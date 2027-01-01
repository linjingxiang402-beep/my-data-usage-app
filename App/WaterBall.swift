import SwiftUI

/// 首页正中的水球。水位就是剩余流量，数字在水面上下是两种颜色。
struct WaterBall: View {
    let summary: UsageSummary
    /// App 不在前台时停下来，省电。
    let isMoving: Bool

    private let size: CGFloat = 244

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 正在显示的水位。刚打开时从 0 涨上来。
    @State private var level = 0.0

    var body: some View {
        ZStack {
            // 不动的部分放在外面，不用每一帧都重画，尤其是阴影。
            Circle()
                .fill(Theme.card)
                .shadow(color: (summary.isLow ? Theme.red : Theme.blue).opacity(0.3), radius: 22, y: 10)
            text
                .foregroundStyle(Color.primary)
            TimelineView(.animation(paused: !isMoving || reduceMotion)) { timeline in
                // 取余数，免得数字太大、算不准。
                water(time: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            }
            .clipShape(Circle())
            Circle()
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 3)
        }
        .frame(width: size, height: size)
        .onChange(of: summary.remainingFraction, initial: true) { _, new in
            withAnimation(reduceMotion ? nil : .spring(duration: 1.5, bounce: 0.3)) { level = new }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("\(summary.remaining.text)，共 \(summary.total.text)")
    }

    /// 前面那层水不透明，正好盖住下面的深色字，再把白字画在水里。
    private func water(time: Double) -> some View {
        let front = Water(level: level, phase: time * 0.32, waveHeight: 7)
        let back = Water(level: level, phase: 0.45 - time * 0.21, waveHeight: 9)
        return ZStack {
            back.fill(Theme.water(isLow: summary.isLow)).opacity(0.35)
            front.fill(Theme.water(isLow: summary.isLow))
            ZStack {
                Bubbles(time: time)
                text
                    .foregroundStyle(Color.white)
            }
            .mask { front }
        }
    }

    private var title: String { summary.isFromEarlierMonth ? "上月剩余" : "本月剩余" }

    private var text: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.medium))
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(summary.remaining.number)
                    .font(.system(size: 66, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: summary.remaining.number)
                Text(summary.remaining.unit)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
            }
            Text("共 \(summary.total.text)")
                .font(.subheadline.weight(.medium))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 20)
        .frame(width: size, height: size)
    }
}

/// 水里慢慢往上冒的小气泡。
private struct Bubbles: View {
    let time: Double

    /// 横向位置、大小、快慢、从哪里开始。
    private static let all: [(x: Double, radius: Double, speed: Double, start: Double)] = [
        (0.24, 3, 0.060, 0.10), (0.36, 5, 0.045, 0.55), (0.47, 2.5, 0.080, 0.30), (0.58, 4, 0.052, 0.80),
        (0.66, 2, 0.095, 0.05), (0.76, 4.5, 0.048, 0.42), (0.30, 2, 0.088, 0.72), (0.70, 3, 0.070, 0.92),
    ]

    var body: some View {
        Canvas { context, size in
            for bubble in Self.all {
                let progress = (time * bubble.speed + bubble.start).truncatingRemainder(dividingBy: 1)
                let sway = sin(time * 1.3 + bubble.start * 20) * 4
                let center = CGPoint(x: size.width * bubble.x + sway, y: size.height * (1 - progress))
                let box = CGRect(x: center.x - bubble.radius, y: center.y - bubble.radius,
                                 width: bubble.radius * 2, height: bubble.radius * 2)
                // 刚出现和快到顶时都是透明的，不会突然冒出来或消失。
                context.fill(Path(ellipseIn: box), with: .color(.white.opacity(0.3 * sin(progress * .pi))))
            }
        }
    }
}
