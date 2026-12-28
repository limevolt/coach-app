// HealthClimb.swift — la montée d'une course menée par Coach (#294), relue dans son tracé quand la montre ne l'avait pas
// encore mesurée. Lecture seule ; rien n'est envoyé ailleurs.

import CoreLocation
import HealthKit
import UIKit

extension HealthReader {
    /// Déjà relues depuis le lancement (nil gardé aussi : pas de tracé).
    private static var climbs: [UUID: Double?] = [:]

    /// Mètres de montée d'après le tracé ; nil sans tracé, sans altitude ou sans accès.
    func climb(of id: String) async -> Double? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        if let known = Self.climbs[uuid] { return known }
        guard await canReadRoutes() else { return nil }
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let workout = try? await find.result(for: healthStore).first else { return nil }
        let query = HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let routes = try? await query.result(for: healthStore) else { return nil }
        var meter = ClimbMeter(), points = 0
        for route in routes {
            meter.rest()
            do {
                for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: healthStore) {
                    meter.add(altitude: location.altitude, accuracy: location.verticalAccuracy)
                    points += 1
                }
            } catch { return nil }
        }
        let up = points > 1 ? meter.up : nil
        Self.climbs[uuid] = .some(up)
        return up
    }

    /// Le tracé se demande à part, une seule fois, quand une course en a besoin et que l'app est à l'écran : l'ajouter à la
    /// demande principale ferait croire que l'accès à Santé n'a jamais été demandé.
    private func canReadRoutes() async -> Bool {
        let types: Set<HKObjectType> = [HKSeriesType.workoutRoute()]
        if (try? await healthStore.statusForAuthorizationRequest(toShare: [], read: types)) == .unnecessary { return true }
        guard UIApplication.shared.applicationState == .active else { return false }
        do { try await healthStore.requestAuthorization(toShare: [], read: types) } catch { return false }
        return true
    }
}

extension PlanStore {
    /// Courses menées par Coach ces deux dernières semaines, sans montée mesurée : complétées à part, après la liste.
    nonisolated static func missesClimb(_ a: HealthActivity, own: String?, now: Date) -> Bool {
        a.ascentM == nil && a.kind == "running" && !a.isFalseStart && a.comes(from: own) && now.timeIntervalSince(a.start) < 14 * 86_400
    }

    /// Une montée relue dans le tracé reste, même si la relecture de Santé ne la donne pas.
    nonisolated static func keepingClimbs(_ list: [HealthActivity], from old: [HealthActivity]) -> [HealthActivity] {
        let known = Dictionary(old.compactMap { a in a.ascentM.map { (a.id, $0) } }, uniquingKeysWith: { a, _ in a })
        return list.map { a in
            var copy = a
            copy.ascentM = a.ascentM ?? known[a.id]
            return copy
        }
    }
}
