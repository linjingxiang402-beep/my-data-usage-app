import SwiftUI

/// 三个发光的圆环：剩余流量、今天用了额度的几成、这个月过了多少。
struct Rings: View {
    static let remaining = [Color(hex: 0x2B6BFF), Color(hex: 0x4FD8FF)]
    static let today = [Color(hex: 0x25D366), Color(hex: 0xC6FF4F)]
    static let month = [Color(hex: 0xFF4D7D), Color(hex: 0xFF9F5A)]
    static let alarm = [Color(hex: 0xE5383B), Color(hex: 0xFF7A59)]

    let summary: UsageSummary?
    let width: CGFloat
    /// 进场动画用：还没出现时是空的。
    var isFilled = true
    var glow: CGFloat = 12

    var body: some View {
        ZStack {
            ring(0, summary?.remainingFraction ?? 0, summary?.isLow == true ? Self.alarm : Self.remaining)
            ring(1, summary?.details.todayFraction ?? 0, Self.today)
            ring(2, summary?.details.monthProgress ?? 0, Self.month)
        }
        .accessibilityHidden(true)
    }

    private func ring(_ index: Int, _ fraction: Double, _ colors: [Color]) -> some View {
        let shown = isFilled ? min(1, max(0, fraction)) : 0
        let inset = width / 2 + CGFloat(index) * (width + width * 0.16)
        return ZStack {
            Circle()
                .trim(from: 0, to: shown)
                .stroke(AngularGradient(colors: colors, center: .center, startAngle: .degrees(0),
                                        endAngle: .degrees(max(1, 360 * shown))),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: colors[1].opacity(glow > 0 ? 0.5 : 0), radius: glow)
            // 快满一圈时，头会盖在尾巴上面。
            Color.clear
                .overlay(alignment: .top) {
                    Circle()
                        .fill(colors[1])
                        .frame(width: width, height: width)
                        .shadow(color: .black.opacity(shown > 0.9 ? 0.3 : 0), radius: 3, x: 3)
                        .offset(y: -width / 2)
                }
                .rotationEffect(.degrees(360 * shown))
        }
        // 是 0 的时候，圆头会留下一个点。
        .opacity(shown > 0 ? 1 : 0)
        .background {
            Circle().stroke(colors[0].opacity(0.24), lineWidth: width)
        }
        .padding(inset)
    }
}
