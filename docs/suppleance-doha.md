# Suppléance de Doha : reproduire et présenter son pôle

Fiche d'Aya. Source : section « Périmètre de Doha » du README, chart et AnalysisTemplate. **Rejoué en partie par
Aya le 5 décembre 2026** (voir « Résultat du rejeu ») ; le mauvais canary a été rejoué par Doha, pas encore sur le poste d'Aya.

## Rejouer le labo (Kind)

Prérequis : Docker Desktop démarré avec l'intégration WSL activée, `kind`, `kubectl`, `helm`, le plugin
`kubectl argo rollouts`, `k6`.

```bash
APP_REVISION=main scripts/dev-bootstrap-kind.sh
kubectl -n supportops get pods
kubectl -n argocd get applications
```

## La chaîne à savoir raconter

1. Un push sur `main` : la CI teste, scanne, construit et publie l'image au SHA du commit.
2. Argo CD voit le changement de valeurs dans Git et synchronise (aucun `kubectl` manuel ; `selfHeal` annule les
   modifications à la main).
3. L'API est un `Rollout` : 20 % du trafic, pause 2 min, 50 %, pause 2 min, puis 100 %.
4. Pendant ce temps, l'`AnalysisTemplate` interroge Prometheus toutes les 30 s : taux de 5xx sur 2 min.
   Au-delà de **2 %** deux fois, le canary est **abandonné** et la version stable garde le trafic.
5. Le retour arrière dans Git se fait par `git revert` (l'abandon ne change que le cluster).

## Déclencher un mauvais canary

Dans `deploy/environments/dev.yaml`, ajouter sous `api:` puis pousser sur la branche suivie par Argo CD :

```yaml
  extraEnv:
    - { name: FAULT_RATE, value: "0.5" }     # la moitié des requêtes /api/ échouent
```

Pendant ce temps, dans deux terminaux :

```bash
kubectl argo rollouts get rollout api -n supportops --watch
k6 run -e BASE_URL=http://localhost -e K6_DURATION=5m load-tests/canary-stress.js
```

Attendu : mesures `error-rate-5xx` au-dessus de 0,02, message `failed (2) > failureLimit (1)`, Rollout `Degraded`,
pods stables intacts. Ensuite `git revert` du commit.

## Self-healing (à montrer)

| Action | Qui répare |
|---|---|
| Supprimer un pod `api` | Kubernetes (ReplicaSet) |
| Mettre le worker à 0 réplique | Argo CD (`selfHeal`) |
| Supprimer le Deployment Mailpit | Argo CD (`selfHeal`) |

## Diagnostiquer un incident de bout en bout

`kubectl -n supportops get pods` → `logs` / `describe` → `kubectl -n argocd get applications` → Prometheus (même
requête que l'analyse) → alerte Alertmanager → webhook → ticket critique dans SupportOps (lien Grafana).

## Questions probables

- *Pourquoi 5 réplicas en démo ?* 20 % de 5 = exactement un pod canary.
- *Pourquoi un seul scheduler ?* Deux Celery Beat dupliqueraient chaque contrôle périodique.
- *Pourquoi `or vector(0)` dans la requête ?* Sans aucune série 5xx, le taux vaut 0, pas « pas de donnée ».
- *Pourquoi le canary est-il désactivé dans `prod.yaml` ?* Argo Rollouts et Prometheus ne sont pas installés sur la VM.

## Résultat du rejeu (5 décembre 2026, Docker Desktop limité à 2 CPU et 4,8 Go)

| Point | Résultat |
|---|---|
| `scripts/dev-bootstrap-kind.sh` | Terminé sans erreur ; Application `Synced/Healthy`, `Rollout` à 5 réplicas |
| Pod `api` supprimé | Remplacé par Kubernetes (29 s, attente du Rollout comprise) |
| Worker mis à 0 réplique | Rétabli par Argo CD en 4 s |
| Deployment Mailpit supprimé | Recréé par Argo CD en 7 s |
| Mauvais canary + k6 | Non rejoué sur ce poste : la machine a saturé (charge moyenne ≈ 30) puis le nœud Kind s'est arrêté (code 137). **Rejoué ensuite par Doha** (PR #48, `docs/guide-helm-gitops.md`) : canary abandonné, 5 pods stables intacts, 151 requêtes en échec sur 11 611 (1,30 %) |

Problèmes trouvés, à traiter avec Doha :

1. `dev.yaml` demande `api.imageTag: v6`, que le script ne construit pas : construire et charger `supportops-backend:v6`
   avant de lancer le script.
2. Toutes les routes `/api` répondent 502 : depuis `9220a3f`, nginx résout l'API à la requête et son `resolver`
   ignore les domaines de recherche DNS, donc le nom court `api` échoue (`could not be resolved`). Vérifié : avec
   `frontend.apiHost: api.supportops.svc.cluster.local`, `/api/auth/me` répond 401 et la connexion 200. Correctif du
   chart proposé sur la branche `fix/frontend-api-dns`, à relire par Doha. Le tag de `prod.yaml` est antérieur à ce commit : le défaut
   apparaîtrait en production au prochain changement de tag.
3. Avec 2 CPU, les demandes CPU remplissent le nœud (99 %) : un nouveau pod reste `Pending`. Prévoir au moins 4 CPU
   pour le canary, ou réduire les réplicas et les demandes pour le labo.
