#!/usr/bin/env bash
# Argo CD-д msa-devops аппыг бүртгэж, v1-ийг байршуулна. Суурь VirtualService-ийг (100% v1) урьдчилан тавина.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! kubectl get ns argocd >/dev/null 2>&1; then
  kubectl create namespace argocd
  kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
fi
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
kubectl apply -f mesh/vs-baseline.yaml
kubectl apply -f argocd/application.yaml
kubectl -n argocd annotate application msa-devops argocd.argoproj.io/refresh=hard --overwrite >/dev/null
echo "Argo CD sync хийхийг хүлээж байна..."
until kubectl -n msa get deploy order inventory-v1 >/dev/null 2>&1; do sleep 3; done
kubectl -n msa rollout status deploy/inventory-v1 --timeout=300s
kubectl -n msa rollout status deploy/order --timeout=300s
kubectl -n msa get pods -o wide
kubectl -n argocd get application msa-devops
