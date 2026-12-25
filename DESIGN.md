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
   « Design système » : jetons, `Eyebrow`, `.card()`, `CollapsibleCard`, styles de boutons). Un élément visuel utilisé à deux endroits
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

## Identité visuelle : « nouvelle ambiance » (validée le 20/11/2026, #40)

Direction : **sportif, mais calme**. Inspirée des apps de suivi de données : un gros chiffre qui
se lit en une seconde, quelques petits chiffres, presque plus de bordures. Référence visuelle :
le canevas « Coach — nouvelle ambiance ». Valeurs dans `Shared/Theme.swift`.

### Un seul héros par écran
- Un seul élément gros sur l'écran : le **héros** (76 pt, semi-gras, `Font.hero`). Tout le reste
  est plus petit et plus discret.
- **Dégradé citron vert → turquoise (`Theme.heroGradient`) réservé à la progression** : accueil
  (séances faites de la semaine). Sur une séance, le héros (la durée) est en blanc.

### Couleurs
- Fond presque noir `Theme.bg` #06080B.
- **Une seule carte pleine** par écran (`Theme.card` #11151B, rayon 24, **sans bordure**) : l'action
  du moment. Le reste en **lignes simples** séparées par `Theme.separator`, avec un chevron `RowChevron` (`Theme.chevron` #64707F, au moins 3:1 sur les fonds).
- `Theme.card2` #1A2029 : tuile dans une carte, bouton sélectionné. `Theme.line` #2A313C : contour
  d'un bouton discret, tiret d'un jour de repos.
- Texte : `Theme.text` pour l'essentiel, `Theme.muted` pour le secondaire et les petits titres.
- Accents, chacun avec **un sens fixe**, utilisés **pour les données** (pastilles, barres, points,
  étiquette du type de séance) plutôt que pour la décoration :
  - citron vert `Theme.accent` #C6F432 : action principale, aujourd'hui, progression, circuits ;
  - turquoise `Theme.teal` #2DD4BF : renforcement ;
  - orange `Theme.warm` #FF7A45 : course, intensité.
- Texte sur fond citron vert : `Theme.accentDark`. Icône sur une pastille pleine : `Theme.onTint`.

### Typographie : 5 tailles, pas une de plus
Police **Outfit** partout, via `Font.coach(...)` (`Shared/Typography.swift`). Le très gras disparaît.

| Rôle | Taille | Graisse | Dans le code |
|---|---|---|---|
| Héros | 76 (montre : 44) | semi-gras | `Font.hero` |
| Titre d'écran | 30 | semi-gras | `Font.screenTitle` |
| Chiffre, titre de carte | 22 | semi-gras | `Font.number` (+ unité grise `Font.unit`) |
| Texte | 17 | moyen | `Font.text` |
| Étiquette | 12, capitales, gris | semi-gras | `Eyebrow` (`Font.label`) |

Le texte secondaire gris sous un titre utilise `Font.detail` (15, normal). Boutons : 17 gras.
Toutes ces tailles suivent Dynamic Type, sauf le héros (taille fixe, comme les chronos de la montre).

### Formes et espaces
Les mesures sont des jetons (`Shared/DesignTokens.swift`) : voir « Design système » plus bas.
- Marges latérales 20 (`Theme.screenMargin`), 24 entre les blocs (`Theme.blockSpacing`, choix du propriétaire, #76).
- Bouton principal : plein citron vert, 52 de haut, rayon 16 (`.coachPrimary()`).
- Bouton discret : contour gris, texte blanc, 44 de haut (`.coachQuiet()`).
- Lignes de liste : 52 de haut (`Theme.rowHeight`).

### Règles du thème
- Jamais de couleur en dur dans une vue : l'ajouter à `Theme` si elle manque.
- Sur un même écran : un accent dominant, deux au maximum (hors couleurs des types de séance
  dans les données).
- La couleur s'accompagne toujours d'une icône (`Theme.icon(for:)`) ou d'un mot.
- Tailles de texte via l'échelle ci-dessus. Jamais de `.system(...)` pour du texte (les icônes
  SF Symbols, si). Seuls le héros et les très grands chiffres de la montre (40 pt et plus) ont
  une taille fixe. `Font.display` (ancien style très gras) disparaît au fil de la migration.
- Vérifier le contraste de chaque couleur de texte sur son fond (4,5:1 minimum).
- Icônes : SF Symbols, même graisse sur un écran.
- Pas de graphique pour l'instant (la future page Suivi, #2, pourra en avoir).

### Montre
La montre garde ses tailles de chronos (`Theme.watch…`) jusqu'à son lot : même ambiance, un
chiffre géant ; pendant l'effort, fond teinté et chiffre de la couleur du type ; pendant le
repos et « Prêt ? », chiffre blanc sur fond carte.

### Encore ouvert
- Sombre uniquement, ou aussi un mode clair ?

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
- **Couleur plein écran** (teinte du type de séance) pour signaler l'état d'un coup d'œil :
  effort, repos, terminé.
- Retour haptique aux transitions (début, fin de série, fin de repos).
- Vérifier l'affichage permanent (luminosité réduite, `isLuminanceReduced`).
- **Pas d'explications sur la montre** (pas de « Comment faire ? ») : elles restent sur l'iPhone.
- **Commandes sur une page à part** (pause, passer, +30 s, terminer, FC, durée) : on y arrive en
  glissant vers la droite, comme dans l'app Exercice. Les écrans d'effort et de repos n'ont pas
  d'autre bouton que l'action de l'étape (« Série faite »).
- **Lancer depuis l'iPhone** : « Démarrer » (un seul gros bouton, sans texte autour ; même libellé sur l'accueil et sur la séance)
  ouvre Coach sur la montre et la séance y démarre aussitôt, sans second « Commencer » (choix du
  propriétaire, 18/11/2026). Exception : une course s'ouvre prête, l'app Exercice demande son départ.
- Doit rester utilisable en courant, en sueur, avec des doigts mouillés.
- **Séance guidée : la montre et l'iPhone ensemble** (choix du propriétaire, maquette « détail de séance et
  séance guidée ») : une seule séance, deux écrans. La montre reste le « cerveau » (chrono, vibrations,
  fréquence cardiaque, enregistrement Santé) ; l'iPhone posé au sol affiche la même séance en grand
  (visuel animé, nom, chrono, exercice suivant pendant le repos). Pause, précédent et suivant agissent sur
  la même séance, des deux côtés. **Sans montre**, l'iPhone mène la séance seul, avec les mêmes écrans.
  **Temps écoulé (#187)** : sous « Tour 2 sur 4 » en haut de l'iPhone, une ligne discrète « 12:34 · reste 18 min » (renfo en
  séries : « 12:34 depuis le début », la fin dépend de toi). Les pauses ne comptent pas, comme sur la page de commandes de la montre.

## iPhone

- **Détail de séance (maquette validée)** : circuit = « N tours » + durée, « 1 tour = X exercices · Y min »,
  puis une **grille de grandes vignettes** (pose clé du personnage animé, **durée en petite pastille, en haut à droite de l'image**
  en mots : « 2 min », « 3 × 10 », nom dessous sur 2 lignes au plus), sans numéro. La durée reste dans la
  vignette : en dessous du nom, on ne savait plus à quel exercice elle allait (retour du propriétaire).
  Toucher une vignette ouvre « Comment faire ? ».
  **Contenu différent à chaque tour** (#157, maquette « détail de séance : chaque tour ») : une ligne dépliable
  par tour (`CircuitRounds`), toutes fermées par défaut : « Tour 2 », dessous les 3 premiers exercices + « +N »
  sur une ligne, la durée du tour à droite (sous le titre en très grand texte), `RowChevron` ; ouverte, la même
  grille de vignettes. Tours identiques : une seule grille, comme avant.
- **« Comment faire ? »** : animation lente par défaut, rien ne bouge dans la mise en page pendant qu'elle
  tourne (pas de légende qui change de hauteur).
- **Visuels des exercices** : nos personnages animés (`Shared/ExerciseAnimation.swift`), un seul style
  pour toute l'app. Pas de photos ni de vidéos (droits, poids de l'app, vie privée du dépôt public).

- **Accueil (version pastilles, #40)** : de haut en bas, « Semaine x sur y · dates » et le titre
  « Cette semaine » avec le bouton ••• ; le héros « séances faites / prévues » ; la semaine en
  **7 pastilles** (pleine = faite, contour = prévue, tiret = repos, anneau citron vert = aujourd'hui,
  icône du type dans la pastille ; toucher une pastille ouvre la séance) ; **la carte du jour**,
  qui change selon le jour (à faire → « Démarrer » ; faite → ses chiffres et « Voir le détail » ;
  repos → « Jour de repos », la prochaine séance, « Générer » et « Séance libre ») ; puis « À venir » en
  lignes simples. Objectifs et consignes viennent ensuite, repliés. Pas de graphique sur l'accueil.
- **Semaines suivantes (#164, maquette validée le 05/12/2026)** : l'en-tête, le héros et les pastilles se
  font glisser, une page par semaine (cette semaine + 2 suivantes, sans dépasser la fin du plan), avec un
  indicateur de page dessous. Semaine à venir : « Semaine prochaine · dates » en gris, « Semaine n sur N »
  en titre, « Aujourd'hui » en texte pour revenir, héros blanc « n séances prévues » (le dégradé reste à
  la progression), puis la carte du jour choisi ; pas de liste en double. VoiceOver : actions « Semaine
  suivante / précédente » et annonce de la semaine. La section repliée des autres semaines est retirée.
- **Générer une séance (#159, même maquette)** : tout jour sans séance, aujourd'hui ou à venir, propose
  « Générer » (« Séance libre » seulement aujourd'hui). Feuille « Nouvelle séance » : en haut, l'avis du
  coach dans une `CoachTile` (« Mieux vaut te reposer », « Plutôt une séance facile » ou « C'est bon, tu peux
  t'entraîner » + pourquoi),
  qui n'est jamais bloquant (retour du 12/12/2026) ; puis 4 tuiles d'activité
  (`ActivityTile`), durée Auto / 30 / 45 (`SegmentedChoice`), puis la séance proposée avec « Ajouter au
  <jour> » et « Autre proposition ». Une séance générée se retire par appui long › « Retirer du plan »
  (pas pendant qu'elle est en cours). Sous l'accueil, « Semaines passées » repliée garde l'accès aux semaines
  finies (marquer non faite, reprogrammer).
- **Titres d'écran courts, sur une seule ligne** même sur un iPhone de 375 pt (« Ton objectif »,
  pas « Quel est ton objectif ? ») : la question va dans le texte gris dessous (retour du propriétaire, #45).
- **Choix en onglets : composant `SegmentedChoice`**, jamais le `Picker` segmenté natif (style par défaut
  d'Apple, pas celui de Coach) : cadre gris fin, option choisie sur fond `Theme.card2`, **contour citron vert**
  (`Theme.selectionStroke`) et texte blanc semi-gras, comme un jour choisi (#45). Le fond seul ne suffit pas :
  `card2` sur une ligne de formulaire grise = 1,04:1, invisible (#74). Un choix qui dépend d'un autre
  (« Genre de course » sous « Course ») vient juste en dessous, avec son petit titre gris (`Font.detail`) ;
  jamais un 4e onglet qui ne tiendrait pas sur 375 pt (#73).
- **Tuiles de jour à choisir** (`DayTile`, « Déplacer à un jour libre » et « Pas dispo un jour ») : discrètes (contour `Theme.line`, texte blanc),
  jamais en citron vert plein, réservé à l'action principale. Jour d'entraînement = petit point citron vert
  sous le chiffre, et « Jour d'entraînement » dit à VoiceOver (pas de couleur seule, #73).
- **Jours de la semaine en 2 lettres** (Lu, Ma, Me…) dans les grilles de 7 : pas de coche ni d'abréviation
  de 3 lettres, qui ne tiennent pas. Jour choisi = fond `Theme.card2`, contour citron vert, texte gras (#45).
- **Interrupteurs : style `.toggleStyle(.coach)`** (`Coach/CoachControls.swift`), jamais le `Toggle` natif
  vert : capsule `Theme.card2`, contour gris (`Theme.controlStroke`) à l'arrêt, contour et pastille citron
  vert avec une coche quand c'est activé — l'état se lit sans la couleur (option A, retour du propriétaire, #45).
- **Plusieurs choix possibles : case à cocher `CoachCheckbox`** (carré arrondi, coche citron vert), pas un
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
  et gris, jamais citron vert : il reste pour le choix et « Continuer »), `tag` (« Conseillé », étiquette au
  contour gris) et `note` (garde-fou sous le choix, icône grise). En très grand texte, les barres passent
  sous le titre.
- **Changer un plan en cours (#46, #122, #123)** : écran Plan › « Réglages du plan » et onglet Réglages › « Mon plan »,
  lignes « Jours » (« Lu Ma Je Sa », « Tous les jours ») et « Intensité » (`PlanSettingsRows`, `PlanLine`). Chaque ligne
  ouvre une feuille `PlanChangeSheet` (Annuler, titre, « Appliquer » en bas) : `TrainingDaysSheet` (pastilles `DayGrid`)
  ou `IntensitySheet` (`RadioRow`, étiquette « Actuel »). Une `InfoLine` dit le résultat (« 5 séances par semaine, dès
  aujourd'hui… ») ou, en orange, ce qui bloque. Effet dès aujourd'hui : pas d'état « prévu ». Niveau impossible :
  `RadioRow(enabled: false)`, rond, titre et barres atténués (`Theme.unavailableOpacity`), la raison à la place de la
  description. `DayGrid` : espace de 4 entre les pastilles (44 pt de large sur petit iPhone).
- **Pas dispo un jour (#232)** : menu ••• › « Pas dispo un jour », ou « Pas dispo ce jour-là » sur la carte d'un jour à
  venir. Feuille `DayOffSheet` (cadre `PlanChangeSheet`) : jours (`DayTiles`, contour citron vert = choisi, point = séance
  prévue), raison (`SegmentedChoice`), et une ligne par séance qui change. Le jour libéré garde un tiret ; sa carte dit
  « pas dispo » ou « autre sport », ce qui a bougé, et « Reprendre le plan prévu ».
- **Mini-séance d'un jour de repos (#205)** : une `CoachTile` dans la carte « Jour de repos » (« Mini-séance facultative · 7 min »),
  bouton discret, jamais citron vert : le repos reste la proposition normale. Feuille `RestDayMiniSheet` : `ExerciseGrid`,
  « Commencer », séance guidée habituelle, puis « C'était comment ? » (`SegmentedChoice` Facile / Bien / Dur), « Une gêne ? »
  (`SelectChip`) et, en bas, « Retirer cette mini-séance » en rouge avec confirmation. « Plus tard » ramène à l'accueil.
- **« Pourquoi ? » (#170)** : sur le détail d'une séance changée par le coach, sous l'étiquette du changement, un lien citron vert
  « Pourquoi ? ». Feuille `CoachWhySheet` : la raison (`.number`), ce qui a changé, « Tes chiffres » (valeur puis libellé gris),
  « La règle », puis « Comment le coach décide » (aussi dans Réglages). Rien n'est ajouté sur l'accueil. Une raison inconnue :
  pas de lien, l'écran n'invente rien.
- **Modifier le plan (#46, maquette « Coach — modifier le plan (#46) », validée le 12/12/2026)** : page `PlanEditView`,
  ouverte par une seule ligne « Modifier le plan » (sous-titre : l'objectif) sur l'écran Plan et dans Réglages › Mon plan.
  Titre `.screenTitle`, puis 3 blocs de `PlanLine` sans petits titres : Disciplines (icônes des types), Intensité,
  Matériel (« Maison 2 · Salle 5 ») ; Jours, Jours de salle (si renfo en salle ou martial cross), Durée des séances ;
  Recalculer le plan. « Mes objectifs » viendra en tête avec #177. Plan terminé : lignes atténuées « Plan terminé ».
  Les feuilles Disciplines, Matériel, Durée et Jours de salle (`DraftPlanSheet`) reprennent les étapes de l'assistant
  (`DisciplinesStep` sans « discipline principale », `EquipmentStep`, `SessionDurationFields`, `DayGrid`) dans le même
  `PlanChangeSheet` : `InfoLine` qui chiffre l'effet, ou en orange ce qui bloque.
- **Recalculer le plan (#191, maquette « Coach — recalculer le plan (#191) », validée le 11/12/2026)** : dernière ligne
  de « Modifier le plan », étiquette `OutlineTag` « Nouveau » quand le coach a changé depuis le dernier
  calcul, atténuée avec « Plan terminé » à la fin du plan. Feuille `RecalcPlanSheet` (même `PlanChangeSheet`) :
  « Ce qui change » + « N séances sur M à venir » (`.number`), 3 lignes de séance (icône et couleur du type, titre,
  date, changement en gris) puis « N autres séances » dépliable, `InfoLine` en bas (« À partir de lundi prochain… »). Chargement seulement après
  0,4 s. Déjà à jour : « Rien à changer », « Appliquer » grisé. Après « Appliquer » : la feuille se ferme sans
  message, avec un retour haptique de réussite.
  Après une mise à jour de l'app, le plan suit tout seul (demande du propriétaire, 23/12/2026) : pas de feuille,
  l'alerte « Coach » habituelle dit combien de séances changent et à partir de quand.
- **Séance test (#168, lot 3, maquette « Coach — séances test (#168) », validée le 13/12/2026)** : carte du jour
  « Aujourd'hui · Test », déroulé sur une ligne (« 15′ + 3 km à fond + 10′ »), tuile `card2` du record à battre
  (trophée, temps `.number`, allure `.unit`) avant « Démarrer ». Le test de course se lance dans l'app Exercice,
  comme les autres courses. Résultat dans une feuille `RunTestResultSheet` qui s'ouvre seule quand le temps est lu :
  héros blanc (pas de dégradé), allure, étiquette record (trophée, « −24 s », contour citron vert) ou `OutlineTag`
  « +9 s » (jamais de rouge), « Tes tests » en une ligne de temps (pas de graphique), « Ce que le coach ajuste »
  en lignes (valeur sous le libellé en très grand texte), « Terminer ». Séance test faite : « Voir ton résultat »,
  ou « Saisir ton temps » si Santé ne le donne pas. Écart à la maquette : pas de bouton « Reporter » sur la carte
  (le déplacement d'une séance existe déjà dans son détail) ; la montée test des escaliers vient dans un lot suivant.
- **Accordéon** : les options d'une ligne cochée (pastilles de variantes, jour et heure du cours) se déplient
  sous la ligne (fondu + glissement vers le bas) et se replient quand on décoche ; simple fondu si
  « Réduire les animations » est activé.
- Action principale en bas de l'écran ou dans la carte, à portée de pouce.
- Le contenu principal se voit sans zoom ni défilement horizontal.
- Espacements en multiples de 8 pt, réguliers d'un écran à l'autre ; marges latérales 16 à 20 pt.
- Notes repliées par défaut (`Collapsible`) : la première ligne sert d'aperçu.
- Actions secondaires (Adapter, Sans matériel, Échanger des jours) regroupées dans un `Menu`,
  pas une rangée de boutons.
- Prévoir les états : vide (aucun plan), chargement, erreur (import JSON invalide), terminé.
- Dynamic Type testé à la plus grande taille, pas seulement par défaut.
- **Barre d'onglets maison `CoachTabBar`** (#64, maquette « Coach — barre d'onglets et boutons du haut »,
  validée par le propriétaire le 23/11/2026) : fond `Theme.bg`, trait `Theme.line` en haut, sans verre ni
  capsule, toujours visible. Onglet choisi = petit trait citron vert collé en haut + icône et libellé citron
  vert, libellé semi-gras ; les autres en `Theme.muted`. Appuyé : pastille `Theme.card2`. Libellés de taille
  fixe, visionneuse de grand contenu à l'appui long. Fondu au-dessus de la barre. Retoucher « Plan » ramène
  à l'accueil, puis en haut de la page, sans rien effacer (`tabReselect`).
  La `TabView` native reste dessous (état des onglets), seule sa barre est masquée (`.coachTabBar(_:)`).
- **Boutons du haut sans bulle** (#64) : texte (17) ou icône (`BarIcon`, cible 44) posés sur le fond, en
  blanc ; retour = « ‹ Plan » ; la validation d'une feuille en citron vert semi-gras, grise si inactive ;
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
| Rayons | 8 · 12 · 16 · 24 | `Radius.xs` (étiquette, case) · `s` (tuile, option d'onglets) · `m` (bouton, champ, choix, bloc compact) · `card` (toutes les cartes, carte du jour comprise) |
| Marges de carte | 16 (carte), 12 (tuile, bloc compact) | `Theme.cardPadding`, `Theme.tilePadding` |
| Hauteurs | 44 · 52 · 64 | `Theme.minTap`, `Theme.primaryButtonHeight` / `rowHeight`, `Theme.largeButtonHeight` |
| Texte | voir « Typographie » | `Font.hero`, `.screenTitle`, `.number`, `.text`, `.detail`, `.unit`, `.label` |
| Couleurs | voir « Couleurs » | `Theme.…` |

- **Rayons concentriques** : un élément collé au bord d'une carte ou d'un cadre (écart de 8 au plus) a un
  rayon = rayon du cadre − marge. Exemple : `SegmentedChoice`, cadre 16, marge 4, option 12. Un bouton
  posé dans une carte garde son propre rayon (16).
- **Désactivé** : jamais une simple transparence. Un bouton indisponible = fond `card2`, texte `muted` lisible (#45,
  confirmé par le propriétaire le 24/11/2026 : « la lisibilité est clé ») :
  `.buttonStyle(.coachPrimary(enabled: false))` **et** `.disabled(true)`. Un bouton bloqué le temps d'un envoi
  garde son aspect actif (`enabled: true`) et montre un chargement.
- **Appuyé** : les boutons s'enfoncent (`Theme.buttonPressedScale` / `buttonPressedOpacity`) ; les boutons du
  haut s'atténuent (`Theme.pressedOpacity`).

### Composants (catalogue)

| Famille | Composant | Quand l'utiliser |
|---|---|---|
| Boutons iPhone | `.buttonStyle(.coachPrimary())` | l'action principale, une seule par écran (« Démarrer » aussi, taille normale, #101) ; `compact: true` dans une ligne |
| | `.buttonStyle(.coachQuiet())` | toute autre action visible (« Voir le détail », « Séance libre ») |
| | `.buttonStyle(.coachPressable)` | une carte, une ligne ou une pastille qui se touche, sans habillage |
| | `primaryActionStyle()` / `quietActionStyle()` | seulement l'étiquette d'un `Menu` (qui n'accepte pas de style de bouton) |
| | `BusyButton`, `StartOnWatchButton`, `BarIcon`, `DestructiveButton` | chargement, lancer sur la montre, bouton du haut, action destructive |
| Boutons montre | `.coachPrimary`, `.coachQuiet`, `.coachDestructive`, `.coachDashed` | mêmes rôles que sur l'iPhone, tailles de la montre |
| Choix | `SegmentedChoice` | 2 ou 3 options exclusives en onglets (exception : 4 durées dans « Adapter », #1, avec `details` pour « Prévue ») |
| | `RadioRow` | choix unique avec explication (rond) |
| | `CoachCheckbox` | plusieurs choix possibles (carré) |
| | `SelectChip` | pastille à choisir dans un groupe |
| | `Toggle` + `.toggleStyle(.coach)` | activer / désactiver |
| | `TrainingDaysPicker`, `EffortPicker`, `DurationPicker` | jours, ressenti, durée |
| Conteneurs | `.card()` | une carte : marge 16, rayon 24 (la carte du jour, un bandeau, une section) |
| | `.block()` | bloc compact d'une liste sur le fond de l'écran : étape du déroulé, exercice, statistique, consigne (marge 12, rayon 16) |
| | `.card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)` | tuile dans une carte |
| | `CollapsibleCard`, `BottomBar` | contenu replié, barre d'action fixée en bas |
| | `.selectableStyle(isOn:)`, `.fieldStyle()` | fond d'un choix, champ de saisie |
| Lignes | `PlanLine`, `SessionRow`, `ExtraActivityLine` | une ligne de liste de 52, séparateur et chevron |
| | `RowChevron`, `.disclosureGroupStyle(RowDisclosureStyle())` | le chevron de toutes les lignes (vers le bas une fois déplié), une ligne dépliable au même style |
| Données | `Eyebrow` | petit titre en capitales grises |
| | `StatValue` | chiffre + unité + libellé |
| | `Chip` | étiquette (muscles, niveau) ; muscles d'un étirement : `Chip` neutre (sans `hot`) sous le titre « Muscles étirés » (#222) |
| | `ProgressRow` | ligne sans action de « Mes progrès » : icône, titre, valeur (#220) |
| | `IntensityBars`, `DayDot`, `WeekHero`, `WizardProgress` | niveau, jour de la semaine, héros de l'accueil, avancement |

**À unifier (lots suivants, avec maquette, car le rendu change)** : `secondaryActionStyle` et
`quietActionStyle(color: Theme.accent)` (un 2e citron vert à côté de l'action principale), `missedStyle`,
le bouton fait à la main d'`OffDaysBanner`, le choix Lent / Normal / Rapide et l'interrupteur « Muscles
sollicités » de la fiche exercice, les trois barres de progression (→ `ProgressBar`), les bandeaux
(→ `Notice` avec icône et titre), l'étiquette de `RadioRow` et `Chip` (→ une seule étiquette), `EyebrowLabelStyle`.

### Garde-fou automatique

`scripts/check-design.py` liste les valeurs tapées à la main dans les vues (couleurs, tailles et styles de
texte, graisses très grasses, rayons, marges, espaces, hauteurs, matières). La compilation l'affiche dans
son journal (`ci-logs`). Pour l'instant c'est un **avertissement** ; il deviendra **bloquant** quand
chaque écran sera passé aux jetons. Exception ponctuelle et justifiée : `// design-ok: raison` en fin de ligne.

### Migration écran par écran

La montre et la typographie des écrans pas encore passés à la nouvelle ambiance (détail de séance, fiche
exercice, jours d'entraînement, écran de fin de la montre) changent visiblement : un lot par écran, avec
maquette avant / après, comme tout écran.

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
