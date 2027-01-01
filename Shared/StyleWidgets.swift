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

/// 天空、太阳和海。流量用得越多，海面越低。
struct SeaWidgetBackground: View {
    @Environment(\.colorScheme) private var scheme
    let summary: UsageSummary

    var body: some View {
        let isNight = scheme == .dark
        GeometryReader { space in
            let width = space.size.width, height = space.size.height
            // 文字都在水面以下，所以海面只在上面一小段里升降。
            let depth = 0.24 + 0.18 * (1 - summary.remainingFraction)
            let sea = height * CGFloat(depth)
            let sun = CGPoint(x: width * 0.66, y: sea - 17)
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: sky(isNight), startPoint: .top, endPoint: UnitPoint(x: 0.5, y: sea / height))
                RadialGradient(colors: [(isNight ? Color(hex: 0xDCE8FF) : Color(hex: 0xFFE2A8)).opacity(0.9), .clear],
                               center: UnitPoint(x: sun.x / width, y: sun.y / height), startRadius: 4, endRadius: 52)
                Circle()
                    .fill(isNight ? Color(hex: 0xE6EEFF) : Color(hex: 0xFFF6DA))
                    .frame(width: 22, height: 22)
                    .position(sun)
                Water(level: 1.03 - depth, phase: 0.62, waveHeight: 3)
                    .fill(Color(hex: isNight ? 0x1B3D78 : 0x5DB4EC))
                Water(level: 1 - depth, waveHeight: 3.5)
                    .fill(LinearGradient(colors: water(isNight), startPoint: UnitPoint(x: 0.5, y: sea / height), endPoint: .bottom))
                light(from: sea, width: width, height: height)
                    .opacity(isNight ? 0.5 : 1)
                bubbles(from: sea, width: width, height: height)
            }
        }
    }

    private func sky(_ isNight: Bool) -> [Color] {
        if isNight { return [Color(hex: 0x070D22), Color(hex: 0x24355F)] }
        return summary.isLow ? [Color(hex: 0x8E3F5C), Color(hex: 0xFF8C5A)] : [Color(hex: 0x86B8F0), Color(hex: 0xFBE3C6)]
    }

    private func water(_ isNight: Bool) -> [Color] {
        isNight ? [Color(hex: 0x1A5AA6), Color(hex: 0x0A2C66), Color(hex: 0x04102E)]
            : [Color(hex: 0x1A8EDB), Color(hex: 0x0C55BE), Color(hex: 0x06225F)]
    }

    private func light(from sea: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        Path { path in
            for (top, size) in [(0.16, 0.05), (0.42, 0.07), (0.6, 0.04), (0.86, 0.06)] {
                let spread = (top - 0.5) * 0.5
                path.move(to: CGPoint(x: width * top, y: sea + 3))
                path.addLine(to: CGPoint(x: width * (top + size), y: sea + 3))
                path.addLine(to: CGPoint(x: width * (top + size * 2.4 + spread), y: height))
                path.addLine(to: CGPoint(x: width * (top - size + spread), y: height))
                path.closeSubpath()
            }
        }
        .fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)],
                             startPoint: UnitPoint(x: 0.5, y: sea / height), endPoint: UnitPoint(x: 0.5, y: 0.9)))
        .blur(radius: 4)
    }

    private func bubbles(from sea: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        ForEach([0, 1, 2, 3, 4, 5], id: \.self) { index in
            let size = CGFloat([7, 4, 5, 3, 6, 4][index])
            Circle()
                .strokeBorder(.white.opacity(0.4), lineWidth: 1)
                .frame(width: size, height: size)
                .position(x: width * [0.93, 0.86, 0.72, 0.55, 0.64, 0.95][index],
                          y: sea + (height - sea) * [0.3, 0.42, 0.2, 0.34, 0.72, 0.8][index])
        }
    }
}

struct SeaWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    let summary: UsageSummary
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
        .shadow(color: Color(hex: 0x06225F, opacity: 0.5), radius: 3, y: 1)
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

    private var skyInk: Color { scheme == .dark || summary.isLow ? .white : Color(hex: 0x0B2A55) }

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
                        WidgetAmount(amount: summary.remaining, size: isWide ? 19 : 15)
                            .frame(width: isWide ? 58 : 44)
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
