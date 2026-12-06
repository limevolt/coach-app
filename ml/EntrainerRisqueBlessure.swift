// EntrainerRisqueBlessure.swift — premier modèle appris du coach (issue #166).
// Lancé sur le Mac par « ml/Entrainer le coach.command » ; jamais compilé dans l'app.
//
// Entrée : le fichier « week_approach_maskedID_timeseries.csv » du jeu de données public
//          de Lövdal, den Hartigh et Azzopardi (2021), DataverseNL, doi:10.34894/UWU9PV, licence CC0.
// Sortie : 5 petits modèles Core ML dont on fait la moyenne. Ils donnent un score de risque de
//          blessure (vers 0 = faible, vers 1 = élevé ; à borner dans [0 ; 1] avant usage)
//          à partir de la charge des trois dernières semaines.
//
// Version 2 : on suit la méthode de l'étude d'origine.
// - Chaque mesure est comparée aux habitudes de l'athlète : écart à sa moyenne sur ses semaines
//   PASSÉES uniquement, divisé par l'écart type de ces semaines. C'est « plus que d'habitude pour
//   toi » qui compte, pas le nombre brut de km. La référence n'utilise ni les blessures ni le futur :
//   c'est exactement ce que l'app pourra calculer avec l'historique de l'utilisateur, et la
//   vérification mesure donc les conditions réelles. Les premières semaines d'un athlète (moins de
//   `historiqueMinimum`) servent seulement de référence.
//   (L'étude prenait les semaines sans blessure de toute la carrière : plus fidèle à l'article, mais
//   les réponses à deviner et le futur influencent alors les entrées.)
// - On ajoute le rapport des km d'une semaine à l'autre (colonnes « rel total kms week … » du jeu
//   de données ; à défaut, la différence en km).
// - Les blessures sont rares (environ 1 semaine sur 75) : chaque modèle apprend sur autant de
//   semaines avec blessure que sans (tirées au hasard), et on fait la moyenne de 5 modèles.
// - Vérification en 5 tours : chaque athlète est mis de côté une fois.
// - Deux variantes comparées : « mesures Coach » (ce que l'app sait calculer) et « toutes les
//   mesures » (dont la récupération et la réussite ressenties, que l'app ne demande pas encore).

import Foundation
import TabularData
import CreateML

// MARK: - Réglages

/// Mesures que Coach sait ou pourra calculer : colonne du jeu de données → nom de l'entrée du modèle.
/// `kmIntenses` et `seancesDures` demandent la FC par zone, pas encore lue par l'app (voir ml/README.md).
let mesuresCoach: [(source: String, nom: String)] = [
    ("nr. sessions", "seances"),
    ("nr. rest days", "joursRepos"),
    ("total kms", "km"),
    ("max km one day", "kmMaxJour"),
    ("total km Z3-Z4-Z5-T1-T2", "kmIntenses"),
    ("nr. tough sessions (effort in Z5, T1 or T2)", "seancesDures"),
    ("nr. strength trainings", "seancesRenfo"),
    ("total hours alternative training", "heuresAutresSports"),
    ("avg exertion", "effortMoyen"),
    ("max exertion", "effortMax"),
]
/// Les trois semaines du jeu de données : sans suffixe, puis « .1 » et « .2 ».
let semaines = ["", ".1", ".2"]
let nbTours = 5
let nbModeles = 5
let tailleEchantillon = 2048
/// Nombre de semaines passées nécessaires avant de calculer un score.
let historiqueMinimum = 8
let parametres = MLBoostedTreeRegressor.ModelParameters(validation: .none, maxDepth: 4, maxIterations: 150,
                                                        stepSize: 0.1, rowSubsample: 0.8)

// MARK: - Outils

func stop(_ message: String) -> Never {
    print("\n❌ " + message)
    exit(1)
}

/// Compare les noms de colonnes sans tenir compte des majuscules, espaces et ponctuation.
func cle(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

func enDouble(_ v: Any?) -> Double? {
    switch v {
    case let d as Double: return d.isNaN ? nil : d
    case let i as Int: return Double(i)
    case let f as Float: return f.isNaN ? nil : Double(f)
    case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
    default: return nil
    }
}

/// Aire sous la courbe ROC : 0,5 = hasard, 1 = parfait.
func aireROC(scores: [Double], blesse: [Bool]) -> Double {
    let paires = zip(scores, blesse).sorted { $0.0 < $1.0 }
    let positifs = Double(blesse.filter { $0 }.count)
    let negatifs = Double(blesse.count) - positifs
    guard positifs > 0, negatifs > 0 else { return .nan }
    var sommeRangs = 0.0
    var i = 0
    while i < paires.count {
        var j = i
        while j + 1 < paires.count && paires[j + 1].0 == paires[i].0 { j += 1 }
        let rangMoyen = Double(i + j) / 2 + 1
        for k in i...j where paires[k].1 { sommeRangs += rangMoyen }
        i = j + 1
    }
    return (sommeRangs - positifs * (positifs + 1) / 2) / (positifs * negatifs)
}

/// Hasard reproductible : le même fichier donne toujours le même résultat.
struct Hasard: RandomNumberGenerator {
    var etat: UInt64
    mutating func next() -> UInt64 {
        etat &+= 0x9E37_79B9_7F4A_7C15
        var z = etat
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - 1. Lecture

let args = CommandLine.arguments
guard args.count >= 3 else { stop("Usage : swift EntrainerRisqueBlessure.swift <fichier.csv> <dossier des modèles>") }
let csvURL = URL(fileURLWithPath: args[1])
let dossierSortie = URL(fileURLWithPath: args[2], isDirectory: true)

print("1/5 Lecture de \(csvURL.lastPathComponent)…")
let brut: DataFrame
do { brut = try DataFrame(contentsOfCSVFile: csvURL) } catch { stop("Lecture impossible : \(error)") }

let colonnesParCle = Dictionary(brut.columns.map { (cle($0.name), $0.name) }, uniquingKeysWith: { a, _ in a })
func colonne(_ nom: String) -> String {
    guard let vrai = colonnesParCle[cle(nom)] else {
        stop("Colonne « \(nom) » introuvable. Colonnes présentes :\n" + brut.columns.map(\.name).joined(separator: "\n"))
    }
    return vrai
}
let colAthlete = colonne("Athlete ID")
let colBlessure = colonne("injury")

var lignesValides: [Int] = []
var athletes: [Int] = []
var blessures: [Double] = []
for ligne in 0..<brut.rows.count {
    guard let id = enDouble(brut[colAthlete][ligne]), let b = enDouble(brut[colBlessure][ligne]) else { continue }
    lignesValides.append(ligne)
    athletes.append(Int(id))
    blessures.append(b > 0 ? 1 : 0)
}
let n = lignesValides.count

/// Toutes les colonnes numériques complètes (sauf athlète, blessure et date).
var brutes: [String: [Double]] = [:]
for col in brut.columns where col.name != colAthlete && col.name != colBlessure && !cle(col.name).contains("date") {
    var v: [Double] = []
    v.reserveCapacity(n)
    for ligne in lignesValides {
        guard let d = enDouble(col[ligne]) else { break }
        v.append(d)
    }
    if v.count == n { brutes[col.name] = v }
}
func valeurs(_ nom: String) -> [Double] {
    guard let v = brutes[colonne(nom)] else { stop("Colonne « \(nom) » incomplète ou non numérique.") }
    return v
}

// MARK: - 2. Mesures relatives aux habitudes de chaque athlète

print("2/5 Préparation du tableau (chaque mesure comparée aux semaines passées de l'athlète)…")
/// Ordre chronologique : colonne de date numérique si elle existe, sinon l'ordre du fichier.
let colonneDate = brut.columns.first { cle($0.name).contains("date") }
var ordre: [Double] = (0..<n).map(Double.init)
if let col = colonneDate {
    let dates = lignesValides.map { enDouble(col[$0]) }
    if dates.allSatisfy({ $0 != nil }) {
        ordre = dates.map { $0! }
        print("   Ordre chronologique : colonne « \(col.name) ».")
    } else {
        print("   Ordre chronologique : ordre du fichier (colonne « \(col.name) » non numérique).")
    }
} else {
    print("   Ordre chronologique : ordre du fichier (pas de colonne de date).")
}
let lignesParAthlete = Dictionary(grouping: 0..<n, by: { athletes[$0] })
    .mapValues { $0.sorted { (ordre[$0], $0) < (ordre[$1], $1) } }
/// Lignes qui ont assez de semaines passées pour être notées.
let lignesNotees: [Int] = lignesParAthlete.values.flatMap { $0.dropFirst(historiqueMinimum) }.sorted()

func relatif(_ v: [Double]) -> [Double] {
    var r = Array(repeating: 0.0, count: v.count)
    for (_, lignes) in lignesParAthlete {
        // Moyenne et écart type cumulés (méthode de Welford : exacte pour une série constante).
        var moyenne = 0.0, sommeEcarts = 0.0, compte = 0.0
        for i in lignes {
            if compte >= 2 {
                let ecart = (sommeEcarts / (compte - 1)).squareRoot()
                r[i] = ecart > 1e-9 ? (v[i] - moyenne) / ecart : 0
            }
            compte += 1
            let delta = v[i] - moyenne
            moyenne += delta / compte
            sommeEcarts += delta * (v[i] - moyenne)
        }
    }
    return r
}

/// Rapport des km d'une semaine à l'autre : colonnes du jeu de données si elles existent,
/// sinon différence en km calculée ici.
let colonnesRapport = ["rel total kms week 0_1", "rel total kms week 1_2", "rel total kms week 0_2"]
    .compactMap { colonnesParCle[cle($0)] }
    .filter { brutes[$0] != nil }
let rapportsFournis = colonnesRapport.count == 3
func variationsKm() -> [(String, [Double])] {
    if rapportsFournis {
        return zip(["rapportKmS0S1", "rapportKmS1S2", "rapportKmS0S2"], colonnesRapport).map { ($0, brutes[$1]!) }
    }
    let k0 = valeurs("total kms"), k1 = valeurs("total kms.1"), k2 = valeurs("total kms.2")
    return [("variationKmS0S1", zip(k0, k1).map { $0 - $1 }),
            ("variationKmS1S2", zip(k1, k2).map { $0 - $1 }),
            ("variationKmS0S2", zip(k0, k2).map { $0 - $1 })]
}

struct Variante {
    let nom: String
    let entrees: [(nom: String, valeurs: [Double])]
}

var entreesCoach: [(String, [Double])] = []
for (index, suffixe) in semaines.enumerated() {
    for m in mesuresCoach { entreesCoach.append(("\(m.nom)S\(index)", valeurs(m.source + suffixe))) }
}
entreesCoach += variationsKm()
let coach = Variante(nom: "mesures Coach", entrees: entreesCoach.map { ($0.0, relatif($0.1)) })

var entreesToutes: [(String, [Double])] = brutes.keys.sorted().enumerated().map { ("m\($0.offset)", brutes[$0.element]!) }
if !rapportsFournis { entreesToutes += variationsKm() }  // sinon, déjà dans les colonnes du jeu de données
let toutes = Variante(nom: "toutes les mesures", entrees: entreesToutes.map { ($0.0, relatif($0.1)) })

let nbBlessures = Int(lignesNotees.map { blessures[$0] }.reduce(0, +))
print("   \(n) semaines, \(lignesParAthlete.count) athlètes ; \(lignesNotees.count) semaines notées (après \(historiqueMinimum) semaines d'historique), dont \(nbBlessures) avec blessure.")
print(rapportsFournis ? "   Variation des km : rapports fournis par le jeu de données." : "   Variation des km : colonnes « rel total kms » absentes, différence en km calculée.")
print("   « mesures Coach » : \(coach.entrees.count) entrées ; « toutes les mesures » : \(toutes.entrees.count) entrées.")

// MARK: - Entraînement

func tableau(_ v: Variante, lignes: [Int]) -> DataFrame {
    var df = DataFrame()
    for e in v.entrees { df.append(column: Column<Double>(name: e.nom, contents: lignes.map { e.valeurs[$0] })) }
    df.append(column: Column<Double>(name: "blessure", contents: lignes.map { blessures[$0] }))
    return df
}

/// 5 modèles, chacun sur autant de semaines avec blessure que sans, tirées au hasard.
func entrainer(_ v: Variante, lignes: [Int], graine: UInt64) throws -> [MLBoostedTreeRegressor] {
    let avec = lignes.filter { blessures[$0] == 1 }
    let sans = lignes.filter { blessures[$0] == 0 }
    guard !avec.isEmpty, !sans.isEmpty else { stop("Pas assez de semaines avec et sans blessure pour entraîner.") }
    var hasard = Hasard(etat: graine)
    return try (0..<nbModeles).map { _ in
        var echantillon: [Int] = []
        for _ in 0..<tailleEchantillon { echantillon.append(avec.randomElement(using: &hasard)!) }
        for _ in 0..<tailleEchantillon { echantillon.append(sans.randomElement(using: &hasard)!) }
        return try MLBoostedTreeRegressor(trainingData: tableau(v, lignes: echantillon),
                                          targetColumn: "blessure", parameters: parametres)
    }
}

func predire(_ modeles: [MLBoostedTreeRegressor], _ v: Variante, lignes: [Int]) throws -> [Double] {
    let df = tableau(v, lignes: lignes)
    var somme = Array(repeating: 0.0, count: lignes.count)
    for m in modeles {
        for (i, p) in try m.predictions(from: df).enumerated() { somme[i] += enDouble(p) ?? 0 }
    }
    return somme.map { $0 / Double(modeles.count) }
}

// MARK: - 3. et 4. Vérification en 5 tours, sur des athlètes jamais vus

var ordreAthletes = lignesParAthlete.keys.sorted()
var hasardTours = Hasard(etat: 2021)
ordreAthletes.shuffle(using: &hasardTours)
let tourDeAthlete = Dictionary(uniqueKeysWithValues: ordreAthletes.enumerated().map { ($0.element, $0.offset % nbTours) })

for (etape, v) in [(3, coach), (4, toutes)] {
    print("\(etape)/5 Vérification « \(v.nom) » (5 tours, chaque athlète mis de côté une fois)…")
    var aires: [Double] = []
    do {
        for tour in 0..<nbTours {
            let test = lignesNotees.filter { tourDeAthlete[athletes[$0]] == tour }
            let entrainement = lignesNotees.filter { tourDeAthlete[athletes[$0]] != tour }
            let modeles = try entrainer(v, lignes: entrainement, graine: UInt64(100 + tour))
            let scores = try predire(modeles, v, lignes: test)
            aires.append(aireROC(scores: scores, blesse: test.map { blessures[$0] == 1 }))
        }
    } catch { stop("Vérification impossible : \(error)") }
    let valides = aires.filter { !$0.isNaN }
    let moyenne = valides.reduce(0, +) / Double(max(valides.count, 1))
    print(String(format: "   Score de vérification (aire ROC) : %.2f en moyenne (de %.2f à %.2f selon le tour)",
                 moyenne, valides.min() ?? .nan, valides.max() ?? .nan))
}
print("   Repères : 0,50 = hasard, 1,00 = parfait ; l'étude d'origine obtient 0,68 avec toutes ses mesures.")

// MARK: - 5. Modèles finaux (« mesures Coach »), entraînés sur tous les athlètes

print("5/5 Entraînement final « mesures Coach » et écriture des modèles…")
do {
    let modeles = try entrainer(coach, lignes: lignesNotees, graine: 7)
    try FileManager.default.createDirectory(at: dossierSortie, withIntermediateDirectories: true)
    for (i, m) in modeles.enumerated() {
        let infos = MLModelMetadata(
            author: "Coach",
            shortDescription: "Risque de blessure \(i + 1)/\(nbModeles) (faire la moyenne des \(nbModeles), borner dans [0 ; 1]). Entrées : écart aux habitudes de l'utilisateur sur 3 semaines.",
            license: "Données : Lövdal, den Hartigh, Azzopardi (2021), DataverseNL doi:10.34894/UWU9PV, CC0.",
            version: "2")
        try m.write(to: dossierSortie.appendingPathComponent("RisqueBlessure\(i + 1).mlmodel"), metadata: infos)
    }
    print("\n✅ \(nbModeles) modèles écrits dans : \(dossierSortie.path)")
} catch { stop("Entraînement final impossible : \(error)") }
