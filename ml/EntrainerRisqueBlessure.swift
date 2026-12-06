// EntrainerRisqueBlessure.swift — premier modèle appris du coach (issue « Coach : machine learning »).
// Lancé sur le Mac par « ml/Entrainer le coach.command » ; jamais compilé dans l'app.
//
// Entrée : le fichier « week_approach_maskedID_timeseries.csv » du jeu de données public
//          de Lövdal, den Hartigh et Azzopardi (2021), DataverseNL, doi:10.34894/UWU9PV, licence CC0.
// Sortie : un modèle Core ML qui donne un score de risque de blessure (vers 0 = faible, vers 1 = élevé ;
//          il peut légèrement sortir de [0 ; 1], l'app le borne avant usage)
//          à partir de la charge des trois dernières semaines.
//
// On ne garde que des mesures que Coach sait calculer lui-même (séances, km, intensité, effort ressenti).

import Foundation
import TabularData
import CreateML

// MARK: - Réglages

/// Mesure du jeu de données → nom de l'entrée du modèle (sans le numéro de semaine).
let mesures: [(source: String, nom: String)] = [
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
/// Un athlète sur cinq est mis de côté pour vérifier le modèle sur des coureurs qu'il n'a jamais vus.
func estAthleteDeTest(_ id: Int) -> Bool { id % 5 == 0 }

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

// MARK: - 1. Lecture

let args = CommandLine.arguments
guard args.count >= 3 else { stop("Usage : swift EntrainerRisqueBlessure.swift <fichier.csv> <modele.mlmodel>") }
let csvURL = URL(fileURLWithPath: args[1])
let sortieURL = URL(fileURLWithPath: args[2])

print("1/4 Lecture de \(csvURL.lastPathComponent)…")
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

// MARK: - 2. Tableau propre

print("2/4 Préparation du tableau…")
var entrees: [(nom: String, source: String)] = []
for (index, suffixe) in semaines.enumerated() {
    for m in mesures { entrees.append(("\(m.nom)S\(index)", colonne(m.source + suffixe))) }
}

var valeurs = Array(repeating: [Double](), count: entrees.count)
var athletes: [Int] = []
var blessures: [Double] = []
var lignesIgnorees = 0
for ligne in 0..<brut.rows.count {
    guard let id = enDouble(brut[colAthlete][ligne]), let b = enDouble(brut[colBlessure][ligne]) else {
        lignesIgnorees += 1; continue
    }
    let ligneValeurs = entrees.map { enDouble(brut[$0.source][ligne]) }
    if ligneValeurs.contains(where: { $0 == nil }) { lignesIgnorees += 1; continue }
    for (k, v) in ligneValeurs.enumerated() { valeurs[k].append(v!) }
    athletes.append(Int(id))
    blessures.append(b > 0 ? 1 : 0)
}

func tableau(_ garder: (Int) -> Bool) -> DataFrame {
    let lignes = athletes.indices.filter { garder(athletes[$0]) }
    var df = DataFrame()
    for (k, e) in entrees.enumerated() {
        df.append(column: Column<Double>(name: e.nom, contents: lignes.map { valeurs[k][$0] }))
    }
    df.append(column: Column<Double>(name: "blessure", contents: lignes.map { blessures[$0] }))
    return df
}

let nbBlessures = Int(blessures.reduce(0, +))
print("   \(blessures.count) semaines gardées (\(lignesIgnorees) ignorées), \(Set(athletes).count) athlètes, \(nbBlessures) blessures.")
print("   Plage de chaque mesure (pour relier les échelles à celles de Coach) :")
for (k, e) in entrees.enumerated() where e.nom.hasSuffix("S0") {
    print("   - \(e.nom.dropLast(2)) : de \(valeurs[k].min() ?? 0) à \(valeurs[k].max() ?? 0)")
}

// MARK: - 3. Vérification sur des athlètes jamais vus

print("3/4 Entraînement de vérification (un athlète sur cinq mis de côté)…")
let parametres = MLBoostedTreeRegressor.ModelParameters(maxDepth: 4, maxIterations: 150, stepSize: 0.1, rowSubsample: 0.8)
let test = tableau(estAthleteDeTest)
do {
    let essai = try MLBoostedTreeRegressor(trainingData: tableau { !estAthleteDeTest($0) },
                                           targetColumn: "blessure", parameters: parametres)
    let scores = try essai.predictions(from: test).map { enDouble($0) ?? 0 }
    let vrais = test["blessure", Double.self].map { ($0 ?? 0) > 0 }
    let auc = aireROC(scores: scores, blesse: vrais)
    print(String(format: "   Score de vérification (aire ROC) : %.2f   — 0,50 = hasard, 1,00 = parfait ; l'étude d'origine obtient 0,68.", auc))
} catch { stop("Entraînement de vérification impossible : \(error)") }

// MARK: - 4. Modèle final, entraîné sur tous les athlètes

print("4/4 Entraînement final et écriture du modèle…")
do {
    let modele = try MLBoostedTreeRegressor(trainingData: tableau { _ in true },
                                            targetColumn: "blessure", parameters: parametres)
    let infos = MLModelMetadata(author: "Coach",
                                shortDescription: "Score de risque de blessure (environ 0 à 1, à borner avant usage) d'après la charge des 3 dernières semaines.",
                                license: "Données : Lövdal, den Hartigh, Azzopardi (2021), DataverseNL doi:10.34894/UWU9PV, CC0.",
                                version: "1")
    try FileManager.default.createDirectory(at: sortieURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try modele.write(to: sortieURL, metadata: infos)
    print("\n✅ Modèle écrit : \(sortieURL.path)")
} catch { stop("Entraînement final impossible : \(error)") }
