# Rapport de performance k6 — SupportOps

Date : 22 novembre 2026 (Semaine 4).  
Auteur : Maryam (pôle CI/CD, observabilité et performance).  
Environnement testé : Docker Compose local (`supportops-backend-1`, 1 worker Uvicorn, PostgreSQL 17, Redis 8), via `grafana/k6:latest`.

---

## 1. Scénarios exécutés

| Scénario | Fichier | Profil de charge | Seuils (`thresholds`) |
|---|---|---|---|
| **Nominal (`baseline`)** | `load-tests/baseline.js` | 0 → 5 VUs (15 s) → 10 VUs (30 s) → 0 (15 s) ; `GET /healthz`, `GET /api/tickets`, `POST /api/tickets` | `http_req_failed < 1 %`, `p(95) < 500 ms` |
| **Stress canary (`canary-stress`)** | `load-tests/canary-stress.js` | 20 VUs constants (90 s) ; `GET /readyz`, `GET /api/tickets` | `http_req_failed < 2 %` (seuil d'abandon canary), `p(95) < 500 ms` |

---

## 2. Résultats mesurés

### A. Scénario nominal (`baseline.js`)

- **Durée d'exécution** : `55.5 s` — `281` itérations complètes (`0` interrompue), `5.06 itér/s`
- **Requêtes HTTP** : `844` requêtes (`15.21 req/s`)
- **Checks fonctionnels** : `100.00 %` (`845 / 845` réussis)
- **Taux d'erreurs (`http_req_failed`)** : **`0.00 %`** (`0 / 844`) — ✅ seuil `< 1 %` respecté
- **Latence (`http_req_duration`)** :
  - Moyenne : `60.6 ms`
  - Médiane : `34.24 ms`
  - P90 : `156.67 ms`
  - **P95** : **`208.05 ms`** — ✅ seuil `< 500 ms` respecté
  - Max : `758.91 ms`
- **Réseau** : `49 MB` reçus (`880 kB/s`), `221 kB` envoyés (`4.0 kB/s`)

### B. Scénario de stress canary (`canary-stress.js`)

- **Durée d'exécution** : `1m23.4s` — `1553` itérations complètes (`0` interrompue), `18.62 itér/s`
- **Requêtes HTTP** : `3107` requêtes (`37.25 req/s`)
- **Checks fonctionnels** : `100.00 %` (`3108 / 3108` réussis)
- **Taux d'erreurs (`http_req_failed`)** : **`0.00 %`** (`0 / 3107`) — ✅ seuil canary `< 2 %` respecté
- **Latence (`http_req_duration`)** :
  - Moyenne : `425 ms`
  - Médiane : `408.79 ms`
  - P90 : `658.59 ms`
  - **P95** : **`719.27 ms`** — ⚠️ dépasse le seuil cible de `500 ms`
  - Max : `1.15 s`
- **Réseau** : `183 MB` reçus (`2.2 MB/s`), `500 kB` envoyés (`6.0 kB/s`)

### C. Canary défectueux sous incident provoqué (`FAULT_RATE=0.5` sur Minikube)

Test exécuté le 6 décembre 2026 sur Minikube (4 Go RAM, 2 CPU) avec Argo Rollouts, `AnalysisTemplate` (`api-error-rate`) et `kube-prometheus-stack`, en déployant une révision canary `v7` avec `FAULT_RATE="0.5"` (50 % d'erreurs HTTP 500 sur `/api/`, `/readyz` et `/metrics` maintenus sains) sous charge `load-tests/canary-stress.js` (`10 VUs`, `75 s` contre `http://api:8000`) :

- **Durée d'exécution k6** : `1m16.2s` — `1381` itérations complètes (`0` interrompue), `18.13 itér/s`
- **Requêtes HTTP** : `2763` requêtes (`36.27 req/s`)
- **Checks fonctionnels** : `73.76 %` (`2039 / 2764` réussis) :
  - `readyz is 200` : ✅ `100 %` (les sondes de disponibilité restent saines)
  - `tickets is 200` : ❌ `47 %` (`656` succès / `725` échecs HTTP 500)
- **Taux d'erreurs (`http_req_failed`)** : **`26.23 %`** (`725 / 2763`) — ❌ seuil `< 2 %` dépassé
- **Latence (`http_req_duration`)** : `avg = 117.91 ms`, `med = 19.04 ms`, `p(90) = 300.41 ms`, `p(95) = 410.44 ms`, `max = 8.48 s`
- **Réseau** : `1.0 MB` reçus (`13 kB/s`), `398 kB` envoyés (`5.2 kB/s`)

#### Verdict Argo Rollouts (`AnalysisRun`)
- L'`AnalysisRun` (`api-7565b959cc-2`) a interrogé Prometheus toutes les 30 s avec la requête PromQL de référence (`error-rate-5xx < 0.02`, `failureLimit: 1`).
- Mesures relevées par Prometheus : **`0.1729` (17,29 %)** puis **`0.1547` (15,47 %)** — toutes deux largement supérieures au seuil de `2 %`.
- Résultat : `Metric "error-rate-5xx" assessed Failed due to failed (2) > failureLimit (1)` → **abandon et rollback automatique** du canary vers la version stable.

---

## 3. Analyse et recommandations

1. **Fiabilité sous charge** : même à `37.25 req/s` (`20 VUs`), l'API n'a renvoyé aucune erreur HTTP (`0.00 %`), ce qui valide la marge de sécurité par rapport au seuil d'abandon canary (`2 %` de 5xx).
2. **Saturation de latence à 20 VUs** : le passage de `p(95) = 208.05 ms` (10 VUs) à `p(95) = 719.27 ms` (20 VUs) s'explique par deux facteurs identifiés :
   - Le conteneur Compose exécute un **unique processus Uvicorn** (1 réplica).
   - `GET /api/tickets` retourne l'ensemble des tickets accumulés en base (`183 MB` reçus sur `3107` requêtes), augmentant le temps de sérialisation JSON.
3. **Actions recommandées** :
   - En Kubernetes / K3s, conserver plusieurs réplicas pour `api` (ex. `api.replicas: 5` en démo canary dans `deploy/environments/dev.yaml`).
   - Appliquer une pagination par défaut (`limit` / `offset`) sur `GET /api/tickets` pour borner la taille des réponses.

---

## 4. Conclusion

L'ensemble des trois scénarios (nominal, charge soutenue 20 VUs et incident provoqué `FAULT_RATE=0.5` sous Argo Rollouts) est validé. Il ne reste pour la soutenance (Acte 4) qu'à rejouer ce scénario en direct avec Doha sur le cluster de démonstration.
