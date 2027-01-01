import Foundation

/// 会晃的水面。左右像钟摆一样来回晃，上下像弹簧一样升降，上面再叠加会传开的波纹。
/// 海上本来就有的浪在 OceanWaves 里。
/// 只管计算，不管怎么画，所以可以直接测试。
struct WaterSurface: Equatable, Sendable {
    static let count = 64

    /// 水面和手机底边的夹角（弧度）。正数表示右边的水面低。
    private(set) var angle = 0.0
    private(set) var spin = 0.0
    private(set) var time = 0.0
    /// 前后倾斜或上下晃动，让水面升了多高（点，往上是正）。
    private(set) var lift = 0.0
    private(set) var liftSpeed = 0.0
    /// 平时拿着手机的角度。每个人拿法不一样，所以只看比平时多歪了多少。
    private var usualLean: Double?
    /// 每个位置的水面被激起的波纹推低了多少（和屏幕坐标一样，往下是正）。
    private(set) var ripples = [Double](repeating: 0, count: count)
    private var speeds = [Double](repeating: 0, count: count)

    /// 倾斜再厉害，水面也不超过这个角度，不然会把字全露出来。
    static let steepest = 0.56
    /// 水面最多升多高、降多低。字在水里，降得太低会露出来，所以降得少。
    static let highest = 170.0
    static let lowest = -50.0

    /// 海面自己也会慢慢起伏，像真的海一样一口气一口气地涨落。
    var swell: Double { 8 * sin(time * 0.82) + 5 * sin(time * 1.31 + 1) }

    /// 手机歪了多少，水面就该往反方向转多少，这样看起来始终是平的。
    /// 参数是重力在手机坐标里的方向：竖着拿时是 (0, -1)，往右歪时 x 是正数。
    static func levelAngle(gravityX x: Double, gravityY y: Double) -> Double {
        // 手机平放时看不出哪边是下，越平越不倾斜。
        let upright = (x * x + y * y).squareRoot()
        let trust = min(1, max(0, (upright - 0.12) / 0.35))
        let angle = -atan2(x, max(abs(y), 0.0001)) * trust
        return steepest * tanh(angle / steepest)
    }

    /// 手机往后仰了多少：竖着是 0，屏幕朝上平放是 90 度。
    static func leanAngle(gravityX x: Double, gravityY y: Double, gravityZ z: Double) -> Double {
        atan2(-z, (x * x + y * y).squareRoot())
    }

    /// 往后仰，水漫上来；往前倾，水退下去。
    static func liftTarget(lean: Double) -> Double {
        let limit = lean > 0 ? highest - 20 : -lowest - 5
        return limit * tanh(lean * 270 / limit)
    }

    /// 海面平时离屏幕顶上 level 点时，最后真正升多高：快碰到标题就越升越慢，不会盖住它。
    /// 整个屏幕都在水下时没有标题要让，想升多高都行。
    static func shownLift(_ lift: Double, level: Double) -> Double {
        let room = level - 126
        guard lift > 0, room > 0 else { return lift }
        return room * tanh(lift / room)
    }

    /// 停了一阵再回来时，拿手机的角度可能变了，重新认一次。
    mutating func forgetUsualLean() { usualLean = nil }

    /// angle 是水面该转到的角度，lean 是手机往后仰的角度（还不知道就是 nil），
    /// push 是手机往上加速的快慢，单位是重力加速度。
    mutating func step(_ seconds: Double, toward target: Double, lean: Double? = nil, push: Double = 0) {
        // 切回来时可能隔了很久，不用把中间都补算一遍。
        let total = min(max(0, seconds), 0.1)
        guard total > 0 else { return }
        let steps = Int((total * 240).rounded(.up))
        let dt = total / Double(steps)
        var goal = 0.0
        if let lean {
            // 一直保持新的角度，几秒后它就成了平时的角度，海面回到代表流量的高度。
            let usual = usualLean ?? lean
            usualLean = usual + (lean - usual) * (1 - exp(-total / 7))
            goal = Self.liftTarget(lean: lean - usual)
        }
        let jolt = min(3, max(-3, push))
        for _ in 0..<steps {
            spin += (-30 * (angle - target) - 1.7 * spin) * dt
            angle += spin * dt
            // 手机猛地往上，水跟不上，就先往下掉。
            liftSpeed += (-24 * (lift - goal) - 2.1 * liftSpeed - 1800 * jolt) * dt
            lift += liftSpeed * dt
            if lift > Self.highest || lift < Self.lowest {
                lift = min(Self.highest, max(Self.lowest, lift))
                liftSpeed = 0
            }
            for i in 0..<Self.count {
                let left = ripples[max(0, i - 1)], right = ripples[min(Self.count - 1, i + 1)]
                speeds[i] += (2600 * (left + right - 2 * ripples[i]) - 9 * ripples[i] - 1.5 * speeds[i]) * dt
            }
            // 水撞到两边的壁，激起波纹。
            speeds[1] -= spin * 156 * dt
            speeds[Self.count - 2] += spin * 156 * dt
            // 上下晃的时候，中间和两边一高一低。
            if jolt != 0 {
                for i in 0..<Self.count {
                    speeds[i] += 700 * jolt * cos(2 * Double.pi * Double(i) / Double(Self.count - 1)) * dt
                }
            }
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
}
