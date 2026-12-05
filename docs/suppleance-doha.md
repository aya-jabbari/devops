# Suppléance de Doha : reproduire et présenter son pôle

Fiche d'Aya. Source : section « Périmètre de Doha » du README, chart et AnalysisTemplate. **Pas encore rejoué par
Aya** : à faire une fois sur son poste avant la soutenance.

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
