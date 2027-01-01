import Foundation

/// 会晃的水面。水整体像钟摆一样绕着水平位置来回晃，上面再叠加会传开的小波纹。
/// 只管计算，不管怎么画，所以可以直接测试。
struct WaterSurface: Equatable, Sendable {
    static let count = 64

    /// 水面和手机底边的夹角（弧度）。正数表示右边的水面低。
    private(set) var angle = 0.0
    private(set) var spin = 0.0
    private(set) var time = 0.0
    private var ripples = [Double](repeating: 0, count: count)
    private var speeds = [Double](repeating: 0, count: count)

    /// 倾斜再厉害，水面也不超过这个角度，不然会把字全露出来。
    static let steepest = 0.56

    /// 手机歪了多少，水面就该往反方向转多少，这样看起来始终是平的。
    /// 参数是重力在手机坐标里的方向：竖着拿时是 (0, -1)，往右歪时 x 是正数。
    static func levelAngle(gravityX x: Double, gravityY y: Double) -> Double {
        // 手机平放时看不出哪边是下，越平越不倾斜。
        let upright = (x * x + y * y).squareRoot()
        let trust = min(1, max(0, (upright - 0.12) / 0.35))
        let angle = -atan2(x, max(abs(y), 0.0001)) * trust
        return steepest * tanh(angle / steepest)
    }

    mutating func step(_ seconds: Double, toward target: Double) {
        // 切回来时可能隔了很久，不用把中间都补算一遍。
        let total = min(max(0, seconds), 0.1)
        guard total > 0 else { return }
        let steps = Int((total * 240).rounded(.up))
        let dt = total / Double(steps)
        for _ in 0..<steps {
            spin += (-30 * (angle - target) - 1.7 * spin) * dt
            angle += spin * dt
            for i in 0..<Self.count {
                let left = ripples[max(0, i - 1)], right = ripples[min(Self.count - 1, i + 1)]
                speeds[i] += (2600 * (left + right - 2 * ripples[i]) - 9 * ripples[i] - 1.5 * speeds[i]) * dt
            }
            // 水撞到两边的壁，激起波纹。
            speeds[1] -= spin * 156 * dt
            speeds[Self.count - 2] += spin * 156 * dt
            for i in 0..<Self.count { ripples[i] = min(60, max(-60, ripples[i] + speeds[i] * dt)) }
            time += dt
        }
    }

    /// 在某个位置点一下，溅起水花。place 是 0...1。
    mutating func splash(at place: Double, strength: Double = 260) {
        let center = min(1, max(0, place)) * Double(Self.count - 1)
        for i in 0..<Self.count {
            let distance = (Double(i) - center) / 2.4
            speeds[i] += strength * exp(-distance * distance)
        }
    }

    /// 每个位置的水面比平均高度低多少（和屏幕坐标一样，往下是正）。
    func heights(width: Double) -> [Float] {
        let slope = tan(angle)
        return (0..<Self.count).map { i in
            let place = Double(i) / Double(Self.count - 1)
            let swell = sin(place * 7.5 + time * 1.25) * 4.2
                + sin(place * 13.1 - time * 1.9 + 1) * 2
                + sin(place * 23 - time * 2.7) * 0.9
            return Float(slope * (place - 0.5) * width + ripples[i] + swell)
        }
    }
}
