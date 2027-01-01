import SwiftUI

/// 总量里有几份：上月留下、本月套餐……
struct PartsCard: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(summary.parts) { part in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(part.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(part.text)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    LevelBar(fraction: part.fraction, color: part.title == summary.parts.first?.title ? Theme.teal : Theme.blue)
                }
                .accessibilityElement(children: .combine)
            }
            if summary.hasCarriedOver {
                Text("先扣上月留下的，到这个月底没用完就没有了。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

struct Tile: View {
    let icon: String
    let color: Color
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(height: 24)
                .accessibilityHidden(true)
            Text(value)
                .font(.headline)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// 照现在的用法够不够用到月底。
struct OutlookCard: View {
    let outlook: UsageSummary.Outlook

    var body: some View {
        Label {
            Text(outlook.text)
        } icon: {
            switch outlook {
            case .enough:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .runsOut:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .needsDays:
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .card(padding: 14)
    }
}

struct WarningCard: View {
    let text: String
    let showReason: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(text)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .font(.subheadline)
            Button("查看出错原因", action: showReason)
                .font(.subheadline.bold())
        }
        .card()
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
    }
}
