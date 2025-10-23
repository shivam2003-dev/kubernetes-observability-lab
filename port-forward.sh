#!/usr/bin/env bash

# Smart port-forwarding script for all observability services
# Checks port availability and uses alternatives if needed

NAMESPACE="observability"
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Function to check if a port is available
check_port() {
    local port=$1
    if lsof -Pi :${port} -sTCP:LISTEN -t >/dev/null 2>&1; then
        return 1  # Port is in use
    else
        return 0  # Port is available
    fi
}

# Function to find an available port
find_available_port() {
    local preferred_port=$1
    local alternative_ports=("${@:2}")
    
    if check_port ${preferred_port}; then
        echo ${preferred_port}
        return 0
    fi
    
    # Try alternative ports
    for port in "${alternative_ports[@]}"; do
        if check_port ${port}; then
            echo ${port}
            return 0
        fi
    done
    
    # If all alternatives are taken, find a random available port
    for port in $(seq 8000 8100); do
        if check_port ${port}; then
            echo ${port}
            return 0
        fi
    done
    
    echo "0"
    return 1
}

# Function to start port-forward in background
start_port_forward() {
    local service=$1
    local service_port=$2
    local preferred_port=$3
    local service_name=$4
    shift 4
    local alternative_ports=("$@")
    
    # Check if service exists
    if ! kubectl get svc ${service} -n ${NAMESPACE} >/dev/null 2>&1; then
        echo -e "${RED}❌ Service ${service} not found${NC}"
        return 1
    fi
    
    # Check if service is headless (ClusterIP: None)
    local cluster_ip=$(kubectl get svc ${service} -n ${NAMESPACE} -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
    local target=""
    
    if [ "${cluster_ip}" == "None" ]; then
        # Headless service - find a pod instead
        local pod_name=$(kubectl get pods -n ${NAMESPACE} -l "app.kubernetes.io/instance=${service%%"-"*}" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
        if [ -z "${pod_name}" ]; then
            # Try alternate selector
            pod_name=$(kubectl get pods -n ${NAMESPACE} --selector=app.kubernetes.io/name=jaeger,app.kubernetes.io/component=all-in-one -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
        fi
        if [ -z "${pod_name}" ]; then
            echo -e "${YELLOW}⚠️  ${service_name}: No pod found for headless service${NC}"
            return 1
        fi
        target="pod/${pod_name}"
    else
        target="svc/${service}"
    fi
    
    # Find available port
    local local_port=$(find_available_port ${preferred_port} "${alternative_ports[@]}")
    
    if [ "${local_port}" == "0" ]; then
        echo -e "${RED}❌ ${service_name}: No available ports found${NC}"
        return 1
    fi
    
    # Kill any existing port-forward for this service
    pkill -f "port-forward.*${service}" 2>/dev/null
    
    # Start port-forward in background
    kubectl port-forward ${target} ${local_port}:${service_port} -n ${NAMESPACE} > /dev/null 2>&1 &
    local pid=$!
    
    # Wait a moment and check if it's still running
    sleep 2
    if ps -p ${pid} > /dev/null 2>&1; then
        if [ "${local_port}" != "${preferred_port}" ]; then
            echo -e "${YELLOW}⚠️  ${service_name}: Port ${preferred_port} was busy, using ${local_port}${NC}"
        else
            echo -e "${GREEN}✅ ${service_name}: http://localhost:${local_port}${NC}"
        fi
        
        # Save the mapping
        echo "${service_name}|${local_port}|${pid}" >> /tmp/observability-ports.txt
        return 0
    else
        echo -e "${RED}❌ ${service_name}: Failed to start port-forward${NC}"
        return 1
    fi
}

# Function to stop all port-forwards
stop_all() {
    echo -e "${YELLOW}Stopping all port-forwards...${NC}"
    
    if [ -f /tmp/observability-ports.txt ]; then
        while IFS='|' read -r name port pid; do
            if ps -p ${pid} > /dev/null 2>&1; then
                kill ${pid} 2>/dev/null
                echo -e "${GREEN}✓ Stopped ${name}${NC}"
            fi
        done < /tmp/observability-ports.txt
        rm /tmp/observability-ports.txt
    fi
    
    # Also kill any kubectl port-forward processes for observability namespace
    pkill -f "kubectl port-forward.*observability" 2>/dev/null
    
    echo -e "${GREEN}All port-forwards stopped${NC}"
}

# Function to show current port-forwards
show_status() {
    echo -e "${GREEN}=== Active Port Forwards ===${NC}"
    echo ""
    
    if [ ! -f /tmp/observability-ports.txt ]; then
        echo "No active port-forwards found"
        return
    fi
    
    while IFS='|' read -r name port pid; do
        if ps -p ${pid} > /dev/null 2>&1; then
            echo -e "${GREEN}✅ ${name}: http://localhost:${port} (PID: ${pid})${NC}"
        else
            echo -e "${RED}❌ ${name}: Process died (PID: ${pid})${NC}"
        fi
    done < /tmp/observability-ports.txt
    
    echo ""
    echo "To stop all: ./port-forward.sh stop"
}

# Main script
case "${1}" in
    stop)
        stop_all
        exit 0
        ;;
    status)
        show_status
        exit 0
        ;;
    start|"")
        # Clear old mapping file
        rm -f /tmp/observability-ports.txt
        
        echo -e "${GREEN}=== Starting Port Forwards for Observability Stack ===${NC}"
        echo ""
        
        # Start all port-forwards with alternatives
        # Format: service service_port preferred_port service_name [alternative_ports...]
        start_port_forward "prometheus-grafana" "80" "3000" "Grafana" "3001" "3002" "3003"
        start_port_forward "prometheus-operated" "9090" "9090" "Prometheus" "9091" "9092" "9093"
        start_port_forward "prometheus-kube-prometheus-alertmanager" "9093" "9094" "Alertmanager" "9095" "9096" "9097"
        start_port_forward "jaeger-query" "16686" "16686" "Jaeger UI" "16687" "16688" "16689"
        start_port_forward "tempo" "3100" "3100" "Tempo" "3101" "3102" "3103"
        start_port_forward "loki" "3100" "3200" "Loki" "3201" "3202" "3203"
        
        echo ""
        echo -e "${GREEN}=== Summary ===${NC}"
        echo ""
        show_status
        
        echo ""
        echo -e "${YELLOW}Service Credentials:${NC}"
        echo "  Grafana: admin / prom-operator"
        echo ""
        echo -e "${YELLOW}📖 Interactive Access Guide:${NC}"
        echo "  open access-guide.html"
        echo ""
        echo -e "${YELLOW}⚠️  Note:${NC}"
        echo "  • Loki (port 3200) is API-only - no web UI"
        echo "  • Access Loki logs through Grafana → Explore → Loki datasource"
        echo "  • Tempo is backend-only - view traces in Grafana or Jaeger UI"
        echo ""
        echo -e "${YELLOW}Commands:${NC}"
        echo "  Check status: ./port-forward.sh status"
        echo "  Stop all:     ./port-forward.sh stop"
        echo ""
        echo -e "${YELLOW}Generate traffic:${NC}"
        echo "  kubectl apply -f k8s/traffic-generator.yaml -n ${NAMESPACE}"
        echo ""
        ;;
    *)
        echo "Usage: $0 {start|stop|status}"
        echo ""
        echo "  start   - Start all port-forwards (default)"
        echo "  stop    - Stop all port-forwards"
        echo "  status  - Show current port-forward status"
        exit 1
        ;;
esac
