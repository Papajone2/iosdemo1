import XCTest

final class OnboardingTests: XCTestCase {
  func testOnboardingAndRecoveryWarningWithoutCreatingSecrets() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let next = app.buttons["onboard-next"]
    XCTAssertTrue(next.waitForExistence(timeout: 30), "Fresh app must show onboarding, not a storage error.")
    for _ in 0..<3 {
      XCTAssertTrue(next.isHittable)
      sleep(2)
      next.tap()
    }
    let create = app.buttons["setup-create"]
    XCTAssertTrue(create.waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["setup-restore"].exists)
    sleep(2)
    create.tap()
    XCTAssertTrue(app.staticTexts["Keep your phrase private"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Never share it"].exists)
    sleep(3)
    // Stop before acknowledging/generating a wallet: no recovery phrase enters the video.
    XCTAssertFalse(app.buttons["setup-warn-next"].isEnabled)
  }
}
