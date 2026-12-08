#!/usr/bin/env bash
# Docker Desktop Kubernetes дээр Istio (minimal profile = зөвхөн istiod) суулгана.
set -euo pipefail
cd "$(dirname "$0")/.."
kubectl config use-context docker-desktop >/dev/null
for d in "$HOME"/istio-*/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done
if ! command -v istioctl >/dev/null; then
  (cd "$HOME" && curl -sL https://istio.io/downloadIstio | sh -)
  for d in "$HOME"/istio-*/bin; do PATH="$d:$PATH"; done
fi
istioctl version --remote=false
istioctl install --set profile=minimal -y
kubectl -n istio-system rollout status deploy/istiod --timeout=300s
kubectl apply -f k8s/namespace.yaml
kubectl create namespace loadtest --dry-run=client -o yaml | kubectl apply -f -
kubectl get ns msa loadtest --show-labels
