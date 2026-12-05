# Rapport de test : persistance et restauration PostgreSQL

Test réalisé le 9 novembre 2026 sur le cluster local **k3d** (K3s v1, StorageClass `local-path`), avec
`scripts/demo-acte5.sh`. Critères du cahier des charges (§7) : « Persistance PVC » et « Restauration de données ».

## Persistance (PVC)

| Volume | Taille | Résultat |
|---|---|---|
| `postgres-data` | 5 Gi | Les données survivent à la suppression du pod (testé lors du chantier PVC) |
| `redis-data` | 1 Gi, AOF activé | Clé écrite, pod supprimé, clé relue à l'identique après recréation |

## Restauration sur base vierge (acte 5)

Scénario exécuté par `scripts/demo-acte5.sh` : état initial, sauvegarde, suppression d'un pod, destruction volontaire
des données, restauration, comparaison.

| Étape | Résultat |
|---|---|
| État initial | 5 utilisateurs, 4 tickets |
| Sauvegarde (`backup-db.sh`) | `backups/supportops-20261109T172708Z.dump`, 18 789 octets |
| Suppression du pod Redis | Recréé par Kubernetes en 7 s, données conservées (PVC) |
| Destruction volontaire | `TRUNCATE tickets CASCADE` : 0 ticket |
| Restauration (`restore-db.sh`) | Base supprimée, recréée, restaurée en **4 s** |
| État final | 5 utilisateurs, 4 tickets, 4 événements : **aucune perte** |

Le script sort en erreur si les comptes diffèrent avant et après.

## Rejeu sur AWS (22 novembre 2026)

Cluster réel : une instance EC2 `m7i-flex.large` en `eu-north-1`, K3s v1.30.5, StorageClass `local-path`, application
déployée par le chart avec `deploy/environments/prod.yaml` (images GHCR `9611e35`), Secret appliqué depuis SOPS.

### Persistance PostgreSQL (critère « Persistance PVC »)

| Étape | Résultat |
|---|---|
| Avant | 5 utilisateurs, 4 tickets, empreinte MD5 des titres `0d0daae3…` |
| Suppression du pod PostgreSQL | Nouveau pod prêt en **8 s**, même PVC `postgres-data` (10 Gi, `Bound`) |
| Après | 5 utilisateurs, 4 tickets, même empreinte : **données intactes** |

### Acte 5 (`scripts/demo-acte5.sh`)

| Étape | Résultat |
|---|---|
| Sauvegarde | `backups/supportops-20261122T125744Z.dump`, 23 076 octets |
| Suppression du pod Redis | Recréé par Kubernetes en **5 s** |
| Destruction volontaire | `TRUNCATE tickets CASCADE` (cascade sur incidents, comments, ticket_events, notifications) : 0 ticket |
| Restauration sur base vierge | Base supprimée, recréée et restaurée en **6 s** |
| État final | 5 utilisateurs, 4 tickets, 4 événements, 1 notification : **aucune perte** |
| Application après restauration | Connexion `user1` via Traefik OK, aucun pod redémarré |

## Acte 5 complet sur AWS (5 décembre 2026)

Application déployée par Argo CD ; `scripts/demo-acte5.sh` (version avec commentaires, incident et 6 tables).

| Étape | Résultat |
|---|---|
| Données ajoutées par l'API | 5 commentaires, 1 incident (webhook authentifié) |
| Avant | users=5 tickets=4 comments=5 incidents=1 ticket_events=9 notifications=5 |
| Sauvegarde | `backups/supportops-20261205T184006Z.dump`, 23 451 octets |
| Suppression du pod Redis | Recréé par Kubernetes en **5 s** |
| Destruction volontaire | `TRUNCATE tickets CASCADE` : 5 tables à 0 |
| Restauration sur base vierge | **5 s** |
| Après | users=5 tickets=4 comments=5 incidents=1 ticket_events=9 notifications=5 : **aucune perte sur les 6 tables** |
| Argo CD après restauration | Les deux Applications `Synced/Healthy` |

### Répétition depuis zéro (5 décembre 2026, 19:08-19:16 UTC)

Nouveau serveur, puis les actes 1 et 5 à la suite.

| Étape | Résultat |
|---|---|
| Acte 1 (`ARGOCD=1 scripts/aws-up.sh`) | Réussi du premier coup en environ **4 min** ; les deux Applications `Synced/Healthy` |
| HTTPS | Interface en 200, TLS 1.3 |
| Démarrage | Un pod `api` redémarré une fois (échec de démarrage lié à la base), puis stable |
| Acte 5, premier lancement | **Échec** (code 141) avant toute sauvegarde : `| head -1` ferme le tube quand deux pods `api` répondent |
| Correction | `sed -n 1p` dans `scripts/demo-acte5.sh`, puis relance complète réussie |
| Suppression du pod Redis | Recréé en **6 s** |
| Restauration sur base vierge | **7 s** |
| Avant et après | users=5 tickets=4 comments=5 incidents=1 ticket_events=9 notifications=5 : **aucune perte** |

## Limites connues

- Jeu de données de démonstration (quelques lignes) : la durée de 4 s ne se généralise pas à une grosse base.
- ~~Test sur k3d uniquement~~ : rejoué sur AWS le 22 novembre 2026 (voir plus haut).
- ~~Tables `comments` et `incidents` vides~~ : couvertes par le rejeu complet du 5 décembre 2026.
- Les sauvegardes restent sur le poste (`backups/`, ignoré par Git). Une copie hors machine reste à prévoir.

## Rejouer

```bash
scripts/demo-acte5.sh          # sauvegarde d'abord, puis détruit et restaure
```
