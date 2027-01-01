#!/usr/bin/env bash
# Builds the image, loads it into a local kind cluster, and installs the Helm chart.
# Pass --monitoring to also install kube-prometheus-stack (Prometheus + Grafana).
set -euo pipefail
cd "$(dirname "$0")/.."

CLUSTER=infra-platform
NS=infra-platform
IMAGE=infra-platform:dev
METRICS_SERVER_VERSION=v0.9.2

for tool in docker kind kubectl helm; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool is not installed." >&2; exit 1; }
done

if ! grep -qx "$CLUSTER" <<<"$(kind get clusters)"; then
  echo ">> Creating kind cluster '$CLUSTER'"
  kind create cluster --name "$CLUSTER" --config deploy/kind/kind-config.yaml
fi

echo ">> Installing metrics-server (needed by the HPA)"
kubectl apply -f "https://github.com/kubernetes-sigs/metrics-server/releases/download/${METRICS_SERVER_VERSION}/components.yaml"
# kind uses self-signed kubelet certificates (lab only)
kubectl patch -n kube-system deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' || true

SET_MONITORING=(--set monitoring.serviceMonitor.enabled=false --set monitoring.prometheusRule.enabled=false)
if [ "${1:-}" = "--monitoring" ]; then
  echo ">> Installing kube-prometheus-stack"
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
  helm repo update >/dev/null
  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
    --namespace monitoring --create-namespace \
    -f monitoring/kube-prometheus-stack-values.yaml --wait --timeout 10m
  SET_MONITORING=()
fi

echo ">> Building $IMAGE and loading it into kind"
docker build -t "$IMAGE" .
kind load docker-image "$IMAGE" --name "$CLUSTER"

echo ">> Installing the chart"
helm upgrade --install infra-platform deploy/helm/infra-platform \
  --namespace "$NS" --create-namespace \
  -f deploy/helm/infra-platform/values-kind.yaml ${SET_MONITORING[@]+"${SET_MONITORING[@]}"} \
  --wait --timeout 3m

kubectl -n "$NS" get deploy,svc,hpa,pods
echo ">> Try it: curl http://localhost:8080/health"
