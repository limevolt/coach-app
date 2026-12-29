# DESIGN.md — règles d'interface de Coach (montre + iPhone)

À lire avant toute modification d'interface, sur l'iPhone comme sur la montre.

## Qui décide de quoi

- **UX et ergonomie → les skills** (`.claude/skills/ios-design-guidelines` et
  `.claude/skills/watchos-design-guidelines`, tirés des guides d'Apple) : navigation,
  hiérarchie, tailles des cibles, Dynamic Type, accessibilité, contraste, Digital Crown,
  affichage permanent, haptique. Ils priment sur nos habitudes.
- **Thème visuel → nous** (section « Identité visuelle » et `Shared/Theme.swift`) : couleurs,
  typographie, ambiance. Coach garde un **design sportif** qui lui est propre.
  Les règles des skills sur l'apparence par défaut (couleurs système, `systemBackground`,
  un seul accent, cartes natives) ne s'appliquent pas au thème.
- **Le thème doit quand même respecter** les exigences d'accessibilité des skills : contraste
  d'au moins 4,5:1 pour le texte, jamais d'information portée par la couleur seule, Dynamic
  Type, « Texte en gras », « Augmenter le contraste ».

## Méthode pour chaque écran

1. **Maquette validée.** Avant de coder, proposer une maquette sur un canevas (comme
   « Coach — maquette accueil iPhone »), au format décrit plus bas, et attendre la validation
   du propriétaire… mais seulement après l'étape suivante.
   - **Critique de la maquette (avant le propriétaire).** Lancer l'agent `design-reviewer` en
     mode « maquette » : il raisonne comme un designer Apple expérimenté (skills iOS/watchOS,
     ce fichier, checklist de relecture) et rend une liste courte de remarques classées.
     Corriger la maquette, puis la présenter au propriétaire avec les remarques non retenues.
     C'est ici que la relecture design rapporte le plus : corriger un dessin ne coûte rien.
2. **Coder avec des composants partagés.** Réutiliser ce qui existe (catalogue de la section
   « Design système » : jetons, `Eyebrow`, `.card()`, styles de boutons). Un élément visuel utilisé à deux endroits
   devient un composant dans `Shared/` ou un fichier commun, au lieu d'être recopié.
   Suivre les skills `ios-design-guidelines`, `watchos-design-guidelines` et `swiftui-pro`.
3. **Captures réelles.** Mettre `[captures]` dans le message du dernier commit : le build
   « Captures » photographie les écrans clés (iPhone, petit iPhone, grande et petite montre,
   très grand texte) avec le plan de démo et lance l'audit d'accessibilité d'Apple.
   Résultat : branche `ci-captures`, dossier au nom de la branche (`README.md` montre tout).
   Un nouvel écran s'ajoute dans `CoachUITests/CoachCaptures.swift` ou
   `CoachWatchUITests/WatchCaptures.swift`.
4. **Contrôle de conformité.** Lancer l'agent `design-reviewer` en mode « conformité » sur les
   captures : il vérifie seulement que le rendu réel correspond à la maquette validée et qu'il
   tient (texte coupé, très grand texte, petits écrans, contraste réel), sans refaire de
   critique du design. Corriger les écarts, puis refaire les captures si le rendu a changé.
   En parallèle, l'agent `code-reviewer` relit la logique du code.
5. **Pull request avec images.** Lister les écrans touchés et joindre les captures clés
   (liens vers `ci-captures`), avec les écarts restants assumés. Le propriétaire valide sur les images.
6. **Retour d'usage.** Chaque remarque du propriétaire après un test sur son iPhone ou sa montre
   devient une règle dans ce fichier, pour ne pas refaire la même erreur.
7. Si un choix va contre ce fichier, le dire et le justifier.

## Identité visuelle : noir et mangue (validée le 25/12/2026, #237, #284)

Direction : **sportif, net, une seule couleur**. Un gros chiffre qui se lit en une seconde, des titres
en italique condensé, du noir et de la mangue. Référence visuelle : le canevas « Coach — refonte, lot 1 : habillage ».
Valeurs dans `Shared/Theme.swift`. L'app est sombre uniquement.

### Une seule couleur
- **Mangue `Theme.accent` #FF9500** : l'action principale, ce qui est fait, aujourd'hui, un choix sélectionné
  (en contour), l'effort en cours (tout l'écran). Rien d'autre. Texte et icône posés dessus : noir (`Theme.onAccent`).
- **Un seul bouton mangue plein par écran.**
- **Rouge `Theme.danger` #FF6B61** : supprimer ou terminer, erreur, alerte de douleur. Toujours avec une icône ou un mot.
  Jamais pour une séance manquée, un temps moins bon ou un réglage impossible.
- **Les sports n'ont pas de couleur** : un symbole (`SportSymbol`) et le nom.
- Fond `Theme.bg` #0A0A0B ; carte `Theme.card` #1A1A1D ; un cran plus clair `Theme.card2` #26262B.
- Contour qui dit quelque chose (bouton discret, choix, jour prévu) : `Theme.controlStroke` (au moins 3:1).
  Séparateur : `Theme.separator`. `Theme.line` : trait décoratif seulement.
- Texte : `Theme.text` pour l'essentiel, `Theme.muted` pour le secondaire.
- Sur la mangue (`onEffort`), il n'y a pas de gris : tout est noir (`Theme.ink`, `Theme.mutedInk`).

### Un seul héros par écran
Un seul élément très gros : le **héros** (96, `Font.hero`), mangue pour la progression, blanc sinon
(durée d'une séance, semaine à venir). Tout le reste est plus petit.

### Typographie : 7 tailles, 2 polices
**Barlow Condensed** (très gras, italique) pour les titres et les chiffres ; **Figtree** pour les textes
(`Shared/Typography.swift`, licences dans `Shared/Fonts`).

| Rôle | Taille | Dans le code |
|---|---|---|
| Héros | 96, fixe | `Font.hero` |
| Titre d'écran | 34 | `Font.screenTitle` |
| Titre de carte, de bloc | 28 | `Font.cardTitle` |
| Petit chiffre, petit titre | 22 | `Font.number` |
| Texte, bouton (gras) | 17 | `Font.text`, `Font.strong` |
| Texte secondaire, unité | 15 | `Font.detail`, `Font.detailStrong` |
| Étiquette, légende | 13 | `Eyebrow` (`Font.label`), `Font.small` |

- Barlow jamais en dessous de 22 : l'italique condensé devient illisible.
- Pas de capitales forcées. Chronos à chasse fixe (`.monospacedDigit()`).
- Tout suit Dynamic Type, sauf le héros et les très grands chronos (`Font.figure`, taille fixe).

### Formes et espaces
Les mesures sont des jetons (`Shared/DesignTokens.swift`) : voir « Design système » plus bas.
- Marges latérales 20 (`Theme.screenMargin`), 24 entre les blocs (`Theme.blockSpacing`, choix du propriétaire, #76).
- Bouton principal : pilule mangue, 48 de haut comme tous les boutons, texte noir (`.coachPrimary()`).
- Bouton discret : pilule au contour gris, texte blanc, 48 de haut (`.coachQuiet()`).
- Deux boutons côte à côte : `SideBySide`, qui les empile en très grand texte.
- Lignes de liste : 54 de haut (`Theme.rowHeight`).

### Règles du thème
- Jamais de couleur en dur dans une vue : l'ajouter à `Theme` si elle manque.
- L'information ne passe jamais par la couleur seule : une forme, une icône ou un mot l'accompagne.
- Jamais de `.system(...)` pour du texte (les icônes SF Symbols, si).
- Vérifier le contraste de chaque texte sur son fond (4,5:1 minimum).
- Icônes : SF Symbols, même graisse sur un écran ; sports : `SportSymbol`.
- **Silhouettes d'exercice** : personnage blanc, partie qui travaille en mangue quand on demande les muscles
  (le reste passe en gris). De profil, ou de face quand le mouvement se lit mieux ainsi (jumping jacks).
- **Icône de l'app** : bulle mangue sur fond noir, trois traits penchés noirs.

### Montre
- **Effort = fond mangue**, textes et chrono noirs, sur tout l'écran, l'heure comprise.
- **Repos, départ, pause et écran en veille (`isLuminanceReduced`) = fond noir.** Chrono blanc au repos,
  mangue en veille pendant l'effort, gris en pause (avec « En pause »).
- Chronos de 98 (46 mm) ou 82 (41 mm) ; un cran plus petit à partir de dix minutes, choisi une fois au départ :
  la taille ne saute pas pendant le décompte (`Theme.watchCountdown(long:)`).

## Principes généraux

- Une information principale par écran. Le reste est secondaire et plus discret.
- Composants natifs SwiftUI d'abord (comportement et accessibilité), habillés avec `Theme`.
- Trois niveaux de texte maximum par écran.
- Cibles tactiles d'au moins 44 pt, contraste suffisant, libellés VoiceOver sur les icônes.
- **Une icône a la couleur de son texte.** Une action destructive (rouge) a son icône rouge aussi,
  y compris dans les menus (`DestructiveButton`).
- **Chaque appui a un retour visible** : état de chargement dans le bouton pendant une attente,
  sans que la mise en page saute.

## Moins de mots (choix du propriétaire, 24/11/2026, #88)

Trop de texte fait perdre l'utilisateur. On garde l'essentiel ; si quelque chose manque, le
propriétaire le signale.

- **Un titre tient sur une ligne**, même sur petit iPhone et en très grand texte. Sinon on
  raccourcit le mot, pas la police.
- **Une ligne de texte secondaire maximum** par élément, aucune si une icône ou un chiffre suffit.
- **Pas de phrase d'explication** sur un écran d'action : elle va dans une fiche, ou disparaît.
- **Icône + chiffre plutôt que mot + chiffre** (trophée 11:58, pas « record 11:58 »). L'icône
  garde un libellé VoiceOver.
- **Petit titre (`Eyebrow`) : un ou deux mots**, ou pas de petit titre.
- **Test** : retirer un mot ; si on comprend toujours, il ne revient pas.

## Apple Watch

- **Lisible en moins de 2 secondes, en mouvement.** Si ça demande de lire une phrase, c'est trop.
- Une action principale par écran : gros bouton pleine largeur en bas.
- 3 ou 4 éléments maximum à l'écran.
- Chiffres très grands, arrondis et à chasse fixe (`.monospacedDigit()`) pour les chronos.
- **Digital Crown** pour ajuster poids et répétitions, pas de petits boutons + / −.
- Navigation cohérente et prévisible : 2 niveaux maximum, pages verticales pour le détail.
- Pendant l'effort : nom de l'exercice, série x/y, chrono ou répétitions. Rien d'autre.
- Pendant le repos : compte à rebours géant + nom de l'exercice suivant. Pas d'animation, pas
  de texte d'explication.
- **Un seul « Commencer » par séance.** Avant le départ, c'est le seul bouton visible. Il lance un
  compte à rebours « Prêt ? » de 5 s (chiffre géant, exercice qui arrive, 3 vibrations à la fin),
  puis le chrono et le premier exercice partent ensemble et tout s'enchaîne. Le chrono ne tourne
  pas avant la fin du compte à rebours. Même chose quand la séance est lancée depuis l'iPhone.
- **Couleur plein écran** pour signaler l'état d'un coup d'œil : mangue = effort, noir = repos ou pause.
- Retour haptique aux transitions (début, fin de série, fin de repos).
- Vérifier l'affichage permanent (luminosité réduite, `isLuminanceReduced`).
- **Pas d'explications sur la montre** (pas de « Comment faire ? ») : elles restent sur l'iPhone.
- **Commandes sur une page à part** (pause, passer, +30 s, terminer, FC, durée) : on y arrive en
  glissant vers la droite, comme dans l'app Exercice. Les écrans d'effort et de repos n'ont pas
  d'autre bouton que l'action de l'étape (« Série faite »).
- **La question du coach (#290)** : en haut de l'accueil et à la fin d'une séance, trois réponses au plus et « Plus tard ».
- **Course menée par Coach (essai, #244)** : départ quand le GPS est prêt, ce qui reste de l'étape en très grand. Dessous,
  la zone du cœur, seulement quand l'étape en vise une : rien d'autre (choix du propriétaire, 28/12/2026). Hors de la cible,
  le mot « Ralentis » ou « Accélère », une flèche, et la zone sur fond blanc. Pilule centrée, juste la largeur des mots et un peu au-dessus
  du bord : l'arrondi de l'écran ne la coupe pas ; plus petite quand « Suivant » est dessous. Après l'échauffement, une séance
  d'effort attend « C'est parti » (le temps de rejoindre l'escalier ou la piste) et continue d'enregistrer. Distance, moyenne et battements sur une deuxième page ; pause et étape
  suivante sur la page de commandes. Mangue en fraction, noir en récupération.
- **Lancer depuis l'iPhone** : « C'est parti » (un seul gros bouton, sans texte autour ; même libellé sur l'accueil et sur la séance)
  ouvre Coach sur la montre et la séance y démarre aussitôt, sans second « Commencer » (choix du
  propriétaire, 18/11/2026). Exception : une course s'ouvre prête et attend « Commencer » sur la montre. Pendant ce temps, l'iPhone
  dit « Prête sur ta montre », avec « Annuler » seulement ; « Course en cours » et « Course terminée » arrivent quand elle est vraiment partie.
  **Séance d'un autre jour** : le même bouton, en contour et sans flèche, dit « La faire aujourd'hui » : on voit que ce n'est pas la
  séance du jour (choix du propriétaire, 29/12/2026). Rien ne bouge dans le plan avant la fin.
  L'app choisit seule : montre joignable, la séance part dessus et l'iPhone la suit ; sinon l'iPhone la mène. Jamais de question.
- Doit rester utilisable en courant, en sueur, avec des doigts mouillés.
- **Séance guidée : la montre et l'iPhone ensemble** (choix du propriétaire, maquette « détail de séance et
  séance guidée ») : une seule séance, deux écrans. La montre reste le « cerveau » (chrono, vibrations,
  fréquence cardiaque, enregistrement Santé) ; l'iPhone posé au sol affiche la même séance en grand
  (visuel animé, nom, chrono, exercice suivant pendant le repos). Pause, précédent et suivant agissent sur
  la même séance, des deux côtés. **Sans montre**, l'iPhone mène la séance seul, avec les mêmes écrans.
  **Temps écoulé (#187)** : sous « Tour 2 sur 4 » en haut de l'iPhone, une ligne discrète « 12:34 · reste 18 min » (renfo en
  séries : « 12:34 depuis le début », la fin dépend de toi). Les pauses ne comptent pas, comme sur la page de commandes de la montre.

## iPhone

### Les écrans de la refonte (#237, maquette v6 validée)

Trois onglets : **Aujourd'hui, Plan, Progrès**. Les Réglages s'ouvrent depuis le haut d'Aujourd'hui.

- **Aujourd'hui (#286)** : semaine et jours en haut (glisser d'une semaine à l'autre ; les flèches font la même chose), puis la carte du jour en mangue : un titre parlé
  (« Aujourd'hui, on pousse. »), les blocs en lignes (durée dans une pastille noire), « C'est parti » en noir et le crayon à
  gauche. Repos : le cercle qui respire au milieu, la prochaine séance posée en bas de la carte. **Marges égales** : le haut
  des lettres du titre, les côtés et le bas du dernier élément sont à la même distance du bord (`dayTitleTop`). La flamme et le compte à rebours sont dans l'en-tête.
- **La conversation (#233, #286)** : `CoachBubble`, en bas à droite, ouvre `ChatView`. Réponses à toucher uniquement, jamais
  de texte libre ; cinq au plus. **Un seul fil, gardé** (300 messages) : « Ton plan » y écrit aussi (`ThreadScroll`). Sous
  chaque changement, « Annuler » tant qu'il peut encore se retirer (`PlanUndo`, 10 derniers, même après avoir fermé l'app) ;
  sous un ressenti, « Changer ma réponse ». Dans une question, « Retour » ramène à celle d'avant.
  **Échanger deux jours** : « Échanger avec un autre jour », sur une séance à venir et sous « Le jour » ; chaque réponse dit le jour et
  sa séance (« Demain : Renfo »). La bulle a un **contour noir** pour se détacher d'une
  carte mangue, et disparaît là où une barre du bas prend sa place.
- **Plan (#287)** : un chemin de semaines qui monte jusqu'au drapeau ; toucher une semaine ouvre sa page. Aucune semaine ne
  porte de reproche. « Ton plan » se change en conversation, l'effet est chiffré avant.
- **La séance (#288)** : le détail en panneaux noirs sur mangue, un par bloc. Pendant : un écran par bloc (sa consigne,
  3-2-1), effort en mangue, « Souffle » en noir. Une seule action en bas, toujours au même endroit.
- **Fin de séance** : « Bien joué. », puis le ressenti dans la conversation.
- **Premier lancement (#289)** : une question par écran, une réponse par pilule, noir et mangue en alternance. Le coach
  commente la réponse d'avant en une phrase courte.
- **Badges (#220)** : sous la courbe, le prochain et les trois derniers ; la page a cinq parties (Course, Renfo, Rythme,
  Repos, Secrets). Jamais de total « sur 200 » ni de reproche ; les parties qui ne concernent pas la personne sont cachées.
- **Réglages (#289)** : « Ton coach », « Ton entraînement », « En savoir plus », chaque ligne ouvre une page.
  Tout s'y ouvre en page, jamais en feuille (`pageOrSheet`), et se ferme en glissant depuis le bord gauche. Ailleurs
  (conversation, création du plan), les mêmes réglages s'ouvrent en feuille.
- **Course officielle (#177)** : un drapeau. Pastille blanche dans la semaine, carte mangue sans bouton le jour J, tuile
  blanche dans la page de la semaine, ligne sous l'objectif en haut de Plan. Ce n'est pas une séance : elle ne s'ouvre pas.
- **Corriger une activité (#288)** : la barre du bas est une question du coach (`CoachBarLine`) et ses réponses.
- **Ton du coach** : court, parlé, tutoiement. Jamais d'humour sur une douleur, une fatigue ou une séance manquée.

### Règles par composant

- **« Comment faire ? »** : animation lente par défaut, rien ne bouge dans la mise en page pendant qu'elle
  tourne (pas de légende qui change de hauteur).
- **Visuels des exercices** : nos personnages animés (`Shared/ExerciseAnimation.swift`), un seul style
  pour toute l'app. Pas de photos ni de vidéos (droits, poids de l'app, vie privée du dépôt public).

- **Une séance en plus (#159, #286)** : elle se demande au coach, dans la conversation (« Je veux bouger » un jour
  de repos, « Ajouter une séance » un autre jour libre). Son avis d'abord, jamais bloquant, puis le sport, la durée et
  la séance proposée : « Je la prends », « Autre proposition », « Changer de sport » ou « Non merci ». Pas de page à part.
  Ajoutée, elle se montre sous la phrase du coach (`SessionLine` : jour, sport, durée) ; la toucher ouvre son détail.
- **Choix en onglets : composant `SegmentedChoice`**, jamais le `Picker` segmenté natif (style par défaut
  d'Apple, pas celui de Coach) : cadre `Theme.card2` de 44 en pilule, option de 36, choisie en blanc avec texte noir,
  les autres en gris (#284). La mangue reste à l'action principale. Un choix qui dépend d'un autre
  (« Genre de course » sous « Course ») vient juste en dessous, avec son petit titre gris (`Font.detail`) ;
  jamais un 4e onglet qui ne tiendrait pas sur 375 pt (#73).
- **Tuiles de jour à choisir** (`DayTile`, « Déplacer à un jour libre » et « Pas dispo un jour ») : discrètes (contour `Theme.controlStroke`, texte blanc),
  jamais en mangue pleine, réservée à l'action principale. Jour d'entraînement = petit point blanc
  sous le chiffre, et « Jour d'entraînement » dit à VoiceOver (pas de couleur seule, #73).
- **Jours de la semaine en 2 lettres** (Lu, Ma, Me…) dans les grilles de 7 : pas de coche ni d'abréviation
  de 3 lettres, qui ne tiennent pas. Jour choisi = fond `Theme.card2`, contour mangue, texte gras (#45).
- **Interrupteurs : style `.toggleStyle(.coach)`** (`Coach/CoachControls.swift`), jamais le `Toggle` natif
  vert : capsule `Theme.card2`, contour gris (`Theme.controlStroke`) à l'arrêt, capsule mangue et pastille noire
  avec une coche quand c'est activé — l'état se lit sans la couleur (option A, retour du propriétaire, #45).
- **Plusieurs choix possibles : case à cocher `CoachCheckbox`** (carré arrondi, plein mangue et coche noire), pas un
  rond (le rond = choix unique, `RadioRow`). Exemple : les disciplines de l'assistant.
- **Séances d'une autre app (#54)** : activité en plus = pastille `Theme.extraFill` + contour `Theme.muted` + icône
  du sport (`ActivityCatalog`, SF Symbol `figure.*`, silhouette générique sinon) ; ligne `ExtraActivityLine` toute
  en gris. Autre sport choisi comme « Séance du jour » = pastille pleine comme une séance faite, avec
  l'icône du sport. Ressenti : `EffortPicker` (5 gros boutons, 2 Facile → 10 Max) partout.
  Séance encore prévue mais sport déjà fait ce jour-là (#221) : petite pastille grise avec l'icône du sport
  (`Theme.sportBadge`), en bas à droite de la pastille du jour. Jour passé sans la séance prévue, mais avec un autre
  sport : pastille grise, sans « ! ». Page d'une activité : ligne « Type d'activité » (`PlanLine`), qui ouvre la feuille
  « C'était quoi ? » (`ActivityKindSheet`) : un appui choisit et ferme.
- **Niveaux (intensité du plan, #57)** : `RadioRow` avec `bars` (barres 1 à 4 `IntensityBars`, couleur du texte
  et gris, jamais mangue : elle reste pour le choix et « Continuer »), `tag` (« Conseillé », étiquette au
  contour gris) et `note` (garde-fou sous le choix, icône grise). En très grand texte, les barres passent
  sous le titre.
- **Changer un plan en cours (#46, #122, #123)** : écran Plan › « Réglages du plan » et Réglages › « Ton entraînement »,
  lignes « Jours » (« Lu Ma Je Sa », « Tous les jours ») et « Intensité » (`PlanSettingsRows`, `PlanLine`). Chaque ligne
  ouvre une feuille `PlanChangeSheet` (Annuler, titre, « Appliquer » en bas) : « Tes jours » (#292)
  ou `IntensitySheet` (`RadioRow`, étiquette « Actuel »). Une `InfoLine` dit le résultat (« 5 séances par semaine, dès
  aujourd'hui… ») ou, avec un triangle, ce qui bloque. Effet dès aujourd'hui : pas d'état « prévu ». Niveau impossible :
  `RadioRow(enabled: false)`, rond, titre et barres atténués (`Theme.unavailableOpacity`), la raison à la place de la
  description. `DayGrid` : espace de 4 entre les pastilles (44 pt de large sur petit iPhone).
- **Pas dispo un jour (#232)** : la conversation, ou « Pas dispo ce jour-là » sur la carte d'un jour à
  venir : le coach dit ce qui bouge avant de le faire. Le jour libéré garde un tiret ; sa carte dit
  « pas dispo » ou « autre sport », ce qui a bougé, et « Reprendre le plan prévu ».
- **Mini-séance d'un jour de repos (#205)** : une ligne `RestRow` en bas de la carte de repos (« En option · Mini-séance · 7 min »),
  de la même forme que la prochaine séance, jamais mangue : le repos reste la proposition normale. Feuille `RestDayMiniSheet` : `ExerciseGrid`,
  « Commencer », séance guidée habituelle, puis « C'était comment ? » (`SegmentedChoice` Facile / Bien / Dur), « Une gêne ? »
  (`SelectChip`) et, en bas, « Retirer cette mini-séance » en rouge avec confirmation. « Plus tard » ramène à l'accueil.
- **« Pourquoi ? » (#170)** : sur le détail d'une séance changée par le coach, sous l'étiquette du changement, un lien blanc
  « Pourquoi ? ». Feuille `CoachWhySheet` : la raison (`.number`), ce qui a changé, « Tes chiffres » (valeur puis libellé gris),
  « La règle », puis « Comment le coach décide » (aussi dans Réglages). Rien n'est ajouté sur l'accueil. Une raison inconnue :
  pas de lien, l'écran n'invente rien.
- **Modifier le plan (#46, maquette « Coach — modifier le plan (#46) », validée le 12/12/2026)** : page `PlanEditView`,
  ouverte par une seule ligne « Modifier le plan » (sous-titre : l'objectif) sur l'écran Plan et dans Réglages › Mon plan.
  Titre `.screenTitle`, puis 3 blocs de `PlanLine` sans petits titres : Disciplines (symboles des sports), Intensité,
  Matériel (« Maison 2 · Salle 5 ») ; Jours, Durée des séances ;
  Recalculer le plan. « Mes objectifs » viendra en tête avec #177. Plan terminé : lignes atténuées « Plan terminé ».
  Les feuilles Disciplines, Matériel et Durée (`DraftPlanSheet`) reprennent les étapes de l'assistant
  (`DisciplinesStep` sans « discipline principale », `EquipmentStep`, `SessionDurationFields`, `DayGrid`) dans le même
  `PlanChangeSheet` : `InfoLine` qui chiffre l'effet, ou avec un triangle ce qui bloque.
- **Tes jours (#292, maquette validée le 29/12/2026)** : page `YourDaysSheet`, à la place de « Jours d'entraînement » et « Jours
  de salle ». Sept colonnes à trois hauteurs : Performer (mangue pleine), Calme (`card2`, contour), Repos (contour seul, court) ;
  symbole de la salle, de l'escalier ou du cours au-dessus du jour. Jour choisi : contour blanc et pointe vers sa carte
  (`SegmentedChoice`, puis pilules Salle et Escaliers ; pas d'escalier un jour calme). Une phrase du coach dessous, jamais bloquante.
  Très grand texte : une carte par jour. Ouverte aussi par « Mes jours » dans la conversation du plan.
- **Recalculer le plan (#191, maquette « Coach — recalculer le plan (#191) », validée le 11/12/2026)** : dernière ligne
  de « Modifier le plan », étiquette `OutlineTag` « Nouveau » quand le coach a changé depuis le dernier
  calcul, atténuée avec « Plan terminé » à la fin du plan. Feuille `RecalcPlanSheet` (même `PlanChangeSheet`) :
  « Ce qui change » + « N séances sur M à venir » (`.number`), 3 lignes de séance (icône et couleur du type, titre,
  date, changement en gris) puis « N autres séances » dépliable, `InfoLine` en bas (« À partir de lundi prochain… »). Chargement seulement après
  0,4 s. Déjà à jour : « Rien à changer », « Appliquer » grisé. Après « Appliquer » : la feuille se ferme sans
  message, avec un retour haptique de réussite.
  Après une mise à jour de l'app, le plan suit tout seul (demande du propriétaire, 23/12/2026) : pas de feuille,
  la fenêtre de Coach (`CoachNotice`) dit combien de séances changent et à partir de quand.
- **Fenêtre de Coach (`CoachNotice`, demande du propriétaire, 28/12/2026)** : jamais l'alerte d'iOS pour un message de l'app. Une carte
  mangue au milieu, l'app assombrie derrière (`Theme.dimOpacity`) : la bulle du coach, un titre parlé, un grand chiffre s'il y en
  a un, une phrase, « Voir mon plan » en noir et « OK ». Toucher à côté ferme. Les questions qui effacent quelque chose
  gardent la confirmation du système.
- **Garde-fous (#168)** : ligne du même nom dans « Ton entraînement » et « Modifier le plan », deux `RadioRow` (« Activés », « Allégés »)
  dans `GuardsSheet`, avec la phrase de risque sous « Allégés » et ce qui ne change jamais en bas.
- **Séance test (#168, lot 3, maquette « Coach — séances test (#168) », validée le 13/12/2026)** : carte du jour
  « Aujourd'hui · Test », déroulé sur une ligne (« 15′ + 3 km à fond + 10′ »), tuile du record à battre
  (trophée, temps `.number`, allure `.detail`) avant « C'est parti ». Le test de course se lance dans l'app Exercice,
  comme les autres courses. Résultat dans une feuille `RunTestResultSheet` qui s'ouvre seule quand le temps est lu :
  héros blanc, allure, étiquette record (trophée, « −24 s », contour gris) ou `OutlineTag`
  « +9 s » (jamais de rouge), « Tes tests » en une ligne de temps (pas de graphique), « Ce que le coach ajuste »
  en lignes (valeur sous le libellé en très grand texte), « Terminer ». Séance test faite : « Voir ton résultat »,
  ou « Saisir ton temps » si Santé ne le donne pas. Écart à la maquette : pas de bouton « Reporter » sur la carte
  (le déplacement d'une séance existe déjà dans son détail) ; la montée test des escaliers vient dans un lot suivant.
- **Accordéon** : les options d'une ligne cochée (pastilles de variantes, jour et heure du cours) se déplient
  sous la ligne (fondu + glissement vers le bas) et se replient quand on décoche ; simple fondu si
  « Réduire les animations » est activé.
- **Mouvements** (#237, `Coach/Motion.swift`) : ce qui s'ouvre part de ce qu'on a touché et y retourne. La conversation
  s'ouvre en cercle depuis la bulle du coach (0,5 s) et s'y replie (0,32 s) ; la carte du jour, une semaine du chemin
  et une séance faite s'agrandissent en page (`zoomSource` / `zoomed`, avec l'arrondi de la vue de départ dans `radius` : sinon un carré noir apparaît à la fermeture, iOS 18 ; avant : le glissement habituel). Messages
  et réponses arrivent avec un petit rebond, l'une après l'autre (`popIn`). « Réduire les animations » : simple fondu.
- **Le coach ne parle que là où on peut lui répondre** : pas de bulle décorative sur une page (page d'une semaine : seul
  le bouton « Modifier avec le coach » ou « Tout revoir dans Progrès »).
- Action principale en bas de l'écran ou dans la carte, à portée de pouce.
- Le contenu principal se voit sans zoom ni défilement horizontal.
- Espacements en multiples de 8 pt, réguliers d'un écran à l'autre ; marges latérales 16 à 20 pt.
- **L'accueil tient sur un écran** : la carte du jour prend la place qui reste entre la semaine et la bulle, son contenu s'étale.
  Le coach n'y parle pas : une pastille sur la bulle dit qu'il attend une réponse, et la conversation s'ouvre sur son mot du jour.
- **Pas d'accordéon dans une séance** : la première consigne va sous le titre, le reste (s'il y en a) dans un panneau simple en bas.
- **Pages ouvertes (séance, semaine, activité)** : tout l'écran, sans barre d'onglets ni bulle, une croix ronde pour fermer.
- Prévoir les états : vide (aucun plan), chargement, erreur (import JSON invalide), terminé.
- Dynamic Type testé à la plus grande taille, pas seulement par défaut.
- **Barre d'onglets maison `CoachTabBar`** (#64, maquette « Coach — barre d'onglets et boutons du haut »,
  validée par le propriétaire le 23/11/2026) : fond `Theme.bg`, trait `Theme.line` en haut, sans verre ni
  capsule, toujours visible. Onglet choisi = petit trait mangue collé en haut + icône et libellé mangue,
  libellé gras ; les autres en `Theme.muted`. Le trait glisse vers l'onglet touché. Appuyé : un peu plus pâle, sans fond (27/12/2026). Libellés de taille
  fixe, visionneuse de grand contenu à l'appui long. Fondu au-dessus de la barre. Retoucher « Plan » ramène
  à l'accueil, puis en haut de la page, sans rien effacer (`tabReselect`).
  La `TabView` native reste dessous (état des onglets), seule sa barre est masquée (`.coachTabBar(_:)`).
- **Boutons du haut sans bulle** (#64) : texte (17) ou icône (`BarIcon`, cible 44) posés sur le fond, en
  blanc ; retour = « ‹ Plan » ; la validation d'une feuille en mangue et en gras, grise si inactive ;
  appuyé = atténué. En haut de page la barre est transparente ; quand la page défile, elle prend le fond
  de l'app avec un trait `Theme.separator` dessous (sans titre au centre). Réglages dans `Coach/NavigationBarStyle.swift`.
- **iOS 26 / Liquid Glass : désactivé pour l'app** (`UIDesignRequiresCompatibility` dans `project.yml`,
  #64) : c'est ce qui permet d'appliquer la maquette validée. Les feuilles et menus restent natifs
  (style iOS 18). On perd la réduction de la barre au défilement. **À revoir avant
  Xcode 27**, qui retirera cette option : il faudra alors masquer le verre bouton par bouton.
  Le verre n'est jamais utilisé pour les cartes.

## Design système (#76)

Le but : **ne jamais réinventer un élément**. Avant de dessiner ou de coder quoi que ce soit, chercher
ici. S'il manque quelque chose, on l'ajoute au catalogue (et à cette liste), puis on l'utilise partout.

Une page de référence visuelle (privée au propriétaire) montre les jetons et les composants dessinés :
https://claude.ai/artifact/SXnzRE61vrJ4j4hH3QcGJB. Quand un jeton ou un composant change ici, la mettre à jour.
Le code reste la référence.

### Jetons (`Shared/DesignTokens.swift`, `Shared/Theme.swift`, `Shared/Typography.swift`)

| Famille | Valeurs | Dans le code |
|---|---|---|
| Espacements | 2 · 4 · 8 · 12 · 16 · 24 · 32 | `Space.hairline` (dans un composant seulement) · `xs` · `s` · `m` · `l` · `xl` · `xxl` |
| Rôles d'espace | marge d'écran 20, entre blocs 24 | `Theme.screenMargin`, `Theme.blockSpacing` |
| Rayons | 8 · 14 · 18 · 26 | `Radius.xs` (étiquette, case) · `s` (tuile, option d'onglets) · `m` (champ, choix, bloc compact) · `card` (toutes les cartes, carte du jour comprise) |
| Marges de carte | 20 (carte), 12 (tuile, bloc compact) | `Theme.cardPadding`, `Theme.tilePadding` |
| Hauteurs | 44 · 48 · 54 | `Theme.minTap`, `quietButtonHeight`, `rowHeight`, `primaryButtonHeight` |
| Texte | voir « Typographie » | `Font.hero`, `.screenTitle`, `.cardTitle`, `.number`, `.text`, `.strong`, `.detail`, `.detailStrong`, `.label`, `.small` |
| Couleurs | voir « Couleurs » | `Theme.…` |

- **Rayons concentriques** : un élément collé au bord d'une carte ou d'un cadre (écart de 8 au plus) a un
  rayon = rayon du cadre − marge. Exemple : `SegmentedChoice`, cadre 22, marge 4, option 18. Un bouton
  posé dans une carte reste une pilule.
- **Désactivé** : jamais une simple transparence. Un bouton indisponible = fond `card2`, texte `muted` lisible (#45,
  confirmé par le propriétaire le 24/11/2026 : « la lisibilité est clé ») :
  `.buttonStyle(.coachPrimary(enabled: false))` **et** `.disabled(true)`. Un bouton bloqué le temps d'un envoi
  garde son aspect actif (`enabled: true`) et montre un chargement.
- **Appuyé** : les boutons s'enfoncent (`Theme.buttonPressedScale` / `buttonPressedOpacity`) ; les boutons du
  haut s'atténuent (`Theme.pressedOpacity`).

### Composants (catalogue)

| Famille | Composant | Quand l'utiliser |
|---|---|---|
| Boutons iPhone | `.buttonStyle(.coachPrimary())` | l'action principale, une seule par écran (« C'est parti » aussi, taille normale, #101) ; `compact: true` dans une ligne |
| | `.buttonStyle(.coachQuiet())` | toute autre action visible (« Voir le détail », « Générer ») |
| | `.buttonStyle(.coachPressable)` | une carte, une ligne ou une pastille qui se touche, sans habillage |
| | `primaryActionStyle()` / `quietActionStyle()` | seulement l'étiquette d'un `Menu` (qui n'accepte pas de style de bouton) |
| | `StartSession`, `BarIcon`, `DestructiveButton` | chargement, lancer sur la montre, bouton du haut, action destructive |
| Boutons montre | `.coachPrimary`, `.coachQuiet` | mêmes rôles que sur l'iPhone, tailles de la montre |
| Choix | `SegmentedChoice` | 2 ou 3 options exclusives en onglets (exception : 4 durées dans « Adapter », #1, avec `details` pour « Prévue ») ; `fitsText` à côté d'un titre |
| | `RadioRow` | choix unique avec explication (rond) |
| | `CoachCheckbox` | plusieurs choix possibles (carré) |
| | `SelectChip` | pastille à choisir dans un groupe |
| | `Toggle` + `.toggleStyle(.coach)` | activer / désactiver |
| | `TrainingDaysPicker`, `EffortPicker`, `DurationPicker` | jours, ressenti, durée |
| Conteneurs | `.card()` | une carte : marge 20, rayon 26 (la carte du jour, un bandeau, une section) |
| | `.block()` | bloc compact d'une liste sur le fond de l'écran : étape du déroulé, exercice, statistique, consigne (marge 12, rayon 18) |
| | `.card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)` | tuile dans une carte |
| | `BottomBar` | barre d'action fixée en bas |
| | `.selectableStyle(isOn:)`, `.fieldStyle()` | fond d'un choix, champ de saisie |
| Coach | `CoachMark`, `BubbleShape`, `CoachBarLine`, `ReplyChips` | sa bulle, ses messages, sa question dans une barre du bas, les réponses à toucher |
| Lignes | `PlanLine`, `SessionRow`, `SessionLine`, `ExtraActivityLine` | une ligne de liste de 54, séparateur et chevron |
| | `RowChevron`, `.disclosureGroupStyle(RowDisclosureStyle())` | le chevron de toutes les lignes (vers le bas une fois déplié), une ligne dépliable au même style |
| Données | `Eyebrow` | petit titre gris (sans capitales) ; `SportEyebrow` avec le symbole du sport |
| | `StatValue` | chiffre + unité + libellé |
| | `Chip` | étiquette (muscles, niveau) ; muscles d'un étirement : `Chip` sous le titre « Muscles étirés » (#222) |
| Badges (#220) | `BadgeView`, `BoardBadge` | le dossard et ses six finitions ; mangue = gagné (date sur le talon), gris = à venir (compteur et jauge). Toujours avec un libellé VoiceOver (`BadgeText.spoken`) |
| | `BadgeCell`, `BadgeSheet`, `BadgeParty` | badge et son nom ; la fiche et sa famille ; l'arrivée d'un nouveau badge (une seule animation, après le ressenti) |
| Progrès (#285) | `MonthCalendar`, `CalendarDot` | le mois en pastilles : mangue = compté, gris = activité calme, anneau mangue = aujourd'hui, pointillés = prévu, petit point = repos à venir, anneau gris = rien de fait (repos ou séance pas faite, sans reproche), anneau blanc = jour choisi |
| | `CurveCard` | ce que la courbe raconte (`CurveStory`), puis la courbe ; un point touché montre sa séance |
| | `TrendLine` | courbe épaisse noire sur la mangue, un point par séance, dessinée d'un trait (immobile si « Réduire les animations ») |
| | `HeartCurveView` | le cœur d'une séance : le plus haut en chiffre, repères ronds à droite, minutes dessous ; toucher la courbe lit un autre moment |
| | `CompareRow` | un chiffre avant → après |
| | `DoneItemCard`, `OpenDayCard` | séance faite en mangue ; repos, prévu ou pas fait en simple contour |
| | `Flame`, `CoachMark`, `BubbleShape` | semaine active ou parfaite ; la bulle du coach (la même que l'icône, toujours `Theme.coachBubble`) ; la forme de ses messages |
| | `IntensityBars`, `DayDot`, `WizardProgress` | niveau, jour de la semaine, héros de l'accueil, avancement |

**À unifier (lots suivants, avec maquette, car le rendu change)** : les trois barres de progression (→ `ProgressBar`), les bandeaux
(→ `Notice` avec icône et titre), l'étiquette de `RadioRow` et `Chip` (→ une seule étiquette), `EyebrowLabelStyle`.

### Garde-fou automatique

`scripts/check-design.py` liste les valeurs tapées à la main dans les vues (couleurs, tailles et styles de
texte, graisses très grasses, rayons, marges, espaces, hauteurs, matières). La compilation l'affiche dans
son journal (`ci-logs`). Pour l'instant c'est un **avertissement** ; il deviendra **bloquant** quand
chaque écran sera passé aux jetons. Exception ponctuelle et justifiée : `// design-ok: raison` en fin de ligne.

## Format d'une maquette (avant de coder)

Pour chaque écran :

- **But** : ce que l'utilisateur vient faire ici, en une phrase.
- **Contenu** : les éléments dans l'ordre, de haut en bas, avec leur taille relative.
- **Action principale** : une seule.
- **Actions secondaires** : où elles se trouvent.
- **États** : vide, en cours, erreur, terminé.
- **Petit écran** : ce qui change sur montre 41 mm ou petit iPhone.

La maquette part du design système « Coach » (canevas avec ses jetons installés), jamais
d'un dessin à l'œil.

## Checklist de relecture

- Comprend-on quoi faire en 2 secondes ?
- Une seule action principale visible ?
- Texte tronqué ou trop petit ? Et avec les grandes tailles de texte ?
- Peut-on retirer un mot ? Un titre passe-t-il sur deux lignes ?
- Alignements et espacements cohérents avec les autres écrans ?
- Chaque couleur vient-elle de `Theme` et a-t-elle un sens ?
- Est-ce que ça fait sportif, ou générique ?
- Est-ce que ça ressemble à une app Apple soignée, ou à un prototype ?
- Sur la montre : utilisable en pleine course ?
- Que retirerait-on si on ne pouvait garder que la moitié ?

## Sources

- [Designing for watchOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos) — Apple
- [Designing for iOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios) — Apple
- [Layout](https://developer.apple.com/design/human-interface-guidelines/layout) — Apple
- [platform-design-skills](https://github.com/ehmo/platform-design-skills) — skills `ios` et `watchos` (licence MIT)
- [SwiftUI Pro](https://github.com/twostraws/SwiftUI-Agent-Skill) — skill `swiftui-pro` de Paul Hudson (licence MIT)
- [Audits d'accessibilité](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app) — Apple
