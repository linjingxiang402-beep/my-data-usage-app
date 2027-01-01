import SwiftUI
import WidgetKit

// 和 App 三种样子配套的小组件。

private extension UsageSummary {
    var title: String { isFromEarlierMonth ? "上月剩余" : "本月剩余" }
}

private struct WidgetAmount: View {
    let amount: DataAmount
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(amount.number)
                .font(.system(size: size, weight: .bold, design: .rounded))
            Text(amount.unit)
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .invalidatableContent()
        .accessibilityElement(children: .combine)
    }
}

// MARK: 深海

/// 和 App 主页同一片海。小组件自己不能动，所以用的是事先算好的静止画面。
struct SeaPicture: View {
    let name: String
    /// 海面离顶上多远，占整个高度的几成。
    let seaLevel: Double

    /// 图片有多大，海面在图片里离顶上多远。
    private static let size = CGSize(width: 380, height: 214)
    private static let sea: CGFloat = 76

    var body: some View {
        GeometryReader { space in
            ZStack {
                // 万一图片没打开，也有个底色，白字不会看不见。
                LinearGradient(colors: [Color(hex: 0x1F74D6), Color(hex: 0x06225F)], startPoint: .top, endPoint: .bottom)
                if let image = cut(to: space.size) {
                    Image(uiImage: image)
                        .resizable()
                }
            }
        }
    }

    /// 只留用得到的那一块。整张图太大，系统可能不显示。
    private func cut(to size: CGSize) -> UIImage? {
        guard size.width > 0, size.height > 0, let image = UIImage(named: name) else { return nil }
        let sea = size.height * CGFloat(seaLevel)
        // 放大到左右和下面都不留空。
        let below = (size.height - sea) / (Self.size.height - Self.sea)
        let scale = max(size.width / Self.size.width, below, sea / Self.sea)
        let whole = CGSize(width: Self.size.width * scale, height: Self.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(x: (size.width - whole.width) * 0.5, y: sea - Self.sea * scale,
                                  width: whole.width, height: whole.height))
        }
    }
}

/// 流量用得越多，海面越低。文字都在水面以下，所以只在上面一小段里升降。
struct SeaWidgetBackground: View {
    let summary: UsageSummary
    let sky: SeaSky

    var body: some View {
        SeaPicture(name: sky.pictureName, seaLevel: 0.26 + 0.14 * (1 - summary.remainingFraction))
    }
}

struct SeaWidgetView: View {
    let summary: UsageSummary
    let sky: SeaSky
    let isWide: Bool

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                WidgetAmount(amount: summary.remaining, size: isWide ? 48 : 40)
                small(isWide ? "\(summary.title) · 共 \(summary.total.text)" : summary.title)
                if !isWide {
                    Text("今天 \(summary.today)")
                        .font(.system(size: 13, weight: .semibold))
                    small("\(summary.daysUntilReset) 天后重置")
                }
            }
            if isWide {
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 5) {
                    row("今天用了", summary.today)
                    row("每天可用", summary.perDay)
                    row("重置还有", "\(summary.daysUntilReset) 天")
                }
            }
        }
        .shadow(color: Color(hex: 0x03204A, opacity: 0.75), radius: 4, y: 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .overlay(alignment: .topLeading) {
            Text(summary.freshness)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(skyInk)
                .invalidatableContent()
                .padding(.trailing, 24)
        }
        .overlay(alignment: .topTrailing) { RefreshButton(color: skyInk) }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(14)
    }

    /// 晚上和下雨的图，天都是暗的。
    private var isDark: Bool { sky.pictureName.contains("Night") || sky.pictureName.contains("Rain") }
    private var skyInk: Color { isDark ? .white : Color(hex: 0x0B2A55) }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium))
            Text(value).font(.system(size: 15, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: 彩色方块

struct TilesWidgetView: View {
    let summary: UsageSummary
    let isWide: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(summary.title)
                    .font(.system(size: 13, weight: .semibold))
                WidgetAmount(amount: summary.remaining, size: 38)
                bar
                Spacer(minLength: 2)
                if !isWide {
                    Text("今天 \(summary.today)")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(summary.daysUntilReset) 天后重置")
                        .font(.system(size: 12, weight: .medium))
                }
                Text(summary.freshness)
                    .font(.system(size: 11, weight: .medium))
                    .invalidatableContent()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { RefreshButton(color: .white) }
            .padding(isWide ? 12 : 16)
            .background {
                // 小号整个都是这个颜色，由外面画。
                if isWide { RoundedRectangle(cornerRadius: 18).fill(Self.fill(summary)) }
            }
            if isWide {
                VStack(spacing: 8) {
                    tile("今天用了", summary.today, TileColor.orange)
                    tile("每天可用", summary.perDay, TileColor.green)
                    tile("重置还有", "\(summary.daysUntilReset) 天", TileColor.purple)
                }
                .frame(width: 148)
            }
        }
        .padding(isWide ? 8 : 0)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    static func fill(_ summary: UsageSummary) -> LinearGradient {
        summary.isLow ? TileColor.red : TileColor.blue
    }

    private var bar: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(.white)
                    .frame(width: max(8, space.size.width * summary.remainingFraction))
                    .widgetAccentable()
            }
        }
        .frame(height: 8)
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    private func tile(_ title: String, _ value: String, _ color: LinearGradient) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 15, weight: .bold))
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

// MARK: 发光圆环

struct RingsWidgetView: View {
    let summary: UsageSummary
    let isWide: Bool

    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 7) {
                Rings(summary: summary, width: isWide ? 12.5 : 10, glow: 5)
                    .overlay {
                        WidgetAmount(amount: summary.remaining, size: isWide ? 18 : 15)
                            .frame(width: isWide ? 52 : 44)
                    }
                    .aspectRatio(1, contentMode: .fit)
                if !isWide {
                    Text(summary.isStale ? summary.freshness : "今天 \(summary.today) · \(summary.daysUntilReset) 天")
                        .font(.system(size: 12, weight: .semibold))
                        .invalidatableContent()
                }
            }
            if isWide {
                VStack(alignment: .leading, spacing: 7) {
                    Text(summary.freshness)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .invalidatableContent()
                    row(summary.isLow ? Rings.alarm[1] : Rings.remaining[1], summary.title,
                        "\(Int((summary.remainingFraction * 100).rounded()))%")
                    row(Rings.today[1], "今天用了", summary.today)
                    row(Rings.month[1], "重置还有", "\(summary.daysUntilReset) 天")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { RefreshButton(color: .white) }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(14)
    }

    private func row(_ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 4)
            Text(value).font(.system(size: 16, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}
