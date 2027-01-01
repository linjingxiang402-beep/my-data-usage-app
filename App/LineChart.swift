import SwiftUI

/// 一条折线，下面带一点颜色。手指按住滑动可以看每个点。
struct LineChart: View {
    struct Mark: Identifiable {
        /// 0...1。
        let x: Double
        let text: String
        var id: Double { x }
    }

    let points: [UsageDetails.Point]
    /// 纵坐标最高是多少，单位 MB。
    let top: Double
    let marks: [Mark]
    /// 从最后一个点画一条虚线到这里，表示估算。
    var forecast: UsageDetails.Point?
    /// 一条横着的虚线，例如今天的额度。
    var limit: Double?
    @Binding var selected: Int?

    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    private let chartHeight: CGFloat = 150

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { space in
                let size = space.size
                ZStack(alignment: .topLeading) {
                    grid
                    area(size)
                        .fill(LinearGradient(colors: [look.accent.opacity(0.42), look.accent.opacity(0.03)],
                                             startPoint: .top, endPoint: .bottom))
                        .opacity(isDrawn || reduceMotion ? 1 : 0)
                    if let limit {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: y(limit, size)))
                            path.addLine(to: CGPoint(x: size.width, y: y(limit, size)))
                        }
                        .stroke(look.ink.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    }
                    line(size)
                        .trim(from: 0, to: isDrawn || reduceMotion ? 1 : 0)
                        .stroke(look.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    if let forecast, let last = points.last {
                        ForecastLine(from: last, to: forecast, top: top)
                            .stroke(look.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 7]))
                    }
                    if let point = selected.flatMap({ points.indices.contains($0) ? points[$0] : nil }) ?? points.last {
                        dot
                            .position(place(point, size))
                            .opacity(isDrawn || reduceMotion ? 1 : 0)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { place in selected = nearest(place.x / max(1, size.width)) }
                .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    selected = nearest(drag.location.x / max(1, size.width))
                })
            }
            .frame(height: chartHeight)
            scale
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1).delay(0.35)) { isDrawn = true }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityHidden(true)
    }

    /// 三条横线，最上面和中间的写着数字。
    private var grid: some View {
        VStack(spacing: 0) {
            ForEach([1.0, 0.5, 0.0], id: \.self) { level in
                Rectangle()
                    .fill(look.track)
                    .frame(height: 1)
                    .overlay(alignment: .topLeading) {
                        if level > 0 {
                            Text(DataAmount(megabytes: top * level).text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize()
                                .offset(y: 3)
                        }
                    }
                if level > 0 { Spacer(minLength: 0) }
            }
        }
    }

    private var scale: some View {
        GeometryReader { space in
            ForEach(marks) { mark in
                Text(mark.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    // 最左和最右的字往里收一点，不超出卡片。
                    .position(x: min(space.size.width - 14, max(14, space.size.width * mark.x)), y: 8)
            }
        }
        .frame(height: 16)
    }

    private var dot: some View {
        Circle()
            .fill(look.accent)
            .frame(width: 11, height: 11)
            .padding(3)
            .background(Color.white, in: Circle())
    }

    private func nearest(_ x: CGFloat) -> Int? {
        points.indices.min { abs(points[$0].x - Double(x)) < abs(points[$1].x - Double(x)) }
    }

    private func y(_ megabytes: Double, _ size: CGSize) -> CGFloat {
        size.height * (1 - CGFloat(min(1, max(0, top > 0 ? megabytes / top : 0))))
    }

    private func place(_ point: UsageDetails.Point, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width * CGFloat(point.x), y: y(point.megabytes, size))
    }

    private func line(_ size: CGSize) -> Path {
        Path { path in
            for (index, point) in points.enumerated() {
                let place = place(point, size)
                if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
            }
        }
    }

    private func area(_ size: CGSize) -> Path {
        var path = line(size)
        guard let first = points.first, let last = points.last, points.count > 1 else { return Path() }
        path.addLine(to: CGPoint(x: size.width * CGFloat(last.x), y: size.height))
        path.addLine(to: CGPoint(x: size.width * CGFloat(first.x), y: size.height))
        path.closeSubpath()
        return path
    }
}

/// 估算的那段虚线。拖滑块时，终点平滑地移动。
private struct ForecastLine: Shape {
    let from: UsageDetails.Point
    var to: UsageDetails.Point
    let top: Double

    init(from: UsageDetails.Point, to: UsageDetails.Point, top: Double) {
        self.from = from
        self.to = to
        self.top = top
    }

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(to.x, to.megabytes) }
        set { to = UsageDetails.Point(x: newValue.first, megabytes: newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        func place(_ point: UsageDetails.Point) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * CGFloat(point.x),
                    y: rect.minY + rect.height * (1 - CGFloat(top > 0 ? min(1, max(0, point.megabytes / top)) : 0)))
        }
        var path = Path()
        path.move(to: place(from))
        path.addLine(to: place(to))
        return path
    }
}
