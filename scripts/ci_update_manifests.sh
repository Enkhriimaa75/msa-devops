#!/usr/bin/env bash
# CI (ubuntu) дээр ажиллана: шинэ image tag-ийг k8s/ манифестад бичиж, releases.log-д тэмдэглэнэ.
# $1 inventory track (v1|v2)  $2 inventory image (хоосон бол алгасна)  $3 order image  $4 commit sha  $5 run id
set -euo pipefail
TRACK=$1 INV=$2 ORD=$3 SHA=$4 RUN=$5
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
if [ -n "$INV" ]; then
  F="k8s/inventory-${TRACK}.yaml"
  sed -i "s|image: .*inventory-service:.*|image: ${INV}|" "$F"
  [ "$TRACK" = v2 ] && sed -i "s|replicas: 0|replicas: 1|" "$F"     # v2-г анх удаа асаана (траффик VirtualService-ээр хаалттай)
  echo "$TS commit=$SHA run=$RUN inventory-$TRACK image=$INV" >> releases.log
fi
if [ -n "$ORD" ]; then
  sed -i "s|image: .*order-service:.*|image: ${ORD}|" k8s/order.yaml
  echo "$TS commit=$SHA run=$RUN order image=$ORD" >> releases.log
fi
grep -h "image:" k8s/*.yaml
