// VerifierColonnes.swift — vérifie deux conventions du jeu de données avant d'intégrer le modèle (#166).
// 1. Quelle semaine est la plus récente : « sans suffixe », « .1 » ou « .2 » ?
// 2. Sens des rapports « rel total kms week 0_1 » : km semaine 0 / semaine 1, ou l'inverse ?
// Lancement : xcrun swift VerifierColonnes.swift donnees/week_approach_maskedID_timeseries.csv

import Foundation
import TabularData

func cle(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
func enDouble(_ v: Any?) -> Double? {
    switch v {
    case let d as Double: return d.isNaN ? nil : d
    case let i as Int: return Double(i)
    case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
    default: return nil
    }
}

let args = CommandLine.arguments
guard args.count >= 2, let df = try? DataFrame(contentsOfCSVFile: URL(fileURLWithPath: args[1])) else {
    print("❌ Usage : xcrun swift VerifierColonnes.swift <fichier.csv>"); exit(1)
}
let noms = Dictionary(df.columns.map { (cle($0.name), $0.name) }, uniquingKeysWith: { a, _ in a })
func col(_ n: String) -> [Double?] {
    guard let vrai = noms[cle(n)] else { print("❌ Colonne « \(n) » introuvable"); exit(1) }
    return (0..<df.rows.count).map { enDouble(df[vrai][$0]) }
}
let athlete = col("Athlete ID"), date = col("Date")
let k0 = col("total kms"), k1 = col("total kms.1"), k2 = col("total kms.2")

// 1. Même athlète, 7 jours plus tard (une ligne par jour).
var parJour: [String: Int] = [:]
for i in 0..<df.rows.count { if let a = athlete[i], let d = date[i] { parJour["\(a)|\(d)"] = i } }
var semaineSuivante = 0, semainePrecedente = 0, paires = 0
for a in 0..<df.rows.count {
    guard let at = athlete[a], let da = date[a], let b = parJour["\(at)|\(da + 7)"],
          let a0 = k0[a], let a1 = k1[a], let b0 = k0[b], let b1 = k1[b], a0 != a1 else { continue }
    paires += 1
    if abs(b1 - a0) < 0.01 { semaineSuivante += 1 }   // « .1 » de J+7 = « sans suffixe » de J
    if abs(b0 - a1) < 0.01 { semainePrecedente += 1 } // l'inverse
}
print("Paires à 7 jours d'écart (km différents d'une semaine à l'autre) : \(paires)")
print("  « .1 » 7 jours plus tard = « sans suffixe » d'aujourd'hui (donc « sans suffixe » = la plus récente) : \(semaineSuivante)")
print("  « sans suffixe » 7 jours plus tard = « .1 » d'aujourd'hui (donc « .2 » = la plus récente) : \(semainePrecedente)")

// 2. Sens des rapports.
let r01 = col("rel total kms week 0_1")
var commeK0surK1 = 0, commeK1surK0 = 0, testees = 0
for i in 0..<df.rows.count {
    guard let r = r01[i], let a = k0[i], let b = k1[i], a > 0, b > 0 else { continue }
    testees += 1
    if abs(r - a / b) < 0.01 { commeK0surK1 += 1 }
    if abs(r - b / a) < 0.01 { commeK1surK0 += 1 }
}
print("Rapport « rel total kms week 0_1 » sur \(testees) lignes :")
print("  = km « sans suffixe » / km « .1 » : \(commeK0surK1)")
print("  = km « .1 » / km « sans suffixe » : \(commeK1surK0)")
let exemples = (0..<df.rows.count).filter { (k1[$0] ?? 1) == 0 && (k0[$0] ?? 0) > 0 }.prefix(3)
print("  Exemples quand km « .1 » = 0 et km « sans suffixe » > 0 :", exemples.map { "km0=\(k0[$0] ?? -1), rapport=\(r01[$0] ?? -1)" }.joined(separator: " ; "))

// 3. Rapports 1_2 et 0_2, et ordre « .1 » / « .2 ».
for (nom, haut, bas) in [("rel total kms week 1_2", k1, k2), ("rel total kms week 0_2", k0, k2)] {
    let r = col(nom)
    var bons = 0, inverses = 0, n = 0
    for i in 0..<df.rows.count {
        guard let v = r[i], let a = haut[i], let b = bas[i], a > 0, b > 0, a != b else { continue }
        n += 1
        if abs(v - a / b) < 0.01 { bons += 1 }
        if abs(v - b / a) < 0.01 { inverses += 1 }
    }
    print("Rapport « \(nom) » sur \(n) lignes (km différents) : sens attendu \(bons), inverse \(inverses)")
}
var suite12 = 0, paires12 = 0
for a in 0..<df.rows.count {
    guard let at = athlete[a], let da = date[a], let b = parJour["\(at)|\(da + 7)"],
          let a1 = k1[a], let a2 = k2[a], let b2 = k2[b], a1 != a2 else { continue }
    paires12 += 1
    if abs(b2 - a1) < 0.01 { suite12 += 1 }
}
print("« .2 » 7 jours plus tard = « .1 » d'aujourd'hui : \(suite12) sur \(paires12)")
