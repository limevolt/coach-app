# Machine learning du coach

Le coach reste un moteur de règles local (`Coach/Engine/`). Ce dossier lui ajoute des modèles **appris sur des données publiques de vrais sportifs**, entraînés sur le Mac avec Create ML, puis embarqués dans l'app avec Core ML. Rien ne part sur un serveur.

Avant d'utiliser une nouvelle source de données : vérifier sa licence et l'inscrire dans [`docs/DONNEES_ML.md`](../docs/DONNEES_ML.md). Pas de licence compatible avec une app payante → pas d'utilisation.

## Modèle 1 : risque de blessure (course)

- **Données** : carnets d'entraînement de 74 coureurs de haut niveau sur 7 ans, avec les blessures (Lövdal et al. 2021, licence CC0).
- **Entrées** : pour chacune des trois dernières semaines, les séances, jours de repos, km, km max sur un jour, km intenses, séances dures, séances de renfo, heures d'autres sports, effort ressenti moyen et max.
- **Sortie** : un score de risque, en général entre 0 et 1. Un modèle de régression peut sortir un peu de cet intervalle (−0,02, 1,03…) : l'app bornera le score entre 0 et 1 avant de l'utiliser.

### Entraîner le modèle (sur le Mac)

1. Ouvre https://doi.org/10.34894/UWU9PV et télécharge le fichier `week_approach_maskedID_timeseries.csv`.
2. Mets-le dans `ml/donnees/` (dossier à créer ; il est ignoré par git, rien ne part sur GitHub).
3. Double-clique sur `ml/Entrainer le coach.command`. La première fois, macOS peut répondre « Apple n'a pas pu vérifier… » (le fichier vient d'Internet). Ferme ce message, puis ouvre Réglages Système → Confidentialité et sécurité, descends jusqu'à la ligne sur « Entrainer le coach.command » et clique sur « Ouvrir quand même ». Autre possibilité : dans le Terminal, tape `bash ` (avec un espace), glisse le fichier dans la fenêtre, puis appuie sur Entrée.
4. Le terminal affiche les étapes 1/4 à 4/4, puis le **score de vérification** (aire ROC), mesuré sur des coureurs que le modèle n'a jamais vus : 0,50 = hasard, 1,00 = parfait. L'étude d'origine obtient 0,68 avec cette approche par semaine.
5. Le modèle est écrit dans `ml/modeles/RisqueBlessure.mlmodel` (lui non plus n'est pas versionné tant qu'on n'a pas décidé de l'intégrer).

Copie la sortie du terminal dans la conversation : on décide ensemble si le modèle est assez bon pour entrer dans l'app.

### Points à vérifier avant l'intégration

- **Ordre des semaines** : le jeu de données nomme ses semaines « sans suffixe », « .1 » et « .2 ». Le lisez-moi de DataverseNL dit laquelle est la plus récente ; l'app devra remplir `…S0`, `…S1`, `…S2` dans le même ordre.
- **Échelles** : le script affiche la plage de chaque mesure. L'effort ressenti et les zones d'intensité du jeu de données doivent être convertis vers ceux de Coach.
- **Population** : ce sont des coureurs de haut niveau. Pour un coureur amateur, le score sert à comparer les semaines entre elles, pas comme une probabilité exacte.
- **Garde-fous** : le moteur de règles garde le dernier mot (jamais plus de +10 % de volume par semaine, douleurs signalées).

## Cross training / HIIT (renfo, martial cross)

Il n'existe pas aujourd'hui de jeu de données public, sous licence compatible avec la vente, qui suive jour après jour l'entraînement et les blessures de pratiquants de cross training. Un vrai modèle appris comme celui de la course n'est donc pas possible pour l'instant. À la place :

- **Niveau** : les tableaux de percentiles publiés sous CC BY (voir `docs/DONNEES_ML.md`) permettent de situer un résultat de séance-test (« tu es dans les 40 % ») et d'ajuster les charges.
- **Charge en renfo** : la formule 1RM publiée, réimplémentée.
- **Risque** : les facteurs mis en évidence par les études (douleur pendant l'entraînement, hausse brutale des heures, passage d'une charge allégée à la charge complète) deviennent des règles du moteur, pas un modèle appris.
- **Plus tard** : le modèle « risque de blessure » de la course compte déjà les séances de renfo et les heures d'autres sports ; il servira d'abord de point de départ pour les semaines mixtes.
