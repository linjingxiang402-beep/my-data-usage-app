import SwiftUI

/// 大号的剩余流量。
struct BigAmount: View {
    let amount: DataAmount
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.06) {
            Text(amount.number)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .animation(.snappy, value: amount.number)
            Text(amount.unit)
                .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .combine)
    }
}

// MARK: 深海

struct SeaHero: View {
    let summary: UsageSummary?
    let status: String

    var body: some View {
        VStack(spacing: 6) {
            if let summary {
                Text(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余")
                    .font(.headline)
                BigAmount(amount: summary.remaining, size: 92)
                    .padding(.vertical, -10)
                Text("已用 \(summary.used.text) · 共 \(summary.total.text)")
                    .font(.headline)
                if let outlook = summary.outlook {
                    Label(outlook.short, systemImage: outlook.icon)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(hex: 0x0A3F94, opacity: 0.42), in: Capsule())
                        .overlay { Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1) }
                        .padding(.top, 2)
                }
            }
            Text(status)
                .font(.footnote.weight(.medium))
                .padding(.bottom, 8)
        }
        // 手机歪着时，字的一角可能露出水面，有影子才看得清。
        .shadow(color: Color(hex: 0x06225F, opacity: 0.6), radius: 7, y: 2)
        .entrance(0)
    }
}

/// 今天、每天、天数，三块都能点开。
struct TileRow: View {
    let summary: UsageSummary
    let space: Namespace.ID

    var body: some View {
        HStack(spacing: 10) {
            tile(.today, "arrow.down", 0x7BF0E0, "今天用了", summary.today)
            tile(.perDay, "gauge.with.needle", 0xFFD28A, "每天可用", summary.perDay)
            tile(.reset, "calendar", 0xFFB3C7, "后重置", "\(summary.daysUntilReset) 天")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ detail: Detail, _ icon: String, _ color: UInt32, _ title: String, _ value: String) -> some View {
        DetailLink(detail: detail, space: space) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(hex: color))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 24)
                .accessibilityHidden(true)
                Text(value)
                    .font(.title3.bold())
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .card(padding: 14)
        }
    }
}

// MARK: 彩色方块

struct TilesHero: View {
    let summary: UsageSummary
    let status: String
    let space: Namespace.ID

    var body: some View {
        VStack(spacing: 10) {
            remaining
                .entrance(0)
            HStack(spacing: 10) {
                DetailLink(detail: .today, space: space) { today }
                    .entrance(1)
                DetailLink(detail: .reset, space: space) { reset }
                    .entrance(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                DetailLink(detail: .perDay, space: space) {
                    small("gauge.with.needle", summary.perDay, "每天可用", TileColor.green)
                }
                .entrance(3)
                if let outlook = summary.outlook {
                    NavigationLink(value: Detail.perDay) {
                        small(outlook.icon, outlook.headline, outlook.caption, TileColor.pink)
                    }
                    .buttonStyle(PressStyle())
                    .entrance(4)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white, .white.opacity(0.88))
    }

    private var remaining: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余") · \(status)")
                .font(.subheadline.weight(.semibold))
            BigAmount(amount: summary.remaining, size: 88)
                .padding(.vertical, -6)
            StackedBar(summary: summary, height: 12)
            HStack {
                if summary.parts.isEmpty {
                    Text("已用 \(summary.used.text)")
                } else {
                    PartsLegend(summary: summary)
                }
                Spacer(minLength: 8)
                Text("共 \(summary.total.text)")
            }
            .font(.footnote.weight(.semibold))
            .padding(.top, 2)
        }
        .look(.colored)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            ZStack {
                summary.isLow ? TileColor.red : TileColor.blue
                Circle().fill(.white.opacity(0.08)).frame(width: 240).offset(x: 150, y: -80)
                Circle().fill(.white.opacity(0.07)).frame(width: 180).offset(x: 180, y: 90)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "arrow.down")
                .font(.title2.bold())
            Spacer(minLength: 4)
            Text(summary.today)
                .font(.title2.bold())
                .contentTransition(.numericText())
            Text("今天用了")
                .font(.subheadline.weight(.semibold))
            if let fraction = summary.details.todayFraction {
                LevelBar(fraction: min(1, fraction), color: .white)
                Text("今天额度的 \(Int((fraction * 100).rounded()))%")
                    .font(.caption.weight(.semibold))
            }
        }
        .look(.colored)
        .tile(TileColor.orange)
    }

    private var reset: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(summary.daysUntilReset) 天")
                    .font(.title2.bold())
                Spacer()
                Text("后重置")
                    .font(.subheadline.weight(.semibold))
            }
            MonthDots(details: summary.details)
        }
        .tile(TileColor.purple)
    }

    private func small(_ icon: String, _ value: String, _ title: String, _ color: LinearGradient) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2.bold())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(value)
                    .font(.title3.bold())
                    .contentTransition(.numericText())
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .tile(color, alignment: .leading)
    }
}

private extension View {
    func tile(_ color: LinearGradient, alignment: Alignment = .topLeading) -> some View {
        self
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .padding(16)
            .background(color, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(RoundedRectangle(cornerRadius: 24))
    }
}

/// 一个点是一天：过去的淡，今天圈起来，剩下的亮。
private struct MonthDots: View {
    let details: UsageDetails

    var body: some View {
        VStack(spacing: 7) {
            ForEach(0..<4) { row in
                HStack(spacing: 0) {
                    ForEach(1..<9) { column in
                        let day = row * 8 + column
                        Circle()
                            .fill(.white.opacity(day > details.daysInMonth ? 0 : day < details.dayOfMonth ? 0.34 : 1))
                            .frame(width: 10, height: 10)
                            .overlay {
                                if day == details.dayOfMonth {
                                    Circle().strokeBorder(.white, lineWidth: 2).frame(width: 17, height: 17)
                                }
                            }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: 发光圆环

struct RingsHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFilled = false

    let summary: UsageSummary?
    let status: String
    let space: Namespace.ID

    var body: some View {
        VStack(spacing: 18) {
            Rings(summary: summary, width: 26, isFilled: isFilled || reduceMotion)
                .frame(width: 292, height: 292)
                .overlay {
                    if let summary {
                        VStack(spacing: 0) {
                            BigAmount(amount: summary.remaining, size: 42)
                            Text(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 112)
                    }
                }
            if let summary {
                HStack(spacing: 10) {
                    legend(.perDay, "剩余流量", "\(Int((summary.remainingFraction * 100).rounded()))%", "每天可用 \(summary.perDay)",
                           summary.isLow ? Rings.alarm[1] : Rings.remaining[1])
                    legend(.today, "今天用了", summary.today, todayShare(summary), Rings.today[1])
                    legend(.reset, "后重置", "\(summary.daysUntilReset) 天", "今天是第 \(summary.details.dayOfMonth) 天", Rings.month[1])
                }
                .fixedSize(horizontal: false, vertical: true)
                .entrance(1)
            }
            Text(status)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.spring(duration: 1.3, bounce: 0.18).delay(0.15)) { isFilled = true }
        }
    }

    private func todayShare(_ summary: UsageSummary) -> String {
        summary.details.todayFraction.map { "额度的 \(Int(($0 * 100).rounded()))%" } ?? " "
    }

    private func legend(_ detail: Detail, _ title: String, _ value: String, _ note: String, _ color: Color) -> some View {
        DetailLink(detail: detail, space: space) {
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(title)
                }
                .font(.footnote.weight(.semibold))
                Text(value)
                    .font(.title3.bold())
                    .contentTransition(.numericText())
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .card(padding: 12)
        }
    }
}

/// 黑底，上面透出一点光。
struct RingsBackdrop: View {
    let color: Color

    var body: some View {
        ZStack {
            Color(hex: 0x05070D)
            RadialGradient(colors: [color.opacity(0.34), color.opacity(0)], center: UnitPoint(x: 0.5, y: 0.27),
                           startRadius: 20, endRadius: 360)
        }
    }
}
