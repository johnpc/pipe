import XCTest

/// Acceptance runner. The **source of truth is the `.feature` files** under
/// `pipeUITests/Features/`. Each scenario maps to one concrete `test…` method in
/// `AcceptanceTests.generated.swift` (regenerated from the features by
/// `scripts/generate_acceptance_tests.py`). Every generated method delegates to
/// `runScenario(feature:scenario:)` below, which parses that feature at runtime
/// and executes its Given/When/Then steps against the definitions in
/// `StepDefinitions.swift`.
///
/// Why generated concrete methods instead of a fully dynamic suite: XCTest's
/// `-only-testing` filtering and crash-recovery both work by selector name, so
/// real methods are required for CI's targeted retry and for clean crash
/// recovery. The `.feature` files remain the only thing an author edits; the
/// generated file is mechanical and kept in sync by a quality gate.
///
/// The app launches in mock mode (`--uitest-mock`), serving bundled real Piped
/// fixtures, so every flow is deterministic. Tags change the launch:
///   `@fail-streams`   `/streams/` requests fail (network error) → Retry UI
///   `@error-streams`  `/streams/` returns a Piped error envelope
///   `@down-instance`  `/streams/` answers 502 like a dead instance
///   `@no-instance`    no Piped instance configured (the first-launch setup state)
///   `@webm-streams`   `/streams/` offers only WebM audio (nothing downloadable)
///   `@short-resume`   any pause counts as "long": Play re-resolves the item
///   `@fake-server`    talk to the fake Piped backend over HTTP instead of
///                     in-process fixtures (`--uitest-instance <url>`), so the
///                     scenario plays real media (scripts/fake_piped)
///   `@dead-primary`   (with `@fake-server`) the primary instance refuses every
///                     connection; the fake backend is the fallback instance
///   `@stalled-media`  (with `@fake-server`) the backend's media answers but
///                     never sends a byte, so the player waits forever
///   `@expired-urls`   (with `@fake-server`) every stream URL the backend hands
///                     out is dead on arrival (403) until the app asks for a
///                     fresh one with `?refresh=1`
/// There is no skip path: every scenario must pass, every time.
///
/// Base class only: the generator emits one subclass per feature file so CI's
/// parallel simulators can split the suite (Xcode parallelizes by class).
class AcceptanceTests: XCTestCase {

    /// Parse the named bundled feature file, find the scenario, and run its steps.
    func runScenario(feature fileName: String, scenario name: String,
                     file: StaticString = #file, line: UInt = #line) {
        continueAfterFailure = false

        guard let scenario = Self.scenario(named: name, inFeature: fileName) else {
            XCTFail("Scenario “\(name)” not found in \(fileName) — regenerate with scripts/generate_acceptance_tests.py",
                    file: file, line: line)
            return
        }

        let app = XCUIApplication()
        // Launch-argument strings mirror MockMode in the app target (the UI-test
        // bundle doesn't link the app, so they're hardcoded here as before).
        var args = ["--uitest-mock"]
        if scenario.tags.contains("@fail-streams") { args.append("--uitest-fail-streams") }
        if scenario.tags.contains("@error-streams") { args.append("--uitest-error-streams") }
        if scenario.tags.contains("@down-instance") { args.append("--uitest-down-instance") }
        if scenario.tags.contains("@no-instance") { args.append("--uitest-no-instance") }
        if scenario.tags.contains("@webm-streams") { args.append("--uitest-webm-streams") }
        if scenario.tags.contains("@fake-server") { args = ["--uitest-instance", StepDefinitions.fakeServerURL] }
        if scenario.tags.contains("@stalled-media") { args = ["--uitest-instance", StepDefinitions.fakeServerURL + "/stall"] }
        if scenario.tags.contains("@expired-urls") { args = ["--uitest-instance", StepDefinitions.fakeServerURL + "/expire"] }
        if scenario.tags.contains("@dead-primary") {
            // A refused loopback port as the primary, the fake backend as the fallback.
            args = ["--uitest-instance", StepDefinitions.deadInstanceURL,
                    "--uitest-fallback-instance", StepDefinitions.fakeServerURL]
        }
        if scenario.tags.contains("@short-resume") { args += ["--uitest-resume-threshold", "0"] }
        app.launchArguments = args
        app.launch()

        let world = GherkinWorld(app: app)
        let registry = StepDefinitions.makeRegistry()

        for step in scenario.steps {
            XCTContext.runActivity(named: "\(step.keyword) \(step.text)") { _ in
                if registry.isAmbiguous(step.text) {
                    XCTFail("Ambiguous step matches multiple definitions: “\(step.text)” (\(name):\(step.line))",
                            file: file, line: line)
                    return
                }
                guard let run = registry.match(step.text) else {
                    XCTFail("Undefined step: “\(step.text)” — add a matching definition in StepDefinitions.swift (\(name):\(step.line))",
                            file: file, line: line)
                    return
                }
                run(world)
            }
        }
    }

    /// Locate and parse a scenario by name in a bundled `.feature` file. The file
    /// may be bundled flattened at the root or under a "Features" subdirectory.
    private static func scenario(named name: String, inFeature fileName: String) -> GherkinScenario? {
        let bundle = Bundle(for: AcceptanceTests.self)
        let resource = (fileName as NSString).deletingPathExtension
        let url = bundle.url(forResource: resource, withExtension: "feature")
            ?? bundle.url(forResource: resource, withExtension: "feature", subdirectory: "Features")
        guard let url, let contents = try? String(contentsOf: url, encoding: .utf8),
              let feature = GherkinParser.parse(contents) else { return nil }
        return feature.scenarios.first { $0.name == name }
    }
}
