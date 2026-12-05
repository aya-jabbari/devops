#!/usr/bin/env bash
# Install Argo CD with KSOPS on a fresh node, then let Argo CD decrypt the secrets and deploy the app
# (act 1 without manual steps). Safe to re-run. KUBECONFIG must point at the cluster.
# Usage: scripts/argocd-bootstrap.sh
# Env:   ARGOCD_VERSION, DEPLOY_APP=0 to stop after the secrets, SOPS_AGE_KEY_FILE (see argocd-age-key.sh)
# PROD only (AWS node): the Kind lab uses scripts/dev-bootstrap-kind.sh.
set -euo pipefail

cd "$(dirname "$0")/.."
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.1.16}"
step() { printf '\n--> %s\n' "$1"; }

wait_app() { # name, timeout in seconds: wait for Synced + Healthy
  local end=$(( $(date +%s) + $2 )) st=""
  while [ "$(date +%s)" -lt "$end" ]; do
    st="$(kubectl -n argocd get application "$1" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
    [ "$st" = "Synced/Healthy" ] && { echo "$1: $st"; return 0; }
    sleep 10
  done
  echo "ERROR: $1 is '${st}' after $2 s:" >&2
  kubectl -n argocd get application "$1" -o jsonpath='{.status.conditions[*].message}{"\n"}{.status.operationState.message}{"\n"}' >&2
  return 1
}

step "Argo CD ${ARGOCD_VERSION}"
kubectl get namespace argocd >/dev/null 2>&1 || kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml" >/dev/null

step "KSOPS: Age key and repo-server patch"
scripts/argocd-age-key.sh
kubectl -n argocd patch deployment argocd-repo-server --patch-file deploy/argocd/ksops-repo-server-patch.yaml
kubectl -n argocd patch configmap argocd-cm --type merge \
  -p '{"data":{"kustomize.buildOptions":"--enable-alpha-plugins --enable-exec"}}'
for d in argocd-repo-server argocd-server argocd-redis; do
  kubectl -n argocd rollout status "deploy/$d" --timeout=300s
done
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

step "Secrets decrypted by Argo CD"
kubectl apply -f deploy/argocd/application-secrets.yaml
wait_app supportops-secrets 300
kubectl -n supportops get secret supportops-secrets -o name

if [ "${DEPLOY_APP:-1}" = "1" ]; then
  step "Application deployed by Argo CD (deploy/argocd/application-prod.yaml)"
  kubectl apply -f deploy/argocd/application-prod.yaml
  wait_app supportops-prod 600
fi
