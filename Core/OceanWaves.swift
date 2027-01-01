import Foundation

/// 海上的浪：几十个大小、方向、快慢都不同的浪加在一起，和真的海一样。
/// 每个浪在一块正方形的海面上都正好是整数个，所以这块海面可以无限拼接。
struct OceanWaves: Sendable {
    struct Wave: Equatable, Sendable {
        /// 两个方向上各有几个浪，都是整数。
        let across: Double
        let along: Double
        /// 浪高，单位是米。
        let height: Double
        /// 每秒转过多少弧度。长浪走得快，短浪走得慢。
        let speed: Double
        let start: Double
    }

    static let count = 72
    /// 这块海面的边长，单位是米。和 Sea.metal 里的 tile 一样。
    static let size = 2.6

    let waves: [Wave]

    init(seed: UInt32 = 20_270_101) {
        // 每次都用同一串随机数，海的样子才固定，也才能测试。
        var state = seed
        func random() -> Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state) / 4_294_967_296
        }
        waves = (0..<Self.count).map { index in
            let place = (Double(index) + random()) / Double(Self.count)
            let wanted = 1.2 * pow(46 / 1.2, place)
            let spread = (random() + random() + random() - 1.5) * 1.5
            let direction = 0.5 + spread
            let across = (wanted * sin(direction)).rounded()
            var along = (wanted * cos(direction)).rounded()
            if across == 0, along == 0 { along = 1 }
            let number = (across * across + along * along).squareRoot()
            let k = number * 2 * Double.pi / Self.size
            let height = 0.0108 * pow(number, -1.08) * (0.6 + 0.8 * random())
            // 大浪靠重力，小波纹靠水的表面张力。
            let speed = (9.81 * k + 7.3e-5 * k * k * k).squareRoot()
            return Wave(across: across, along: along, height: height, speed: speed, start: random() * 2 * Double.pi)
        }
    }

    /// 某一时刻的样子，按显卡要的顺序排好：横、竖、高、转到哪了。
    /// strength 是浪比平时大几倍。
    func table(at seconds: Double, strength: Double = 1) -> [SIMD4<Float>] {
        waves.map { wave in
            // 先用双精度算好再交给显卡，开多久都不会抖。
            let phase = (wave.start - wave.speed * seconds * 0.8).truncatingRemainder(dividingBy: 2 * Double.pi)
            return SIMD4(Float(wave.across), Float(wave.along), Float(wave.height * strength), Float(phase))
        }
    }
}
