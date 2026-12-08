# Comment le coach réfléchit

Ce document explique simplement, sans lire le code, ce que fait le coach de Coach et pourquoi.
Il est mis à jour à chaque lot qui touche le moteur (`Coach/Engine/`) et servira de base à la FAQ de l'app.
Le détail des valeurs et des décisions est dans les issues citées entre parenthèses.

## Les principes

- **Tout se passe sur le téléphone.** Pas de serveur, pas d'IA générative : des règles écrites à l'avance,
  plus deux petits modèles appris (risque de blessure, progression) qui tournent sur l'appareil (#52).
- **Les règles de sécurité gardent le dernier mot.** Un modèle appris peut proposer de pousser ; une
  douleur, une fatigue ou une charge inhabituelle passent toujours avant.
- **Une seule chose change à la fois**, et chaque changement porte une note visible
  (« Allégée par le coach (…) », « Allongée par le coach (…) ») qui dit pourquoi.
- **Jamais de rattrapage** : une séance manquée n'est pas ajoutée ailleurs.
- **Jamais le jour même** : une fois la semaine affichée, le coach ne change que les séances à partir du
  lendemain (la séance du jour est peut-être déjà sur la montre).
- **Rien n'est propre à une personne** : objectif, jours, matériel et durées viennent du plan et des réglages.

## 1. Créer le plan (#43, #47, #48, #49, #57)

À partir des réglages (objectif, jours disponibles, matériel, intensité choisie), le coach compose chaque
semaine : combien de séances de chaque sport, lesquelles, puis à quel jour.

- Jamais deux jours durs d'affilée (sauf en intensité « Soutenu » ou « Intense », jamais trois).
- Rien qui fatigue les jambes la veille d'une séance clé (fractionné, escaliers, sortie longue).
- Le volume ne monte jamais de plus de 10 % par semaine dans le plan de départ, avec affûtage avant l'épreuve.
- Sans données de départ, le plan commence prudemment, avec une séance test.

## 2. Après chaque séance : le retour rapide (#44)

Après une séance, on note le ressenti (effort de 1 à 10), une douleur éventuelle, la fatigue.

- **Trop dur deux fois de suite** (ressenti 2 points au-dessus de l'effort prévu) : la prochaine séance dure
  est allégée et la course ne progresse pas la semaine suivante.
- **Trop facile trois fois de suite** : le coach propose de monter (rien d'automatique).
- **Douleur** : les séances des 3 jours suivants qui sollicitent la zone passent en version légère, ou sans
  impact si la douleur est marquée. Deux fois la même zone en 14 jours : escaliers et intervalles retirés un
  moment, et conseil de consulter.
- **Très fatigué** : la séance dure du lendemain est allégée.
- Le « mot du coach » résume en deux phrases la séance et ce qui change dans le plan (#154).

## 3. Le sport fait ailleurs compte aussi (#115)

Une séance lue dans Santé (squash, vélo, autre app de course…) :

- remplace la séance du jour si on la choisit ainsi : un footing remplacé est compté fait, un fractionné ou
  une sortie longue est refait plus tard dans la semaine si un jour libre le permet ;
- un sport dur ou qui charge les jambes allège la séance dure ou clé suivante.

## 4. Chaque lundi : la charge de la semaine (#115, #166, #168, #179)

Le coach compare la charge de la semaine passée (durée × ressenti, tous sports) à la moyenne des semaines
d'avant :

- **nettement plus chargée** (× 1,3) : pas de progression cette semaine ;
- **beaucoup plus chargée** (× 1,5) : en plus, la première séance dure est allégée (une seule).

**Risque de blessure appris (#166).** Un modèle appris sur des données publiques de coureurs (étude
Lövdal et al. 2021, licence libre) regarde les 3 dernières semaines (volumes, intensité, enchaînements)
et dit si la charge ressemble à celles qui ont précédé des blessures. Il compare à ton propre historique :
risque « à surveiller » → pas de progression ; risque « élevé » → une séance dure allégée et les courses
raccourcies de 15 %. Il ne fait jamais augmenter la charge.

**Progression apprise sur toi (#168).** Le coach mesure ta forme à chaque footing : vitesse ÷ fréquence
cardiaque (plus tu vas vite au même cœur, plus tu es en forme). Il apprend comment ta forme réagit à ta
charge : ce qui te fait progresser à long terme (« forme », environ 6 semaines) et ce qui te fatigue à court
terme (« fatigue », environ 1 semaine). C'est le modèle de Banister, ajusté sur tes propres séances.
Chaque lundi, il simule plusieurs semaines possibles (de −15 % à +30 % de course) et choisit celle qui
devrait te rendre le plus en forme dans 3 semaines, sans dépasser un plafond de fatigue.
Puis il ajuste footings et sorties longues, avec ces garde-fous :

- au plus +30 % de course par semaine et +30 % par séance ;
- aucune sortie de plus de 10 % au-delà de ta plus longue des 30 derniers jours (#179) ;
- reprise en douceur après une vraie coupure ;
- une semaine volontairement plus légère dans le plan reste légère.

## 5. Entre deux lundis (#168)

Le coach n'attend plus le lundi pour réagir :

- **Frein.** Si un footing montre un cœur nettement plus haut que d'habitude pour l'allure (forme au moins
  3 points sous ce que le modèle prévoyait), la prochaine séance dure de la semaine est allégée tout de suite
  (« cœur plus haut que d'habitude »). Le frein reste jusqu'au lundi : pas d'allongement ensuite, une
  seconde chance déjà accordée est annulée, mais une baisse décidée lundi reste appliquée.
  Les footings très mauvais (maladie, chaleur) comptent, même s'ils sont écartés du calcul de la forme.
- **Seconde chance de pousser.** À partir du mercredi, si les 2 derniers footings sont nettement au-dessus de
  la prévision (2 points), dont un de cette semaine, et que la fatigue reste sous le plafond, le coach ajoute
  10 % (dans la limite de +30 %). Décidé une seule fois par semaine.
- **Après chaque séance faite**, la suite de la semaine est recalculée ; les séances faites ou du jour
  gardent leur version.

Ces deux règles n'agissent que quand le modèle de progression est assez fiable (assez de footings) ;
avant, ce sont les règles du retour rapide (§ 2) qui protègent.

## 6. Ce qui vient ensuite

- Progression des intervalles (#168, lot 2) : le coach adapte lui-même répétitions, durée d'effort,
  récupération et allure selon ta forme, ta fatigue et la réussite des séances précédentes, en s'appuyant
  sur les études d'entraînement.
- Escaliers et séances-tests ; écran « Pourquoi ? » qui affiche ces explications pour chaque changement (#170).

## Historique

| Date | Lot | Ce qui a changé |
|---|---|---|
| 11/2026 | #43, #47–49, #57 | Plan généré sur l'iPhone |
| 11/2026 | #44, #154 | Retour rapide après séance, mot du coach |
| 11/2026 | #115 | Sport fait ailleurs, charge de la semaine |
| 12/2026 | #166, #172 | Risque de blessure appris, zones cardiaques |
| 12/2026 | #168, #179 | Progression apprise, sécurité de la plus longue sortie |
| 12/2026 | #168 | Frein et seconde chance entre deux lundis |
