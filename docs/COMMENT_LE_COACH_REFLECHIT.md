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
  (« Allégée par le coach (…) », « Allongée par le coach (…) ») qui dit pourquoi. « Pourquoi ? », sur la séance,
  ouvre la raison en clair, la règle et tes chiffres (#170).
- **Jamais de rattrapage** : une séance manquée n'est pas ajoutée ailleurs.
- **Jamais le jour même** : une fois la semaine affichée, le coach ne change que les séances à partir du
  lendemain (la séance du jour est peut-être déjà sur la montre).
- **Rien n'est propre à une personne** : objectif, jours, matériel et durées viennent du plan et des réglages.

## 1. Créer le plan (#43, #47, #48, #49, #57)

À partir des réglages (objectif, jours disponibles, matériel, intensité choisie), le coach compose chaque
semaine : combien de séances de chaque sport, lesquelles, puis à quel jour.

- Jamais deux jours durs d'affilée (sauf en intensité « Soutenu » ou « Intense », jamais trois).
- **Deux séances rapides par semaine en « Soutenu » et « Intense »** (#168), course principale, même avec du renfo et du
  martial cross : pour leur faire de la place, un renfo passe en version calme : la Force lourde reste entière
  (3 séries), sans le défi ni le Finisher, 25 min au plus, haut du corps si besoin. Il n'est
  plus compté comme un jour dur. Rien ne change pour la sécurité : jamais trois jours durs de suite, un jour de repos, la
  même hausse de volume. Si les jours choisis sont trop serrés, ou si le volume est trop petit, il n'en reste qu'une et le
  renfo reprend sa version normale.
- Rien qui fatigue les jambes la veille d'une séance clé (fractionné, escaliers, sortie longue).
- Le volume ne monte jamais de plus de 10 % par semaine dans le plan de départ, avec affûtage avant l'épreuve.
- Les séances vont de 5 en 5 min : un petit volume monte par marches de 5 min
  (45 puis 50 min, par exemple), au plus d'une marche d'avance sur cette hausse.
- **Ton âge, si tu le donnes** (#210, « Matériel » dans l'assistant et dans « Modifier le plan ») : à partir de 50 ans, +8 %
  par semaine au plus et une seule paire de jours durs d'affilée, même en « Intense ». Le modèle appris (partie 5) est limité
  à +20 %, puis +15 % à partir de 60 ans, où la sortie longue s'allonge une semaine sur deux. L'intensité reste : c'est elle
  qui entretient la forme. Les études ne montrent pas de récupération nettement plus lente avec l'âge, donc ces règles sont
  une simple prudence. Donné en cours de plan, ton âge compte à partir de la semaine suivante. Sans réponse, rien ne change.
- Sans données de départ, le plan commence prudemment, avec une séance test.
- **Le seuil dès la phase de base (#168)**, en « Soutenu » et « Intense » : 20 min au départ, un peu plus si
  c'est réussi. En plus des côtes à partir de 4 courses par semaine, s'il reste un footing facile ; sinon une semaine sur deux (une sur trois si le parcours de
  l'objectif est précisé). Jamais avec un mollet, un pied ou un ischio à ménager. Avant, les premières semaines n'avaient qu'environ 5 min dures.
- **Plus d'effort dur dans les séances rapides (#168, 28/12/2026)** : échauffement et retour au calme de 15 min sous 50 min de
  séance, 19 min sous 60, 23 au-delà ; côtes de 1 min dès la phase de base (6 au départ) ; jusqu'à 14 côtes ou 15 × 1 min en phase
  spécifique ; seuil du plan limité à 31 min, le reste va aux footings (sans footing
  dans la semaine : 20 min avec une autre séance rapide). Repères : Nuuttila et al. (2022), 30 à 47 min d'effort
  soutenu ou dur par semaine ; Esfarjani et Laursen (2007), deux séances d'intervalles longs et deux footings par semaine,
  3 000 m plus rapide de 7,3 % en 10 semaines (petit groupe).
- **De vrais footings (#295)**, en « Soutenu » et « Intense » : 30 min au moins. Plus court, un footing fait surtout récupérer.
  S'il n'y a pas assez de minutes, le coach met moins de courses ; si la semaine y perdait, il garde des footings de 25 min le
  temps que la sortie longue monte. Rien ne change en semaine allégée, en affûtage, au retour d'une pause, autour d'une course
  officielle, avec très peu de course, ou avec une zone des jambes à ménager.
- **Un départ juste après des vacances (#295)**, en « Soutenu » et « Intense » : la moyenne lue dans Santé compte les semaines
  sans course. Un nouveau plan part alors à 90 min de course par semaine (une séance par course au plus), et le coach le dit.
  Il faut deux courses par semaine et une course d'au moins 30 min dans le mois ; sinon il part du vrai volume. Un plan déjà
  commencé garde son départ : une mise à jour de l'app ne le fait pas bondir.
- **La dose d'effort dur monte par étapes (#168)** : la première semaine, 20 min au plus (30 en « Soutenu » et « Intense ») ; ensuite
  10 min de plus au plus que la meilleure des dernières semaines ; jamais plus du quart du temps de course. Le seuil raccourcit
  d'abord, puis les intervalles. En phase spécifique, des intervalles longs une semaine sur deux à la place des côtes.
- **Une séance rapide courte reste en semaine allégée** (sauf en « Doux ») : le volume baisse, pas l'intensité (Bosquet et
  al. 2007).
- **La première sortie longue part de ta plus longue course des 30 derniers jours (#168)**, + 10 % au plus (dès 2 courses par
  semaine) ; le reste du volume va aux autres courses.
- **Les garde-fous (#168, 28/12/2026)** sont activés par défaut. Dans les réglages, tu peux les **alléger** pour progresser plus
  vite, avec un risque de blessure plus grand : première semaine à 30 min d'effort dur (40 en « Soutenu » et « Intense »), puis
  15 min de plus au plus par étape, jusqu'à 30 % du temps de course ; une sortie peut dépasser de 20 % ta plus longue course
  récente (10 % sinon) ; l'estimation du risque de blessure (#166) ne freine plus rien. **Ce qui freine toujours** : une
  douleur, une grosse fatigue, une récupération très basse, une semaine vraiment trop chargée, une reprise après un arrêt, les
  semaines légères et l'affûtage. Ce sont des valeurs de départ, à revoir avec tes ressentis.
- **La sortie longue est vraiment la plus longue (#230)** : 60 % du temps de course avec 2 courses par semaine, 45 %
  avec 3, un tiers à partir de 4. Elle gagne au plus 10 % (ou 5 min) par semaine ; le total de la semaine reste
  limité à +10 % : au départ, les autres courses sont un peu plus courtes. Semaine allégée : jamais plus longue que
  la précédente.
- **Escaliers cochés (#230)**, sans parcours d'objectif (sinon, voir l'objectif plus bas) : ils restent au programme en phase de développement, en alternance avec les intervalles
  longs, à la place du tempo ; avec deux séances dures par semaine, escaliers chaque semaine, et intervalles longs ou
  tempo en alternance.
- **Martial cross, l'atelier cardio (#223)** : c'est de la course ou du rameur, jamais de la frappe (le sac vient
  au 3e atelier) ni du cardio au poids du corps. Le même à chaque tour : tapis de course s'il y en a un, sinon
  rameur, sinon corde à sauter (pas si le genou est à ménager), sinon course dehors en aller-retour.
    La corde compte comme un saut : quand c'est elle, les autres ateliers du tour restent sans saut.
  - Course : une **vitesse en km/h**. Tour 1 à l'allure d'endurance (6:00/km tant qu'il n'y a pas de test, puis
    l'allure du test 3 km + 25 %), puis +0,5 à 1 km/h par tour jusqu'à l'avant-dernier tour (2 km/h de plus au
    maximum), et on redescend d'un cran au dernier tour.
  - Rameur : une **puissance en watts** sur le même principe (110 W au tour 1, 20 W par km/h de montée).
  - « Sans matériel » : le tapis ou le rameur devient de la corde à sauter si on en a une, sinon de la course
    dehors à la même vitesse. Une séance allégée garde la vitesse du tour 1 à chaque tour.
  - Repère pendant l'atelier : « Baisse de 0,5 km/h si tu ne peux plus dire une phrase. » (au rameur : 10 W).
  - **Recalé sur ton ressenti** (décision du 24/12/2026) : à chaque mise à jour du plan (n'importe quel jour), le
    coach regarde l'effort ressenti des 2 derniers martial cross seuls faits (moins de 4 semaines, dont au moins un
    fait après les séances qui ont décidé le dernier changement : une même séance ne sert jamais deux fois).
    Moyenne de 9 ou plus : tour 1 plus lent de 0,5 km/h (et 10 W de moins au rameur). Moyenne de 6 ou moins, sans
    douleur notée sur ces séances ni fatigue (douleur récente, fatigue au plafond, récupération en baisse) :
    0,5 km/h (et 10 W) de plus. Sinon rien. Jamais plus d'un cran par semaine (du lundi au dimanche) ; tour 1 entre 7 et 14 km/h et entre
    70 et 200 W ; départ à 10 km/h et 110 W. Le test 3 km garde la priorité pour la vitesse quand il existe.
- **Échauffement sans alerte cardiaque (#178)** : au départ, le cœur met quelques minutes à monter et le capteur
  du poignet peut tarder à le capter (surtout par temps froid). Les courses faciles (footing, récupération, sortie
  longue, sortie progressive, trail) commencent donc par **10 min d'échauffement en aisance, sans alerte**, puis
  le bloc principal avec son alerte de zone, et finissent par **5 min de retour au calme**, sans alerte. La durée
  totale ne change pas : le bloc principal est raccourci d'autant. Sous 25 min, l'échauffement passe à 5 min
  (et sous 15 min, il n'y a plus de retour au calme, pour garder au moins 5 min de bloc principal). Les séances
  de qualité et la séance test gardent leur échauffement, sans alerte non plus. La même règle vaut pour les
  **versions faciles décidées par le coach** (séance allégée après un autre sport, une gêne, une récupération en
  baisse, une semaine trop chargée…), pour le footing proposé par l'app et pour « Adapter » (section 11).
  Quand le coach ajuste seulement la durée d'une course (plafond de la plus longue sortie, progression), le cadre
  suit la nouvelle durée ; une séance encadrée plus dure que la zone 2 (un tempo court, par exemple) n'est pas
  raccourcie telle quelle : elle devient la version facile.

## 2. Après chaque séance : le retour rapide (#44)

Après une séance, on note le ressenti (effort de 1 à 10), une douleur éventuelle, la fatigue.

- **Trop dur deux fois de suite** (ressenti 2 points au-dessus de l'effort prévu) : la prochaine séance dure
  est allégée et la course ne progresse pas la semaine suivante.
- **Trop facile trois fois de suite** : le coach propose de monter (rien d'automatique).
- **Douleur** : les séances des 3 jours suivants qui sollicitent la zone passent en version légère, ou sans
  impact si la douleur est marquée. Deux fois la même zone en 14 jours : escaliers et intervalles retirés un
  moment, et conseil de consulter. Tu peux quand même choisir des escaliers dans « Adapter » : le coach te prévient.
- **Très fatigué** : la séance dure du lendemain est allégée.
- Le « mot du coach » résume en deux phrases la séance et ce qui change dans le plan (#154).

## 3. Le sport fait ailleurs compte aussi (#115)

Une séance lue dans Santé (squash, vélo, autre app de course…) :

- n'est jamais reliée toute seule à la séance prévue (#221, #236) : elle arrive en gris, « en plus ». Seule
  exception : une course lancée depuis Coach (« Démarrer » ou « Commencer » sur la montre) et commencée
  dans les 30 minutes est la séance faite, même arrêtée tôt ;
- c'est toi qui la comptes comme « séance du jour », et tu peux en compter plusieurs le même jour : seule la
  première remplace la séance prévue, les suivantes comptent aussi, et une séance dure allège la séance
  dure ou clé du lendemain (sauf une séance que tu as générée toi-même) ; « Retirer » la remet en gris à tout moment,
  et la séance prévue redevient à faire si rien d'autre ne la compte faite (relancer, régénérer) ;
- compte toujours dans la charge de la semaine, séance du jour ou non. Une course en gris le jour d'une course
  prévue non faite n'est pas comptée deux fois dans le volume de la semaine ;
- **pense à compter comme « séance du jour » une séance du plan faite avec une autre app** (ou à toucher « Je l'ai
  faite » : la séance est faite, même si tu en as fait moins) : sinon la séance prévue reste « à faire » et le coach n'en tire aucun signal de
  progression. C'est aussi le cas d'une course ouverte directement dans l'app Exercice de la montre ;
- même sport que la séance prévue et au moins 70 % de sa durée : c'est cette séance. Elle est faite, le coach ne la
  fait pas refaire ;
- remplace la séance du jour si on la choisit ainsi, pour un autre sport ou une séance bien plus courte : un footing remplacé est compté fait, un fractionné ou
  une sortie longue est refait plus tard dans la semaine si un jour libre le permet ;
- un sport dur ou qui charge les jambes allège la séance dure ou clé suivante ;
- **« Type d'activité »** : si la montre s'est trompée (escaliers enregistrés comme une course), tu corriges le sport
  sur l'activité. Le coach juge alors ton ressenti pour ce sport-là, plus pour la séance prévue. Sans
  ressenti, des escaliers de 20 min ou plus sont durs ; ils ne comptent pas dans ton allure de course. Une course lancée depuis Coach puis corrigée
  **remplace** la séance prévue : la journée reste faite, mais la séance prévue ne progresse pas.
  Rien n'est effacé : revenir au bon type remet tout comme avant, et une douleur notée compte toujours ;
- **escaliers faits un autre jour que prévu** : tu peux les compter pour la séance d'escaliers de la même semaine
  (au moins 70 % de sa durée), ou à la place de la séance du jour. La séance est faite, mais des escaliers libres
  ne font pas monter les intervalles prévus ;
- **marche** : elle ne compte pas, pour que des balades ne freinent jamais ta progression. À partir de 60 min avec au
  moins 300 m de montée, c'est une randonnée, comptée comme une activité légère (sauf si ton ressenti dit autre chose).

## 4. Chaque lundi : la charge de la semaine (#115, #166, #168, #179)

Le coach compare la charge de la semaine passée (durée × ressenti, tous sports) à la moyenne des semaines
d'avant :

- **nettement plus chargée** (× 1,3) : pas de progression cette semaine ;
- **beaucoup plus chargée** (× 1,5) : en plus, la première séance dure est allégée (une seule).

**Risque de blessure appris (#166).** Un modèle appris sur des données publiques de coureurs (étude
Lövdal et al. 2021, licence libre) regarde les 3 dernières semaines (volumes, intensité, enchaînements)
et dit si la charge ressemble à celles qui ont précédé des blessures. Il compare à ton propre historique :
risque « à surveiller » → pas de progression du volume ; risque « élevé » → les courses faciles
raccourcies de 15 % ; une séance dure n'est allégée qu'en cas de vraie surcharge (rapport de charge au-dessus de 1,3) ou si
c'est un circuit. Il ne fait jamais augmenter la charge.

**Le risque ne freine pas deux fois (#168, 28/12/2026).** Le modèle compare la personne à elle-même : quelqu'un qui
progresse l'inquiète souvent. Sans vraie surcharge (rapport de charge sous 1,3), un risque « élevé » ne coupe donc rien dans
une semaine que le plan veut déjà légère, ni si une séance a déjà été coupée pour cette raison dans les 3 semaines
d'avant : il empêche seulement la hausse du volume. Un risque « à surveiller » laisse les intervalles monter d'un cran. Repère : dans
l'étude de Nuuttila et al. (2022, 30 coureurs loisirs), le plan ajusté à chacun, qui a fait gagner 6,2 % sur 10 km contre
2,9 % au plan fixe, n'a baissé la charge que dans 10 % des décisions.

**Jamais plus long que prévu (#175).** « Pas de progression » ou « risque » ne rallongent jamais une course
courte : une course de 10 min reste à 10 min même si celle de la semaine dernière en faisait 5. Mais un
fractionné court allégé (5 × 3 min, 15 min) perd quand même son intensité : il devient 15 min faciles.

**Progression apprise sur toi (#168).** Le coach mesure ta forme à chaque footing : vitesse ÷ fréquence
cardiaque (plus tu vas vite au même cœur, plus tu es en forme). Il apprend comment ta forme réagit à ta
charge : ce qui te fait progresser à long terme (« forme », environ 6 semaines) et ce qui te fatigue à court
terme (« fatigue », environ 1 semaine). C'est le modèle de Banister, ajusté sur tes propres séances.
Chaque lundi, il simule plusieurs semaines possibles (de −15 % à +30 % de course) et choisit celle qui
devrait te rendre le plus en forme dans 3 semaines, sans dépasser un plafond de fatigue.
**Pas de baisse sans vraie fatigue** (#168, 28/12/2026) : si garder la charge habituelle reste sous le plafond de fatigue,
le coach ne propose jamais moins. Et une semaine plus légère prévue par le plan, ou raccourcie par le coach par prudence, ne
sert pas de référence pour raccourcir la suivante (si au moins la moitié a été courue, et dans la limite de 1,3 fois ce qui a vraiment été couru en moyenne
sur 4 semaines).
Puis il ajuste footings et sorties longues, avec ces garde-fous :

- au plus +30 % de course par semaine et +30 % par séance ;
- aucune sortie de plus de 10 % au-delà de ta plus longue des 30 derniers jours (#179) ;
- reprise en douceur après une vraie coupure ;
- une semaine volontairement plus légère dans le plan reste légère.

**Un autre sport ne bloque plus toute la semaine (#230).** Une séance allégée ou déplacée à cause d'un autre sport reste
telle quelle, et ses minutes perdues ne sont pas rattrapées ; mais les autres courses peuvent s'allonger, sous le plafond
de fatigue. Et si des courses ont été manquées ou remplacées la semaine dernière alors que le coach veut pousser, il garde
le plan au lieu de le raccourcir (si au moins la moitié a été courue, et si le plan
ne dépasse pas 1,3 fois ce qui a vraiment été couru en moyenne sur 4 semaines).
Même chose quand une **sortie longue remplacée par un autre sport** n'a pas pu être refaite (#243) : les sorties
longues suivantes sont ramenées à sa durée, mais les footings de ces semaines peuvent quand même s'allonger (jamais
au-delà de la sortie longue de la semaine).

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
  gardent leur version. Le plafond de la plus longue sortie est toujours remis à jour, même si une
  séance changée par le coach est déjà faite ou si une autre règle faible a changé la séance entre-temps (#182).

Ces deux règles n'agissent que quand le modèle de progression est assez fiable (assez de footings) ;
avant, ce sont les règles du retour rapide (§ 2) qui protègent.

## 6. Les intervalles s'adaptent à toi (#168, lot 2)

Le plan choisit le type d'intervalles selon la période (courts, longs ou au seuil, par blocs de plusieurs
semaines) ; le coach en choisit le contenu, séance après séance, d'après ce que disent les études :
les intervalles longs (2 min et plus, au moins 15 min d'effort) font le plus progresser la VO2max, les
intervalles courts répétés (30 s / 15 s) aussi, le travail au seuil apporte beaucoup pour peu de fatigue,
et garder la plupart du temps en facile marche mieux chez les coureurs loisirs.

- Chaque type a une **échelle de séances**, chaque cran environ +10 % d'effort (un peu plus tout en bas), un
  seul réglage à la fois : une répétition de plus (courts), un effort 30 s plus long (longs, seuil), ou une
  récupération plus courte (seuil).
- **Séance précédente réussie** (toute faite, ressenti pas plus d'un point au-dessus de l'effort prévu, sans
  douleur) → un cran au-dessus ; **deux crans** si la seconde chance de la semaine est active (deux footings
  nettement meilleurs que prévu, fatigue sous le plafond).
- **Trop facile** (ressentie 6 ou moins) → deux crans aussi, sans dépasser + 30 % de temps d'effort.
- **Une semaine légère n'efface pas le niveau** : après une séance réussie plus courte que d'habitude, le coach retrouve le
  meilleur niveau réussi depuis la dernière séance ratée, sur 28 jours. Jamais plus de + 30 % d'effort d'un coup.
- **Semaine légère ou affûtage** (volume de course sous 90 % de la semaine d'avant) → la séance du plan reste, sans hausse.
- **Juste** (ressenti 2 points au-dessus, ou pas de retour noté) → même niveau.
- **Ratée** (raccourcie, douleur, ressenti 3 points au-dessus) → un cran en dessous.
- **Jamais de hausse** en cas de frein, de fatigue, de risque élevé, de semaine trop chargée, de douleur notée sur n'importe
  quelle séance dans les 14 jours, ou de forte hausse du volume de course la même semaine (+20 % ; un seul cran
  dès +10 %). Sans réussite, la séance ne dépasse jamais celle du plan.
- **Après une pause** : dernière séance du même type il y a plus de 4 semaines → pas de hausse (3 avant le 28/12/2026 :
  un test et une semaine légère suffisaient à bloquer la progression) ; plus de
  6 semaines → un cran en dessous.
- **Limites** : au moins trois quarts du temps de course en facile (70 % avec les garde-fous allégés ; footings comptés après le plafond de la plus
  longue sortie, #169), durée de séance choisie dans les réglages
  respectée, plafonds d'environ 24 min d'effort (courts), 25 min (longs) et 40 min (seuil).
- Une semaine voulue légère par le plan reste légère ; la séance test, les sorties longues et les séances au km
  ne sont jamais modifiées. Échauffement, retour au calme et consignes du plan restent, avec une phrase
  d'intensité en plus.

**Escaliers et côtes aussi (#230).** Avant, ces séances restaient les mêmes pendant des semaines. Elles suivent maintenant
les mêmes règles, avec leur propre échelle :

- **Escalier long** : de 4 × 60 s à 6 × 60 s, puis des montées plus longues (4 × 90 s, 5 × 90 s… jusqu'à 10). **Côtes** : de
  6 × 30 s à 10 × 60 s. **Escalier court** : une montée complète de plus. La récupération reste le temps de redescendre.
- Leur plan ne monte presque pas tout seul : une séance « juste » garde donc le niveau atteint, même au-dessus du plan.
- **Le niveau atteint n'est pas oublié** : une semaine retenue (fatigue, sommeil) ou raccourcie par une montée
  chronométrée ne fait pas repartir de zéro ; la fois suivante, on retrouve le meilleur niveau des 28 derniers jours.
  Après un échec ou une douleur, on repart un cran plus bas.
- **Deux crans d'un coup** seulement si l'effort total ne monte pas de plus de 30 %.
- Limite : la séance reste dans la durée choisie dans les réglages. À 30 min, le maximum est vite atteint (4 × 90 s).
- **Durée de séance au maximum (#243)** : sur un escalier long, le coach continue alors à temps d'effort égal, avec des
  montées plus longues : 4 × 90 s, puis 3 × 120 s, puis 2 × 180 s (même durée de séance). Une montée ne dure jamais
  plus qu'une montée complète rapide de ton escalier (80 % du temps pour le monter tranquillement) ; si le coach ne
  connaît pas ton escalier, il ne le fait pas. Le niveau atteint reste tant que la séance n'est pas ratée : le coach
  regarde la plus longue montée réussie depuis le dernier échec, sur 28 jours, au même temps d'effort. Une semaine de
  montée chronométrée ou une semaine allégée entre deux ne le fait donc pas revenir à des montées plus courtes.
  L'escalier pris en compte est celui de la séance (son nom dans la consigne), pas le plus long de ton profil.
- Quand plus rien ne peut monter dans cette durée, la consigne le dit : « Tu es au maximum de tes séances de 30 min ;
  15 min de plus te feraient progresser. » (la durée suivante des réglages où le cran suivant tient).
- **Escaliers en continu (#243)**, la séance de fin de plan : ils progressent aussi d'une séance à l'autre, une minute
  de plus après chaque séance réussie, avec les mêmes règles (durée de séance, trois quarts du temps en facile, niveau
  gardé, un cran plus bas après un échec). Jamais plus d'une minute de plus par séance, même quand ta forme est
  au-dessus de la prévision. Et tant qu'une durée n'a pas été tenue, au plus 25 % de plus que ta plus longue séance en
  continu tenue (en plus de la durée de séance et du plafond de 60 min) : si le plan prévoit plus, la séance est
  raccourcie. La récupération du matin et la séance test ne les modifient pas. Une douleur sur ces escaliers suit la
  règle de douleur habituelle (séances suivantes allégées ou sans impact), en plus d'une minute de moins.
- Au plus environ 10 min de montée en zone 4, 18 min en zone 5. Quand le plan passe à une zone plus haute, le nombre de
  montées n'augmente pas en même temps.

### Un tour de martial cross (#49)

Cardio → abdos 40 s → repos 20 s → renfo → abdos 40 s → repos 20 s → sac → abdos 40 s → repos 20 s. Cinq tours font 45 min
(ateliers de 2 min) ou 1 h (ateliers de 3 min).

- **Renfo en intervalles** : 40 s d'effort, 20 s de repos, avec 2 exercices (atelier de 2 min) ou 3 (atelier de 3 min).
  Jambes, puis haut du corps, puis jambes : un muscle récupère pendant que l'autre travaille.
- **Cardio et sac** : tu enchaînes avec les abdos, sans repos entre les deux.
- **Épaule ou poignet à ménager** : du gainage sans appui sur les mains à la place des pompes.
- Ce format est plus dense : le premier circuit reste au niveau atteint avant.
- **Séance allégée** : 40 s de repos au plus entre deux exercices, moins de tours, et jamais plus longue que prévu.

### Le martial cross aussi (#188)

Après chaque circuit, ton ressenti règle le suivant. La séance ne devient pas plus longue.

- **Fini avec un ressenti de 8 ou moins** : un niveau de plus. **9, ou pas de ressenti** : pareil la fois suivante (sans
  ressenti, le coach ne peut pas te faire monter). **10, circuit écourté ou douleur** : un niveau de moins.
- Six niveaux : repos de 30, 25, 20 (le plan), puis 15 s ; ensuite des accélérations au cardio et au sac (15 s vite, 15 s
  normal), aux derniers tours, puis à tous les tours sauf le premier. Après le dernier, le coach te demande plus de coups
  et de répétitions.
- Un repos ne descend jamais sous 15 s. Le tour 1 reste une mise en route, et on n'accélère jamais sur les sauts.
- Les réglages de temps se font sur les abdos et le renfo (45 s / 15 s au-dessus du plan). Le cardio et le sac gardent leur
  durée ; sous le plan, tu souffles aussi 10 à 20 s après eux.
- Une seule chose monte à la fois : la semaine où le circuit gagne un niveau, la vitesse du cardio ne monte pas.
- Un circuit plus facile réussi, par exemple en semaine légère, ne te fait pas perdre ton niveau (28 jours).
- Après une douleur (14 jours), avec trop de fatigue, une récupération en baisse, une semaine déjà chargée ou plus de
  3 semaines sans circuit : jamais plus dur que le plan. Pareil en semaine légère.
- Les cours collectifs ne changent jamais.

## 7. La récupération du matin (#186)

Chaque nuit, la montre mesure la variabilité cardiaque (VFC), le cœur au repos et le sommeil. Le coach les
compare à ta propre normale des 60 derniers jours (il lui faut au moins 3 semaines de mesures), comme dans
les études où guider l'entraînement par la VFC a mieux fait progresser des coureurs loisirs qu'un plan fixe.

- **Bien récupéré** (VFC de la semaine au-dessus de ta normale, cœur au repos normal) : la séance dure du
  jour devient un peu plus dure (un cran d'intervalles, un tour de circuit) et les intervalles peuvent monter
  de deux crans.
- **Récupération en baisse** (VFC sous ta normale, ou cœur au repos +5 battements deux jours de suite, ou
  moins de 6 h de sommeil deux nuits de suite) : la séance dure du jour devient plus facile, et rien ne monte.
- **Nettement en baisse** (VFC basse et cœur au repos haut) : en plus, la prochaine séance dure est allégée.
- Réglage « Adapter à ma récupération » (activé par défaut) : la séance du jour change toute seule, et
  « Garder le plan prévu » la remet comme avant. Désactivé : la carte du jour propose « Alléger » ou
  « Corser ». C'est la seule exception à « jamais le jour même », et jamais sur une séance commencée.
- Les mesures restent sur l'iPhone ; sans montre ou sans accord dans Santé, rien ne change.

## 8. Modifier le plan en cours (#46, #122, #123, #194)

Dans « Modifier le plan », tu changes tes disciplines, ton intensité, ton matériel, tes jours ou la
durée des séances. Le coach recompose les séances qui restent, dès aujourd'hui ; le passé et les séances faites ne
bougent pas. Avant d'appliquer, il te dit l'effet (« Par semaine : course 3, renfo 1 ») ou ce qui bloque (aucune
discipline, martial cross sans salle ni sac de frappe). Dans cette page, on ne choisit plus de discipline
principale : celle du plan reste tant qu'elle est cochée, sinon c'est la première dans l'ordre course, renfo, martial
cross. Avec les objectifs (#177), c'est l'épreuve visée qui fixera les priorités.

**Monter en charge sans à-coup (#196).** Un changement ne fait jamais sauter la charge d'un coup :
- Séances plus longues : la nouvelle durée est atteinte par paliers, +15 % par semaine (ou +10 min). Une baisse vaut
  tout de suite.
- Sortie longue : elle repart de la plus longue course prévue avant le changement, puis +10 % (ou +5 min) par semaine.
- Semaines allégées, affûtage et entretien : jamais au-dessus du dernier volume vraiment prévu (×0,65 pour une semaine
  allégée). Un changement fait pendant une semaine allégée ne fait pas bondir la suivante.
- Course recochée après une pause : moins de 2 semaines, on reprend au même niveau ; 2 à 4 semaines, à 85 % ;
  plus, à 70 % ; et la première semaine complète de reprise reste à ce niveau, sans hausse. Course ajoutée en cours
  de plan : le niveau d'avant le plan compte comme une reprise depuis le début du plan.
- Le premier palier de durée est la première semaine complète : un changement fait un dimanche ne saute pas de palier.
- Le coach se souvient de la montée en cours : un second changement (jours, matériel…) ou « Recalculer » repart du
  palier atteint, sans sauter d'un coup à la durée visée.
- Une longue pause se mesure depuis la dernière course du plan, même plus de 8 semaines avant.
- Discipline ajoutée : sa première semaine est une semaine de mise en route : le choix des séances (sortie longue
  facile plutôt que progressive, côtes plutôt que fractionné court) et leur contenu suivent la phase de base (#200).
  Elle garde la légèreté de la vraie semaine : un renfo ajouté pendant l'affûtage ou une semaine allégée, c'est une
  seule séance de renfo, et les fractionnés d'affûtage restent réduits de moitié.

Le jour d'un cours collectif n'est jamais un jour de salle (#200) : ce jour-là, le coach ne place rien d'autre que le
cours, donc un renfo réservé à la salle disparaîtrait chaque semaine. Il n'est pas proposé, et un plan dont le seul jour
de salle est celui du cours demande d'en choisir un autre. Si ton profil n'a pas pu être lu (iPhone pas encore
déverrouillé), le coach ne calcule rien plutôt que d'oublier tes zones à ménager. Une séance faite pendant que le coach calcule
(journal de la montre arrivé entre-temps) n'est jamais refaite : le calcul recommence avec elle. Tes réglages, ton
matériel et le plan sont enregistrés ensemble : si l'un n'a pas pu l'être, rien ne change.

### Tes jours : performer, calme ou repos (#292)

Dans « Tes jours », chaque jour a un niveau :

- **Performer** : tout est possible, séance rapide comprise.
- **Calme** : footing, sortie longue tranquille ou renfo. Jamais de séance rapide, de test ni de martial cross seul.
- **Repos** : rien.

Tu dis aussi où tu as la salle et l'escalier. Une séance d'escaliers va d'abord un jour où tu en as un ; sinon, elle se fait en
côte. Sans rien changer, tous tes jours sont « Performer » et le plan reste le même. Le jour d'un cours reste au cours.

Des jours calmes ne doivent pas te coûter de progrès :

- quand le lundi est un de tes rares jours pour performer, le coach garde le dimanche léger : la sortie longue passe un autre jour,
  et le renfo du dimanche devient plus calme s'il le faut. En dernier, une deuxième séance rapide devient un footing : perdre
  le lundi coûterait plus (sur les sportifs fictifs, le circuit et un renfo) ;
- s'il manque de la place pour un circuit, un renfo le remplace si possible ;
- s'il n'a plus assez de jours pour performer, ou s'ils sont collés, il te le dit et propose un jour. Tu peux appliquer quand même :
  une séance rapide devient alors un footing.

Quand une séance change de jour (« Pas dispo », sport fait à la place, séance d'un autre jour), le coach ne met jamais une séance
rapide un jour calme. Toi, tu peux : il te le rappelle, sans refuser.

## 9. Recalculer le plan (#191)

Quand l'app est mise à jour, le coach peut savoir faire mieux qu'au moment où ton plan a été créé (par exemple,
des exercices différents à chaque tour de martial cross). **Le plan se met à jour tout seul** à la première
ouverture après la mise à jour, une seule fois, et un message dit combien de séances changent et à partir de quand.

- Les séances que tu as modifiées, déplacées ou générées restent, comme celles que le coach a déplacées ou allégées à
  cause d'un autre sport.
- Pas pendant une séance que l'iPhone suit (ce sera à l'ouverture suivante), ni pour un plan importé ou terminé.
- Le coach préfère te laisser décider dans trois cas : très ancien plan sans point de départ enregistré, sorties
  longues encore raccourcies après un autre sport, ou nouvelle séance qui tomberait mal autour d'une séance que tu
  as déplacée. La ligne **Recalculer** de « Modifier le plan » porte l'étiquette
  « Nouveau », et c'est toi qui valides.

La ligne **Recalculer** reste là pour le faire toi-même. Dans les deux cas :

- Le coach refait les semaines à partir de lundi prochain, comme à la création du plan : mêmes réglages (jours,
  intensité, disciplines), même point de départ, et ce qu'il a retenu de toi. Une baisse passagère de cette semaine
  (frein, risque de blessure) ne fait donc pas baisser tout le reste du plan. Ensuite, comme après tout changement
  du plan, il remet la charge de la semaine, tes retours et le sport fait ailleurs.
- La semaine en cours ne bouge pas (sa charge est décidée, une séance est peut-être déjà sur la montre), ni le passé,
  ni les séances faites. Avec la même version du coach et les mêmes réglages, rien ne change.
- Un « Ne pas changer » que tu avais choisi sur une séance refaite est oublié : la nouvelle séance n'est plus la même.
- Avec « Recalculer », rien ne change avant « Appliquer » : il montre d'abord combien de séances changent, et quoi
  (« Exercices différents à chaque tour », « 1 h 05 → 1 h 10 »). « Annuler » ne touche à rien.

## 10. Un jour sans séance : en ajouter une (#159)

Un jour de repos (« Je veux bouger ») ou un jour libre (« Ajouter une séance »), le coach te propose, dans la
conversation, une séance de l'activité choisie
(course, escaliers, renfo, martial cross), adaptée à la phase du plan. Avant de choisir, le coach donne son
avis en une phrase, **sans jamais bloquer** : c'est toi qui décides.

- **« Mieux vaut te reposer »** : récupération de cette nuit nettement en baisse (seulement pour aujourd'hui),
  ou douleur marquée notée dans les 3 jours d'avant (#169 ; « facile » seulement pour l'épaule ou le poignet).
  Si tu t'entraînes quand même : footing de récupération ou gainage, 30 min au plus.
- **« Plutôt une séance facile »** : récupération en baisse, douleur ou gêne notée deux fois au même endroit en
  14 jours (avec le conseil de consulter), séance dure la veille ou le lendemain, séance clé le lendemain (sortie longue
  comprise), 3 jours ou moins avant l'épreuve, semaine allégée ou affûtage. Un footing tranquille reste
  normal (un footing facile à côté d'une séance dure, c'est la règle « dur / facile ») ; le renfo passe au
  haut du corps ; escaliers et martial cross perdent leur intensité (zone 2, circuit calme sans sauts ni
  sprints, 30 min au plus).
  Aussi (#169) : une gêne dans les 3 jours d'avant ; le jour même ou la veille, un autre sport dur ou qui charge les
  jambes, ou « très fatigué » ; une sortie longue la veille ; fatigue au plafond ou cœur plus haut que d'habitude
  (cette semaine et les 2 jours qui viennent) ; risque de blessure en hausse ou semaine dernière très chargée (cette
  semaine).
- **Zone douloureuse** (#169) : elle est ménagée. Douleur marquée : mobilité et gainage doux à la place,
  si l'activité charge la zone. Gêne : séance allégée d'environ 30 %. De 4 à 7 jours après une douleur marquée,
  l'avis redevient normal, mais une séance qui charge la zone reste allégée ou sans impact.
- **« C'est bon, tu peux t'entraîner »** sinon : la séance suit le plan, à la durée habituelle.
- **La séance choisie compte aussi** (#169) : même un bon jour, elle devient facile, avec la raison, si ta semaine a
  déjà ses jours exigeants (2 le plus souvent, autres sports compris), ou si elle fait dépasser le seuil de charge du
  lundi (1,3 fois l'habitude, chapitre sur la charge). La charge n'est regardée que pour la semaine en cours. Dans ce cas, un footing passe à
  20 ou 30 min, et le renfo devient du gainage.
- Une séance passée que tu n'as pas faite ne compte pas. Les zones à ménager sont respectées comme ailleurs
  (pas d'escaliers avec un genou à ménager), et une course ne dépasse jamais +10 % de la plus longue course
  **faite** sur les 30 jours d'avant (ou prévue, si l'app n'a jamais vu de course). Après plus de 30 jours sans courir : 30 min.
- **Une séance que tu as générée t'appartient** (#235) : une fois ajoutée, le coach ne la change plus jamais
  (ni allègement, ni raccourcissement, ni déplacement), même si la semaine est chargée ou la nuit mauvaise.
  Son avis, il te l'a donné avant de choisir. Sa charge compte quand même pour la suite du plan : si une règle
  devait alléger une séance (semaine très chargée, séances trop dures…), elle passe à la séance suivante du
  plan. Toi seul peux la remplacer (« Séance principale du jour »), changer sa durée ou la retirer.

## 11. Pas le temps : choisir la durée de la séance (#1)

Dans « Adapter », tu choisis 15, 30, 45 min ou 1 h. Le coach refait la séance pour qu'elle tienne dans ce temps :

- **Plus court = plus dur que prévu** : une séance raccourcie doit rester utile. À 15 min, format
  **explosif** (8 × 30 s vite, montées rapides, tabata 20 s / 10 s) ; à 30 min, **intense** (2 min en zone 4,
  circuit 40 s / 20 s). Un jour facile (footing, sortie longue) ou une semaine plus légère du plan, 15 et 30 min
  restent **intenses**, sans aller jusqu'à l'explosif.
- **Un jour facile ne doit pas fatiguer les jambes** (#203) : si la veille ou le lendemain porte une séance clé
  (fractionné, escaliers, sortie longue) ou une séance dure qui charge les jambes (circuit, renfo des jambes ;
  un renfo du haut du corps ne compte pas), telle qu'elle est aujourd'hui (une voisine déjà raccourcie en
  intense compte), ou si la version intense ferait passer la semaine sous 75 % de course facile, le jour facile raccourci devient **tonique** : footing en zone 2 puis
  jusqu'à 6 accélérations de 20 s (1 min de trot entre deux, jamais plus de la moitié du temps). Genou à
  ménager : le footing seul. Tonique aussi après un autre sport dur fait la veille ou le jour même, et dans les 3 jours
  avant ta course. Une séance passée pas faite ne compte pas. Pour le reste du coach, la version tonique reste un footing facile.
- **Format court** : ni charge lourde, et un seul exercice explosif (celui de la séance, sinon des burpees).
  Une séance qui n'a que des exercices avec charge devient un circuit tiré d'une liste au poids du corps
  (squat, pompes, fentes, mountain climbers, gainage, pont fessier, Superman), 4 à 6 exercices, un seul
  explosif, sans saut ni fente si le genou est à ménager (#203).
- **Renfo court en charge lourde** (#203, pas encore proposé dans l'app) : au lieu du tabata, les deux exercices principaux en charge
  lourde, 2 ou 3 séries de 3 à 6 répétitions, au moins 2 min de repos, avec la charge du plan (jamais plus).
- **45 min** : la séance prévue, avec des répétitions en moins s'il le faut ; **1 h** : plus de volume en
  endurance (zone 2), jamais plus de temps en zone haute que prévu ; renfo : une série de plus au plus.
- Martial cross à 30 min : le circuit prévu avec des tours en moins. Escaliers : les montées changent par
  répétitions, jamais en temps.
- **Garde-fous** : genou à ménager = ni saut ni sprint. Séance allégée par le coach, fatigue au plafond, risque
  de blessure en hausse ou frein demandé = version **calme** seulement, 45 min au plus. L'écran dit toujours
  pourquoi.
- **Douleur notée ces 14 derniers jours** (#203) : seule la zone gênée est ménagée. Si la séance la sollicite
  (les jambes et le dos pour la course, tout pour un circuit) ou si un exercice prévu la charge (Nordic, pont
  fessier ou hip thrust pour les ischios et la hanche), version calme, sans série en plus ; sinon (une épaule pour un
  footing, une cheville pour un renfo du haut du corps), la séance peut être plus dure, jamais explosive, sans
  exercice qui charge la zone. Une douleur « Autre » (zone inconnue) garde la version calme partout.
- **Zone douloureuse, version calme** (#203) : l'exercice qui charge la zone est retiré, comme tout ce qui saute. S'il en
  reste moins de deux, le coach met du gainage doux.
- **Une séance raccourcie par toi n'est pas un échec** (#203) : les intervalles ne la comptent ni comme un
  niveau atteint ni comme une séance ratée, ne la réécrivent pas, et le retour rapide ne recopie jamais son
  contenu court sur la séance suivante. Adaptée à 45 min ou 1 h avec toutes ses répétitions, elle compte normalement.
- **Garde-fous** : genou à ménager = ni saut ni sprint. Séance allégée par le coach, douleur notée ces
  14 derniers jours, fatigue au plafond, risque de blessure en hausse ou frein demandé = version **calme**
  seulement, 45 min au plus. L'écran dit toujours pourquoi.
- **Échauffement sans alerte cardiaque (#178)** : une version calme, ou un footing à 45 min ou 1 h, a le cadre
  d'une course facile (10 min d'échauffement, 5 sous 25 min ; 5 min de retour au calme), pris dans la durée
  choisie. Une version plus dure garde son échauffement et son retour au calme, sans alerte non plus.
- Une nouvelle durée repart toujours de la séance prévue (15 puis 60 min = 60 min directement), sauf si le
  coach a changé la séance entre-temps.

## 12. La séance test de course (#168, lot 3)

- **Toutes les 4 semaines**, la première séance d'intervalles de la semaine devient un **test 3 km** : 15 min
  d'échauffement, 3 km le plus vite possible, 10 min de retour au calme. Il se lance comme les autres courses,
  dans l'app Exercice ; le bloc de 3 km s'arrête seul.
- Sans intervalles à plat dans la semaine (phase de base), le test prend la place de la séance d'escaliers ou de côtes,
  sauf si elle contient déjà une montée chronométrée (#230).
- **Pas de test** : semaine voulue plus légère par le plan, dans les **10 jours avant un objectif**, risque de
  blessure élevé, frein, récupération nettement en baisse. Récupération en baisse le matin du test : footing
  facile, et le test revient un autre jour.
- **Un test en retard passe devant** : après 5 semaines sans test (ou depuis le début du plan), une semaine légère ou un risque
  estimé en hausse ne le repousse plus, et il peut prendre la place d'une séance d'escaliers, même en continu. Douleur,
  fatigue, frein, semaine trop chargée, récupération très basse, retour d'un arrêt et course proche passent toujours avant.
- **Le temps** est relu dans Santé : les 3 km les plus rapides de la course (8 à 40 min). Sinon, il se saisit à
  la main.
- **Ce qu'il change** : l'allure du 3 km donne l'allure seuil (× 1,08) et la VMA (vitesse du 3 km ÷ 0,95). Les
  intervalles longs (efforts de 3 min ou moins : allure du 3 km ; plus longs : + 3 %) et au seuil (efforts de
  moins de 8 min) reçoivent une **alerte d'allure** (± 3 %, au moins 8 s/km) à la place de la zone cardiaque,
  plus juste sur des efforts courts. Répétitions et dehors seulement ; en montée, garder l'effort, pas l'allure.
- **Garde-fous** : jamais deux efforts à fond en moins de 4 semaines (le test de niveau de la semaine 1 compte) ;
  pas de test après une douleur notée ces 14 jours ou avec une fatigue au plafond ; séances de moins de 40 min :
  10′ + 3 km + 5′. Allures oubliées (retour aux zones cardiaques) après 84 jours sans test ou une pause de course
  de plus de 42 jours. Un temps plus rapide de plus de 5 % que le meilleur se confirme avant de compter, et un
  temps peut toujours être corrigé.
- **Un test moins bon ne fait jamais baisser les allures** : elles suivent le meilleur des 2 derniers tests
  (un jour sans, la chaleur, le vent ne comptent pas).
- **Un test plus court si tes courses sont courtes** : si le test complet dépasse de plus de 10 % ta plus longue course des 30 derniers jours,
  il passe en version courte (10′ + 3 km + 5′, environ 30 min), la plus courte possible.

**Le point avant ton épreuve** (#168, 28/12/2026). Après chaque test, et dans l'onglet Plan sous l'objectif :

- **Temps estimé le jour J**, avec une fourchette. Formule connue (Riegel) : temps du 3 km × (distance ÷ 3)^1,07. Fourchette :
  de − 5 à + 7 % jusqu'au semi, de − 5 à + 9 % au-delà. Réglé sur les vrais temps de coureurs amateurs (Vickers et Vertosick,
  2016) : le milieu est juste jusqu'au semi ; au marathon, le coach ajoute de 5 % (5 h de course par semaine ou
  plus) à 9 % (3 h ou moins), d'après tes grosses semaines : l'affûtage ne compte pas contre toi. Environ 2 coureurs sur 3 tombent dans la fourchette. Ces données partent d'un 5 km, pas d'un 3 km. À partir
  de 3 tests, la moitié du progrès mesuré est supposée continuer, 5 % au plus ; jamais de baisse prévue.
- **En avance, dans les temps ou en retard** : seulement avec un temps visé, sur un parcours plat. « Dans les temps » : le temps
  visé est au milieu de la fourchette ou un peu plus lent. Si le parcours monte, le
  temps donné est l'équivalent sur le plat.
- **Endurance** : la plus longue course des 6 dernières semaines face à la sortie longue à atteindre.
- **Vitesse qui stagne** (moins de 1 % gagné en deux intervalles de test) : les intervalles montent de deux crans au lieu d'un
  après une séance réussie et ressentie 8 ou moins, sans dépasser + 30 % de temps d'effort. Fatigue, douleur, charge et récupération gardent le dernier mot.

## 13. La séance de renfo en trois parties (#219)

*Actif depuis la version 5 du moteur (« Recalculer » pour un plan calculé avant). La forme du jour et « Adapter › durée » refont la même séance à une autre longueur ; « alléger » donne la version calme.*

- **Trois parties** : un échauffement enchaîné (5 exercices de 40 s), des blocs, puis des étirements (4 × 40 s).
- **Trois blocs** :
  - **Force** : 2 exercices, 3 séries, 75 s de récupération, en gardant 2 répétitions en réserve. 8, 10 puis
    12 répétitions sur les semaines du cycle. Sans charge, des exercices sur une jambe dès le début (sur deux
    jambes au poids du corps, c'est trop facile pour progresser) ; plus dur quand le plan avance.
  - **Défi**, le bloc où tu bats ton record : pyramide chrono de 5 tours 10-8-6-8-10, ou le plus de tours
    possible en 12 min. Au plus un exercice qui saute par défi ; le socle coureur reste sans saut.
  - **Finisher** : le plus de tours possible en 4 min (6 min en séance longue), avec des exercices qui ne
    sont pas dans le défi.
- **La séance ne dure pas toujours pareil** : courte (~20–25 min), normale (~30–35) ou longue (~40–45), avec
  toujours le même défi. Avec 2 séances renfo dans la semaine : une normale et une longue ; avec 3 : une de
  chaque. Semaine plus légère : jamais de longue. Autre séance dure le même jour : courte.
- **Ta forme du jour** (réglage « Adapter à ma récupération ») : frais → un cran plus long ; en baisse → un
  cran plus court ; nettement en baisse → version calme, sans défi. Les limites de la semaine restent.
- **Deux défis par zone, en alternance** d'une semaine et d'une séance à l'autre. Ceux du haut n'ont pas de burpees : ce
  renfo peut tomber la veille d'une séance clé.
- **Les répétitions montent quand tu réussis** : record battu → +1 répétition par tour la fois suivante. La
  fois d'après, avec plus de répétitions, finir à moins de 5 % de ton ancien record (ou faire autant de
  répétitions au total) compte comme réussi. Pas réussi, séance très dure, douleur ou forme en baisse : même
  cible. Après 3 montées, un exercice passe à sa version plus dure et un nouveau record commence. Le record ne
  compare que des défis identiques.
- **Quand le record compte** : à la fin d'une séance guidée (iPhone ou montre), une seule fois par séance. Le
  coach attend ton effort ressenti (2 h au plus) : 10, 9 deux séances de défi de suite, « fatigué » ou douleur
  marquée = séance très dure, pas de montée. Un défi se fait à fond : un 9 isolé ne bloque pas la montée.
  « Deux de suite » : deux séances guidées avec chrono notées 9 ou plus (un 10 puis un 9 aussi) ; un effort
  non noté ne casse pas la série. Le défi ne monte pas non plus après une douleur des 14 derniers jours, avec une fatigue
  ou une charge élevée, ou en semaine allégée : comme les intervalles et le martial cross. Le record, lui, est gardé.
  Pour « deux séances trop dures », un renfo avec défi compte à partir de 9, deux fois de suite. Après une montée, les séances de renfo à venir avec ce défi sont refaites au nouveau niveau,
  sauf une séance que tu as créée toi-même ou que le coach a déjà changée (douleur, forme du jour).
- **L'écran dit où tu en es** : ton record du défi, ou l'objectif quand il vient de monter. Record battu sans montée :
  la raison est écrite dessous (« Mêmes répétitions : effort 9 ou plus deux fois de suite. », fatigue, douleur, récupération).
- **Plus de variante plus dure possible** (toutes faites, ou interdites par une zone à ménager) : les répétitions
  continuent de monter, jusqu'à +5 par tour, au lieu de retomber.
- **Un record par version du défi** : le défi du haut avec tractions, haltères, élastique ou rowing sous une table a
  chacun son record, comme le défi du bas avec kettlebell et le défi complet avec wall ball ou corde à sauter
  (maison et salle ne se mélangent pas). Cocher ou décocher du matériel qui change le contenu d'un défi le fait
  donc repartir d'un nouveau record (première fois : le record est posé, sans montée).
- **Ton matériel à la maison** (#225) : le coach se sert de ce que tu as coché, en plus du poids du corps.
  - Élastiques : rowing (s'il n'y a ni barre ni haltères), tirage vers le visage, pont fessier (sans charge),
    Pallof press (« par côté », temps compté deux fois ; Finisher du socle coureur).
  - Barre de traction : tractions, relevés de genoux suspendu (Finisher du socle coureur et du haut du corps).
  - Socle coureur : soulevé de terre, pont fessier, mollets et Nordic curl gardent leur place dans la Force ; le
    gainage avec matériel ne vient qu'après. Un Finisher n'a qu'un exercice qui lève la cuisse (relevés de genoux
    ou mountain climbers).
  - Kettlebell : le swing remplace les burpees dans un défi du bas.
  - Médecine-ball : le wall ball remplace le squat sauté dans un défi complet ; sinon la corde à sauter.
  - Corde à sauter : à la place des jumping jacks à l'échauffement, et dans le Finisher du bas quand le défi n'a
    pas déjà un exercice explosif. 50 sauts par tour dans un défi, +10 sauts à chaque montée (au lieu de +1).
    Elle compte comme un saut : au plus un exercice explosif par défi, et rien pour un mollet, une cheville, un
    tibia ou un pied à ménager.
  - Dos à ménager : pas de swing ni de wall ball ; épaule à ménager : ni wall ball ni exercice suspendu ; hanche
    à ménager : pas de relevés de genoux.
  - Le wall ball compte comme un exercice explosif partout : une séance allégée après une gêne le retire.
  - Corde à sauter et médecine-ball sont du matériel de la maison : la salle ne les suppose pas.
- **Zones à ménager** : genou = ni sauts ni fentes ; mollet, cheville, tibia, pied = aucun saut ; hanche = ni
  montées de genoux, ni mountain climbers, ni relevés de genoux ; dos = ni soulevé de terre ni Superman ; ischios = pas de Nordic ;
  épaule = ni poussée au-dessus de la tête ni dips ; poignet = aucun appui sur les mains. Un exercice retiré du
  défi est remplacé par un exercice sûr.
- **Durée affichée** : effort + récupérations + 10 s de passage par exercice + 3 s par répétition (5 s pour
  un exercice explosif, deux fois pour un exercice « par jambe » ou « par côté »), en fourchette ± 10 %. Trop long : le
  Finisher saute d'abord, puis une série de Force, puis un exercice de Force ; jamais le défi.

## 14. Pas dispo un jour, ou un autre sport (#232)

Tu touches « Pas dispo ce jour-là » (ou « ••• » puis « Pas dispo un jour ») et tu dis pourquoi : pas dispo, sport léger
ou sport dur. Le coach libère le jour et te montre ce qu'il change avant de l'appliquer :

- il recase d'abord la séance la plus importante : séance test, sortie longue, séance dure, renfo, puis footing ;
- toujours dans la même semaine, sur un de tes jours d'entraînement libres, le plus proche possible. Rien n'est
  rattrapé la semaine suivante : ajouter des séances à une semaine déjà pleine augmente le risque de blessure ;
- une séance dure ou longue n'est jamais collée à un autre jour dur ;
- pas de jour libre qui convient : la séance importante prend le jour d'un footing, sinon d'un renfo. Celui-ci va
  ailleurs si possible, sinon il est supprimé ;
- un cours collectif garde son jour et son heure : il est supprimé, pas déplacé ;
- un sport dur compte comme un jour dur, et la séance dure ou longue du lendemain est allégée ;
- une sortie longue supprimée : les suivantes repartent de sa durée, ou de ta plus longue course des 30 derniers jours,
  sans bond ;
- avant une course : rien de dur ni de long dans les 3 derniers jours, rien du tout après l'avant-veille ;
- aujourd'hui après midi, seulement une séance dont l'heure est encore à venir ;
- un autre sport dur déjà fait compte comme un jour dur. Un sport annoncé dur, puis noté facile ou modéré : la séance du
  lendemain retrouve son contenu ;
- les minutes d'une course supprimée ne sont pas données aux autres courses, et la semaine suivante ne baisse pas pour
  autant.

« Reprendre le plan prévu » annule tout d'un geste, même avec plusieurs jours libérés. Une séance faite ou en cours ne
bouge pas. Si le plan est recalculé, les jours libérés le restent. Un nouveau plan les oublie : à redire.

## 15. La mini-séance de renfo les jours de repos (#205)

- **Une option du plan**, désactivée au départ : « Mini-séances les jours de repos », dans l'assistant et dans « Modifier
  le plan ». La proposition s'affiche sur la carte « Jour de repos » ; ne rien faire suffit pour la passer.
- **Facultative** : elle n'est pas dans ton plan, donc jamais comptée comme manquée. Seule une mini-séance
  faite compte (progression, charge). Arrêtée avant la fin, elle compte pour sa part et ne fait pas progresser.
- **5 à 10 minutes, 2 exercices au poids du corps**, de deux familles différentes : poussée (pompes, dips sur
  chaise), tirage (tractions, seulement avec une barre à la maison), gainage-abdos (gainage, relevés de
  jambes). 3 séries, 60 s de récupération, en gardant 2 à 3 répétitions en réserve. **Aucun exercice de
  jambes**, pour ne jamais fatiguer la course du lendemain.
- **Jamais le même couple d'exercices deux fois de suite** : le coach prend le couple fait il y a le plus
  longtemps, sans exercice commun avec la dernière fois si possible. S'il ne reste qu'un seul couple possible
  (zones à ménager, matériel), pas de mini-séance.
- **Quand elle n'est pas proposée** : un jour avec une séance du plan ou un autre sport, ou un jour libéré (« Pas dispo ») ; la veille ou le
  lendemain d'un renfo, d'un circuit ou d'un martial cross (mêmes muscles) ; le lendemain d'un autre sport
  dur ou d'une mini-séance ; plus de 3 dans la semaine ; si elle prendrait le dernier jour de repos complet de
  la semaine (il en reste toujours au moins un) ; 3 jours ou moins avant l'épreuve ; récupération du matin en
  baisse ; douleur signalée ces 3 derniers jours ; fatigue au plafond (semaine dernière plus de 30 % au-dessus
  de l'habitude, ou risque de blessure à surveiller).
- **Zones à ménager** : épaule = ni pompes, ni dips, ni tractions, ni gainage ; poignet = ni pompes ni dips ;
  dos et hanche = pas de relevés de jambes. Une gêne signalée (« Une gêne ? » à la fin, ou après n'importe quelle séance)
  ménage la zone 14 jours. Une gêne notée après une mini-séance compte aussi pour tout le plan : les séances des 3 jours
  suivants qui chargent la zone sont allégées, et rien ne monte pendant 14 jours. Douleur « Autre » : pas de mini-séance pendant 14 jours.
- **Elle progresse** (double progression) : on garde l'exercice et on ajoute des répétitions. Ton ressenti règle le pas :
  facile → +2 répétitions (+10 s en gainage), et le double dès le deuxième « facile » de suite ; bien → +1 (+5 s) ; dur ou
  pas de réponse → on garde. Pas tout fait → on garde. Deux « dur » de suite → 2 répétitions de moins (10 s en gainage) ; si
  tu es déjà au plus bas, la version plus facile (pompes inclinées…). Au plafond (3 × 15, 3 × 8 en tractions, 3 × 45 s en
  gainage), une version plus dure (pompes pieds surélevés, puis archer, 3 à 8 par côté…).
- **Elle compte dans la charge** : durée × ressenti, comme les autres séances (facile 4, juste 5, dur 7).

## 16. L'épreuve visée fixe les priorités (#177, lot 1)

Pour un plan avec une date, tu décris l'épreuve par des choix : disciplines (course, escaliers, renfo, combat),
distance, parcours (plat, vallonné, montagne, escaliers) et ambition (finir à l'aise ou viser un temps). Le titre
n'est qu'un nom. Sans date (« Être en forme »), rien ne change.

- **Seulement ce que tu as coché** : le coach ne propose jamais une discipline que tu n'as pas cochée dans le plan.
  Si une autre aiderait, il te le conseille (« Conseil : cocher Renfo aiderait pour les marches »), sans l'ajouter.
- **La séance clé dépend du parcours** et passe en premier. S'il n'y a qu'une séance de qualité dans la semaine, la
  2e de la liste prend sa place une semaine sur trois : tu varies, sans séance dure en plus :
  - escaliers : côtes ou escaliers en base ; puis côtes ou escaliers et intervalles longs ; près de l'épreuve,
    escaliers en continu et côtes ou escaliers (sans escalier encodé : côtes ou escaliers, puis allure soutenue) ;
  - vallonné ou montagne : côtes ; puis côtes et intervalles longs ; près de l'épreuve, côtes et allure soutenue.
    En montagne, un trail chaque semaine (au lieu d'une sur deux) si Trail est coché. En intensité « Modéré » ou plus,
    il passe avant la 2e séance de qualité (décisions du 24/12/2026) : c'est elle qui devient un footing. La semaine
    garde au plus 3 séances dures : 1 qualité, le trail et le renfo jambes ; le renfo « socle coureur » (et tout autre
    renfo, puis le martial cross seul) saute ces semaines-là, même avec deux séances par jour. Cette règle n'abaisse
    jamais le plafond de l'intensité : en « Intense », il reste à 4. Elle vaut aussi quand la semaine en cours est
    recalculée après un changement de réglages : le trail et le renfo jambes restent, sauf si la semaine a déjà ses
    séances dures (alors le renfo jambes, puis le trail, partent en dernier recours : jamais plus que le plafond). En « Doux », le trail suit la
    règle générale (il devient un footing quand la semaine a trop de séances dures) ;
  - plat : intervalles longs ; puis intervalles longs et allure soutenue ; près de l'épreuve, allure soutenue et
    intervalles courts.
  Un parcours choisi remplace la règle des escaliers cochés (#230) : avec un objectif « Plat », par exemple, pas
  d'escaliers obligatoires chaque semaine même si Escaliers est coché. Sans parcours, cette règle reste la même.
  L'affûtage et l'entretien ne changent pas de séances clés.
- **L'affûtage allège tout, pas seulement la course** : renfo court, puis version calme sans défi la semaine de
  l'épreuve ; martial cross seul réduit d'environ 40 %. L'intensité des courses reste.
- **Finir à l'aise** : c'est l'ambition par défaut. Une séance de qualité de moins dans les semaines qui en ont deux
  ou plus.
- **Renfo**, s'il est coché : sur un parcours qui monte, jambes et gainage d'abord.
- **Sortie longue** (si tu n'en as pas choisi) : 5 km → 60 min, 10 km → 75 min, semi → 1 h 45, marathon → 2 h 30.

## 17. Mes progrès : semaines actives, badges, records (#220)

- **Une semaine est active** dès que tu as fait un sport : une séance, une mini-séance ou un autre sport (la marche et les
  activités calmes ne comptent pas). C'est elle que compte la flamme.
- **La série compte des semaines, pas des jours** : le repos ne la casse jamais. Une ou deux semaines vides la mettent en
  pause ; à la troisième de suite, elle repart de zéro.
- **Se reposer ne coûte rien.** Après une douleur marquée, ou la même gêne deux fois en 14 jours, la semaine et les deux
  suivantes ne comptent jamais contre toi. De la fatigue signalée excuse la semaine (et la suivante si c'est le week-end).
  Une semaine où le coach t'a conseillé le repos non plus. Et après une vraie douleur, la série attend ton retour au sport,
  jusqu'à douze semaines.
- **Semaine parfaite** : toutes les séances prévues par ton plan. La semaine où tu notes une douleur marquée, la même
  gêne deux fois en 14 jours ou de la fatigue n'est pas comptée comme parfaite : le coach ne pousse jamais à finir une
  semaine quand ça fait mal. La suivante, avec le plan adapté, compte. Une semaine où tu changes de plan sans avoir tout fait
  non plus.
- **200 badges**, pour toujours : ils restent quand le plan change, et les séances déjà faites dans Coach comptent, à leur
  vraie date. Six finitions, de la plus courante à la plus rare : Mat, Rayé, Double, Cranté, Nuit, Éclat.
  - **On compte des cumuls ou de la régularité**, jamais ce que tu fais en un jour ou en une semaine.
  - **La plus longue course** ne compte que si ton plan la prévoyait (10 % près), ou si c'est une course officielle.
  - **Le repos a ses badges** : semaines avec un vrai jour sans sport, semaines allégées bien suivies, séances calmes.
  - **Courses officielles, défis et tests** : le temps ne compte pas. Une course compte si au moins 90 % de la distance est
    courue ce jour-là, et compte pour sa distance officielle.
  - **Un plan est mené au bout** après son dernier jour, avec au moins la moitié des séances.
  - **« Prochain badge »** montre le plus avancé, parmi ceux qui ne poussent pas à en faire trop. La plus longue course, le
    gain au test, les courses et les semaines parfaites n'ont ni jauge ni « encore ».
    Les tests et les défis ne sont jamais proposés : c'est le plan qui les place. Un jour ou une semaine de douleur ou de
    fatigue, seuls les badges de repos sont mis en avant.
  - **Secrets** : treize badges sans indice.
  - Un badge gagné ne se retire pas, sauf si tu annules la séance le jour même.
- **Records de ce plan** : ta plus longue course (parmi celles que Coach a lues) et ton meilleur 3 km depuis le début du
  plan. Si tu as déjà fait mieux avant, ton record de toujours est rappelé en petit.
- **Le jour même**, la carte de la séance faite montre le badge ou le record, et un nouveau badge se fête une fois,
  après ton ressenti. Jamais quand une douleur ou de la fatigue est
  signalée, ni un matin où le coach conseillait le repos. La plus longue course n'est fêtée que si c'était la course prévue,
  à 10 % près : jamais de bravo pour avoir largement dépassé le plan.
- **Le calendrier** montre tout ce que tu as fait. Les séances du plan et les autres sports s'ajoutent au total ; la
  marche, le yoga et les étirements se voient, sans compter. Une séance pas faite est un rond vide, comme un repos.
- **Tes courbes** : une par sport. En course, l'allure de tes footings (sans la sortie longue) ; en renfo, les
  répétitions de la même séance, ou le temps du même défi ; escaliers et Martial cross, la durée. Le coach dit d'abord ce
  que ça veut dire, la courbe vient après :
  - **À partir de 6 séances**, il compare la valeur du milieu des 3 premières et des 3 dernières : une séance ratée ne
    fausse rien. Avant, il compte seulement. La courbe montre les 12 dernières.
  - **Footing** : un changement se dit à partir de **10 secondes par km**. Le cœur compte à partir de **3 battements**,
    s'il est mesuré sur au moins 2 séances de chaque côté. Plus vite sans mesure du cœur : le coach te demande si tu peux encore
    parler, il ne félicite pas à tort. Les séances toniques ne comptent pas comme des footings. Plus vite avec un cœur plus haut : le coach te dit de garder
    tes footings faciles. Plus lent avec un cœur plus bas : c'est plus facile, pas moins bien.
  - **Défi** : 3 % et 5 secondes au moins. **Répétitions** : 5 % et 5 au moins ; plus lourd avec moins de répétitions
    est un progrès, si aucun autre exercice n'a baissé. Plus de répétitions avec moins de poids n'est pas annoncé « mieux ».
  - **Moins bien** : c'est dit simplement, sans reproche et sans inventer la cause.
  - **Pas de conclusion** sur une durée, ni sur des courses de tous les genres mélangées.
  - **3 semaines sans ce sport** : on repart de zéro, l'avant n'est plus comparé.
  - Douleur, fatigue ou repos conseillé : le coach ne pousse pas, il te dit d'écouter ton corps.
  - Touche un point pour voir la séance, puis touche-la pour l'ouvrir.
- Rien de tout ça ne change ton plan, et tout reste sur ton iPhone.

### Revenir en arrière (#286)

- **Chaque changement que tu demandes se retire**, depuis son message dans la conversation, même plus tard (les 10
  derniers). Il faut que ses séances soient encore à venir et n'aient pas changé depuis ; le plus récent se retire d'abord.
- **Ton corps passe avant.** Si tu as signalé une gêne ou de la fatigue entre-temps, la séance remise est tout de suite
  adaptée, et le coach le dit. Une séance dure que tu avais ajoutée toi-même ne revient pas ces jours-là.
- **Une zone à ménager ajoutée reste ménagée** : l'ancien plan, qui n'en tenait pas compte, ne revient pas.
- **Tes autres réglages ne bougent jamais** : si tu les as changés depuis, un plan recalculé ne s'annule plus.
- « Plus tard » repousse une question du coach de 2 heures.

## 18. Le premier lancement : six questions, un plan (#289)

Le coach pose ses questions une par une ; chaque réponse règle le plan. Rien n'est définitif : tout se change après.

- **Ton objectif** (un ou plusieurs). Préparer une course : les séances de course passent d'abord, jusqu'au jour J.
  Prendre du muscle : le renfo passe d'abord. Perdre du poids, garder la forme ou reprendre : la course d'abord si tu
  l'as choisie, sinon ton premier sport.
- **Ta course** : distance, relief et date, puis tes sports. Une course à préparer demande de courir : le coach le dit.
- **Le relief de ta course (#287)**. Tout plat, vallonné ou montagne. Tu peux aussi donner le nombre de **marches** du
  parcours : à partir de **300 marches**, les escaliers deviennent la clé du plan, surtout à la fin, si tu as choisi ce
  sport et si ton escalier est assez long. Sinon, ce sont des côtes. En dessous de 300, c'est le relief qui décide.
- **Tes jours** : au moins deux. Les jours donnés sont des jours possibles, le coach y garde du repos.
- **Ton matériel** : maison, salle ou rien. Le martial cross seul demande un sac ou une salle.
- **Tes zones à ménager** : prises en compte dans tous les exercices, comme avant (#47).
- **Comment je te pousse** : Tranquille, Comme il faut ou À fond. Le garde-fou reste : si tu bouges peu en ce moment,
  « À fond » démarre plus bas (#57). Sans historique dans Santé, il démarre à « Modéré », passe à « Soutenu » en semaine 4,
  et ne monte pas plus haut.
- **Un nouveau plan** connaît déjà ton matériel et tes zones à ménager. Une correction faite dans le résumé reste, même si
  tu reviens aux questions.
- **Ton niveau** vient de Santé si tu l'autorises, sinon d'un niveau prudent ; il se corrige sur la dernière page.

## 19. Quand le coach parle le premier (#286)

- **Séance faite sans ressenti**, aujourd'hui ou hier : « C'était comment ? » Facile compte 2 sur 10, Costaud 7, Rincé 10
  (9 pour un renfo avec défi, fait pour être à fond : il en faut deux de suite pour alléger). « Costaud » ne rend jamais la
  suite plus dure, « Rincé » l'allège.
  La question part aussi sur la montre ; une seule réponse compte, la première.
- **Séance d'hier pas faite** : « On la remet ? », avec les jours libres et « On la saute », sans reproche. Une seule
  question, pour la séance la plus importante. **Jamais** après une douleur, une fatigue ou un matin où le repos était
  conseillé, ni pour un jour « pas dispo ». Une grosse séance (longue, fractionné…) ne se remet que dans sa semaine : la
  suivante a déjà la sienne.
- **Une question à la fois** : la deuxième attend ta réponse à la première. Si tu parles d'autre chose, elle se repose.
- **« On la saute »** ne touche que cette séance : rien ne bouge autour, et le coach n'en reparle pas.
- **Le lundi** : deux phrases, sur la semaine finie et celle qui commence. Peu de séances faites : ni chiffre, ni blague.
- **Un record ou un badge** : un mot de bravo, une fois.
- **Tu choisis un jour pour une séance** : le coach prévient si elle y est mal placée (veille ou lendemain dur, trois
  jours durs de suite, objectif trop proche, deuxième sortie longue de la semaine, plus aucun jour de repos), avec les mêmes règles que « Pas dispo un jour ». Il conseille, tu décides.
- **Tu lances aujourd'hui la séance d'un autre jour** : tu l'ouvres, tu touches « La faire aujourd'hui », c'est tout. Si le moment
  est mauvais (hier était dur, nuit difficile, douleur, course trop proche, sortie bien plus longue que d'habitude), le coach le dit
  une fois et te laisse choisir. Si tu abandonnes, rien ne change. Une fois faite, elle compte pour aujourd'hui et le coach arrange la suite :
  - la séance qui était prévue aujourd'hui prend la place libérée. Si elle tombait mal (deux jours durs de suite, semaine allégée),
    elle va un autre jour libre ou prend la place d'un footing, entière. Sans jour possible, elle est allégée. S'il n'y a vraiment
    aucune place, elle reste là et le coach te dit de ne pas faire les deux. Ton cours garde son jour.
  - après une grosse séance, le lendemain ne reste pas gros : il change de jour, ou il est allégé.
  - s'il n'y avait rien aujourd'hui, le jour libéré devient un repos. Ou une séance du sport que tu as le moins fait autour, si tout
    est au vert : rien de dur la veille ni le lendemain, pas de douleur ni de fatigue, un jour de repos gardé dans la semaine, cinq
    jours de suite au plus, et une seule séance ajoutée ainsi par semaine.
  - le coach te dit ce qu'il a changé, avec « Annuler » le jour même. Si tu ne rouvres l'app que le lendemain, il le fait à ce moment-là.
- **Tu échanges deux jours** : toutes les séances encore à faire changent de jour, à une semaine près. Le coach ne prévient que
  de ce que l'échange change, et si ton cours part un jour où il n'a pas lieu. Si ta nuit a changé la séance d'aujourd'hui,
  celle qui prend sa place suit ta nuit à son tour ; l'autre repart comme prévue.
- **Tu raccourcis une séance** : si elle devient plus dure, il le dit avant.
- **Rappels** : éteints au départ, un par jour au plus (celui d'après-séance compris), aucun après une douleur ou une fatigue.
- **De l'humour seulement quand tout va bien.**

## 20. La course menée par Coach (essai, #244, #290)

Éteint au départ : l'app Exercice d'Apple mène les courses. Allumé, tes courses ne sont plus que dans Coach : une seule
app à la fois peut suivre une course.

- Chaque étape avance seule, à la distance ou au temps prévu, après un décompte « 3, 2, 1 » qui vibre doucement.
- La montre vibre si l'allure ou le pouls sort de la cible ; elle attend que la valeur soit fiable, et ne répète pas sans
  cesse. Deux coups lents : ralentis. Trois coups rapides : accélère.
- Les zones de pouls se calculent entre ton pouls au repos (lu dans Santé, 60 sinon) et ta fréquence maximale : 60, 70, 80
  et 90 % de cet écart. Sans fréquence maximale connue, pas de consigne de pouls.
- « Ralentis » dès que le pouls dépasse la zone. « Accélère » s'il reste en dessous, et pas avant deux minutes (cinq à
  l'échauffement) : le pouls met ce temps à monter. L'échauffement vise la zone 2. En zone facile, un pouls bas n'est pas grave : une seule vibration par étape, et « Tu peux
  accélérer ». Jamais en zone 3 (escaliers, trail) : dans une descente, on va doucement. En récupération et au retour au calme, jamais d'« Accélère » : le pouls doit redescendre.
- GPS perdu : la séance continue, sans consigne d'allure le temps qu'il revienne.
- La course est enregistrée dans Santé avec son tracé, et compte comme une course faite avec Exercice.

## 21. Un objectif, et des courses officielles en plus (#177)

**Un seul objectif à la fois** : c'est lui que ton plan prépare. Tu peux ajouter jusqu'à trois **courses officielles**
(un 10 km avant ton semi, par exemple), à la création du plan ou plus tard dans « Modifier ». Ce ne sont pas des
séances que le coach invente : ce sont de vraies courses, à une date que tu connais.

**Autour d'une course**, le coach protège ta fraîcheur et ta récupération, selon le temps qu'elle devrait te prendre :

| Durée estimée | Avant : court et facile | Après : rien de dur, ni long, ni lourd pour les jambes |
|---|---|---|
| Moins de 1 h 15 | 2 jours | 3 jours |
| De 1 h 15 à 2 h 30 | 3 jours | 7 jours |
| Plus de 2 h 30 | 7 jours | 14 jours |

En montagne, deux jours de récupération en plus : les descentes abîment les cuisses. Courue « tranquille », une course
demande moins : 1 ou 2 jours avant, et 2, 4 ou 7 jours après.

**Dans la semaine de la course**, elle remplace la séance dure, la sortie longue est raccourcie d'un quart, et le reste
s'allège pour que la course compte dans ta charge. Si ta semaine est petite, la course prend la place des footings.
Après une course de moins de 1 h 15, la montée reprend dès la semaine complète suivante. Une séance ajoutée à la
demande suit les mêmes règles.

**Quand elle est trop près d'une autre**, le coach te le dit (« C'est 7 jours avant ton semi ») et propose de la courir
tranquille, de changer la date, ou de la laisser. Il garde deux semaines avant ton objectif, trois si la course est un
semi ou plus, davantage après une longue course en montagne. Si une course dure plus d'une fois et demie la plus longue
sortie de ton plan, il te conseille de la courir tranquille. Un marathon sans préparation, il te propose d'en faire ton
objectif.

**Après ton objectif**, une course peut devenir **la suivante** : la récupération d'abord, puis assez de semaines pour
la préparer (4 pour un 10 km, 6 pour un semi, 8 pour un marathon, 12 entre deux marathons). Le jour venu, le coach te
propose le nouveau plan. Il repart de ce que tu as vraiment fait. Après un objectif de plus de 1 h 15, la première semaine
complète est à 65 % de ton volume d'avant, la suivante à 85 %.

**« Mes envies »** ne propose que ce qui change vraiment tes séances : prendre du muscle, gagner en force, ou juste
aider ta course.

## 22. Ce qui vient ensuite

- Montée test des escaliers (chrono sur la montre) ; foulée, VMA et récupération cardiaque de la montre (#228) ;
  écran « Pourquoi ? » qui affiche ces explications pour chaque changement (#170).

## 22. Le bloc course avant l'objectif (#293)

Quatre à six semaines avant l'affûtage, le coach te propose **une seule fois** de courir plus. Rien ne change sans ton oui.

- **Une course de plus par semaine**, à la place d'un renfo, ou du martial cross si tu préfères garder tes renfos. Il faut
  au moins deux renfos par semaine : échanger seulement le martial cross ne fait pas gagner à coup sûr.
- **Il reste toujours un renfo** : une séance lourde par semaine suffit à garder sa force quelques semaines (Rønnestad
  2010, Bickel 2011). Un cours collectif ne saute jamais.
- La course ajoutée est un footing la première semaine. Le volume, la plus longue sortie et les séances dures gardent leurs
  limites habituelles. Une semaine trop courte pour une course de plus garde ses renfos.
- **Pas proposé** si tu cours trop peu pour une course de plus, après une douleur, quand la fatigue ou le risque est haut, en reprise, ou si une zone des jambes est ménagée.
- Tu peux l'arrêter quand tu veux : ta semaine habituelle revient lundi. Sinon elle revient seule, pour l'affûtage.
- **Ce qu'il apporte** : sur nos sportifs fictifs, un petit gain en course (moins de 1 % sur 3 km), contre environ 2 % de force.
  C'est un coup de pouce, pas une transformation. Le modèle est simple : il ne prouve pas ce que toi tu gagneras.

## Historique

| Date | Lot | Ce qui a changé |
|---|---|---|
| 11/2026 | #43, #47–49, #57 | Plan généré sur l'iPhone |
| 11/2026 | #44, #154 | Retour rapide après séance, mot du coach |
| 11/2026 | #115 | Sport fait ailleurs, charge de la semaine |
| 12/2026 | #166, #172 | Risque de blessure appris, zones cardiaques |
| 12/2026 | #168, #179 | Progression apprise, sécurité de la plus longue sortie |
| 12/2026 | #168 | Frein et seconde chance entre deux lundis |
| 12/2026 | #168 (lot 2) | Intervalles adaptés séance après séance |
| 12/2026 | #186 | Récupération du matin : séance du jour adaptée à la nuit |
| 12/2026 | #191 | Recalculer le plan avec la dernière version du coach, dès lundi prochain |
| 12/2026 | #46 | Modifier le plan : disciplines, matériel, durée, jours de salle |
| 12/2026 | #196 | Montée progressive après un changement ; semaines allégées et affûtage plafonnés |
| 12/2026 | #159 | Générer une séance un jour libre, avec l'avis du coach (repos, facile ou feu vert) |
| 12/2026 | #1 | Choisir la durée d'une séance : plus court = plus dur, garde-fous de sécurité |
| 12/2026 | #168 (lot 3) | Séance test 3 km toutes les 4 semaines, allures des intervalles recalées |
| 12/2026 | #235 | Une séance générée n'est plus jamais modifiée par le coach |
| 12/2026 | #219 (étape 1) | Règles de la séance renfo en trois parties (Force, WOD, Finisher), longueur variable et records |
| 12/2026 | #230 (lot 1) | Escaliers et côtes qui progressent, sortie longue plus longue, un autre sport ne bloque plus la semaine, test 3 km possible en phase de base |
| 12/2026 | Suite de #191 | Après une mise à jour de l'app, le plan se met à jour tout seul, dès lundi prochain |
| 12/2026 | #175, #182 | Cas limites : une course courte n'est jamais rallongée, un fractionné court allégé perd son intensité ; plafond de la plus longue sortie toujours recalculé |
| 12/2026 | #243 | Durée de séance au maximum : montées plus longues à effort égal, consigne « 15 min de plus te feraient progresser », escaliers en continu qui progressent, sortie longue remplacée qui ne bloque plus les footings |
| 12/2026 | #200 | Mise en route composée en phase de base (en gardant la légèreté de l'affûtage), jour du cours jamais jour de salle, séance faite pendant le calcul gardée, enregistrement d'un seul bloc, aucun calcul avec un profil illisible |
| 12/2026 | #236, #221 | Plus de liaison automatique d'une activité Santé : seule une course lancée depuis Coach est reliée d'office ; plusieurs séances du jour (la première seule remplace), toujours retirables ; course en gris pas comptée deux fois dans le volume |
| 12/2026 | #221 | Type d'activité à corriger (« C'était quoi ? »), escaliers durs par défaut et reliables à la séance d'escaliers de la semaine, longue marche avec du dénivelé lue comme une randonnée |
| 12/2026 | #232 | Pas dispo un jour ou autre sport : le jour est libéré et la semaine s'arrange, en un geste et annulable |
| 12/2026 | #205 | Mini-séance de renfo facultative les jours de repos : garde-fous, rotation des exercices, progression par répétitions puis variantes, charge |
| 12/2026 | #203 | Durée de la séance, suite : jour facile raccourci « tonique » à côté d'une séance dure ou sous 75 % de facile, douleur ménagée seulement là où elle est, renfo court en charge lourde (option), circuit au poids du corps plus varié, une séance raccourcie n'est pas un échec |
| 12/2026 | #82 | « Adapter » prévient quand on choisit des escaliers pendant une alerte douleur |
| 12/2026 | #210 | Tranche d'âge facultative : à partir de 50 ans, volume qui monte un peu plus doucement, sans baisser l'intensité. Pour tous : un petit volume ne reste plus bloqué à cause des séances de 5 en 5 min |
| 12/2026 | #188 | Martial cross : effort et repos des ateliers selon le ressenti du circuit d'avant |
| 12/2026 | #223 | Martial cross : atelier cardio en course ou rameur, vitesse ou puissance qui monte de tour en tour |
| 12/2026 | #177 (lot 1) | L'épreuve visée (parcours, distance, ambition) choisit la séance clé, le renfo de soutien et la sortie longue |
| 12/2026 | #177, #223 | Montagne : le trail passe avant la 2e qualité, 3 séances dures au plus ; martial cross : consigne « une phrase » et vitesse du cardio recalée sur le ressenti |
| 12/2026 | #49 | Martial cross : renfo en intervalles 40 s / 20 s, cardio et sac enchaînés avec les abdos, séance allégée jamais plus longue |
| 12/2026 | #170 | « Pourquoi ? » : raison, règle et chiffres d'un changement du coach ; page « Comment le coach décide » |
| 12/2026 | #220 | Mes progrès : semaines tenues, jalons et records, sans jamais pousser à ignorer une douleur ou le repos |
| 12/2026 | #169 (suite) | « Générer une séance » tient compte des douleurs récentes, des autres sports durs, de la fatigue et de la charge de la semaine ; part de course facile comptée après le plafond de la plus longue sortie |
| 12/2026 | #178 | Courses faciles : 10 min d'échauffement sans alerte cardiaque (5 min sous 25 min), 5 min de retour au calme ; plus d'alerte pendant l'échauffement des séances de qualité ; même cadre pour les séances allégées par le coach et dans « Adapter » |
| 12/2026 | #219 (étape 2) | Séances renfo du plan en trois parties ; forme du jour, durée choisie et allègement changent la longueur |
| 12/2026 | #219 (étape 3) | Records des WOD comptés après chaque séance guidée ; séances à venir refaites au nouveau niveau |
| 12/2026 | #225 | Renfo : exercices avec le matériel de la maison (élastiques, barre, kettlebell, médecine-ball, corde) |
| 12/2026 | #219, #169 | Séance de renfo : record du WOD ou objectif affiché, et la raison quand il ne monte pas |
| 12/2026 | Relecture d'ensemble | Gêne après une mini-séance lue par tout le plan ; régler le cardio du martial cross n'annule plus la progression des courses ; affûtage du renfo et du circuit ; mêmes freins pour le WOD ; WOD du haut sans burpees ; séance clé variée une semaine sur trois ; gêne à l'épaule ou au poignet prise en compte dans le circuit ; douleur marquée prioritaire sur un allègement ; deuxième alerte limitée aux séances qui font travailler la zone ; jour « pas dispo » qui ne cache plus une semaine légère |
| 12/2026 | #286, #233 | Le coach parle le premier (ressenti, séance pas faite, lundi, bravo) ; avertit quand un jour choisi est mal placé |
| 12/2026 | #287, #177 | Marches du parcours : dès 300, les escaliers deviennent la clé |
| 12/2026 | #288 | Le bloc « WOD » s'appelle « Défi » : mêmes règles, mêmes records |
| 12/2026 | #289 | Premier lancement : les réponses et ce qu'elles règlent |
| 12/2026 | #290, #244 | Course menée par Coach (essai) ; ressenti donné sur la montre |
| 12/2026 | #286, #290 | Rincé vaut 10 (9 après un défi) et Costaud 7 ; une question à la fois ; grosse séance manquée remise dans sa semaine seulement ; conseils « deuxième sortie longue » et « plus de jour de repos » |
| 12/2026 | #244 | Course menée par Coach : zones avec le pouls au repos, « Accélère » réservé aux efforts durs |
| 12/2026 | #286 | Une séance en plus se demande dans la conversation : mêmes règles, mêmes avis |
| 12/2026 | #285 | Tes courbes : ce que ça veut dire d'abord (6 séances, 3 premières face aux 3 dernières) ; records et jalons de ce plan |
| 12/2026 | #286 | La conversation garde tout ; chaque changement se retire depuis son message, même plus tard ; une séance remise suit la douleur ou la fatigue notée depuis |
| 12/2026 | #177 | Courses officielles en plus de l'objectif : jours faciles avant, récupération après, la course remplace la séance dure ; prochain objectif, avec reprise à 65 puis 85 % |
| 12/2026 | #220 | 200 badges gardés d'un plan à l'autre, à la place des jalons ; la flamme compte les semaines actives (au moins un sport) |
| 12/2026 | #168 (suite), #165 | Deux séances rapides par semaine en « Soutenu » et « Intense », pas de baisse sans vraie fatigue, temps estimé avant l'épreuve ; une équipe de sportifs fictifs vit ses plans à chaque compilation |
| 12/2026 | #168, #166 | Le risque ne coupe plus une semaine déjà légère, ni deux fois en 4 semaines ; seuil dès la phase de base ; intervalles qui montent plus vite quand c'est trop facile ; estimation réglée sur 2 303 coureurs |
| 12/2026 | #168, #166 | Séances rapides plus fournies, une séance rapide courte en semaine allégée, risque sans surcharge = footings plus courts mais séance rapide gardée |
| 12/2026 | #168 | Réglage « Garde-fous » (activés, ou allégés) ; un test 3 km en retard passe devant |
| 12/2026 | #293 | Bloc course avant l'objectif, proposé une fois |
| 12/2026 | #244 | Course menée par Coach : retirée de l'app Exercice, « Accélère » aussi en échauffement et en facile |
| 12/2026 | #295 | « Soutenu » et « Intense » : footings de 30 min au moins ; nouveau plan : les semaines de vacances ne le font plus partir trop bas |
| 12/2026 | #286 | Échanger deux jours : le coach ne prévient que de ce qui change, dit si le cours n'a pas lieu ce jour-là, et la séance qui arrive aujourd'hui suit la récupération du matin |
| 12/2026 | #286 | Lancer aujourd'hui la séance d'un autre jour : elle compte pour aujourd'hui, et le coach arrange le jour libéré |
| 12/2026 | #292 | « Tes jours » : performer, calme ou repos, avec la salle et l'escalier ; les séances rapides gardent leur place malgré les jours calmes |
