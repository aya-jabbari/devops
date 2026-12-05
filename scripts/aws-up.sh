#!/usr/bin/env bash
# Bring up the AWS K3s node and its platform layer (Aya's pole) in one command:
#   preflight -> terraform apply -> kubeconfig -> node Ready -> HTTPS (Traefik) -> secrets.
# Argo CD, Argo Rollouts, Prometheus and the app itself are installed afterwards by their owners.
# Usage: scripts/aws-up.sh            (asks for terraform confirmation; AUTO_APPROVE=1 to skip it)
# Env:   ARGOCD=1 installs Argo CD + KSOPS and deploys the app; AWS_PROFILE (default supportops); EXTRA_ADMIN_CIDRS="a.b.c.d/32,..." to also allow teammates.
# Costs money while the node runs: finish with scripts/aws-down.sh.
set -euo pipefail

cd "$(dirname "$0")/.."
export AWS_PROFILE="${AWS_PROFILE:-supportops}"
export PATH="$HOME/.local/bin:$PATH"
TF="terraform -chdir=infrastructure/terraform"
LOG="infrastructure/terraform/sessions.log"     # local only (ignored by Git): feeds docs/rapport-couts.md
step() { printf '\n==> %s\n' "$1"; }
stamp() { date -u +%Y-%m-%dT%H:%M:%SZ; }

step "Preflight"
for tool in terraform aws kubectl sops ssh openssl; do
  command -v "$tool" >/dev/null || { echo "ERROR: $tool not found in PATH." >&2; exit 1; }
done
aws sts get-caller-identity --query Arn --output text
[ -f infrastructure/terraform/terraform.tfvars ] \
  || { echo "ERROR: infrastructure/terraform/terraform.tfvars missing (copy terraform.tfvars.example)." >&2; exit 1; }
# Home IPs change often: allow the CURRENT public IP (plus EXTRA_ADMIN_CIDRS) instead of trusting terraform.tfvars.
my_ip="$(curl -4 -s --max-time 5 ifconfig.me)"
[[ "$my_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "ERROR: cannot detect your public IP." >&2; exit 1; }
cidrs="\"${my_ip}/32\""
IFS=',' read -ra extra <<< "${EXTRA_ADMIN_CIDRS:-}"
for c in "${extra[@]}"; do [ -n "$c" ] && cidrs+=",\"${c}\""; done
ADMIN_VAR="admin_cidrs=[${cidrs}]"
echo "SSH, Kubernetes API and Argo CD will only accept: ${cidrs}"

step "terraform apply (billing starts now)"
$TF init -input=false >/dev/null
echo "$(stamp) apply-start" >> "$LOG"
if [ "${AUTO_APPROVE:-0}" = "1" ]; then $TF apply -input=false -var "$ADMIN_VAR" -auto-approve
else $TF apply -input=false -var "$ADMIN_VAR"; fi
ip="$($TF output -raw public_ip)"
started="$(stamp)"
echo "${started} apply-done ip=${ip}" >> "$LOG"

step "kubeconfig and node"
ssh-keygen -R "$ip" >/dev/null 2>&1 || true    # an Elastic IP can come back with a new host key
SSH_USER=ubuntu scripts/get-kubeconfig.sh "$ip" kubeconfig
export KUBECONFIG="$PWD/kubeconfig"
kubectl wait --for=condition=Ready node --all --timeout=180s
# K3s installs Traefik through a Helm job: the Deployment appears a little after the node is Ready.
for _ in $(seq 1 60); do kubectl -n kube-system get deploy traefik >/dev/null 2>&1 && break; sleep 5; done
kubectl -n kube-system rollout status deploy/traefik --timeout=300s

step "HTTPS (Traefik default certificate)"
scripts/tls-setup.sh "$ip"

step "Secrets"
if [ "${ARGOCD:-0}" = "1" ]; then
  scripts/argocd-bootstrap.sh                  # Argo CD + KSOPS decrypt the secrets and deploy the app (act 1)
elif kubectl get namespace argocd >/dev/null 2>&1; then
  scripts/argocd-age-key.sh                    # Argo CD present: KSOPS decrypts in the cluster
else
  scripts/secrets-apply.sh                     # no Argo CD: plan B (spec §5.2), decrypted from this machine
  echo "(For act 1 without manual steps: ARGOCD=1 scripts/aws-up.sh)"
fi

step "Ready"
cat <<EOF
Node      : $(kubectl get nodes --no-headers | awk '{print $1, $2, $5}')
SSH       : ssh ubuntu@${ip}
kubectl   : export KUBECONFIG=$PWD/kubeconfig
HTTPS     : https://${ip//./-}.sslip.io/   (self-signed)
Next      : Argo Rollouts (Doha) and Prometheus (Maryam) -- see README "Production (AWS)".
Billing   : running since ${started}. Stop it with scripts/aws-down.sh
EOF
