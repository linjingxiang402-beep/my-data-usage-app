import SwiftUI

/// 每天用了多少。可以看最近 7 天，也可以看整个月；点一根柱子看那天的数字。
struct UsageChartCard: View {
    enum Span: String, CaseIterable, Identifiable {
        case week = "7 天"
        case month = "本月"
        var id: String { rawValue }
    }

    let summary: UsageSummary

    @State private var span: Span
    @State private var selected: String?

    init(summary: UsageSummary, span: Span = .week) {
        self.summary = summary
        _span = State(initialValue: span)
    }

    private var bars: [UsageSummary.Bar] { span == .week ? summary.bars : summary.monthBars }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("每天用量")
                    .font(.headline)
                Spacer()
                Picker("看多久", selection: $span) {
                    ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(selected == nil ? .secondary : .primary)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.2), value: caption)
            BarColumns(bars: bars, isDense: span == .month, selected: $selected)
                // 切换时重新长一遍。
                .id(span)
            VStack(alignment: .leading, spacing: 4) {
                if let note = summary.todayNote {
                    Text(note)
                }
                Text("从你开始用这个 App 那天起记录，之前的没有。")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .card()
        .onChange(of: span) { _, _ in selected = nil }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private var caption: String {
        guard let bar = bars.first(where: { $0.id == selected }) else { return "点一根柱子，看那天用了多少。" }
        return "\(bar.title)　\(bar.usedMB.map { "用了 " + DataAmount(megabytes: $0).text } ?? "没有记录")"
    }
}

private struct BarColumns: View {
    let bars: [UsageSummary.Bar]
    /// 整个月的时候柱子很细，放不下每根的数字。
    let isDense: Bool
    @Binding var selected: String?

    private let chartHeight: CGFloat = 110

    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasGrown = false

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                    column(bar, index: index)
                        .frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { place in
                let id = bar(at: place.x, width: space.size.width)
                selected = selected == id ? nil : id
            }
            // 横着滑可以连着看；竖着滑还是滚动页面。
            .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                selected = bar(at: drag.location.x, width: space.size.width)
            })
        }
        .frame(height: chartHeight + (isDense ? 22 : 44))
        .onAppear { hasGrown = true }
    }

    private func bar(at x: CGFloat, width: CGFloat) -> String? {
        guard width > 0, !bars.isEmpty else { return nil }
        return bars[min(bars.count - 1, max(0, Int(x / width * CGFloat(bars.count))))].id
    }

    private func column(_ bar: UsageSummary.Bar, index: Int) -> some View {
        VStack(spacing: 6) {
            if !isDense {
                Text(bar.valueText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(height: 16)
            }
            shape(bar)
                .frame(height: hasGrown || reduceMotion ? max(3, chartHeight * bar.height) : 3)
                .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.35)
                    .delay(Double(index) * (isDense ? 0.012 : 0.04)), value: hasGrown)
                .frame(height: chartHeight, alignment: .bottom)
                .opacity(selected == nil || selected == bar.id ? 1 : 0.35)
            Text(isDense && index % 7 != 0 ? " " : bar.label)
                .font(isDense ? .caption : .footnote)
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(height: 16)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement()
        .accessibilityLabel(bar.title)
        .accessibilityValue(bar.usedMB.map { DataAmount(megabytes: $0).text } ?? "没有记录")
    }

    /// 没有记录的日子只留一个小点，和「用了 0」分开。
    @ViewBuilder
    private func shape(_ bar: UsageSummary.Bar) -> some View {
        if bar.usedMB != nil {
            RoundedRectangle(cornerRadius: isDense ? 3 : 9)
                .fill(bar.isToday ? look.today : look.bar)
                .frame(width: isDense ? 7 : 30)
        } else {
            Circle()
                .fill(look.faint.opacity(bar.isFuture ? 0.35 : 0.8))
                .frame(width: 3, height: 3)
        }
    }
}

/// 每个月一共用了多少。只有一个月时没什么可比的，不显示。
struct MonthsCard: View {
    @Environment(\.look) private var look
    let months: [UsageSummary.Month]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("每月用量")
                .font(.headline)
            ForEach(months) { month in
                HStack(spacing: 10) {
                    Text(month.label)
                        .frame(width: 42, alignment: .leading)
                    LevelBar(fraction: month.fraction, color: month.isCurrent ? look.accent : look.accent.opacity(0.5))
                    Text(month.text)
                        .monospacedDigit()
                        .frame(width: 76, alignment: .trailing)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            Text("按每个月最后一次读到的数字算，这个月的还会增加。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .card()
    }
}

/// 一条细长的横条。
struct LevelBar: View {
    @Environment(\.look) private var look
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(look.track)
                if fraction > 0 {
                    Capsule().fill(color)
                        .frame(width: max(8, space.size.width * fraction))
                }
            }
        }
        .frame(height: 8)
        .animation(.spring(duration: 0.6), value: fraction)
        .accessibilityHidden(true)
    }
}
