# Guide Helm et GitOps

Ce guide explique comment déployer, faire évoluer et réparer SupportOps avec
Helm, Argo CD et Argo Rollouts. Il s'adresse à un membre de l'équipe qui n'a
pas écrit ces fichiers. Voir aussi [`suppleance-doha.md`](suppleance-doha.md)
(rejeu et questions probables) et [`demo-actes-1-5.md`](demo-actes-1-5.md).

## 1. Vue d'ensemble

```text
 Pull Request relue  ──►  main  (source de vérité)
                            │   Argo CD surveille le dépôt
                            ▼
        Application « supportops » = chart deploy/helm/supportops
                                   + deploy/environments/<env>.yaml
                            │
                            ▼
        Namespace « supportops »
          api (Rollout canary) ◄── AnalysisRun ◄── Prometheus
          frontend · worker · scheduler · postgres · redis · mailpit · ingress
```

Règle d'or : **ce que Git dit, le cluster le fait**. Une modification faite à
la main dans le cluster est annulée par Argo CD (`selfHeal`).

## 2. Démarrer le laboratoire local (Kind)

Prérequis : Docker Desktop **démarré** avec l'intégration WSL activée (sinon
`docker could not be found in this WSL 2 distro`), `kind`, `kubectl`, `helm`,
le plugin `kubectl argo rollouts`.

```bash
APP_REVISION=main scripts/dev-bootstrap-kind.sh
```

Le script est rejouable. Il crée le cluster, construit les images locales
(étiquette `dev`), installe ingress-nginx, Argo CD, Argo Rollouts et
kube-prometheus-stack, crée le secret de développement **dans le cluster
seulement**, puis applique l'Application `supportops`. `APP_REVISION` est la
révision suivie par Argo CD dans le laboratoire : après la fusion d'une branche,
repointer sur `main` :

```bash
kubectl -n argocd patch application supportops --type merge \
  -p '{"spec":{"source":{"targetRevision":"main"}}}'
```

`dev.yaml` demande l'image `api.imageTag: v6`, que le script ne construit pas.
Si les pods `api` restent en `ErrImagePull`, construire et charger cette étiquette :

```bash
docker build --provenance=false --sbom=false -t ghcr.io/aya-jabbari/supportops-backend:v6 backend/
kind load docker-image ghcr.io/aya-jabbari/supportops-backend:v6 --name supportops
```

- Application : http://localhost (comptes de démonstration : voir le README)
- Tableau Rollouts : `kubectl argo rollouts dashboard -p 3100`
- Après un redémarrage du PC : démarrer Docker Desktop, `docker start supportops-control-plane`,
  `kind export kubeconfig --name supportops`, attendre le nœud `Ready`, relancer les
  `port-forward`. Un pod resté `Unknown` se supprime avec
  `kubectl -n supportops delete pod <nom> --force --grace-period=0`.

## 3. Le chart `deploy/helm/supportops`

| Valeur | Rôle |
|---|---|
| `api.rollout.enabled` | `true` : l'API est un `Rollout` (canary) ; `false` : un `Deployment` |
| `api.rollout.steps` | étapes du canary (20 % → pause 2 min → 50 % → pause 2 min) |
| `api.rollout.analysis.threshold` | seuil de 5xx qui déclenche l'abandon (0,02 = 2 %) |
| `api.rollout.analysis.prometheusAddress` | adresse du Prometheus interrogé |
| `api.imageTag` | version de l'API (par défaut `backendImage.tag`) |
| `api.extraEnv` | variables d'environnement ajoutées à l'API (démonstration de panne) |
| `frontend.apiHost` | nom de l'API vu par nginx ; un nom court est complété en `<nom>.<namespace>.svc.cluster.local` |
| `serviceMonitor.enabled` | crée le `ServiceMonitor` (nécessite le CRD Prometheus Operator) |
| `postgres.persistence.*`, `redis.persistence.*` | volumes persistants |
| `ingress.className`, `ingress.host` | `nginx` sur Kind, `traefik` sur K3s |

Les étiquettes d'images suivent le contrat de `docs/interfaces.md` :
`ghcr.io/aya-jabbari/supportops-<composant>:<sha>`. La CI ne publie que depuis `main`.

```bash
helm lint deploy/helm/supportops
helm template supportops deploy/helm/supportops -f deploy/environments/dev.yaml
```

## 4. Faire évoluer l'application (GitOps)

1. Changer `api.imageTag` (ou `frontendImage.tag`) dans `deploy/environments/<env>.yaml`.
2. Ouvrir une Pull Request, la faire relire, la fusionner dans `main`.
3. Argo CD synchronise tout seul (`prune`, `selfHeal`, 5 tentatives espacées).

**Retour arrière : `git revert` du commit, puis push.** Un `abort` du Rollout ne
change que le cluster ; tant que Git contient la mauvaise version, l'application
reste `Degraded`.

## 5. Canary et analyse automatique

L'analyse tourne en tâche de fond dès la première étape : requête de référence de
`docs/interfaces.md` (fenêtre de 2 min), une mesure toutes les 30 s, abandon si le
taux de 5xx dépasse le seuil plus d'une fois (`failureLimit: 1`). Le canary pèse
par répliques (pas de routeur de trafic) : avec 5 pods, 20 % = 1 pod.

```bash
kubectl argo rollouts get rollout api -n supportops --watch
kubectl argo rollouts promote api -n supportops      # passer à l'étape suivante
kubectl argo rollouts abort api -n supportops        # abandonner à la main
kubectl argo rollouts retry rollout api -n supportops
kubectl -n supportops get analysisrun
```

## 6. Rejouer la démonstration « mauvaise version »

1. Construire une image avec une nouvelle étiquette et la charger dans Kind :
   ```bash
   docker build --provenance=false --sbom=false -t ghcr.io/aya-jabbari/supportops-backend:v7 backend/
   kind load docker-image ghcr.io/aya-jabbari/supportops-backend:v7 --name supportops
   ```
2. Dans `deploy/environments/dev.yaml`, mettre `api.imageTag: v7` et ajouter :
   ```yaml
   api:
     extraEnv:
       - name: FAULT_RATE
         value: "0.5"
   ```
3. Commit et push sur la révision suivie par Argo CD.
4. Générer du trafic : `for i in $(seq 200); do curl -s -o /dev/null http://localhost/api/auth/me; sleep 0.3; done`
   (ou `load-tests/canary-stress.js` avec k6 pour une charge réaliste).
5. Observer : après deux mesures au-dessus de 2 %, le Rollout est abandonné, la
   version stable n'est pas touchée.
6. Retirer `extraEnv` de `dev.yaml`, commit, push : l'application redevient `Healthy`.

Résultats de référence : version saine = 8 mesures à `0` (promue) ; version
défectueuse = `0` → `0,0355` → `0,0575` (abandon).

Rejeu sous charge k6 (`k6 run -e BASE_URL=http://localhost -e K6_VUS=5 -e K6_DURATION=6m
load-tests/canary-stress.js`) : AnalysisRun `api-74bc97445d-8` en échec, mesures
`0` → `0,0515` → `0,0788`, Rollout `Degraded` (`RolloutAborted`), les 5 pods stables
intacts. Sur 11 611 requêtes, 151 ont échoué (1,30 %). Le seuil k6
`http_req_failed < 2 %` reste vert : il juge les 6 minutes du test, alors que
l'analyse juge une fenêtre de 2 minutes pendant le canary. Ce qui est démontré,
c'est que le canary limite l'impact de la mauvaise version, pas que k6 échoue.

## 7. Production (nœud K3s sur AWS)

- `deploy/environments/prod.yaml` : images fixées au SHA d'un commit de `main`
  (jamais `latest`), Ingress `traefik`, volumes `local-path`.
- `deploy/argocd/application-prod.yaml` : suit `main`, `prune: false` pour
  protéger le volume PostgreSQL. À ne **jamais** appliquer sur le même cluster
  que `application.yaml` (même release, même namespace).
- Le canary est désactivé (`api.rollout.enabled: false`) tant qu'Argo Rollouts et
  Prometheus ne sont pas installés sur la VM ; renseigner alors
  `api.rollout.analysis.prometheusAddress`.
- Le Secret `supportops-secrets` vient de `deploy/secrets/` (SOPS + Age, voir
  `docs/secrets-sops-age.md`) ; aucun secret en clair dans Git.

## 8. Dépannage

| Symptôme | Cause et remède |
|---|---|
| `docker could not be found in this WSL 2 distro` | Docker Desktop est fermé ou l'intégration WSL est désactivée : le démarrer |
| `connection refused` sur `127.0.0.1:<port>` | le conteneur Kind est arrêté : `docker start supportops-control-plane`, puis `kind export kubeconfig --name supportops` |
| Toutes les routes `/api` répondent 502 | le résolveur d'exécution de nginx ignore les domaines de recherche DNS : `frontend.apiHost` doit être un nom complet (le chart complète les noms courts) |
| L'Application suit une ancienne branche | repointer sur `main` (commande de la section 2) |
| `no matches for kind "Rollout"` | CRD absents : le script les installe avec `kubectl apply --server-side` |
| Argo CD n'insiste plus après 5 échecs | cliquer sur **Sync** dans l'interface ; le bloc `retry` limite les tentatives |
| Pods `api` en `ErrImagePull` | l'étiquette de `dev.yaml` n'est pas chargée dans Kind (section 2) |
| Pod `Pending`, nœud plein | les demandes CPU saturent un petit nœud : prévoir au moins 4 CPU pour le canary |
| `kubectl exec deploy/api` échoue | l'API est un Rollout : choisir un pod avec `-l app.kubernetes.io/component=api` |
| `kind load` échoue sur les attestations | construire avec `--provenance=false --sbom=false` |
| Probe du worker en échec | Kubernetes n'interprète pas `$(POD_NAME)` : la probe passe par `sh -c` |
| Rollout `Degraded` après un abandon | normal tant que Git contient la mauvaise version : `git revert` |

## 9. Limites connues

- Argo CD, Argo Rollouts et Prometheus n'ont été vérifiés que sur Kind ; Argo CD
  avec KSOPS a été rejoué sur AWS par Aya, pas Argo Rollouts ni Prometheus.
- L'analyse ne regarde que le taux de 5xx, pas la latence.
- Les étiquettes `dev` et `vN` du laboratoire n'existent que sur la machine locale.
- Le mauvais canary a été rejoué sous charge k6 (5 VUs, 6 min) sur Kind
  uniquement, pas sur AWS.
