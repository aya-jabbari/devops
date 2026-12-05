# Rapport de coûts : infrastructure cloud

Livrable du pôle Aya (cahier des charges v2.1, §5 et §7). Version de travail : complétée après chaque session cloud,
finalisée en semaine 5.

## Contexte

| Élément | Valeur |
|---|---|
| Fournisseur | AWS, compte de l'équipe sur le **Free plan** |
| Crédits | 120 $ à l'ouverture, +20 $ de crédit d'activité, 139,89 $ restants au 3 décembre 2026, expiration le 8 mai 2027 |
| Région | `eu-north-1` (Stockholm) : le Free plan verrouille le compte sur cette région |
| Instance | `m7i-flex.large` (2 vCPU, 8 Go), seul type éligible Free plan assez grand pour la pile complète |
| Disque | gp3 30 Go, chiffré, supprimé avec l'instance |
| Réseau | 1 IP élastique (IPv4 publique facturée à l'heure) ; VPC, sous-réseau, passerelle, groupe de sécurité : gratuits |
| Règle | `terraform destroy` à la fin de chaque session : rien ne tourne entre deux sessions |

## Prix unitaires (`eu-north-1`, à la demande, Linux)

Relevés le 22 novembre 2026 dans les fichiers de prix publics d'AWS (Price List, publication du 21 novembre 2026).
Les montants sont en dollars US hors taxes.

| Ressource | Prix unitaire | Ramené à l'heure | Source |
|---|---|---|---|
| Instance `m7i-flex.large` | 0,10175 $ / h | **0,1018 $** | Price List EC2, Linux, Stockholm |
| Disque gp3 30 Go | 0,0836 $ / Go-mois | **0,0034 $** (30 × 0,0836 / 730 h) | Price List EC2, `EUN1-EBS:VolumeUsage.gp3` |
| IPv4 publique (IP élastique) | 0,005 $ / h, attachée ou non | **0,0050 $** | Price List VPC, `EUN1-PublicIPv4:InUseAddress` |
| VPC, sous-réseau, passerelle Internet, groupe de sécurité | gratuit | 0 | n/a |
| Trafic sortant | 100 Go/mois offerts par AWS, négligeable pour une démo | ≈ 0 | n/a |
| **Total infrastructure allumée** | | **≈ 0,110 $ / h** | |

L'instance représente 92 % du coût horaire. Pour comparaison, au même endroit :

| Type | vCPU / RAM | Prix / h | Mois 24/7 (avec disque et IP) | Utilisable ? |
|---|---|---|---|---|
| `t3.medium` | 2 / 4 Go | 0,0432 $ | 37,69 $ | Non : refusé par le Free plan |
| `c7i-flex.large` | 2 / 4 Go | 0,0908 $ | 72,42 $ | Oui, mais 4 Go est juste pour K3s + Argo CD + Prometheus |
| **`m7i-flex.large`** | 2 / 8 Go | 0,1018 $ | **80,44 $** | **Oui (choisi)** : seulement 12 % plus cher que `c7i-flex.large` pour deux fois plus de mémoire |

## Journal des sessions

Heures en UTC. L'instance est facturée à la seconde (minimum 60 s), du lancement à la destruction ; l'IP élastique,
de son allocation à sa libération.

| # | Date | Allocation IP | Instance créée | Destruction | Durée instance | Durée IP | Activité |
|---|---|---|---|---|---|---|---|
| 1 | 22/11/2026 | 12:33 | 12:36 | 13:23-13:24 | 47 min (0,78 h) | 52 min (0,86 h) | Premier `apply`, K3s, secrets SOPS, déploiement Helm, persistance PVC, acte 5, `destroy` · **0,086 $ mesurés, 0,11 $ de crédits** |
| 2 | 05/12/2026 | 18:30 | 18:30 | 18:43 | ≈ 12 min (0,21 h) | ≈ 13 min (0,22 h) | `ARGOCD=1 aws-up.sh` : Argo CD + KSOPS, application déployée par GitOps, HTTPS, acte 5 sur 6 tables, `aws-down.sh` · **≈ 0,023 $ estimés** |
| 3 | 05/12/2026 | 19:08 | 19:08 | 19:16 | ≈ 8 min (0,13 h) | ≈ 8 min (0,14 h) | Répétition des actes 1 et 5 depuis zéro, `destroy` · **≈ 0,015 $ estimés** |

### Coût de la session 1

Quantités mesurées par AWS (Cost Explorer, journée du 22/11, données définitives relevées le 3 décembre 2026) :

| Poste | Estimation (journal) | Mesuré par AWS (type d'usage) | Valeur au prix catalogue |
|---|---|---|---|
| Instance | 0,784 h → 0,080 $ | 0,775 h (`EUN1-BoxUsage:m7i-flex.large`) | 0,0789 $ |
| Disque gp3 | 0,784 h → 0,003 $ | 0,0336 Go-mois (`EUN1-EBS:VolumeUsage.gp3`) | 0,0028 $ |
| IPv4 publique | 0,863 h → 0,004 $ | 0,772 h attachée + 0,089 h libre (`EUN1-PublicIPv4:*`) | 0,0043 $ |
| Trafic, requêtes API, KMS | ≈ 0 | 0,1 Go entrant, 4 Mo sortant | 0 $ |
| **Total** | **≈ 0,087 $** | | **0,086 $** |

L'estimation tirée du journal des sessions est juste à 1 % près : les durées mesurées par AWS (0,775 h d'instance,
0,861 h d'IP) confirment les heures notées. Les 0,089 h (5 min) d'IP « libre » correspondent aux ≈ 4 minutes entre
la création de l'IP élastique et son association (dont l'échec du premier `apply`, `t3.medium` refusé), et à la minute
entre la destruction de l'instance et la libération de l'IP.

**Ce que voit le compte :** Cost Explorer affiche **0 $** sur chaque ligne (coût net pris en charge par le Free plan) ;
la consommation réelle apparaît sur le solde de crédits, passé de 139,99995 $ à **139,89 $**, soit **0,11 $**. L'écart
avec les 0,086 $ calculés vient de l'arrondi du solde au centime et de la façon dont AWS impute les crédits ; il reste
inférieur à 3 centimes.

Montant payé : **0 $**, l'usage est couvert par les crédits du Free plan.

Le solde de crédits était passé de 120 $ à 139,99 $ juste après la session : AWS accorde des crédits supplémentaires pour
certaines activités de découverte, dont le premier lancement d'une instance EC2. La facturation est publiée avec un
délai (jusqu'à 24 h) : le 22 novembre à 13:30 UTC, Cost Explorer affichait encore 0 $ pour la journée.

Commandes de relevé (le lendemain de chaque session) :

```bash
AWS_PROFILE=supportops aws ce get-cost-and-usage --region us-east-1 \
  --time-period Start=2026-11-22,End=2026-11-23 --granularity DAILY \
  --metrics UnblendedCost UsageQuantity --group-by Type=DIMENSION,Key=USAGE_TYPE
AWS_PROFILE=supportops aws freetier get-account-plan-state --region us-east-1 \
  --query accountPlanRemainingCredits.amount      # solde de crédits
```

### Vérification après destruction (session 1)

`terraform state list` vide ; dans `eu-north-1` : 0 instance, 0 IP élastique, 0 volume EBS, 0 paire de clés. Seul reste
le VPC par défaut du compte (gratuit, préexistant).

### Coût de la session 2

Estimation d'après `infrastructure/terraform/sessions.log` : 0,21 h × (0,10175 + 0,00344) $ + 0,22 h × 0,005 $ ≈ **0,023 $**.
La facturation du 5 décembre n'est publiée qu'avec un délai (jusqu'à 24 h) : le solde affichait encore 139,89 $ juste après
le `destroy`. **Coût réel à relever à partir du 6 décembre** avec les commandes ci-dessus (période 2026-12-05 → 2026-12-06).

Vérification après destruction (script `aws-down.sh`) : 0 instance, 0 IP élastique, 0 volume, 0 paire de clés, état
Terraform vide.

### Coût de la session 3 (répétition)

Même calcul : 0,13 h × (0,10175 + 0,00344) $ + 0,14 h × 0,005 $ ≈ **0,015 $**. Le relevé Cost Explorer de la période
2026-12-05 → 2026-12-06 couvrira les sessions 2 et 3 ensemble (≈ 0,038 $ attendus). Après `destroy` : 0 instance,
0 IP élastique, 0 volume, 0 paire de clés, état Terraform vide.

## Bilan au 5 décembre 2026

| | Sessions | Durée d'instance | Coût au prix catalogue | Payé |
|---|---|---|---|---|
| Session 1 (mesurée) | 1 | 0,78 h | 0,086 $ | 0 $ |
| Session 2 (estimée) | 1 | 0,21 h | ≈ 0,023 $ | 0 $ |
| Session 3 (estimée) | 1 | 0,13 h | ≈ 0,015 $ | 0 $ |
| **Total** | 3 | **≈ 1,1 h** | **≈ 0,12 $** | **0 $** (crédits Free plan) |

Il reste environ 139,9 $ de crédits : moins de 0,2 % consommés. La démonstration finale et ses répétitions (≈ 8 h)
coûteront moins de 1 $.

## Projections

Sur la base de 0,110 $ / h pour l'infrastructure allumée.

| Scénario | Durée | Coût | Part des 139,99 $ de crédits |
|---|---|---|---|
| Une session de travail | 3 h | 0,33 $ | 0,2 % |
| Jour de la démonstration (répétition + soutenance) | 8 h | 0,88 $ | 0,6 % |
| **Plan prévu jusqu'à la soutenance** : 12 sessions de 3 h + jour de démo | 44 h | **4,85 $** | **3,5 %** |
| Infrastructure oubliée allumée une semaine | 168 h | 18,51 $ | 13 % |
| Infrastructure allumée en continu un mois | 730 h | 80,44 $ | 57 % |
| Instance détruite mais IP élastique oubliée, un mois | 730 h | 3,65 $ | 2,6 % |

Les crédits couvrent environ **1 270 heures** d'infrastructure allumée, soit plus de 50 jours en continu : ils ne sont pas
une contrainte pour le projet, tant que la règle « une session, puis `destroy` » est tenue. Le risque principal est
l'oubli : une semaine allumée coûte autant que 56 sessions de 3 heures.

## Mesures de maîtrise des coûts

- `terraform destroy` à chaque fin de session, puis vérification qu'il ne reste ni instance, ni IP élastique, ni volume.
- Disque supprimé avec l'instance (`delete_on_termination = true`) : aucun volume orphelin.
- Une seule IP publique (IP élastique), pas d'IP publique automatique sur le sous-réseau.
- Un seul nœud, une seule région, aucun service managé payant (base de données, équilibreur de charge, NAT).
- Budget AWS avec alertes e-mail (guide `docs/guide-acces-aws.md`, étape A4) et alertes Free plan.

## À compléter

- Nouvelles sessions dans le journal, avec leur activité (heures fournies par `infrastructure/terraform/sessions.log`,
  écrit par `scripts/aws-up.sh` et `scripts/aws-down.sh`) et leur coût relevé le lendemain.
- Bilan final (semaine 5) : total consommé, écart entre estimation et réel, crédits restants.
