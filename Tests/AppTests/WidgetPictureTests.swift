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
    private static let noon = Date(timeIntervalSince1970: 1_799_928_000)
    private static let night = noon.addingTimeInterval(10 * 3600)

    @Test(arguments: [DemoScenario.normal, .low, .stale, .big], [ColorScheme.light, .dark])
    func 画出小组件(_ demo: DemoScenario, _ scheme: ColorScheme) throws {
        let state = SavedState(hasAccount: true, usage: demo.usage, status: demo.status, loginState: .open, now: demo.now)
        let summary = try #require(state.summary)
        let name = "\(demo.rawValue)-\(scheme == .dark ? "深色" : "浅色")"
        // 深海只看时间和天气，不看手机是浅色还是深色。
        let sky = SeaSky(at: scheme == .dark ? Self.night : Self.noon, place: .spain, weather: nil)
        try save(SmallUsageView(summary: summary), Self.small, scheme, "小组件-小号-\(name)")
        try save(MediumUsageView(summary: summary), Self.medium, scheme, "小组件-中号-\(name)")
        for (size, isWide, title) in [(Self.small, false, "小号"), (Self.medium, true, "中号")] {
            try save(SeaWidgetView(summary: summary, sky: sky, isWide: isWide)
                .background { SeaWidgetBackground(summary: summary, sky: sky) },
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

    /// 九张事先算好的海都要在安装包里，少一张就会只剩底色。
    @Test(arguments: ["SeaDay", "SeaDusk", "SeaNight", "SeaDayCloudy", "SeaNightCloudy",
                      "SeaDayRain", "SeaNightRain", "SeaDaySnow", "SeaNightSnow"])
    func 每种天气的海都有图(_ name: String) throws {
        #expect(UIImage(named: name) != nil)
        let state = SavedState(hasAccount: true, usage: DemoScenario.big.usage, status: DemoScenario.big.status,
                               loginState: .open, now: DemoScenario.big.now)
        let summary = try #require(state.summary)
        var sky = SeaSky()
        sky.night = name.contains("Night") ? 1 : 0
        sky.dusk = name.contains("Dusk") ? 1 : 0
        sky.cloud = name.contains("Cloudy") ? 1 : 0.2
        sky.rain = name.contains("Rain") ? 0.7 : 0
        sky.snow = name.contains("Snow") ? 0.7 : 0
        #expect(sky.pictureName == name)
        try save(SeaWidgetView(summary: summary, sky: sky, isWide: true)
            .background { SeaWidgetBackground(summary: summary, sky: sky) }, Self.medium, .light, "天气-\(name)", padding: 0)
    }

    @Test(arguments: [DemoScenario.big, .low, .stale])
    func 画出灵动岛和锁屏(_ demo: DemoScenario) throws {
        let state = SavedState(hasAccount: true, usage: demo.usage, status: demo.status, loginState: .open, now: demo.now)
        let content = IslandContent(try #require(state.summary), sky: SeaSky())
        // 系统规定锁屏上最高 160。
        try save(IslandLockView(content: content), CGSize(width: 408, height: 148), .dark, "锁屏-实时活动-\(demo.rawValue)", padding: 0)
        try save(HStack {
            IslandRing(content: content)
            Spacer()
            Text(content.compact)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(content.color)
        }.background(.black), CGSize(width: 250, height: 37), .dark, "灵动岛-收起-\(demo.rawValue)", padding: 8)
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
