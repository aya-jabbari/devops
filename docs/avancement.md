# Avancement : pôle Aya (Cloud, données et résilience)

Mis à jour le 5 décembre 2026 (semaine 5). Référence : cahier des charges v2.1 (§5, §6, §7).

Légende : ✅ fait et vérifié · 🟡 écrit, vérifié partiellement (local ou sans cluster) · ⬜ pas commencé

## Infrastructure cloud

AWS, compte de l'équipe sur le Free plan : région `eu-north-1` (Stockholm, imposée par le Free plan), une instance
`m7i-flex.large` (seul type éligible assez grand), un seul nœud K3s. Première session réelle le 22 novembre 2026.

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| Terraform : VPC, sous-réseau, groupe de sécurité minimal, IP élastique, VM Ubuntu, clé SSH | ✅ | `infrastructure/terraform/` | `apply` (16 ressources) et `destroy` le 22/11 ; plan suivant à `No changes` après correction du remplacement en boucle |
| cloud-init : K3s sans intervention | ✅ | `cloud-init.yaml` | Nœud `Ready` environ 1 min après la création de l'instance |
| Export du kubeconfig | ✅ | `scripts/get-kubeconfig.sh` | `kubectl` depuis le poste, API limitée à l'IP d'administration |
| Bring-up et teardown en une commande | ✅ | `scripts/aws-up.sh`, `scripts/aws-down.sh` | Session 2 du 5/12 de bout en bout ; course au démarrage de Traefik corrigée |
| Règle de pare-feu et sortie Terraform pour Argo CD | ✅ | `network.tf`, `outputs.tf` | Port 30443 limité à l'IP d'administration ; `0.0.0.0/0` refusé par validation |
| Job CI de validation Terraform (§5.3, avec Maryam) | ✅ | `.github/workflows/ci.yml` | Exécuté à chaque PR (CI verte sur `main`) |
| Accès de l'équipe au compte | ✅ | `docs/guide-acces-aws.md` | Utilisateur IAM `aya`, aucune clé dans Git |
| Rapport de coûts | 🟡 | `docs/rapport-couts.md` | Session 1 mesurée (0,086 $), session 2 estimée (≈ 0,023 $), bilan ; coût réel de la session 2 à relever le 6/12 |

## Secrets, données, réseau

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| SOPS + Age : règles, Secret chiffré, contrôle anti-clair | ✅ | `.sops.yaml`, `deploy/secrets/`, `scripts/` | 4 clés destinataires (dont la nouvelle clé de Doha ; une ancienne clé à confirmer) ; contenu déchiffré identique après `updatekeys` |
| Rotation de clé | ✅ | `docs/secrets-sops-age.md` | Rejouée le 9/11 : l'ancienne clé est refusée après retrait |
| Secrets déchiffrés dans le cluster (acte 1) | ✅ | `scripts/secrets-apply.sh` | Sur AWS le 22/11 : 6 valeurs identiques au fichier SOPS (empreintes comparées) |
| Déchiffrement par Argo CD (KSOPS) | ✅ | `scripts/argocd-bootstrap.sh`, `deploy/argocd/ksops-repo-server-patch.yaml` | Sur AWS le 5/12 : Secret créé par Argo CD, 6 valeurs identiques ; mise à jour par un push sur `main` à montrer ; relecture de Doha |
| PVC PostgreSQL et Redis (`local-path`) | ✅ | `templates/postgres.yaml`, `templates/redis.yaml` | Sur AWS : pod PostgreSQL supprimé, recréé en 8 s, données identiques (empreinte MD5) |
| Traefik et TLS | ✅ | `scripts/tls-setup.sh`, `deploy/tls/tlsstore.yaml` | Sur AWS le 5/12 : HTTPS 200 (TLS 1.3) par nom `sslip.io` et par IP |
| Alerte espace disque des PVC (§5.3, avec Maryam) | ✅ | `monitoring/alert_rules.yml` | Validée par Maryam avec `promtool` et dans Prometheus (Minikube) |
| `prod.yaml` pour l'infrastructure réelle (§5.3, avec Doha) | ✅ | `deploy/environments/prod.yaml` | Application déployée sur AWS avec ces valeurs le 22/11 (7 pods Running) |

## Sauvegarde et restauration

| Livrable (§5) | État | Où | Vérification |
|---|---|---|---|
| Sauvegarde PostgreSQL | ✅ | `scripts/backup-db.sh` | Dump créé, dump vide refusé, pas de fichier partiel |
| Restauration sur base vierge | ✅ | `scripts/restore-db.sh` | Sur AWS : restaurée en 6 s, aucune perte |
| Acte 5 scripté | ✅ | `scripts/demo-acte5.sh`, `scripts/demo-data.py` | Sur AWS le 5/12 : aucune perte sur les 6 tables, restauration en 5 s |
| Rapport de restauration | ✅ | `docs/restauration-rapport.md` | k3d (9/11) et AWS (22/11) |

## Ce qui reste

| # | Quoi | Qui |
|---|---|---|
| 1 | Montrer une mise à jour de secret par un push sur `main` | Doha + Aya |
| 2 | Remarques de Doha sur KSOPS (PR #41) : clé Age dédiée à Argo CD, `prune: false` sur `supportops-secrets` | Aya |
| 3 | Proposition de Maryam : état Terraform distant (S3), à décider | Aya |
| 4 | Coût réel des sessions 2 et 3 | Aya |
| 5 | Vidéo des actes 1 et 5 (répétition faite sur AWS le 5/12, `docs/demo-actes-1-5.md`) | Aya |
| 6 | Rejouer le mauvais canary sur son poste (suppléance de Doha) | Aya |

Contributions croisées §5.3 faites le 6/12 : `terraform plan` par Maryam, restauration sur Kind par Doha
(`docs/fiches-binomes.md`).

## Semaine 5

- Vidéo des actes 1 et 5, rapport de coûts final.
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
