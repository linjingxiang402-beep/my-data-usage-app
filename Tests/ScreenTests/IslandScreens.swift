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
        // 模拟器有时要等一会儿才显示，所以隔几秒拍一张。
        for (wait, name) in [(UInt32(2), "2秒"), (4, "6秒"), (8, "14秒")] {
            sleep(wait)
            try save("灵动岛-桌面-\(name)")
        }

        desktop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        sleep(2)
        try save("灵动岛-展开")
        // 点一下空白的地方收起来。
        desktop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        sleep(3)
        try save("灵动岛-收回")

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
