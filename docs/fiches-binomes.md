# Fiches des contributions croisées avec le pôle d'Aya (§5.3)

Deux contributions doivent être faites **par la coéquipière elle-même**. Chaque fiche tient en 15 minutes.
Aucun secret ne doit être copié dans ce fichier.

## Maryam : `terraform plan` et une proposition d'amélioration

Prérequis : Terraform 1.7+, ses propres identifiants AWS (utilisateur IAM, jamais la clé d'Aya), une clé SSH
(`ssh-keygen -t ed25519` si besoin). Un `plan` ne crée rien et ne coûte rien.

```bash
cd infrastructure/terraform
cp terraform.tfvars.example terraform.tfvars          # ignoré par Git
export AWS_PROFILE=<mon-profil>
terraform init
terraform plan -var "admin_cidrs=[\"$(curl -4 -s ifconfig.me)/32\"]"
```

**Ne jamais lancer `apply`** : l'état Terraform est local sur le poste d'Aya, un `apply` ailleurs créerait une deuxième
infrastructure facturée. Attendu sur un poste sans état : uniquement des ressources « to add », aucune modification.

| À consigner | Réponse de Maryam |
|---|---|
| Date | 2026-12-06 |
| Résumé du plan (ligne `Plan: ...`) | `Plan: 16 to add, 0 to change, 0 to destroy.` (profil IAM `maryam`, région `eu-north-1`) |
| Amélioration proposée | Configurer un backend distant Terraform (bucket S3 avec chiffrement/versioning ou état partagé) pour ne plus dépendre d'un `terraform.tfstate` local sur un seul poste, et éviter qu'un `apply` lancé depuis une autre machine ne crée une deuxième infrastructure facturée. |
| Décision d'Aya (retenue / non, pourquoi) | |

## Doha : restauration sur base vierge

Faisable sans AWS, sur son labo Kind (le script est le même partout).

```bash
APP_REVISION=main scripts/dev-bootstrap-kind.sh        # si le labo n'existe pas
kubectl -n supportops get pods                         # tout Running
scripts/backup-db.sh backups                           # note le nom du dump
scripts/restore-db.sh backups/<le-dump>.dump           # taper "restore" : la base est supprimée puis restaurée
```

| À consigner | Réponse de Doha |
|---|---|
| Date et cluster (Kind / AWS) | 6 décembre 2026, Kind (labo local) |
| Comptes de lignes avant | comments 0, incidents 0, notifications 3, ticket_events 4, tickets 4, users 5 |
| Comptes de lignes après (affichés par le script) | identiques : mêmes six tables, mêmes valeurs |
| Durée, problèmes rencontrés | Restauration en 1,3 s (`--yes`), dump de 23 151 octets. Aucun problème ; aucun pod redémarré, l'application répond après la restauration. |
