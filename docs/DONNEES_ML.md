# Registre des données d'apprentissage

Coach pourra être vendu. On n'entraîne donc un modèle que sur une source dont la licence autorise l'usage commercial, et jamais sur des données aspirées (scraping) d'une plateforme. Chaque source est vérifiée à la source avant usage et notée ici, avec l'attribution demandée.

Ce registre ne remplace pas l'avis d'un juriste avant une mise en vente.

## Sources utilisées

| Source | Contenu | Licence | Attribution | Vérifié le |
|---|---|---|---|---|
| Lövdal, den Hartigh, Azzopardi (2021), *Injury Prediction in Competitive Runners With Machine Learning*, DataverseNL, doi:10.34894/UWU9PV | Carnets d'entraînement de coureurs de demi-fond et fond, avec blessures, 2012-2019 | CC0 1.0 (domaine public) | Non obligatoire, citée par courtoisie | 2026-12-06 |
| Vickers et Vertosick (2016), *An empirical study of race times in recreational endurance runners*, doi:10.1186/s13102-016-0052-y | Questionnaire de 2 303 coureurs amateurs. Sert seulement à régler la formule du temps estimé (`RaceForecast`) ; les données ne sont ni dans l'app ni dans le dépôt | CC BY 4.0 (données : CC0) | Article cité ici et dans le code | 2026-12-28 |

## Sources autorisées, pas encore utilisées

| Source | Contenu | Licence | Vérifié le |
|---|---|---|---|
| National Running Club Database (NRCD), zenodo.org/records/22077479 | Résultats de cross universitaires | CC BY 4.0 (citer l'auteur) | 2026-12-06 |
| Formule 1RM de Marzagao (2026), arXiv 2603.17495 | Formule publiée (pas de données) | Réimplémentée, article cité | 2026-12-06 |
| Feito et al. (2023), *Normative Scores for CrossFit® Open Workouts: 2011–2022*, Sports 11(2):24, doi:10.3390/sports11020024 | Tableaux de percentiles publiés (hommes / femmes) pour les séances de l'Open | Article CC BY 4.0 : on peut reprendre les tableaux en citant l'article | 2026-12-06 |
| Mangine et al. (2018), *Normative Values for Self-Reported Benchmark Workout Scores in CrossFit® Practitioners*, Sports Medicine – Open 4:39, doi:10.1186/s40798-018-0156-x | Valeurs de référence de séances-tests classiques (déclarées par les pratiquants) | Article CC BY 4.0 | 2026-12-06 |
| free-exercise-db (github.com/yuhonas/free-exercise-db) | Plus de 800 exercices décrits en JSON | Unlicense (domaine public) | 2026-12-06 |
| Lenk et al. (2025), PMC12451023 | Une, deux ou trois séances d'intervalles par semaine (26 personnes, 6 semaines) | Article CC BY 4.0 | 2026-12-28 |
| Nuuttila et al. (2022), PMC9473708 | Plan ajusté à chacun contre plan fixe (30 coureurs loisirs, 12 semaines) : repère pour la fréquence des baisses | Article CC BY 4.0 | 2026-12-28 |
| Zenodo 19393810 | Données de montres et temps au marathon | CC BY 4.0 | 2026-12-28 |

## À vérifier

| Source | Point ouvert |
|---|---|
| PERSIST (Albert et al. 2022, doi:10.3390/data8010009) — effort ressenti en musculation | L'article est sous CC BY 4.0 ; la licence des données elles-mêmes reste à confirmer. |
| open-wod-db (github.com/WodWiz/open-wod-db) — descriptions structurées de séances de référence | CC BY 4.0 annoncé ; vérifier le fichier de licence et l'usage des noms de marque. |

## Exclues

| Source | Raison |
|---|---|
| FitRec / Endomondo (UCSD) | Usage académique uniquement, usage commercial interdit. |
| BMClab « run_ww_19_20 » | Données aspirées d'un réseau social de sportifs, licence non claire. |
| Résultats bruts du classement officiel de l'Open CrossFit (et jeux tirés de ce classement, par ex. Maven Analytics) | Données aspirées du site de l'organisateur. On n'utilise que les tableaux déjà publiés sous CC BY (voir plus haut). |

## Note sur les marques

« CrossFit » est une marque déposée : l'app parle de « cross training », de « HIIT » ou de « martial cross », jamais de « CrossFit ».
