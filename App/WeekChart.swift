import SwiftUI

/// 最近 7 天的柱状图。没有记录的日子画横线，不画成 0。
struct WeekChart: View {
    let bars: [UsageSummary.Bar]

    private let chartHeight: CGFloat = 96

    var body: some View {
        HStack(spacing: 0) {
            ForEach(bars) { bar in
                VStack(spacing: 6) {
                    Text(bar.valueText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    column(bar)
                        .frame(height: chartHeight, alignment: .bottom)
                    Text(bar.label)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(bar.label)
                .accessibilityValue(bar.usedMB.map { DataAmount(megabytes: $0).text } ?? "没有记录")
            }
        }
    }

    @ViewBuilder
    private func column(_ bar: UsageSummary.Bar) -> some View {
        if bar.usedMB != nil {
            RoundedRectangle(cornerRadius: 5)
                .fill(Theme.blue)
                .frame(width: 25, height: max(3, chartHeight * bar.height))
        } else {
            Color.clear.frame(width: 25)
        }
    }
}
