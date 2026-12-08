#!/usr/bin/env bash
# GitHub репо үүсгэж, Docker Hub secret тохируулаад v1 кодыг push хийнэ (CI #1).
set -euo pipefail
cd "$(dirname "$0")/.."
DH_USER=${DH_USER:-enkhriimaa}
OWNER=$(gh api user -q .login)
echo "GitHub хэрэглэгч: $OWNER   Docker Hub: $DH_USER"
perl -pi -e "s/GITHUB_OWNER/$OWNER/" argocd/application.yaml
perl -pi -e "s|docker.io/enkhriimaa/|docker.io/$DH_USER/|" k8s/*.yaml
[ -d .git ] || git init -q -b main
git add -A
git commit -q -m "feat: order + inventory v1, k8s манифест, Istio, CI, шийдвэрийн шалгуур" || true
gh repo view "$OWNER/msa-devops" >/dev/null 2>&1 || gh repo create msa-devops --public --source=. --remote=origin
git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$OWNER/msa-devops.git"
gh secret set DOCKERHUB_USERNAME --body "$DH_USER" --repo "$OWNER/msa-devops"
echo ">>> Docker Hub-ийн Read & Write access token-оо доор paste хийгээд Enter дарна (дэлгэцэнд харагдахгүй):"
gh secret set DOCKERHUB_TOKEN --repo "$OWNER/msa-devops"
git push -u origin main
echo "CI эхлэхийг хүлээж байна..."
SHA=$(git rev-parse HEAD); RUN=""
until [ -n "$RUN" ]; do sleep 5; RUN=$(gh run list --repo "$OWNER/msa-devops" --commit "$SHA" --limit 1 --json databaseId -q '.[0].databaseId'); done
echo "CI run: $RUN (commit ${SHA:0:7})"
gh run watch "$RUN" --repo "$OWNER/msa-devops" --exit-status
git pull -q --rebase origin main
echo; echo "== CI #1 дууслаа. Манифест дахь image:"; grep -h "image:" k8s/*.yaml
