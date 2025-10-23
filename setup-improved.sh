#!/usr/bin/env bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

CLUSTER_NAME="observability-lab"
NAMESPACE="observability"

echo -e "${GREEN}=== Observability Lab Setup ===${NC}"
echo ""

# Step 1: Create kind cluster
echo -e "${YELLOW}[1/8] Creating kind cluster...${NC}"
if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
    echo "Cluster already exists. Deleting..."
    kind delete cluster --name ${CLUSTER_NAME}
fi

cat <<EOF | kind create cluster --name ${CLUSTER_NAME} --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
- role: worker
- role: worker
EOF
echo -e "${GREEN}✓ Cluster created${NC}"

# Step 2: Create namespace
echo -e "${YELLOW}[2/8] Creating namespace...${NC}"
kubectl create ns ${NAMESPACE} || true
echo -e "${GREEN}✓ Namespace ready${NC}"

# Step 3: Add Helm repos
echo -e "${YELLOW}[3/8] Adding Helm repositories...${NC}"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>/dev/null || true
helm repo add grafana https://grafana.github.io/helm-charts 2>/dev/null || true
helm repo add jaegertracing https://jaegertracing.github.io/helm-charts 2>/dev/null || true
helm repo update > /dev/null
echo -e "${GREEN}✓ Helm repos updated${NC}"

# Step 4: Install Prometheus Stack (includes Prometheus, Alertmanager, Grafana)
echo -e "${YELLOW}[4/8] Installing Prometheus + Alertmanager + Grafana (this takes ~2 minutes)...${NC}"
helm install prometheus prometheus-community/kube-prometheus-stack \
  -n ${NAMESPACE} \
  --set prometheus.prometheusSpec.maximumStartupDurationSeconds=300 \
  --set alertmanager.enabled=true \
  --wait \
  --timeout 10m
echo -e "${GREEN}✓ Prometheus stack installed${NC}"

# Step 5: Install Loki
echo -e "${YELLOW}[5/8] Installing Loki for logs...${NC}"
helm install loki grafana/loki-stack \
  -n ${NAMESPACE} \
  --set promtail.enabled=true \
  --set grafana.enabled=false \
  --wait \
  --timeout 5m
echo -e "${GREEN}✓ Loki installed${NC}"

# Step 6: Install Tempo
echo -e "${YELLOW}[6/8] Installing Tempo for tracing...${NC}"
helm install tempo grafana/tempo \
  -n ${NAMESPACE} \
  --wait \
  --timeout 5m
echo -e "${GREEN}✓ Tempo installed${NC}"

# Step 7: Install Jaeger
echo -e "${YELLOW}[7/8] Installing Jaeger for tracing...${NC}"
helm install jaeger jaegertracing/jaeger \
  -n ${NAMESPACE} \
  --set provisionDataStore.cassandra=false \
  --set allInOne.enabled=true \
  --set storage.type=memory \
  --set query.enabled=false \
  --set collector.enabled=false \
  --set agent.enabled=false \
  --wait \
  --timeout 5m
echo -e "${GREEN}✓ Jaeger installed${NC}"

# Step 8: Deploy OpenTelemetry Collector and demo services
echo -e "${YELLOW}[8/8] Building and deploying demo services...${NC}"

# Deploy OpenTelemetry Collector
kubectl apply -f k8s/otel-collector.yaml -n ${NAMESPACE}

# Build and load demo service images
echo "  Building service-a..."
docker build -t service-a:latest ./service-a -q
echo "  Building service-b..."
docker build -t service-b:latest ./service-b -q

echo "  Loading images into kind..."
kind load docker-image service-a:latest --name ${CLUSTER_NAME}
kind load docker-image service-b:latest --name ${CLUSTER_NAME}

# Deploy services
kubectl apply -f k8s/services.yaml -n ${NAMESPACE}

# Wait for deployments
echo "  Waiting for deployments to be ready..."
kubectl wait --for=condition=available --timeout=120s deployment/otel-collector -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=120s deployment/service-a -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=120s deployment/service-b -n ${NAMESPACE}

echo -e "${GREEN}✓ Demo services deployed${NC}"

echo ""
echo -e "${GREEN}==========================================
Setup Complete! 
==========================================${NC}"
echo ""
echo "✅ Prometheus (metrics storage)"
echo "✅ Alertmanager (alert management)"
echo "✅ Grafana (visualization)"
echo "✅ Loki + Promtail (log aggregation)"
echo "✅ Tempo (distributed tracing)"
echo "✅ Jaeger (distributed tracing alternative)"
echo "✅ OpenTelemetry Collector"
echo "✅ Demo microservices (service-a, service-b)"
echo ""
echo -e "${YELLOW}Access the services:${NC}"
echo ""
echo "  Grafana (user: admin, pass: prom-operator):"
echo "    kubectl port-forward svc/prometheus-grafana 3000:80 -n ${NAMESPACE}"
echo "    → http://localhost:3000"
echo ""
echo "  Prometheus:"
echo "    kubectl port-forward svc/prometheus-operated 9090:9090 -n ${NAMESPACE}"
echo "    → http://localhost:9090"
echo ""
echo "  Alertmanager:"
echo "    kubectl port-forward svc/prometheus-kube-prometheus-alertmanager 9093:9093 -n ${NAMESPACE}"
echo "    → http://localhost:9093"
echo ""
echo "  Jaeger UI:"
echo "    kubectl port-forward svc/jaeger-query 16686:16686 -n ${NAMESPACE}"
echo "    → http://localhost:16686"
echo ""
echo -e "${YELLOW}Generate traffic:${NC}"
echo "  kubectl apply -f k8s/traffic-generator.yaml -n ${NAMESPACE}"
echo ""
echo -e "${YELLOW}View all pods:${NC}"
echo "  kubectl get pods -n ${NAMESPACE}"
echo ""
