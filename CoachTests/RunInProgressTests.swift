// RunInProgressTests.swift — course lancée depuis l'iPhone (#152) : en cours jusqu'à « Course terminée »
// ou au délai maximal, gardée si l'app est relancée, page rouverte à la demande. Données fictives.

import XCTest
@testable import Coach

@MainActor
final class RunInProgressTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "RunInProgressTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func testStartMarksTheRunAndOpensThePage() {
        let run = RunInProgress(defaults: nil)
        let before = run.openToken
        run.start("demo-run")
        XCTAssertEqual(run.sessionId(), "demo-run")
        XCTAssertGreaterThan(run.openToken, before)
    }

    func testOpenWithoutRunDoesNothing() {
        let run = RunInProgress(defaults: nil)
        let before = run.openToken
        run.open()
        XCTAssertEqual(run.openToken, before)
    }

    func testEndRemovesTheRun() {
        let run = RunInProgress(defaults: nil)
        run.start("demo-run")
        run.end()
        XCTAssertNil(run.sessionId())
    }

    func testRunExpiresAfterItsLifetime() {
        let run = RunInProgress(defaults: nil)
        let t0 = Date.now
        run.start("demo-run", at: t0)
        XCTAssertEqual(run.sessionId(at: t0.addingTimeInterval(RunInProgress.lifetime - 1)), "demo-run")
        XCTAssertNil(run.sessionId(at: t0.addingTimeInterval(RunInProgress.lifetime + 1)))
    }

    func testRunSurvivesARelaunch() throws {
        let store = try defaults()
        RunInProgress(defaults: store).start("demo-run")
        XCTAssertEqual(RunInProgress(defaults: store).sessionId(), "demo-run")
        RunInProgress(defaults: store).end()
        XCTAssertNil(RunInProgress(defaults: store).sessionId())
    }
}
