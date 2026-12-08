#!/usr/bin/env bash
# v2 асаасны дараа ажиллуулна: нотолгоо → 3 нөхцөлийн туршилт → буцаалт → evidence.tar.gz
cd "$(dirname "$0")/.."
bash scripts/10_check.sh
bash scripts/20_experiments.sh
bash scripts/30_rollback.sh
kubectl -n msa logs deploy/order -c order --tail=2000 > evidence/order.log 2>/dev/null
tar czf evidence.tar.gz evidence
echo; echo "Бүх нотолгоо: $(pwd)/evidence.tar.gz"
