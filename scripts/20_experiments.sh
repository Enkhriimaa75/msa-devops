#!/usr/bin/env bash
# Гурван нөхцөл: суурь (100% v1), canary (90/10), саатал (90/10 + 25% дуудлагад 1.5 сек).
# Нөхцөл бүрд: VirtualService → Envoy тохиргоо шалгах → 20 халаалтын хүсэлт → метрик snapshot →
# 200 хүсэлт (зэрэгцээ 10) → метрик зөрүү + логийн тоо.
source "$(dirname "$0")/lib.sh"
N=${N:-200}; C=${C:-10}
: > evidence/summary.jsonl
i=0
for spec in baseline:vs-baseline.yaml canary:vs-canary.yaml delay:vs-delay.yaml; do
  label=${spec%%:*}; vs=${spec#*:}; i=$((i+1))
  OUT="evidence/2${i}_${label}.txt"; : > "$OUT"
  note "### 2${i}_${label}.txt  $(date '+%Y-%m-%d %H:%M:%S %z')   N=$N C=$C"
  section "VirtualService: $vs"
  run "kubectl apply -f mesh/$vs"
  run "grep -vE '^(apiVersion|kind|metadata|  name:|  namespace:)' mesh/$vs"
  sleep 8
  section "order sidecar дахь бодит Envoy route (жин, саатал)"
  run route_check
  section "Халаалт (20 хүсэлт, тооцохгүй)"
  lg "warm-$label" --url "$URL" --n 20 --c 5 --label warmup --quiet | grep 'амжилт' | tee -a "$OUT"
  mesh_snapshot > /tmp/mesh_before
  START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  section "Ачааллын тест: $N хүсэлт, зэрэгцээ $C"
  lg "lg-$label" --url "$URL" --n "$N" --c "$C" --label "$label" --timeout 5000 > /tmp/lg_out
  tee -a "$OUT" < /tmp/lg_out | grep -v '^REQ' 
  grep '^SUMMARY ' /tmp/lg_out | sed 's/^SUMMARY //' >> evidence/summary.jsonl
  sleep 3
  mesh_snapshot > /tmp/mesh_after
  section "Mesh метрик (istio_requests_total, order sidecar, reporter=source) — энэ цонхонд нэмэгдсэн"
  mesh_delta /tmp/mesh_before /tmp/mesh_after | tee -a "$OUT"
  section "Лог: цонхонд нөөцийн pod тус бүрийн хүлээн авсан хүсэлт"
  for d in inventory-v1 inventory-v2; do
    n=$(kubectl -n $NS logs deploy/$d -c inventory --since-time="$START" 2>/dev/null | grep -c '"path":"/inventory/SKU-1001"')
    note "  $d: $n мөр (GET /inventory/SKU-1001)"
  done
  n_to=$(kubectl -n $NS logs deploy/order -c order --since-time="$START" 2>/dev/null | grep -c '"invError":"TIMEOUT"')
  note "  order: invError=TIMEOUT мөр = $n_to"
  section "Логийн жишээ мөр"
  kubectl -n $NS logs deploy/order -c order --since-time="$START" 2>/dev/null | grep -m1 '"invVersion":"v1"' | tee -a "$OUT"
  kubectl -n $NS logs deploy/order -c order --since-time="$START" 2>/dev/null | grep -m1 '"invVersion":"v2"' | tee -a "$OUT"
  kubectl -n $NS logs deploy/order -c order --since-time="$START" 2>/dev/null | grep -m1 '"invError"' | tee -a "$OUT"
  kubectl -n $NS logs deploy/inventory-v2 -c inventory --since-time="$START" 2>/dev/null | grep -m1 '/inventory/SKU-1001' | tee -a "$OUT"
done

OUT=evidence/29_summary.txt; : > "$OUT"
section "Нэгтгэл ба шалгуур (docs/decision-criteria.md)"
python3 - evidence/summary.jsonl <<'PY' | tee -a "$OUT"
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
print(f"{'нөхцөл':10} {'хүсэлт':>6} {'v1':>5} {'v2':>5} {'бусад':>6} {'амжилт%':>8} {'p50':>7} {'p95':>7} {'p99':>7} {'v1 p95':>7} {'v2 p95':>7}")
R = {}
for r in rows:
    bv = r['byVersion']; v1 = bv.get('v1', {}); v2 = bv.get('v2', {})
    other = r['requests'] - v1.get('count', 0) - v2.get('count', 0)
    R[r['label']] = r
    print(f"{r['label']:10} {r['requests']:>6} {v1.get('count',0):>5} {v2.get('count',0):>5} {other:>6} {r['successRate']:>8} {r['latencyMs']['p50']:>7} {r['latencyMs']['p95']:>7} {r['latencyMs']['p99']:>7} {str(v1.get('p95','-')):>7} {str(v2.get('p95','-')):>7}")
    print(f"{'':10} цонх {r['windowStart']} → {r['windowEnd']} ({r['durationSec']} с), төлөв {r['byStatus']}")
c, d = R.get('canary'), R.get('delay')
def res(ok): return 'PASS' if ok else 'FAIL'
if c:
    v1 = c['byVersion'].get('v1', {}); v2 = c['byVersion'].get('v2', {})
    share = 100 * v2.get('count', 0) / c['requests']
    print(f"C1 canary амжилт {c['successRate']}% ≥ 99%  → {res(c['successRate'] >= 99)}")
    if v2.get('p95') is not None and v1.get('p95') is not None:
        print(f"C2 v2 p95 {v2['p95']} мс ≤ v1 p95 {v1['p95']} + 50 мс → {res(v2['p95'] <= v1['p95'] + 50)}")
    print(f"C3 v2-ийн хувь {share:.1f}% (5–15%) → {res(5 <= share <= 15)}")
if d:
    print(f"C4 саатал: амжилт {d['successRate']}% ≥ 95% БА p95 {d['latencyMs']['p95']} мс ≤ 1000 мс → {res(d['successRate'] >= 95 and d['latencyMs']['p95'] <= 1000)}")
PY
note; note "Нотолгоо: evidence/2*_*.txt, evidence/29_summary.txt"
