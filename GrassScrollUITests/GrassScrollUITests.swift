import XCTest

final class GrassScrollUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchesWithoutPermissionPrompt() {
        let app = XCUIApplication.grassScrollForTesting()
        app.launch()
        XCTAssertTrue([.runningBackground, .runningForeground].contains(app.state))
        XCTAssertFalse(app.staticTexts["Grass Scroll Permissions"].exists)
    }

    @MainActor
    func testLaunchPerformance() {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication.grassScrollForTesting().launch()
        }
    }
}

extension XCUIApplication {
    @MainActor
    static func grassScrollForTesting() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["GRASSSCROLL_UI_TESTING"] = "1"
        app.launchArguments += ["-hidesMenuBarIcon", "NO"]
        return app
    }
}
