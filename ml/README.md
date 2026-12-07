# Machine learning du coach

Le coach reste un moteur de règles local (`Coach/Engine/`). Ce dossier lui ajoute des modèles **appris sur des données publiques de vrais sportifs**, entraînés sur le Mac avec Create ML, puis embarqués dans l'app avec Core ML. Rien ne part sur un serveur.

Avant d'utiliser une nouvelle source de données : vérifier sa licence et l'inscrire dans [`docs/DONNEES_ML.md`](../docs/DONNEES_ML.md). Pas de licence compatible avec une app payante → pas d'utilisation.

## Modèle 1 : risque de blessure (course)

- **Données** : carnets d'entraînement de 74 coureurs de haut niveau sur 7 ans, avec les blessures (Lövdal et al. 2021, licence CC0).
- **Entrées** : pour chacune des trois dernières semaines, les séances, jours de repos, km, km max sur un jour, km intenses, séances dures, séances de renfo, heures d'autres sports, effort ressenti moyen et max ; plus le rapport des km d'une semaine à l'autre. Chaque mesure est **comparée aux habitudes de l'athlète** (écart à sa moyenne sur ses **semaines passées**, divisé par leur écart type) : c'est « plus que d'habitude pour toi » qui compte. Cette référence n'utilise ni les blessures ni le futur : l'app fera exactement le même calcul, et la vérification mesure donc les conditions réelles. Les 8 premières semaines de chaque athlète servent seulement de référence.
- **Sortie** : la moyenne de 5 petits modèles, en général entre 0 et 1. Un modèle de régression peut sortir un peu de cet intervalle : l'app bornera le score entre 0 et 1 avant de l'utiliser.
- **Méthode** (celle de l'étude d'origine) : les blessures sont rares, donc chaque modèle apprend sur autant de semaines avec blessure que sans, tirées au hasard ; vérification en 5 tours, chaque athlète étant mis de côté une fois.

### Entraîner le modèle (sur le Mac)

1. Ouvre https://doi.org/10.34894/UWU9PV et télécharge le fichier `week_approach_maskedID_timeseries.csv`.
2. Mets-le dans `ml/donnees/` (dossier à créer ; il est ignoré par git, rien ne part sur GitHub).
3. Double-clique sur `ml/Entrainer le coach.command`. La première fois, macOS peut répondre « Apple n'a pas pu vérifier… » (le fichier vient d'Internet). Ferme ce message, puis ouvre Réglages Système → Confidentialité et sécurité, descends jusqu'à la ligne sur « Entrainer le coach.command » et clique sur « Ouvrir quand même ». Autre possibilité : dans le Terminal, tape `bash ` (avec un espace), glisse le fichier dans la fenêtre, puis appuie sur Entrée.
4. Le terminal affiche les étapes 1/5 à 5/5, avec deux **scores de vérification** : « mesures Coach » (mesures que l'app sait calculer ou pourra calculer, voir plus bas) et « toutes les mesures » (avec la récupération et la réussite ressenties, que l'app ne demande pas encore). Chaque score (aire ROC) est mesuré sur des coureurs que le modèle n'a jamais vus : 0,50 = hasard, 1,00 = parfait. L'étude d'origine obtient 0,68 avec cette approche par semaine et toutes ses mesures. (Version 1, sans comparaison aux habitudes de l'athlète : 0,56.)
5. Les 5 modèles sont écrits dans `ml/modeles/RisqueBlessure1.mlmodel` à `RisqueBlessure5.mlmodel` (ils ne sont pas versionnés tant qu'on n'a pas décidé de les intégrer).

Copie la sortie du terminal dans la conversation : on décide ensemble si le modèle est assez bon pour entrer dans l'app.

### Intégration dans l'app (#166)

Les 5 modèles sont dans `Coach/Models/` ; `Coach/Engine/InjuryRisk.swift` construit leurs entrées avec les mêmes conventions que ce script (écarts connus ci-dessous), et `Coach/InjuryRiskModel.swift` fait la moyenne des 5, bornée entre 0 et 1.

Conventions du jeu de données, vérifiées avec `ml/VerifierColonnes.swift` :

- **Une ligne par jour** : chaque ligne décrit les 3 semaines qui précèdent ce jour. L'app calcule une ligne par jour de la même façon.
- **« sans suffixe » = semaine la plus récente** (`…S0`), puis « .1 » (`…S1`) et « .2 » (`…S2`).
- **Rapport des km** = km S0 ÷ km S1 (et S1 ÷ S2, S0 ÷ S2). Semaine de référence à 0 km : division par 0,000001 (valeurs énormes reproduites telles quelles).
- **Habitudes** : chaque entrée est comparée aux jours précédents de l'utilisateur (moyenne et écart type cumulés), jamais au futur ; 8 jours précédents au minimum.
- **Écarts connus avec l'entraînement** : dans l'app, les 3 premières semaines de données ne servent pas de référence (premier score possible 29 jours après la première séance) ; au moins 3 semaines de scores avant toute décision. Le score de vérification (0,67) mesure le modèle sur le jeu de données, pas ce traitement exact de l'app : pas de comparaison de parité pour l'instant.
- **Contrôlé avec `VerifierColonnes.swift`** : ordre « sans suffixe » / « .1 » et sens du rapport 0_1. Le script contrôle aussi les rapports 1_2 et 0_2 et l'ordre « .1 » / « .2 » (à relancer pour confirmer).
- **Km intenses et séances dures** : FC par zone (#172). Séance dure aussi si la séance prévue est de qualité (fractionné, escaliers) ou si l'effort ressenti est d'au moins 8/10.
- **Population** : coureurs de haut niveau. Le score sert à comparer les semaines de l'utilisateur entre elles : il est rangé parmi ses scores des 12 semaines précédentes (10 % les plus hauts : risque élevé ; 25 % : à surveiller ; rien avant 3 semaines).
- **Garde-fous** : le risque ne fait jamais augmenter la charge ; les règles de sécurité gardent le dernier mot.

## Cross training / HIIT (renfo, martial cross)

Il n'existe pas aujourd'hui de jeu de données public, sous licence compatible avec la vente, qui suive jour après jour l'entraînement et les blessures de pratiquants de cross training. Un vrai modèle appris comme celui de la course n'est donc pas possible pour l'instant. À la place :

- **Niveau** : les tableaux de percentiles publiés sous CC BY (voir `docs/DONNEES_ML.md`) permettent de situer un résultat de séance-test (« tu es dans les 40 % ») et d'ajuster les charges.
- **Charge en renfo** : la formule 1RM publiée, réimplémentée.
- **Risque** : les facteurs mis en évidence par les études (douleur pendant l'entraînement, hausse brutale des heures, passage d'une charge allégée à la charge complète) deviennent des règles du moteur, pas un modèle appris.
- **Plus tard** : le modèle « risque de blessure » de la course compte déjà les séances de renfo et les heures d'autres sports ; il servira d'abord de point de départ pour les semaines mixtes.
