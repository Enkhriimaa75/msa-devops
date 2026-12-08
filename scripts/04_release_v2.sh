#!/usr/bin/env bash
# Нөөцийн сервисийн өөрчлөлт (v2) → commit → CI (тест, build, push, манифест) → Argo CD → inventory-v2 pod.
# VirtualService 100% v1 хэвээр тул v2 асав ч траффик авахгүй.
set -euo pipefail
cd "$(dirname "$0")/.."
git pull -q --rebase origin main
cp changes/inventory-v2/server.js changes/inventory-v2/VERSION services/inventory/
git add services/inventory
git commit -m "feat(inventory): v2 — хариунд warehouse (агуулах) талбар нэмэв" 
git push origin main
echo "CI эхлэхийг хүлээж байна..."
SHA=$(git rev-parse HEAD); RUN=""
until [ -n "$RUN" ]; do sleep 5; RUN=$(gh run list --commit "$SHA" --limit 1 --json databaseId -q '.[0].databaseId'); done
echo "CI run: $RUN (commit ${SHA:0:7})"
gh run watch "$RUN" --exit-status
git pull -q --rebase origin main
kubectl -n argocd annotate application msa-devops argocd.argoproj.io/refresh=hard --overwrite >/dev/null
echo "inventory-v2 асахыг хүлээж байна..."
until [ "$(kubectl -n msa get deploy inventory-v2 -o jsonpath='{.spec.replicas}')" = 1 ]; do sleep 3; done
kubectl -n msa rollout status deploy/inventory-v2 --timeout=300s
kubectl -n msa get deploy -o wide
