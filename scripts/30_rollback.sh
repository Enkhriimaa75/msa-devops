#!/usr/bin/env bash
# Буцаалт: (1) mesh — VirtualService-ээр v2-ийн жинг 0; (2) GitOps — inventory-v2 replicas 0 commit → Argo CD.
source "$(dirname "$0")/lib.sh"
OUT=evidence/30_rollback.txt; : > "$OUT"
note "### 30_rollback.txt  $(date '+%Y-%m-%d %H:%M:%S %z')"
section "1. Mesh буцаалт: 100% v1"
run "kubectl apply -f mesh/vs-rollback.yaml"
sleep 8
run route_check
mesh_snapshot > /tmp/mesh_before
START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
section "Буцаалтын дараах шалгалт: 100 хүсэлт"
lg lg-rollback --url "$URL" --n 100 --c 10 --label rollback --timeout 5000 > /tmp/lg_out
grep -v '^REQ' /tmp/lg_out | tee -a "$OUT"
grep '^SUMMARY ' /tmp/lg_out | sed 's/^SUMMARY //' >> evidence/summary.jsonl
sleep 3
mesh_snapshot > /tmp/mesh_after
section "Mesh метрик — буцаалтын цонх"
mesh_delta /tmp/mesh_before /tmp/mesh_after | tee -a "$OUT"
section "Лог: цонхонд inventory-v2-т ирсэн хүсэлт"
for d in inventory-v1 inventory-v2; do
  n=$(kubectl -n $NS logs deploy/$d -c inventory --since-time="$START" 2>/dev/null | grep -c '"path":"/inventory/SKU-1001"')
  note "  $d: $n мөр"
done
section "2. GitOps буцаалт: inventory-v2 replicas 1 → 0 (git commit → Argo CD)"
git pull -q --rebase origin main
perl -pi -e 's/replicas: 1/replicas: 0/' k8s/inventory-v2.yaml
run "git diff --stat"
git add k8s/inventory-v2.yaml && git commit -q -m "rollback: inventory-v2 replicas 0 (v2-ийн туршилт шалгуур хангаагүй)" && git push -q origin main
run "git log --oneline -3"
argo_refresh
until [ "$(kubectl -n $NS get deploy inventory-v2 -o jsonpath='{.spec.replicas}')" = 0 ]; do sleep 3; done
sleep 5
run "kubectl -n $NS get deploy"
run "kubectl -n $NS get pods"
run "kubectl -n argocd get application msa-devops -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision"
section "v1 хэвийн хариулж байна"
lg lg-after --url "$URL" --n 20 --c 5 --label after-rollback --quiet | tee -a "$OUT"
note; note "Нотолгоо: $OUT"
