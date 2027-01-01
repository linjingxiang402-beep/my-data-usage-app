import SwiftUI

/// 起伏的水面，用在小组件和日历里。App 首页的海在 Sea.swift。
struct Water: Shape {
    /// 水面的高度，0 是底，1 是顶。
    var level: Double
    /// 波浪走到哪了，每加 1 走完一个浪。
    var phase = 0.15
    var waveHeight: CGFloat = 5

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let level = min(1, max(0, level))
        let surface = rect.maxY - rect.height * level
        // 快见底时浪变小。
        let height = waveHeight * min(1, level * 12)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        while true {
            let angle = ((x - rect.minX) / rect.width * 1.3 + phase) * 2 * .pi
            path.addLine(to: CGPoint(x: x, y: surface + sin(angle) * height))
            if x >= rect.maxX { break }
            x = min(x + 3, rect.maxX)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
