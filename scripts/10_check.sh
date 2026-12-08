#!/usr/bin/env bash
# Байршуулалт, бэлэн байдал, DNS-ээр дотоод дуудлага, API гэрээ, CI-commit-tag холбоосын нотолгоо.
source "$(dirname "$0")/lib.sh"
OUT=evidence/10_deploy.txt; : > "$OUT"
note "### 10_deploy.txt  $(date '+%Y-%m-%d %H:%M:%S %z')"
section "Орчин ба хувилбар"
run "sw_vers 2>/dev/null | head -2; uname -m"
run "kubectl version 2>/dev/null | head -2"
run "kubectl get nodes -o wide"
run "istioctl version"
run "docker version --format 'Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'"
section "CI/CD: commit — run — image tag"
run "git log --oneline -8"
run "cat releases.log"
run "gh run list --limit 5 --json databaseId,headSha,status,conclusion,displayTitle,createdAt --template '{{range .}}{{.databaseId}}  {{printf \"%.7s\" .headSha}}  {{.status}}/{{.conclusion}}  {{.createdAt}}  {{.displayTitle}}{{\"\\n\"}}{{end}}'"
RUN=$(gh run list --limit 1 --json databaseId -q '.[0].databaseId')
run "gh run view $RUN"
section "Argo CD"
run "kubectl -n argocd get application msa-devops -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision"
section "Kubernetes нөөц ба бэлэн байдал"
run "kubectl -n $NS get deploy -o custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,REPLICAS:.spec.replicas,IMAGE:.spec.template.spec.containers[0].image"
run "kubectl -n $NS get pods -o wide"
run "kubectl -n $NS get svc,endpoints"
run "kubectl -n $NS get destinationrule,virtualservice"
run "kubectl -n $NS get deploy inventory-v1 -o jsonpath='{.spec.template.spec.containers[0].readinessProbe}'; echo"
run "kubectl -n $NS get pods -o 'custom-columns=POD:.metadata.name,READY:.status.conditions[?(@.type==\"Ready\")].status,CONTAINERS:.spec.containers[*].name'"
section "Сервисийн DNS нэрээр дотоод дуудлага (order pod → inventory)"
run "kubectl -n $NS exec deploy/order -c order -- node -e \"fetch('http://inventory.msa.svc.cluster.local:8080/inventory/SKU-1001').then(async r=>console.log(r.status, 'x-inventory-version='+r.headers.get('x-inventory-version'), await r.text()))\""
section "Захиалгын API-ийн эцсийн хариу (кластер доторх клиентээс)"
cat > /tmp/msa_api_check.js <<'JS'
const B='http://order.msa.svc.cluster.local';
const show=async(l,p,o)=>{const r=await fetch(B+p,o);console.log(l.padEnd(34),r.status,await r.text());};
const post=(b)=>({method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(b)});
(async()=>{
await show('GET availability SKU-1001 qty=2','/api/orders/availability?sku=SKU-1001&qty=2');
await show('GET availability SKU-1003 (0 ш)','/api/orders/availability?sku=SKU-1003&qty=1');
await show('GET availability SKU-9999','/api/orders/availability?sku=SKU-9999');
await show('GET availability qty=0 (буруу)','/api/orders/availability?sku=SKU-1001&qty=0');
await show('POST /api/orders SKU-1004 x2','/api/orders',post({sku:'SKU-1004',qty:2}));
await show('POST /api/orders SKU-1003 x1','/api/orders',post({sku:'SKU-1003',qty:1}));
})();
JS
kubectl -n loadtest delete pod apicheck --ignore-not-found >/dev/null 2>&1
run "kubectl -n loadtest run apicheck --image=$(order_image) --restart=Never --rm -i --quiet --command -- node -e \"\$(cat /tmp/msa_api_check.js)\""
section "order логийн сүүлийн мөрүүд"
run "kubectl -n $NS logs deploy/order -c order --tail=6"
note; note "Нотолгоо: $OUT"
