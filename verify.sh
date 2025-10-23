#!/usr/bin/env bash

# Quick verification script to check all components
NAMESPACE="observability"

echo "=== Checking Observability Stack Components ==="
echo ""

echo "Pods in observability namespace:"
kubectl get pods -n ${NAMESPACE} -o wide
echo ""

echo "Services in observability namespace:"
kubectl get svc -n ${NAMESPACE}
echo ""

echo "=== Component Health Check ==="
echo ""

# Check each component
components=(
    "prometheus-kube-prometheus-operator:Prometheus Operator"
    "prometheus-kube-prometheus-prometheus:Prometheus"
    "prometheus-kube-prometheus-alertmanager:Alertmanager"
    "prometheus-grafana:Grafana"
    "loki:Loki"
    "tempo:Tempo"
    "jaeger:Jaeger"
    "otel-collector:OpenTelemetry Collector"
    "service-a:Demo Service A"
    "service-b:Demo Service B"
)

for item in "${components[@]}"; do
    IFS=':' read -r pod_name component_name <<< "$item"
    if kubectl get pods -n ${NAMESPACE} -l "app.kubernetes.io/name=${pod_name}" 2>/dev/null | grep -q Running || \
       kubectl get pods -n ${NAMESPACE} -l "app=${pod_name}" 2>/dev/null | grep -q Running; then
        echo "✅ ${component_name}"
    else
        echo "❌ ${component_name} - Not running"
    fi
done

echo ""
echo "=== Quick Access Commands ==="
echo ""
echo "Grafana (admin/prom-operator):"
echo "  kubectl port-forward svc/prometheus-grafana 3000:80 -n ${NAMESPACE}"
echo ""
echo "Prometheus:"
echo "  kubectl port-forward svc/prometheus-operated 9090:9090 -n ${NAMESPACE}"
echo ""
echo "Jaeger:"
echo "  kubectl port-forward svc/jaeger-query 16686:16686 -n ${NAMESPACE}"
echo ""
echo "Generate traffic:"
echo "  kubectl apply -f k8s/traffic-generator.yaml -n ${NAMESPACE}"
echo ""
