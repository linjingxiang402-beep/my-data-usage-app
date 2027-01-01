import SwiftUI
import Testing
import UIKit
@testable import MyDataUsage

/// 把小组件画成图片，尺寸和 iPhone 16 Pro Max 桌面上的一样。
@MainActor
struct WidgetPictureTests {
    private static let small = CGSize(width: 170, height: 170)
    private static let medium = CGSize(width: 364, height: 170)
    private static let lockWide = CGSize(width: 172, height: 76)
    private static let lockRing = CGSize(width: 76, height: 76)

    @Test(arguments: [DemoScenario.normal, .low, .stale], [ColorScheme.light, .dark])
    func 画出小组件(_ demo: DemoScenario, _ scheme: ColorScheme) throws {
        let state = SavedState(hasAccount: true, usage: demo.usage, status: demo.status, loginState: .open, now: demo.now)
        let summary = try #require(state.summary)
        let name = "\(demo.rawValue)-\(scheme == .dark ? "深色" : "浅色")"
        try save(SmallUsageView(summary: summary), Self.small, scheme, "小组件-小号-\(name)")
        try save(MediumUsageView(summary: summary), Self.medium, scheme, "小组件-中号-\(name)")
        for (size, isWide, title) in [(Self.small, false, "小号"), (Self.medium, true, "中号")] {
            try save(SeaWidgetView(summary: summary, isWide: isWide).background { SeaWidgetBackground(summary: summary) },
                     size, scheme, "深海-\(title)-\(name)", padding: 0)
            try save(TilesWidgetView(summary: summary, isWide: isWide)
                .background { if !isWide { Rectangle().fill(TilesWidgetView.fill(summary)) } },
                     size, scheme, "方块-\(title)-\(name)", padding: 0)
            // 圆环一直是黑底，浅色深色都一样。
            if scheme == .dark {
                try save(RingsWidgetView(summary: summary, isWide: isWide).background(Color(hex: 0x05070D)),
                         size, scheme, "圆环-\(title)-\(demo.rawValue)", padding: 0)
            }
        }
    }

    @Test(arguments: [DemoScenario.normal, .stale])
    func 画出锁屏小组件(_ demo: DemoScenario) throws {
        let state = SavedState(hasAccount: true, usage: demo.usage, status: demo.status, loginState: .open, now: demo.now)
        let summary = try #require(state.summary)
        try save(LockScreenUsageView(summary: summary), Self.lockWide, .dark, "锁屏-长方形-\(demo.rawValue)", padding: 4)
        try save(LockScreenRingView(summary: summary), Self.lockRing, .dark, "锁屏-圆形-\(demo.rawValue)", padding: 4)
    }

    @Test func 画出没登录的小组件() throws {
        let state = SavedState(hasAccount: false, usage: UsageData(), status: FetchStatus(), loginState: .open, now: Date())
        try save(WidgetMessageView(message: state.widgetMessage), Self.small, .light, "小组件-小号-没登录")
    }

    private func save(_ view: some View, _ size: CGSize, _ scheme: ColorScheme, _ name: String,
                      padding: CGFloat = 16) throws {
        let renderer = ImageRenderer(content: view
            .padding(padding)
            .frame(width: size.width, height: size.height)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .environment(\.colorScheme, scheme))
        renderer.scale = 3
        let image = try #require(renderer.uiImage)
        #expect(image.size == size)
        // 只有 GitHub 上的检查流程会设这个文件夹。
        guard let folder = ProcessInfo.processInfo.environment["PICTURE_DIR"] else { return }
        try #require(image.pngData()).write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
