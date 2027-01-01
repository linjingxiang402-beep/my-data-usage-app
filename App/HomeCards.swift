import SwiftUI

extension UsageSummary.Outlook {
    var icon: String {
        switch self {
        case .enough: return "checkmark"
        case .runsOut: return "exclamationmark.triangle.fill"
        case .needsDays: return "clock"
        }
    }

    /// 方块里的大字和小字。
    var headline: String {
        switch self {
        case .enough: return "够用"
        case .runsOut(let day): return day.trimmingCharacters(in: .whitespaces)
        case .needsDays(let days): return "再记 \(days) 天"
        }
    }

    var caption: String {
        switch self {
        case .enough: return "照这样到月底"
        case .runsOut: return "照这样会用完"
        case .needsDays: return "就能估算够不够"
        }
    }
}

/// 总量里有几份：上月留下、本月套餐……
struct PartsCard: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PartsLegend(summary: summary)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            StackedBar(summary: summary, height: 10)
            if summary.hasCarriedOver {
                Text("先扣上月留下的，到这个月底没用完就没有了。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

/// 颜色点加文字，例如「● 上月留下 10.4 GB」。
struct PartsLegend: View {
    @Environment(\.look) private var look
    let summary: UsageSummary

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(summary.parts.enumerated()), id: \.element.id) { index, part in
                HStack(spacing: 6) {
                    Circle()
                        .fill(look.color(ofPart: index))
                        .frame(width: 9, height: 9)
                    Text(part.title)
                    Text(part.remaining)
                        .bold()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// 一根条里分几段，空的部分是已经用掉的。
struct StackedBar: View {
    @Environment(\.look) private var look
    let summary: UsageSummary
    let height: CGFloat

    var body: some View {
        GeometryReader { space in
            let shares = summary.parts.isEmpty ? [0, summary.remainingFraction] : summary.parts.map(\.share)
            HStack(spacing: 3) {
                ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
                    if share > 0 {
                        Capsule()
                            .fill(look.color(ofPart: index))
                            .frame(width: max(height, (space.size.width - 6) * share))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(look.track, in: Capsule())
            .animation(.spring(duration: 0.7), value: shares)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private extension Look {
    func color(ofPart index: Int) -> Color {
        switch index {
        case 0: return carried
        case 1: return plan
        default: return accent.opacity(0.6)
        }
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
    @Environment(\.look) private var look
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
                .tint(look.accent)
        }
        .card()
    }
}
