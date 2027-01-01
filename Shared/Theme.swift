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
}

extension Color {
    /// 例如 0x1F7AE0。
    init(hex: UInt32, opacity: Double = 1) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// 「彩色方块」每一块的颜色。都够深，白字能看清。
enum TileColor {
    static let blue = fill(0x2673E0, 0x1550C8)
    static let red = fill(0xD9302B, 0x9E1B13)
    static let orange = fill(0xCC430E, 0xB3320A)
    static let purple = fill(0x6A45DB, 0x4A2BB0)
    static let green = fill(0x0B7A60, 0x07614D)
    static let pink = fill(0xB02A6B, 0x8A1C52)

    private static func fill(_ top: UInt32, _ bottom: UInt32) -> LinearGradient {
        LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
