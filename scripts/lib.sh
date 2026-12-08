#!/usr/bin/env bash
# Mac (bash 3.2) дээр ажиллана. Командыг гаралттайгаар нь evidence файлд бичнэ.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p evidence
for d in "$HOME"/istio-*/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done
export PATH
NS=msa
URL='http://order.msa.svc.cluster.local/api/orders/availability?sku=SKU-1001&qty=1'
OUT=/dev/null
section() { printf '\n==================== %s ====================\n' "$*" | tee -a "$OUT"; }
run() { printf '$ %s\n' "$*" | tee -a "$OUT"; eval "$@" 2>&1 | tee -a "$OUT"; }
note() { printf '%s\n' "$*" | tee -a "$OUT"; }
order_image() { kubectl -n $NS get deploy order -o jsonpath='{.spec.template.spec.containers[0].image}'; }
argo_refresh() { kubectl -n argocd annotate application msa-devops argocd.argoproj.io/refresh=hard --overwrite >/dev/null 2>&1 || true; }

# loadtest namespace-д (sidecar-гүй) нэг удаагийн pod ажиллуулж, логийг буцаана
lg() {
  local name=$1; shift
  kubectl -n loadtest delete pod "$name" --ignore-not-found >/dev/null 2>&1
  kubectl -n loadtest run "$name" --image="$(order_image)" --restart=Never --command -- node tools/loadtest.js "$@" >/dev/null
  kubectl -n loadtest wait --for=jsonpath='{.status.phase}'=Succeeded "pod/$name" --timeout=300s >/dev/null || note "АНХААР: $name pod амжилттай дуусаагүй"
  kubectl -n loadtest logs "$name"
  kubectl -n loadtest delete pod "$name" --wait=false >/dev/null 2>&1
}

# order pod-ийн Envoy sidecar дахь Istio метрик: inventory руу илгээсэн хүсэлт (version, code, flags, тоо)
mesh_snapshot() {
  kubectl -n $NS exec deploy/order -c istio-proxy -- pilot-agent request GET stats/prometheus 2>/dev/null \
  | grep '^istio_requests_total' | grep 'reporter="source"' | grep 'destination_service_name="inventory"' \
  | while read -r line; do
      v=$(printf '%s' "$line" | sed -E 's/.*destination_version="([^"]*)".*/\1/')
      c=$(printf '%s' "$line" | sed -E 's/.*response_code="([^"]*)".*/\1/')
      f=$(printf '%s' "$line" | sed -E 's/.*response_flags="([^"]*)".*/\1/')
      n=$(printf '%s' "$line" | awk '{print $NF}')
      printf '%s %s %s %s\n' "$v" "$c" "$f" "$n"
    done
}
# хоёр snapshot-ийн зөрүү (тухайн цонхонд нэмэгдсэн тоо)
mesh_delta() {
  awk 'NR==FNR { b[$1" "$2" "$3]=$4; next } { k=$1" "$2" "$3; d=$4-(k in b ? b[k] : 0); if (d>0) printf "  version=%-3s response_code=%-4s response_flags=%-4s хүсэлт=%d\n", $1, $2, $3, d }' "$1" "$2"
}
route_check() {
  istioctl proxy-config routes deploy/order -n $NS --name 8080 -o json 2>/dev/null \
  | grep -E -A1 '"name": "outbound\|8080\|v[12]\|inventory' | grep -E 'name|weight' | sed 's/^ *//'
  istioctl proxy-config routes deploy/order -n $NS --name 8080 -o json 2>/dev/null | grep -E 'fixedDelay|"numerator"' | sed 's/^ *//' | head -4
}
