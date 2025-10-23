#!/usr/bin/env bash
set -euo pipefail

# Minimal setup script for observability lab on kind
CLUSTER_NAME="observability-lab"
NAMESPACE="observability"

echo "Creating kind cluster ${CLUSTER_NAME}..."
cat <<EOF | kind create cluster --name ${CLUSTER_NAME} --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
- role: worker
- role: worker
EOF

kubectl create ns ${NAMESPACE} || true

echo "Installing Prometheus & Grafana via Helm..."
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts || true
helm repo add grafana https://grafana.github.io/helm-charts || true
helm repo add jaegertracing https://jaegertracing.github.io/helm-charts || true
helm repo update

# Prometheus + Alertmanager + Grafana (kube-prometheus-stack includes all three)
helm install prometheus prometheus-community/kube-prometheus-stack \
  -n ${NAMESPACE} \
  --create-namespace \
  --set prometheus.prometheusSpec.maximumStartupDurationSeconds=300 \
  --set alertmanager.enabled=true \
  --wait

# Loki (for logs)
helm install loki grafana/loki-stack \
  -n ${NAMESPACE} \
  --set promtail.enabled=true \
  --set grafana.enabled=false \
  --wait

# Tempo (for tracing)
helm install tempo grafana/tempo \
  -n ${NAMESPACE} \
  --wait

# Jaeger (alternative/additional tracing - can coexist with Tempo)
helm install jaeger jaegertracing/jaeger \
  -n ${NAMESPACE} \
  --set provisionDataStore.cassandra=false \
  --set allInOne.enabled=true \
  --set storage.type=memory \
  --set query.enabled=false \
  --set collector.enabled=false \
  --set agent.enabled=false \
  --wait

# Deploy OpenTelemetry Collector
kubectl apply -f k8s/otel-collector.yaml -n ${NAMESPACE}

# Build and load demo service images into kind
echo "Building demo services images..."
docker build -t service-a:latest ./service-a
docker build -t service-b:latest ./service-b

kind load docker-image service-a:latest --name ${CLUSTER_NAME}
kind load docker-image service-b:latest --name ${CLUSTER_NAME}

# Deploy demo services
kubectl apply -f k8s/services.yaml -n ${NAMESPACE}

# Wait for deployments
kubectl rollout status deployment/service-a -n ${NAMESPACE}
kubectl rollout status deployment/service-b -n ${NAMESPACE}

echo ""
echo "=========================================="
echo "Setup complete! All components deployed:"
echo "=========================================="
echo "✅ Prometheus (metrics)"
echo "✅ Alertmanager (alerts)"
echo "✅ Grafana (visualization)"
echo "✅ Loki + Promtail (logs)"
echo "✅ Tempo (tracing)"
echo "✅ Jaeger (tracing alternative)"
echo "✅ OpenTelemetry Collector"
echo "✅ Demo microservices (service-a, service-b)"
echo ""
echo "Access services via port-forward:"
echo "  Grafana:      kubectl port-forward svc/prometheus-grafana 3000:80 -n ${NAMESPACE}"
echo "  Prometheus:   kubectl port-forward svc/prometheus-operated 9090:9090 -n ${NAMESPACE}"
echo "  Alertmanager: kubectl port-forward svc/prometheus-kube-prometheus-alertmanager 9093:9093 -n ${NAMESPACE}"
echo "  Jaeger UI:    kubectl port-forward svc/jaeger-query 16686:16686 -n ${NAMESPACE}"
echo ""
echo "Generate traffic:"
echo "  kubectl apply -f k8s/traffic-generator.yaml -n ${NAMESPACE}"
echo ""
