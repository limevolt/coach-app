"""Tests du script macOS, hors de la cible iOS (Xcode requis pour les tests Swift).

Depuis la racine : python3 -B -m unittest discover -s ml/tests -v
"""

import csv
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ML = Path(__file__).resolve().parents[1]
MESURES = (
    "nr. sessions", "nr. rest days", "total kms", "max km one day",
    "total km Z3-Z4-Z5-T1-T2", "nr. tough sessions (effort in Z5, T1 or T2)",
    "nr. strength trainings", "total hours alternative training",
    "avg exertion", "max exertion",
)
RAPPORTS = tuple(f"rel total kms week {p}" for p in ("0_1", "1_2", "0_2"))
NOMS_RAPPORTS = ("rapportKmS0S1", "rapportKmS1S2", "rapportKmS0S2")
NOMS_VARIATIONS = ("variationKmS0S1", "variationKmS1S2", "variationKmS0S2")

# Le script n'est pas un module importable. On conserve le code avant la
# vérification et on observe ses résultats, sans lancer les 55 entraînements.
DEBUT_VERIFICATION = "for (etape, v) in [(3, coach), (4, toutes)] {"
SONDE = """
let selection = Array(lignesNotees.reversed())
let donnees = tableau(coach, lignes: selection)
let resultat: [String: Any] = [
    "lignes": lignesValides,
    "athletes": athletes,
    "notees": lignesNotees,
    "ordre": lignesParAthlete.mapKeysPourTest(),
    "km": coach.entrees.first { $0.nom == "kmS0" }!.valeurs,
    "constant": coach.entrees.first { $0.nom == "seancesS0" }!.valeurs,
    "variations": Dictionary(uniqueKeysWithValues: variationsKm()),
    "coach": coach.entrees.map { $0.nom },
    "toutes": toutes.entrees.map { $0.nom },
    "tours": tourDeAthlete.mapKeysPourTest(),
    "cibles": donnees["blessure", Double.self].compactMap { $0 },
    "kmTableau": donnees["kmS0", Double.self].compactMap { $0 }
]
let json = try JSONSerialization.data(withJSONObject: resultat)
print("TEST_JSON:" + String(decoding: json, as: UTF8.self))

extension Dictionary where Key == Int {
    func mapKeysPourTest() -> [String: Value] {
        Dictionary<String, Value>(uniqueKeysWithValues: map { (String($0.key), $0.value) })
    }
}
"""


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("xcrun"), "Xcode requis")
class EntrainerRisqueBlessureTests(unittest.TestCase):
    def setUp(self):
        dossier = tempfile.TemporaryDirectory()
        self.addCleanup(dossier.cleanup)
        self.dossier = Path(dossier.name)
        self.csv = self.dossier / "semaines.csv"
        self.sortie = self.dossier / "modeles"
        self.source = ML / "EntrainerRisqueBlessure.swift"

    def ecrire_csv(self, semaines, *, rapports=(), date=True, incompletes=()):
        """Chaque semaine : (athlète, date, blessure, km S0)."""
        entetes = [
            mesure + suffixe for suffixe in ("", ".1", ".2") for mesure in MESURES
            if mesure + suffixe not in incompletes
        ]
        with self.csv.open("w", newline="", encoding="utf-8") as fichier:
            writer = csv.writer(fichier)
            writer.writerow([
                "Athlete ID", "injury", *(["Week Date"] if date else []),
                *entetes, "recovery", "mesure incomplete", *rapports,
            ])
            for index, (athlete, semaine, blessure, km) in enumerate(semaines):
                valeurs = {"total kms": km, "total kms.1": km - 3, "total kms.2": km + 2}
                ratios = dict(zip(RAPPORTS, (1.25, 0.80, 1.10)))
                writer.writerow([
                    athlete, blessure, *([semaine] if date else []),
                    *(valeurs.get(colonne, 0.1) for colonne in entetes),
                    index + 1, "" if index == 0 else 7,
                    *(ratios[colonne] for colonne in rapports),
                ])

    def lancer(self, source):
        return subprocess.run(
            ["xcrun", "swift", str(source), str(self.csv), str(self.sortie)],
            cwd=self.dossier, capture_output=True, text=True, timeout=20,
            stdin=subprocess.DEVNULL,
        )

    def observer(self, suite=""):
        source = self.source.read_text(encoding="utf-8")
        debut, marqueur, fin = source.partition(DEBUT_VERIFICATION)
        self.assertTrue(marqueur and fin, "Mettre à jour le point d'observation du script.")
        script = self.dossier / "Observer.swift"
        script.write_text(debut + SONDE + suite, encoding="utf-8")
        resultat = self.lancer(script)
        self.assertEqual(resultat.returncode, 0, resultat.stdout + resultat.stderr)
        ligne = next(line for line in resultat.stdout.splitlines() if line.startswith("TEST_JSON:"))
        return json.loads(ligne.removeprefix("TEST_JSON:"))

    def testHistoriqueChronologiqueSepareParAthlete(self):
        # Première ligne du fichier = neuvième semaine de l'athlète 11.
        # L'athlète 22 a exactement huit semaines et n'est jamais noté.
        semaines = [(11, 9, 1, 30), (11, 10, 0, 10_000), (None, 1, 0, 500)]
        for i, km in enumerate([10, 14] * 4, start=1):
            semaines.extend([(11, i, 0, km), (22, i, 0, 500 + i)])
        self.ecrire_csv(semaines)
        resultat = self.observer()

        self.assertEqual(resultat["lignes"], [0, 1, *range(3, 19)])
        self.assertEqual(resultat["notees"], [0, 1])
        # Moyenne 12, écart type échantillon sqrt(32/7) sur les huit semaines passées.
        self.assertAlmostEqual(resultat["km"][0], 18 / (32 / 7) ** 0.5)
        self.assertEqual(resultat["constant"], [0] * 18)
        # Le tableau doit garder les mesures et cibles alignées même dans l'ordre inverse.
        self.assertEqual(resultat["cibles"], [0, 1])
        self.assertEqual(resultat["kmTableau"], [resultat["km"][1], resultat["km"][0]])

    def testOrdreDuFichierQuandLesDatesNeSontPasNumeriques(self):
        semaines = [(11, "inconnue" if i == 4 else 100 - i, 0, 20) for i in range(9)]
        self.ecrire_csv(semaines)
        resultat = self.observer()
        self.assertEqual(resultat["notees"], [8])
        self.assertEqual(resultat["ordre"]["11"], list(range(9)))

    def testRapportsCompletsRetenusUneSeuleFoisParVariante(self):
        self.ecrire_csv([(11, 1, 0, 20)], rapports=RAPPORTS)
        resultat = self.observer()
        self.assertEqual(resultat["variations"], dict(zip(NOMS_RAPPORTS, [[1.25], [0.80], [1.10]])))
        self.assertCountEqual(resultat["coach"][-3:], NOMS_RAPPORTS)
        # 30 mesures Coach, une mesure de récupération et trois rapports.
        # L'identifiant, la cible, la date et la mesure incomplète sont exclus.
        self.assertEqual(len(resultat["toutes"]), 34)

    def testRapportsPartielsRemplacesParLesTroisDifferences(self):
        self.ecrire_csv([(11, 1, 0, 20), (11, 2, 0, 32)], rapports=RAPPORTS[:1], date=False)
        resultat = self.observer()
        self.assertEqual(resultat["variations"], dict(zip(NOMS_VARIATIONS, [[3, 3], [-5, -5], [-2, -2]])))
        self.assertCountEqual(resultat["coach"][-3:], NOMS_VARIATIONS)
        self.assertCountEqual(resultat["toutes"][-3:], NOMS_VARIATIONS)
        self.assertEqual(resultat["notees"], [])

    def testToursEquilibresEtReproductiblesParAthlete(self):
        ids = [101, 106, 111, 116, 121, 126, 131]  # Même reste modulo 5.
        semaines = [(athlete, i, int(i == 9), 20 + i) for i in range(10) for athlete in ids]
        self.ecrire_csv(semaines)
        resultat = self.observer()
        tours = resultat["tours"]
        self.assertEqual(set(tours), {str(athlete) for athlete in ids})
        self.assertEqual(sorted(list(tours.values()).count(tour) for tour in range(5)), [1, 1, 1, 2, 2])
        self.assertEqual(resultat["notees"], list(range(56, 70)))
        self.ecrire_csv(list(reversed(semaines)))
        self.assertEqual(self.observer()["tours"], tours)

    def testPredictionMoyenneLesModelesDansOrdreDesLignes(self):
        self.ecrire_csv([(11, i, i % 2, 20 + i) for i in range(12)])
        self.observer(r"""
let minuscule = MLBoostedTreeRegressor.ModelParameters(validation: .none, maxDepth: 2,
                                                       maxIterations: 2, stepSize: 0.5, rowSubsample: 1)
func petitModele(cibles: [Double]) throws -> MLBoostedTreeRegressor {
    var df = DataFrame()
    df.append(column: Column<Double>(name: "kmS0", contents: [0, 1, 2, 3]))
    df.append(column: Column<Double>(name: "blessure", contents: cibles))
    return try MLBoostedTreeRegressor(trainingData: df, targetColumn: "blessure", parameters: minuscule)
}
let bas = try petitModele(cibles: [0, 0.1, 0.2, 0.3])
let haut = try petitModele(cibles: [0.7, 0.8, 0.9, 1])
let variante = Variante(nom: "km", entrees: [("kmS0", [0, 1, 2, 3])])
let lignes = [3, 0, 3]
let entree = tableau(variante, lignes: lignes)
let previsionsBasses = try bas.predictions(from: entree).compactMap { enDouble($0) }
let previsionsHautes = try haut.predictions(from: entree).compactMap { enDouble($0) }
let ensemble = try predire([bas, haut], variante, lignes: lignes)
guard previsionsBasses.count == 3, previsionsHautes.count == 3, ensemble.count == 3,
      previsionsBasses != previsionsHautes else { stop("Prédictions de test non discriminantes.") }
for i in lignes.indices {
    let attendu = (previsionsBasses[i] + previsionsHautes[i]) / 2
    guard abs(ensemble[i] - attendu) < 1e-9 else { stop("Moyenne incorrecte, ligne \\(i).") }
}
""")

    def testNeLancePasEntrainementSansBlessureDansLesSemainesNotees(self):
        # Une blessure pendant l'échauffement ne constitue pas un exemple d'entraînement.
        self.ecrire_csv([(11, i, int(i == 0), 20 + i) for i in range(9)])
        resultat = self.lancer(self.source)
        self.assertEqual(resultat.returncode, 1, resultat.stdout + resultat.stderr)
        self.assertIn("1 semaines notées (après 8 semaines d'historique), dont 0 avec blessure", resultat.stdout)
        self.assertIn("Pas assez de semaines avec et sans blessure", resultat.stdout)
        self.assertFalse(self.sortie.exists())

    def testRefuseUneMesureCoachManquante(self):
        self.ecrire_csv([(11, 1, 0, 20)], incompletes=("avg exertion.2",))
        resultat = self.lancer(self.source)
        self.assertEqual(resultat.returncode, 1, resultat.stdout + resultat.stderr)
        self.assertIn("Colonne « avg exertion.2 » introuvable", resultat.stdout)
        self.assertFalse(self.sortie.exists())


class LanceurTests(unittest.TestCase):
    def testPasseLeDossierDesModelesDepuisLeDossierDuScript(self):
        with tempfile.TemporaryDirectory() as dossier:
            racine = Path(dossier)
            ml = racine / "essai ml"
            donnees = ml / "donnees"
            donnees.mkdir(parents=True)
            (donnees / "week_approach_maskedID_timeseries.csv").touch()
            lanceur = shutil.copy(ML / "Entrainer le coach.command", ml)
            xcrun = racine / "xcrun"
            xcrun.write_text('#!/bin/bash\npwd -P\nprintf "%s\\n" "$@"\n', encoding="utf-8")
            xcrun.chmod(0o755)
            resultat = subprocess.run(
                ["bash", lanceur], cwd=racine, env={**os.environ, "PATH": f"{racine}:{os.environ['PATH']}"},
                input="\n", capture_output=True, text=True, timeout=5,
            )
            self.assertEqual(resultat.returncode, 0, resultat.stdout + resultat.stderr)
            self.assertEqual(resultat.stdout.splitlines(), [
                str(ml.resolve()), "swift", "EntrainerRisqueBlessure.swift",
                "donnees/week_approach_maskedID_timeseries.csv", "modeles",
            ])
