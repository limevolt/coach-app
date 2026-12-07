// InjuryRiskModel.swift — les 5 modèles Core ML du risque de blessure (#166), embarqués dans l'app.
// Entraînés sur le Mac par `ml/EntrainerRisqueBlessure.swift` (données Lövdal et al. 2021, CC0) ;
// tout est calculé sur l'appareil, rien n'est envoyé ailleurs.
// Score = moyenne des 5 modèles, bornée entre 0 et 1. Les entrées viennent de `InjuryRisk`.

import CoreML
import Foundation

final class InjuryRiskModel {
    static let modelNames = (1...5).map { "RisqueBlessure\($0)" }
    static let outputName = "blessure"

    private let models: [MLModel]

    /// Nil si un des modèles manque ou ne se charge pas : le coach fait alors sans le risque appris.
    init?(bundle: Bundle = Bundle(for: InjuryRiskModel.self)) {
        var loaded: [MLModel] = []
        for name in Self.modelNames {
            guard let url = bundle.url(forResource: name, withExtension: "mlmodelc"),
                  let model = try? MLModel(contentsOf: url) else { return nil }
            loaded.append(model)
        }
        models = loaded
    }

    /// Score de risque d'un jour (0 = faible, 1 = élevé), ou nil si une entrée manque.
    func score(_ inputs: [String: Double]) -> Double? {
        guard InjuryRisk.inputNames.allSatisfy({ inputs[$0] != nil }),
              let provider = try? MLDictionaryFeatureProvider(dictionary: inputs.mapValues { NSNumber(value: $0) })
        else { return nil }
        var total = 0.0
        for model in models {
            guard let out = try? model.prediction(from: provider),
                  let value = out.featureValue(for: Self.outputName)?.doubleValue else { return nil }
            total += value
        }
        return min(max(total / Double(models.count), 0), 1)
    }
}
