import SwiftUI

/// 点开首页的卡片以后看到的那一页。
struct DetailPage: View {
    let detail: Detail
    let summary: UsageSummary
    let style: AppStyle
    let sky: SeaSky
    let isMoving: Bool

    @State private var sea = Sea()

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                switch detail {
                case .today: TodayPage(summary: summary)
                case .perDay: EnoughPage(summary: summary)
                case .reset: ResetPage(summary: summary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            sea.scroll = offset * 0.4
        }
        .background { backdrop.ignoresSafeArea() }
        .navigationTitle(detail.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 背景一直是深色，标题要一直是白字。
            ToolbarItem(placement: .principal) {
                Text(detail.title)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
        }
        .toolbarColorScheme(style.barScheme(sky, isUnderwater: true), for: .navigationBar)
        .look(style == .tiles ? .colored : style.look)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var backdrop: some View {
        switch style {
        case .sea:
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1268C8), Color(hex: 0x06225F)], startPoint: .top, endPoint: .bottom)
                // 整页都在水面以下。
                SeaView(sea: sea, surface: -46, sky: sky, isMoving: isMoving)
            }
        case .tiles:
            switch detail {
            case .today: Rectangle().fill(TileColor.orange)
            case .perDay: Rectangle().fill(TileColor.green)
            case .reset: Rectangle().fill(TileColor.purple)
            }
        case .rings:
            switch detail {
            case .today: RingsBackdrop(color: Rings.today[0])
            case .perDay: RingsBackdrop(color: Rings.remaining[0])
            case .reset: RingsBackdrop(color: Rings.month[0])
            }
        }
    }
}

/// 最上面的大数字和一句说明。
private struct Headline: View {
    let number: String
    let unit: String
    let text: String

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(number)
                    .font(.system(size: 88, weight: .bold, design: .rounded))
                Text(unit)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            Text(text)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
        .entrance(0)
    }
}

/// 一个数字加一行小字。
private struct Fact: View {
    let value: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.headline)
            Text(title)
                .font(.footnote)
                .faint()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

private func gigabytes(_ megabytes: Double) -> String { DataAmount(megabytes: megabytes).text }

// MARK: 重置日期

private struct ResetPage: View {
    let summary: UsageSummary
    @State private var selected: String?

    private var details: UsageDetails { summary.details }
    private var shown: UsageSummary.Bar? {
        summary.monthBars.first { $0.id == selected } ?? summary.monthBars.first { $0.isToday }
    }

    var body: some View {
        Headline(number: "\(summary.daysUntilReset)", unit: "天",
                 text: "\(details.resetDay)零点重置 · 今天是第 \(details.dayOfMonth) 天，共 \(details.daysInMonth) 天")
        calendar
            .entrance(1)
        HStack(spacing: 10) {
            Fact(value: details.averageMB.map(gigabytes) ?? "还没有", title: "平均每天")
            Fact(value: details.busiestDay ?? "还没有", title: "用得最多")
            Fact(value: "\(details.missingDays) 天", title: "没有记录")
        }
        .fixedSize(horizontal: false, vertical: true)
        .entrance(2)
        Text("从你开始用这个 App 那天起记录。平均只算记录完整的日子，今天还没过完，不算。")
            .font(.footnote)
            .faint()
            .padding(.horizontal, 4)
            .entrance(3)
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if let shown {
                    Text(shown.title)
                    Spacer()
                    Text(shown.usedMB.map { "用了 \(gigabytes($0))" } ?? (shown.isFuture ? "还没到" : "没有记录"))
                        .bold()
                }
            }
            .font(.subheadline)
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.25), value: selected)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
                    Text(name)
                        .font(.footnote)
                        .faint()
                }
                ForEach(0..<details.leadingBlanks, id: \.self) { _ in
                    Color.clear
                }
                ForEach(Array(summary.monthBars.enumerated()), id: \.element.id) { index, day in
                    Button {
                        selected = day.id
                    } label: {
                        DayDrop(day: day, order: index, isSelected: day.id == shown?.id)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Text("点一天看用了多少。水越满，那天用得越多。")
                .font(.footnote)
                .faint()
        }
        .card()
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// 日历里的一天：像一个装了水的小球。
private struct DayDrop: View {
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false

    let day: UsageSummary.Bar
    let order: Int
    let isSelected: Bool

    var body: some View {
        let isHere = hasArrived || reduceMotion
        ZStack {
            if day.usedMB != nil {
                Circle()
                    .fill(look.track)
                Water(level: isHere ? 0.06 + day.height * 0.84 : 0, phase: Double(order) * 0.37, waveHeight: 2)
                    .fill(day.isToday ? look.today : look.bar)
                    .clipShape(Circle())
            } else if !day.isFuture {
                // 没有记录，和「用了 0」分开。
                Circle()
                    .strokeBorder(look.faint.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            Text(day.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(day.isFuture ? look.ink.opacity(0.6) : look.ink)
                .shadow(color: .black.opacity(day.isFuture ? 0 : 0.55), radius: 2, y: 1)
            if isSelected {
                Circle()
                    .strokeBorder(look.ink, lineWidth: 2.5)
                    .padding(-3)
            }
        }
        .frame(width: 42, height: 42)
        .scaleEffect(isHere ? 1 : 0.2)
        .opacity(isHere ? 1 : 0)
        .onAppear {
            withAnimation(.spring(duration: 0.6, bounce: 0.4).delay(0.3 + Double(order) * 0.022)) { hasArrived = true }
        }
        .contentShape(Circle())
        .accessibilityElement()
        .accessibilityLabel(day.title)
        .accessibilityValue(day.usedMB.map(gigabytes) ?? (day.isFuture ? "还没到" : "没有记录"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: 今天

private struct TodayPage: View {
    @Environment(\.look) private var look
    @State private var selected: Int?
    let summary: UsageSummary

    private var details: UsageDetails { summary.details }

    var body: some View {
        let amount = details.todayMB.map { DataAmount(megabytes: $0) }
        Headline(number: amount?.number ?? "–", unit: amount?.unit ?? "",
                 text: amount == nil ? "今天还没有记录" : "今天用了")
        if let allowance = details.todayAllowanceMB, let fraction = details.todayFraction {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("今天的额度")
                    Spacer()
                    Text(gigabytes(allowance)).bold()
                }
                .font(.headline)
                LevelBar(fraction: min(1, fraction), color: fraction > 1 ? .orange : look.accent)
                Text(fraction > 1 ? "超过了 \(gigabytes((fraction - 1) * allowance))，后面几天少用一点就行。"
                    : "用了 \(Int((fraction * 100).rounded()))%，还可以用 \(gigabytes((1 - fraction) * allowance))。")
                    .font(.subheadline)
                Text("额度是把今天开始时剩下的流量，平均分给到月底的每一天。")
                    .font(.footnote)
                    .faint()
            }
            .card()
            .entrance(1)
        }
        chart
            .entrance(2)
        HStack(spacing: 10) {
            Fact(value: details.yesterdayMB.map(gigabytes) ?? "没有记录", title: "昨天用了")
            Fact(value: details.averageMB.map(gigabytes) ?? "还没有", title: "这个月平均每天")
        }
        .fixedSize(horizontal: false, vertical: true)
        .entrance(3)
        if let note = summary.todayNote {
            Text(note)
                .font(.footnote)
                .faint()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .entrance(4)
        }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("今天怎么用的")
                .font(.headline)
            if details.todayLine.count > 1 {
                Text(caption)
                    .font(.subheadline)
                    .faint()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: selected)
                LineChart(points: details.todayLine, top: max(1, (details.todayLine.map(\.megabytes).max() ?? 1) * 1.15),
                          marks: [0, 6, 12, 18, 24].map { .init(x: Double($0) / 24, text: "\($0)点") }, selected: $selected)
            } else {
                Text("今天再多读几次，这里就会画出一条线，看得出几点用得多。小组件自己刷新也算。")
                    .font(.subheadline)
                    .faint()
            }
        }
        .card()
    }

    private var caption: String {
        let points = details.todayLine
        guard let point = selected.flatMap({ points.indices.contains($0) ? points[$0] : nil }) ?? points.last else { return "" }
        let minutes = min(1439, Int((point.x * 1440).rounded()))
        return String(format: "到 %02d:%02d 一共用了 ", minutes / 60, minutes % 60) + gigabytes(point.megabytes)
    }
}

// MARK: 够不够用

private struct EnoughPage: View {
    @Environment(\.look) private var look
    @State private var selected: Int?
    @State private var perDayGB: Double
    let summary: UsageSummary

    private var details: UsageDetails { summary.details }

    init(summary: UsageSummary) {
        self.summary = summary
        // 先按这个月平均每天的用量来估算；还没有的话，就按每天可用的来。
        let start = summary.details.averageMB ?? summary.details.todayAllowanceMB ?? 1024
        _perDayGB = State(initialValue: min(Self.most(summary), max(0.1, (start / 102.4).rounded() / 10)))
    }

    /// 滑块最多能拉到多少。
    private static func most(_ summary: UsageSummary) -> Double {
        let fair = max(summary.details.averageMB ?? 0, summary.details.todayAllowanceMB ?? 0) / 1024
        return min(50, max(5, (fair * 2.5).rounded(.up)))
    }

    var body: some View {
        if summary.isFromEarlierMonth {
            Headline(number: "–", unit: "", text: "这个月的数据还没读到")
            Text("回到首页点「刷新」，读到这个月的数据以后再来看。")
                .font(.subheadline)
                .card()
                .entrance(1)
        } else {
            let perDay = details.remainingMB / Double(summary.daysUntilReset)
            let amount = DataAmount(megabytes: perDay)
            Headline(number: amount.number, unit: amount.unit,
                     text: "从今天到月底，每天可以用这么多")
            if let outlook = summary.outlook {
                OutlookCard(outlook: outlook)
                    .entrance(1)
            }
            tryIt
                .entrance(2)
        }
    }

    private var tryIt: some View {
        let forecast = details.forecast(perDayMB: perDayGB * 1024)
        return VStack(alignment: .leading, spacing: 14) {
            Text("试一试")
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("如果每天用 \(String(format: "%.1f", perDayGB)) GB")
                    .font(.subheadline)
                    .faint()
                Text(forecast.emptyDay.map { "\($0)就用完了" } ?? "月底还剩 \(gigabytes(forecast.leftMB))")
                    .font(.title2.bold())
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: perDayGB)
            }
            // 自己取整到 0.1。交给系统取整的话，滑块下面会画满刻度。
            Slider(value: Binding(get: { perDayGB }, set: { perDayGB = ($0 * 10).rounded() / 10 }),
                   in: 0...Self.most(summary)) {
                Text("每天用多少 GB")
            }
            .tint(look.accent)
            LineChart(points: details.remainingLine, top: max(1, details.totalMB),
                      marks: marks, forecast: forecast.end, hasTrailingLabels: true, selected: $selected)
                .animation(.smooth(duration: 0.25), value: perDayGB)
            Text("实线是这个月到现在剩下的流量，虚线是照上面的用法往后估算的。")
                .font(.footnote)
                .faint()
        }
        .card()
        .sensoryFeedback(.selection, trigger: perDayGB)
    }

    private var marks: [LineChart.Mark] {
        [1, 10, 20, details.daysInMonth].map {
            LineChart.Mark(x: Double($0 - 1) / Double(details.daysInMonth - 1), text: "\($0)号")
        }
    }
}
