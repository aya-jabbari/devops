#!/usr/bin/env bash
# Tear down the AWS K3s node and PROVE nothing billable is left (instance, Elastic IP, EBS volume, key pair).
# Usage: scripts/aws-down.sh          (asks for terraform confirmation; AUTO_APPROVE=1 to skip it)
# Env:   AWS_PROFILE (default supportops). Destroys the cluster and all its data: take a backup first if needed.
set -euo pipefail

cd "$(dirname "$0")/.."
export AWS_PROFILE="${AWS_PROFILE:-supportops}"
export PATH="$HOME/.local/bin:$PATH"
TF="terraform -chdir=infrastructure/terraform"
LOG="infrastructure/terraform/sessions.log"
REGION="${AWS_REGION:-$(aws configure get region || echo eu-north-1)}"
stamp() { date -u +%Y-%m-%dT%H:%M:%SZ; }

ip="$($TF output -raw public_ip 2>/dev/null || true)"

printf '==> terraform destroy\n'
if [ "${AUTO_APPROVE:-0}" = "1" ]; then $TF destroy -input=false -auto-approve; else $TF destroy -input=false; fi
echo "$(stamp) destroy-done" >> "$LOG"

printf '\n==> Leftovers in %s (all must be 0)\n' "$REGION"
left=0
check() {
  local n; n="$(aws ec2 "$2" --region "$REGION" "${@:3}" --output text)"
  printf '%-14s %s\n' "$1" "$n"; [ "$n" = "0" ] || left=1
}
check instances   describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
                  --query 'length(Reservations)'
check elastic-ips describe-addresses  --query 'length(Addresses)'
check volumes     describe-volumes    --query 'length(Volumes)'
check key-pairs   describe-key-pairs  --query 'length(KeyPairs)'
printf '%-14s %s\n' "tf-state" "$($TF state list 2>/dev/null | wc -l)"

[ -n "$ip" ] && ssh-keygen -R "$ip" >/dev/null 2>&1 || true
rm -f kubeconfig                                   # points at a server that no longer exists

if [ "$left" -ne 0 ]; then
  echo "WARNING: billable resources remain in ${REGION}: check the AWS console now." >&2; exit 1
fi
echo "Nothing billable left. Session times for docs/rapport-couts.md:"
tail -3 "$LOG"
