import SwiftUI

/// 起伏的水面。above 是 true 时画水面以上的部分，用来给文字分两种颜色。
struct Water: Shape {
    /// 剩余比例，0...1。
    var level: Double
    /// 波浪走到哪了，每加 1 走完一个浪。
    var phase = 0.15
    var waveHeight: CGFloat = 5
    var above = false

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let level = min(1, max(0, level))
        // 全满时也留一点空，才看得见水面；见底时浪变小。
        let surface = rect.maxY - rect.height * level * 0.93
        let height = waveHeight * min(1, level * 12)
        let edge = above ? rect.minY : rect.maxY

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: edge))
        var x = rect.minX
        while true {
            let angle = ((x - rect.minX) / rect.width * 1.3 + phase) * 2 * .pi
            path.addLine(to: CGPoint(x: x, y: surface + sin(angle) * height))
            if x >= rect.maxX { break }
            x = min(x + 3, rect.maxX)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: edge))
        path.closeSubpath()
        return path
    }
}

/// 同样的内容，水面以下是白字，水面以上是普通颜色的字。
struct TwoTone<Content: View>: View {
    let water: Water
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            content
                .foregroundStyle(Color.primary)
                .mask { dry }
            content
                .foregroundStyle(Color.white)
                .mask { water }
                .accessibilityHidden(true)
        }
    }

    private var dry: Water {
        var dry = water
        dry.above = true
        return dry
    }
}

// MARK: 「流量水位」小组件

struct WaterBackground: View {
    let summary: UsageSummary

    var body: some View {
        ZStack {
            Color(uiColor: .secondarySystemGroupedBackground)
            Water(level: summary.remainingFraction, phase: 0.6)
                .fill(Theme.water(isLow: summary.isLow))
                .opacity(0.35)
            Water(level: summary.remainingFraction)
                .fill(Theme.water(isLow: summary.isLow))
        }
    }
}

struct WaterLevelView: View {
    let summary: UsageSummary
    let isWide: Bool

    var body: some View {
        TwoTone(water: Water(level: summary.remainingFraction)) {
            content
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(17)
                }
        }
        .overlay(alignment: .topTrailing) {
            // 图标画在上面那层，这里只负责接住手指。
            RefreshButton(color: .clear)
                .padding(16)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isWide {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    title
                    number(size: 50)
                    Spacer(minLength: 4)
                    small("共 \(summary.total.text)")
                    small(summary.freshness)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 5) {
                    row("今天用了", summary.today)
                    row("每天可用", summary.perDay)
                    row("重置还有", "\(summary.daysUntilReset) 天")
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                title
                number(size: 40)
                Spacer(minLength: 4)
                Text("今天 \(summary.today)")
                    .font(.system(size: 13, weight: .semibold))
                small("\(summary.daysUntilReset) 天后重置")
                small(summary.freshness)
            }
        }
    }

    private var title: some View {
        Text(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余")
            .font(.system(size: 13, weight: .medium))
    }

    private func number(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(summary.remaining.number)
                .font(.system(size: size, weight: .bold, design: .rounded))
            Text(summary.remaining.unit)
                .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
        }
        .invalidatableContent()
        .accessibilityElement(children: .combine)
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13))
            Text(value).font(.system(size: 15, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}
