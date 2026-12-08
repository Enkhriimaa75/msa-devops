# MSA DevOps — захиалга ба нөөцийн сервис (v1/v2, Istio canary)

| Хавтас | Агуулга |
|---|---|
| `services/order` | Захиалгын сервис (Node 22, гадны сангүй). `tools/loadtest.js` — ачааллын тест |
| `services/inventory` | Нөөцийн сервис v1 (`VERSION` 1.0.0) |
| `changes/inventory-v2` | v2 өөрчлөлт (warehouse талбар, `VERSION` 2.0.0) — `04_release_v2.sh` хуулж commit хийнэ |
| `k8s/` | Argo CD-ийн удирддаг манифест (Namespace, Deployment, Service, DestinationRule) |
| `mesh/` | VirtualService: baseline 100/0, canary 90/10, delay 90/10+fault, rollback 100/0 |
| `.github/workflows/ci.yaml` | test → multi-arch build/push → `k8s/` дахь tag-ийг commit (GitOps) |
| `docs/decision-criteria.md` | Туршилтаас өмнө тогтоосон шийдвэрийн шалгуур |

Дараалал (Mac, Docker Desktop Kubernetes):
```
bash scripts/01_setup_repo.sh      # GitHub репо, secret, v1 push → CI #1
bash scripts/02_install_istio.sh   # Istio minimal
bash scripts/03_argocd_app.sh      # Argo CD app, 100% v1 VirtualService
bash scripts/04_release_v2.sh      # v2 commit → CI #2 → inventory-v2 pod
bash scripts/run_experiments.sh    # нотолгоо, 3 нөхцөл, буцаалт → evidence.tar.gz
```
Локал тест: `node --test services/*/test/*.test.js`
