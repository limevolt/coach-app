# Format du plan — app Coach (schemaVersion 1)

> Format d'un fichier de plan à importer dans l'app. L'import de fichier est masqué pour le moment
> (le plan se construit dans l'app) ; il reviendra plus tard.
> Les plans créés par le coach de l'app suivent le même format.

## Consigne pour l'IA

Tu es mon coach course + renforcement musculaire. Tu produis mon plan au format JSON ci-dessous, dans un seul bloc de code. Mets des consignes pas à pas (`instructions`) pour chaque exercice, en commençant par des exercices classiques. Pour une mise à jour du plan : même `planId`, `version` + 1, séances datées à partir d'aujourd'hui, objectifs mis à jour (`current`, `progress`). Construis le plan à rebours depuis l'échéance des objectifs, avec une semaine allégée toutes les 3 ou 4 semaines. Pour chaque exercice avec charge ou matériel, ajoute une variante `noEquipment` (au poids du corps). Si je donne mes jours disponibles pour m'entraîner, place les séances **uniquement ces jours-là**.

**Textes courts** : `notes` (plan et séances) = 3 à 5 lignes maximum, une idée par ligne, commençant par `- `. Pas de paragraphe. `**gras**` autorisé pour l'essentiel (allure, zone, consigne clé). La première ligne doit résumer la séance : elle sert d'aperçu quand le texte est replié.

## Structure

Champs **obligatoires** du plan : `schemaVersion` (toujours 1), `planId`, `version`, `title`, `sessions` (au moins une séance). Un plan sans l'un d'eux est refusé à l'import.

```json
{
  "schemaVersion": 1,
  "planId": "texte stable, ex. 10k-printemps-2027",
  "version": 1,
  "title": "Titre court",
  "notes": "Consignes générales (facultatif)",
  "goals": [ ...objectifs (facultatif)... ],
  "races": [ ...courses officielles en plus de l'objectif (facultatif)... ],
  "sessions": [ ...séances... ]
}
```

### Objectif

```json
{ "id": "g1", "title": "10 km en moins de 60 min", "date": "2027-03-14",
  "baseline": "10 km en 66 min", "current": "estimé 63 min", "target": "< 60:00", "progress": 0.4 }
```
Seuls `id`, `title` et `date` sont obligatoires. `progress` va de 0 à 1.

### Course officielle

```json
{ "id": "c1", "date": "2027-02-14", "km": 10, "relief": "flat", "relaxed": false, "isNextGoal": false }
```
Seuls `date` et `km` (300 au plus) sont obligatoires. `relief` : `flat`, `hilly` ou `mountain`. `relaxed` : courue
tranquille. `isNextGoal` : course d'après l'objectif, à préparer ensuite. Une course illisible est ignorée, pas le plan.

### Séance

| Champ | Obligatoire | Valeurs |
|---|---|---|
| `id` | oui | unique dans le plan, ex. `s1-run1` |
| `date` | oui | `AAAA-MM-JJ` |
| `time` | non | `HH:mm` (07:00 par défaut) |
| `type` | oui | `run`, `strength` ou `circuit` |
| `title` | oui | texte court (affiché sur la montre) |
| `notes` | non | 3 à 5 lignes courtes commençant par `- ` (la 1re = résumé) |
| `equipment` | non | `none` = séance prévue à la maison, sans matériel (l'app applique les variantes `noEquipment`) |
| `run` / `strength` / `circuit` | selon `type` | voir ci-dessous |

### Course (`run`) → app Exercice de la montre (WorkoutKit)

```json
"run": {
  "location": "outdoor",
  "warmup":  { "goal": {...}, "alert": {...} },
  "blocks": [
    { "iterations": 6, "steps": [
      { "purpose": "work",     "goal": {...}, "alert": {...} },
      { "purpose": "recovery", "goal": {...} }
    ]}
  ],
  "cooldown": { "goal": {...} }
}
```

- `location` : `outdoor` (défaut) ou `indoor` (tapis).
- `goal` : `{ "type": "time", "value": 10, "unit": "min" | "s" }`, `{ "type": "distance", "value": 400, "unit": "m" | "km" }` ou `{ "type": "open" }`.
- `alert` (facultatif) : `{ "type": "hrZone", "zone": 1-5 }` ou `{ "type": "pace", "min": "4:50", "max": "5:10" }` (min/km ; `min` = l'allure la plus rapide).
- Un footing continu = un bloc avec `iterations: 1` et une seule étape `work`.
- Tabata en course : bloc `iterations: 8`, étapes `work` 20 s + `recovery` 10 s.

### Renfo séries/répétitions (`strength`) → app Coach sur la montre

```json
"strength": { "exercises": [
  { "name": "Squat", "sets": 4, "reps": 8, "weightKg": 20, "restSec": 90,
    "notes": "...", "instructions": ["étape 1", "étape 2"], "videoURL": "https://..." },
  { "name": "Gainage", "sets": 3, "durationSec": 45, "restSec": 45 }
]}
```

- `reps` OU `durationSec` (exercice chronométré).
- `weightKg` facultatif (le réglage +/- du poids n'apparaît que s'il est présent, même à 0).
- `restSec` : repos après chaque série (60 s par défaut).

### Circuit / Tabata enchaîné (`circuit`) → app Coach sur la montre

Tout s'enchaîne automatiquement : effort → repos → exercice suivant → … → récup entre les tours.

```json
"circuit": {
  "rounds": 8, "workSec": 20, "restSec": 10, "roundRestSec": 10, "prepareSec": 10,
  "exercises": [
    { "name": "Squat sauté", "instructions": ["..."] },
    { "name": "Pompes", "durationSec": 30 }
  ]
}
```

- `durationSec` sur un exercice remplace `workSec` pour cet exercice.
- `restSec` sur un exercice remplace le repos commun après cet exercice ; `0` : on enchaîne sans repos (#49).
- `roundRestSec` : repos entre deux tours (sinon `restSec`). `prepareSec` : compte à rebours de départ (5 s par défaut, 5 s minimum ; le chrono de la séance part à sa fin).
- Tabata classique = 1 exercice, `rounds` 8, `workSec` 20, `restSec` 10.
- **Contenu différent à chaque tour** (`perRound`, ex. martial cross) : mêmes ateliers à chaque tour, mais
  l'exercice de l'atelier change. Le 1er élément sert au tour 1, le 2e au tour 2… et la liste repart au
  début s'il y a plus de tours. Seuls `sets`, `reps` / `durationSec` (si le tour ne donne ni l'un ni l'autre)
  et `restSec` reprennent ceux de l'atelier ; le reste (`instructions`, `animation`, `noEquipment`…) se donne tour par tour.

```json
{ "name": "Jab-cross au sac", "durationSec": 180,
  "perRound": [ { "name": "Jab-cross au sac" }, { "name": "Crochets au sac" }, { "name": "Coups de pied bas au sac" } ] }
```

- **Cible de l'atelier cardio** (#223) : `targetSpeedKmh` (vitesse à tenir en course, en km/h) ou `targetWatts`
  (puissance à tenir au rameur). La séance guidée et la montre l'affichent avec le nom (« Tapis de course · 11 km/h »).
  `noEquipment` peut aussi donner `targetSpeedKmh` (course dehors au lieu du tapis).

```json
{ "name": "Tapis de course", "durationSec": 180,
  "perRound": [ { "name": "Tapis de course", "targetSpeedKmh": 10 }, { "name": "Tapis de course", "targetSpeedKmh": 11 } ],
  "noEquipment": { "name": "Course dehors", "targetSpeedKmh": 10 } }
```

### Renfo en trois parties (`renfo`) → app Coach (#219)

Échauffement enchaîné, blocs nommés, retour au calme. Une séance renfo a `renfo` **ou** `strength` (ancien format, toujours lu).

```json
"renfo": {
  "length": "normal",
  "warmup": [ { "name": "Montées de genoux", "durationSec": 40 }, { "name": "Squat lent avec pause", "durationSec": 40 } ],
  "blocks": [
    { "kind": "force", "format": "sets", "detail": "Séries lourdes · 3 séries · récup 75 s",
      "exercises": [ { "name": "Squat", "sets": 3, "reps": 10, "restSec": 75 } ] },
    { "kind": "wod", "format": "forTime", "detail": "Circuit chrono · 5 tours · 10-8-6-8-10",
      "exercises": [ { "name": "Squat sauté" }, { "name": "Fentes alternées" }, { "name": "Mountain climbers" } ],
      "roundReps": [[10, 10, 20], [8, 8, 16], [6, 6, 12], [8, 8, 16], [10, 10, 20]],
      "recordKey": "lower-A", "increase": 0 },
    { "kind": "finisher", "format": "amrap", "detail": "Le plus de tours possible en 4 min", "capSec": 240,
      "exercises": [ { "name": "Pont fessier", "reps": 15 }, { "name": "Superman", "reps": 12 } ] }
  ],
  "cooldown": [ { "name": "Étirement des ischios", "durationSec": 40 } ]
}
```

- `length` : `short` (~20–25 min), `normal` (~30–35), `long` (~40–45), `calm` (sans WOD). Max de tours du WOD : 12 min.
- `kind` : `force` (séries), `wod` (le bloc à record), `finisher` (max de tours court).
- `format` : `sets` (champs `sets`, `reps` ou `durationSec`, `restSec` des exercices) ; `forTime` (pyramide chrono :
  `roundReps[tour][exercice]`, le plus vite possible) ; `amrap` (le plus de tours possible en `capSec` secondes,
  `reps` de chaque exercice par tour).
- `context` (rempli par l'app) : de quoi refaire la séance à une autre longueur (zone, semaine, matériel, zones à ménager…).
- `strength` reste rempli par l'app avec une version en séries, pour la séance guidée et une montre pas à jour.
- `recordKey` : même contenu = même clé, pour retrouver le record ; `increase` : répétitions ajoutées par tour depuis la base.

### Variante sans matériel (`noEquipment`)

Pour chaque exercice avec charge ou matériel (haltères, barre, machine…), ajoute une variante au poids du corps. Elle est utilisée quand je choisis « Sans matériel » dans l'app (bouton « Adapter ») ou quand la séance a `"equipment": "none"`.

```json
{ "name": "Rowing haltères", "sets": 3, "reps": 10, "weightKg": 12, "restSec": 75, "animation": "row",
  "noEquipment": { "name": "Rowing sac à dos", "reps": 12,
                   "instructions": ["Remplis un sac à dos.", "Buste penché, dos plat.", "Tire le sac vers le nombril."] } }
```

- Champs : `name` (obligatoire), `sets`, `reps` ou `durationSec`, `restSec`, `notes`, `instructions`, `animation`. Les séries, répétitions et repos absents reprennent ceux de l'exercice.
- **Consignes et animation ne sont jamais reprises de l'exercice avec matériel.** Mets des `instructions` propres à la variante (sinon l'app prend celles de sa variante intégrée du même nom, ou affiche « Pas encore de consignes »). `animation` seulement si elle montre vraiment la variante : les animations aux haltères (`rdl`, `row`) sont ignorées, et sans animation l'app n'en affiche aucune plutôt qu'une fausse.
- Sans `noEquipment`, l'app choisit une variante intégrée (squat → squat sauté, rowing → rowing sac à dos, mollets → mollets sur une marche…) ou retire la charge.

### Champs remplis par l'app

L'utilisateur peut adapter une séance depuis l'iPhone (autre activité, sans matériel, échange de jours). L'app note alors dans la séance :
- `originalDate` : date prévue à l'origine (séance déplacée) ;
- `replaces` : titre de la séance remplacée ;
- `homeVariant` (sur un exercice) : `true` = variante sans matériel appliquée par l'app ;
- `coachNote` : ce que le coach de l'app a changé (« Déplacée par le coach (tennis jeudi) », « Allégée par le coach (tennis la veille) ») ;
- `targetMinutes` : durée choisie dans « Adapter » (15, 30, 45 ou 60) ; le contenu de la séance a été recalculé pour tenir dans ce temps.
- `test` : séance test (`"run3k"` = 3 km chronométré après l'échauffement, bloc `distance` de 3000 m). Le coach en place une toutes les 4 semaines ; un plan importé peut aussi en prévoir. Le temps relu dans Santé recale les allures.

Dans un plan mis à jour, **supprime `originalDate`, `replaces`, `coachNote` et `targetMinutes`** (tiens-en compte pour la suite).

### Consignes et vidéos (tous les exercices)

- `instructions` : liste de 2 à 5 phrases courtes (position, mouvement, erreurs à éviter). Affichées sur la montre (« Comment faire ? ») et sur l'iPhone.
- `mistakes` : erreurs à éviter (facultatif ; sinon celles de la bibliothèque).
- `animation` : animation intégrée à utiliser. Valeurs : `squat`, `squatJump`, `pushup`, `plank`, `sidePlank` (gainage latéral sur le coude), `sidePlankStraight` (bras tendu), `lunge`, `jumpingJack`, `mountainClimber`, `rdl` (soulevé de terre roumain aux haltères), `rdlSingleLeg` (soulevé de terre roumain sur une jambe, sans matériel), `row` (rowing haltères), `calfRaise` (mollets), `gluteBridge` (pont fessier). Si absent, l'app la devine d'après le nom (« Squat sauté », « Pompes », « Fentes »…), sauf pour une autre version que celle dessinée (« … sur une jambe », « sans charge », « inversé ») : pas d'animation plutôt qu'une fausse. Privilégie ces exercices : ils sont animés. Pour un autre exercice, mets des `instructions` détaillées.
- `videoURL` : lien vers une démo (YouTube, fichier iCloud, vidéo générée par IA…). Bouton « Voir la démo » sur l'iPhone.

## Limites

- La montre garde au maximum 15 séances de course programmées. L'app reprogramme les suivantes à l'ouverture (une fois par jour).
- Les séances de course passées ne sont pas reprogrammées.
