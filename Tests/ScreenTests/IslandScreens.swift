import XCTest

/// 真的把灵动岛放出来，在桌面和锁屏上截图。用的是模拟数据。
final class IslandScreens: XCTestCase {
    @MainActor
    func test灵动岛() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "big", "-style", "sea", "-still", "YES", "-showIsland", "YES",
                               "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        sleep(4)
        let desktop = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(desktop.alerts.firstMatch.exists, "有询问框挡着")
        XCUIDevice.shared.press(.home)
        sleep(3)
        try save("灵动岛-桌面")

        desktop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        sleep(2)
        try save("灵动岛-展开")

        // 模拟器没有公开的锁屏按钮。
        let lock = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: lock) else { return }
        XCUIDevice.shared.perform(lock)
        sleep(2)
        XCUIDevice.shared.perform(lock)
        sleep(3)
        try save("灵动岛-锁屏")
    }

    @MainActor
    private func save(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["PICTURE_DIR"])
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
}
