# Déroulé des actes 1 et 5 (pilote : Aya)

Répété depuis zéro sur AWS le 5 décembre 2026 (acte 1 : environ 4 min ; session complète : 8 min). Prévoir environ 15 minutes pour les deux actes, `destroy` compris.

## Avant de commencer (la veille)

- [ ] `AWS_PROFILE=supportops aws sts get-caller-identity` répond.
- [ ] La clé Age est présente (`~/.config/sops/age/keys.txt`) et `sops -d deploy/secrets/supportops-secrets.enc.yaml` marche.
- [ ] `git switch main && git pull` : Argo CD déploie ce qui est sur `main`.
- [ ] Dernière CI verte sur `main`, images du SHA de `prod.yaml` présentes sur GHCR.
- [ ] Rien ne tourne : `terraform -chdir=infrastructure/terraform state list` est vide.

## Acte 1 : infrastructure, K3s, secrets déchiffrés

```bash
ARGOCD=1 scripts/aws-up.sh          # une confirmation Terraform ("yes"), puis plus aucune manipulation
export KUBECONFIG=$PWD/kubeconfig
```

À montrer et à dire :

| Montrer | Commande | À expliquer |
|---|---|---|
| Le plan Terraform (16 ressources) | affiché avant la confirmation | VPC, groupe de sécurité, IP élastique, instance ; SSH/API limités à mon IP |
| Nœud K3s | `kubectl get nodes` | installé par cloud-init au premier démarrage |
| Argo CD | `kubectl -n argocd get applications` | deux Applications : secrets et application |
| Secrets | `kubectl -n supportops get secret supportops-secrets` ; `head -12 deploy/secrets/supportops-secrets.enc.yaml` | chiffré dans Git, déchiffré **dans le cluster** par KSOPS ; la clé Age n'est jamais dans Git |
| HTTPS | `https://<ip-avec-tirets>.sslip.io/` | certificat auto-signé par défaut de Traefik |

Puis les comptes de démo : `kubectl -n supportops exec deploy/api -c api -- python -m app.seed`
(si l'API est un Rollout : remplacer `deploy/api` par le nom d'un pod `api`).

## Acte 5 : self-healing, perte volontaire, restauration (pilote Aya, copilote Doha)

```bash
scripts/demo-acte5.sh
```

Le script ajoute commentaires et incident, compte les 6 tables, sauvegarde, supprime le pod Redis (recréé en ≈ 5 s),
vide les tickets, restaure sur une base vierge (≈ 5 s) et compare. La dernière ligne attendue commence par `PROOF:`.

## Fin (obligatoire)

```bash
scripts/aws-down.sh                 # doit finir par "Nothing billable left"
```

## Si quelque chose casse

| Symptôme | Cause probable | Action |
|---|---|---|
| SSH ou `kubectl` refusés | IP publique changée depuis l'`apply` | relancer `scripts/aws-up.sh` (met à jour le groupe de sécurité) |
| Application `supportops-secrets` en erreur | clé Age absente du cluster | `scripts/argocd-age-key.sh` puis `kubectl -n argocd rollout restart deploy/argocd-repo-server` |
| `argocd-repo-server` en `Init:CrashLoopBackOff` | patch KSOPS | `kubectl -n argocd logs <pod> -c install-ksops` |
| Pods en attente du Secret | Argo CD n'a pas encore synchronisé | attendre, puis `kubectl -n argocd get applications` |
| Argo CD indisponible | panne ou réseau | plan B (§5.2) : `scripts/secrets-apply.sh` puis `helm upgrade --install` avec `prod.yaml` |
