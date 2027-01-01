import SwiftUI
import WidgetKit

enum Theme {
    static let blue = Color(red: 0x1F / 255, green: 0x7A / 255, blue: 0xE0 / 255)
    static let buttonBlue = Color(red: 0x1F / 255, green: 0x6F / 255, blue: 0xCC / 255)
    static let red = Color(red: 0xD9 / 255, green: 0x30 / 255, blue: 0x25 / 255)
    static let teal = Color(red: 0x0B / 255, green: 0x7F / 255, blue: 0x86 / 255)
    static let indigo = Color(red: 0x4B / 255, green: 0x55 / 255, blue: 0xC4 / 255)
    static let page = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let track = Color.primary.opacity(0.1)

    /// 水的颜色，上浅下深。上面那个也够深，白字能看清。
    static func water(isLow: Bool) -> LinearGradient {
        LinearGradient(colors: isLow
            ? [red, Color(red: 0x9E / 255, green: 0x1B / 255, blue: 0x13 / 255)]
            : [Color(red: 0x1F / 255, green: 0x74 / 255, blue: 0xD6 / 255),
               Color(red: 0x15 / 255, green: 0x50 / 255, blue: 0xA3 / 255)],
            startPoint: .top, endPoint: .bottom)
    }
}

/// 剩余流量的进度条。
struct RemainingBar: View {
    let fraction: Double
    let isLow: Bool
    let height: CGFloat

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if fraction > 0 {
                    Capsule()
                        .fill(isLow ? Theme.red : Theme.blue)
                        .frame(width: max(height, space.size.width * fraction))
                        .widgetAccentable()
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("剩余")
        .accessibilityValue("\(Int((fraction * 100).rounded()))%")
    }
}

/// 大号数字加小号单位，例如「80.4 GB」。
struct AmountText: View {
    let amount: DataAmount
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.1) {
            Text(amount.number)
                .font(.system(size: size, weight: .bold))
            Text(amount.unit)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .combine)
    }
}
