# Avancement : pôle Aya (Cloud, données et résilience)

Mis à jour le 3 décembre 2026 (semaine 5). Référence : cahier des charges v2.1 (§5, §6, §7).

Légende : ✅ fait et vérifié · 🟡 écrit, vérifié partiellement (local ou sans cluster) · ⬜ pas commencé

## Infrastructure cloud

AWS, compte de l'équipe sur le Free plan : région `eu-north-1` (Stockholm, imposée par le Free plan), une instance
`m7i-flex.large` (seul type éligible assez grand), un seul nœud K3s. Première session réelle le 22 novembre 2026.

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| Terraform : VPC, sous-réseau, groupe de sécurité minimal, IP élastique, VM Ubuntu, clé SSH | ✅ | `infrastructure/terraform/` | `apply` (16 ressources) et `destroy` le 22/11 ; plan suivant à `No changes` après correction du remplacement en boucle |
| cloud-init : K3s sans intervention | ✅ | `cloud-init.yaml` | Nœud `Ready` environ 1 min après la création de l'instance |
| Export du kubeconfig | ✅ | `scripts/get-kubeconfig.sh` | `kubectl` depuis le poste, API limitée à l'IP d'administration |
| Bring-up et teardown en une commande | 🟡 | `scripts/aws-up.sh`, `scripts/aws-down.sh` | Contrôles préalables et vérification des restes testés contre le vrai compte (lecture seule) ; enchaînement complet à rejouer à la prochaine session |
| Règle de pare-feu et sortie Terraform pour Argo CD | ✅ | `network.tf`, `outputs.tf` | Port 30443 limité à l'IP d'administration ; `0.0.0.0/0` refusé par validation |
| Job CI de validation Terraform (§5.3, avec Maryam) | ✅ | `.github/workflows/ci.yml` | Exécuté à chaque PR (CI verte sur `main`) |
| Accès de l'équipe au compte | ✅ | `docs/guide-acces-aws.md` | Utilisateur IAM `aya`, aucune clé dans Git |
| Rapport de coûts | 🟡 | `docs/rapport-couts.md` | Prix unitaires officiels, estimation de la session 1 (≈ 0,09 $), projections ; coût réel Cost Explorer à relever |

## Secrets, données, réseau

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| SOPS + Age : règles, Secret chiffré, contrôle anti-clair | ✅ | `.sops.yaml`, `deploy/secrets/`, `scripts/` | 3 destinataires (Aya, Maryam, Doha, PR #21) ; ma clé déchiffre toujours |
| Rotation de clé | ✅ | `docs/secrets-sops-age.md` | Rejouée le 9/11 : l'ancienne clé est refusée après retrait |
| Secrets déchiffrés dans le cluster (acte 1) | ✅ | `scripts/secrets-apply.sh` | Sur AWS le 22/11 : 6 valeurs identiques au fichier SOPS (empreintes comparées) |
| Déchiffrement par Argo CD (KSOPS) | 🟡 | `deploy/secrets/kustomization.yaml`, `scripts/argocd-age-key.sh`, `deploy/argocd/ksops-repo-server-patch.yaml` | `kustomize build` identique à Argo CD : OK en local, refus avec une mauvaise clé ; à appliquer sur AWS avec Doha |
| PVC PostgreSQL et Redis (`local-path`) | ✅ | `templates/postgres.yaml`, `templates/redis.yaml` | Sur AWS : pod PostgreSQL supprimé, recréé en 8 s, données identiques (empreinte MD5) |
| Traefik et TLS | 🟡 | `scripts/tls-setup.sh`, `deploy/tls/tlsstore.yaml`, `docs/tls-traefik.md` | Certificat par défaut de Traefik pour l'IP et `<ip>.sslip.io` ; vérifié sans cluster, à tester sur AWS |
| Alerte espace disque des PVC (§5.3, avec Maryam) | ✅ | `monitoring/alert_rules.yml` | Validée par Maryam avec `promtool` et dans Prometheus (Minikube) |
| `prod.yaml` pour l'infrastructure réelle (§5.3, avec Doha) | ✅ | `deploy/environments/prod.yaml` | Application déployée sur AWS avec ces valeurs le 22/11 (7 pods Running) |

## Sauvegarde et restauration

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| Sauvegarde PostgreSQL | ✅ | `scripts/backup-db.sh` | Dump créé, dump vide refusé, pas de fichier partiel |
| Restauration sur base vierge | ✅ | `scripts/restore-db.sh` | Sur AWS : restaurée en 6 s, aucune perte |
| Acte 5 scripté | ✅ / 🟡 | `scripts/demo-acte5.sh`, `scripts/demo-data.py` | Joué sur AWS le 22/11 sans perte ; nouvelle version (commentaires, incident, 6 tables) à rejouer sur le cluster |
| Rapport de restauration | ✅ | `docs/restauration-rapport.md` | k3d (9/11) et AWS (22/11) |

## Prochaine session AWS (à regrouper pour économiser les crédits)

```bash
scripts/aws-up.sh        # nœud, kubeconfig, HTTPS, secrets
```

| # | Quoi | Qui | Critère |
|---|---|---|---|
| 1 | HTTPS : `curl -kv https://<ip>.sslip.io/health` | Aya | Traefik et TLS |
| 2 | Argo CD + patch KSOPS + `argocd-age-key.sh` + `application-secrets.yaml` ; changer une valeur sur `main` | Doha + Aya | Secrets déchiffrés par Argo CD, acte 1 sans manipulation |
| 3 | Argo Rollouts et kube-prometheus-stack sur le nœud (release `monitoring`, namespace `monitoring`) | Doha, Maryam | Canary en production |
| 4 | `scripts/demo-acte5.sh` (nouvelle version) | Aya | Restauration de toutes les tables |
| 5 | `terraform plan` par Maryam, `restore-db.sh` par Doha (§5.3) | Maryam, Doha | Contributions croisées |

```bash
scripts/aws-down.sh      # destroy + preuve qu'il ne reste rien de facturable
```

Capacité : `m7i-flex.large` a 8 Go. Session du 22/11 : 17 % de mémoire utilisée avec K3s et l'application seuls ; Argo CD,
Argo Rollouts et kube-prometheus-stack (≈ 2 à 3 Go) tiennent dans la marge.

## Semaine 5

- Répétition des actes 1 et 5 sur AWS, rapport de coûts final.
- Suppléance de Doha : savoir reproduire et présenter le chart, Argo CD et le canary (`scripts/dev-bootstrap-kind.sh`).

## Écarts assumés par rapport au cahier des charges

- PostgreSQL 17 et Redis 8 au lieu de 16 et 7 (voir `docs/interfaces.md` §7).
- AWS `eu-north-1` et `m7i-flex.large` : imposés par le Free plan du compte de l'équipe.
- Certificat TLS auto-signé : pas de nom de domaine.

## Risques connus

- La clé privée Age d'Aya doit être sauvegardée hors du poste (les clés de Maryam et Doha déchiffrent aussi depuis la PR #21).
- La clé d'accès AWS d'Aya a circulé en capture d'écran : à remplacer par Maryam.
- Premier démarrage de PostgreSQL : ne pas supprimer le pod pendant l'initialisation (volume à moitié initialisé).
- Les sauvegardes restent dans `backups/` sur le poste (ignoré par Git) : prévoir une copie hors machine.
- Bug signalé à Maryam : `incident_service.py` appelle `notify_incident.delay()` sans vérifier `notifications_enabled` ;
  si Redis est indisponible, le webhook Alertmanager ne répond plus.
