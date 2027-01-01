import SwiftUI

/// App 的三种样子，右上角可以随时换。
enum AppStyle: String, CaseIterable, Identifiable {
    case sea, tiles, rings

    var id: Self { self }

    var title: String {
        switch self {
        case .sea: return "深海"
        case .tiles: return "彩色方块"
        case .rings: return "发光圆环"
        }
    }

    /// 顶上按钮和状态栏的深浅。nil 是跟着手机。
    func barScheme(_ sky: SeaSky, isUnderwater: Bool) -> ColorScheme? {
        switch self {
        case .sea: return isUnderwater || sky.isDark ? .dark : .light
        case .tiles: return nil
        case .rings: return .dark
        }
    }

    var icon: String {
        switch self {
        case .sea: return "water.waves"
        case .tiles: return "square.grid.2x2"
        case .rings: return "circle.circle"
        }
    }

    var look: Look {
        switch self {
        case .sea: return .sea
        case .tiles: return .tiles
        case .rings: return .rings
        }
    }
}

/// 点进去能看到更多的三页。
enum Detail: String, Hashable {
    case today, perDay, reset

    var title: String {
        switch self {
        case .today: return "今天"
        case .perDay: return "够不够用"
        case .reset: return "重置日期"
        }
    }
}

/// 卡片、文字和图表用什么颜色。
struct Look {
    let ink: Color
    let faint: Color
    let card: Color
    let border: Color
    let track: Color
    let carried: Color
    let plan: Color
    let bar: LinearGradient
    let today: LinearGradient
    /// 折线和滑块。
    let accent: Color
    let button: Color
    let buttonInk: Color

    private static func fade(_ top: UInt32, _ bottom: UInt32) -> LinearGradient {
        LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .top, endPoint: .bottom)
    }

    static let sea = Look(
        ink: .white, faint: .white.opacity(0.82), card: Color(hex: 0x062A5C, opacity: 0.5), border: .white.opacity(0.18),
        track: .white.opacity(0.24), carried: Color(hex: 0x7BF0E0), plan: .white,
        bar: fade(0x9FDCFF, 0x4FAEF5), today: fade(0xB9FFF3, 0x4BE0CB),
        accent: Color(hex: 0x7BF0E0), button: .white, buttonInk: Color(hex: 0x0C55BE))

    static let tiles = Look(
        ink: .primary, faint: .secondary, card: Theme.card, border: .clear,
        track: Theme.track, carried: Theme.teal, plan: Theme.blue,
        bar: fade(0x7FB5F7, 0x5A9BEA), today: fade(0xFF8A4C, 0xD9480F),
        accent: Theme.blue, button: Theme.buttonBlue, buttonInk: .white)

    static let rings = Look(
        ink: .white, faint: .white.opacity(0.72), card: .white.opacity(0.1), border: .clear,
        track: .white.opacity(0.14), carried: Color(hex: 0x4FE3D0), plan: Color(hex: 0x3D8BFF),
        bar: fade(0x2FAE6A, 0x1E7F4C), today: fade(0xC6FF4F, 0x25D366),
        accent: Color(hex: 0x7BEA5B), button: Color(hex: 0x2563EB), buttonInk: .white)

    /// 「彩色方块」点进去以后，整页都是那一块的颜色。
    static let colored = Look(
        ink: .white, faint: .white.opacity(0.86), card: .black.opacity(0.2), border: .clear,
        track: .white.opacity(0.26), carried: Color(hex: 0x7BF0E0), plan: .white,
        bar: fade(0x7CC4FF, 0x3D8BFF), today: fade(0xFF9F45, 0xE8710A),
        accent: Color(hex: 0xFFE58A), button: .white, buttonInk: .black)
}

private struct LookKey: EnvironmentKey {
    static let defaultValue = Look.tiles
}

extension EnvironmentValues {
    var look: Look {
        get { self[LookKey.self] }
        set { self[LookKey.self] = newValue }
    }
}

extension View {
    /// 里面的卡片和文字都跟着换颜色。
    func look(_ look: Look) -> some View {
        environment(\.look, look).foregroundStyle(look.ink)
    }

    /// 次要的文字。不用系统的 .secondary，它在彩色背景上太暗。
    func faint() -> some View { modifier(Faint()) }

    func card(padding: CGFloat = 18) -> some View { modifier(Card(padding: padding)) }

    /// 进场：一个接一个浮上来。
    func entrance(_ order: Int) -> some View { modifier(Entrance(order: order)) }
}

private struct Card: ViewModifier {
    @Environment(\.look) private var look
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(padding)
            .background(look.card, in: RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(look.border, lineWidth: 1) }
            .contentShape(RoundedRectangle(cornerRadius: 24))
    }
}

private struct Faint: ViewModifier {
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content.foregroundStyle(look.faint)
    }
}

private struct Entrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false
    let order: Int

    func body(content: Content) -> some View {
        let isHere = hasArrived || reduceMotion
        content
            .opacity(isHere ? 1 : 0)
            .scaleEffect(isHere ? 1 : 0.94)
            .offset(y: isHere ? 0 : 36)
            .onAppear {
                withAnimation(.spring(duration: 0.7, bounce: 0.28).delay(0.1 + Double(order) * 0.07)) { hasArrived = true }
            }
    }
}

/// 按下去会缩一点。
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.45), value: configuration.isPressed)
    }
}

/// 点了以后，这张卡片放大展开成一整页。
struct DetailLink<Content: View>: View {
    let detail: Detail
    let space: Namespace.ID
    @ViewBuilder let content: Content

    var body: some View {
        NavigationLink(value: detail) { content }
            .buttonStyle(PressStyle())
            .matchedTransitionSource(id: detail, in: space) {
                $0.clipShape(RoundedRectangle(cornerRadius: 24))
            }
            .accessibilityHint("点开看更多")
    }
}
