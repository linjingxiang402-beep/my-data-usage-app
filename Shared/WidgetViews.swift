import AppIntents
import SwiftUI
import WidgetKit

/// 小组件的画面。放在 Shared 里，这样测试能直接把它们画成图片检查。
struct SmallUsageView: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            AmountText(amount: summary.remaining, size: 36)
                .invalidatableContent()
            RemainingBar(fraction: summary.remainingFraction, isLow: summary.isLow, height: 8)
                .padding(.top, 4)
            Spacer(minLength: 4)
            Text("今天 \(summary.today)")
                .font(.system(size: 13))
            Text("\(summary.daysUntilReset) 天后重置")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(summary.freshness)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .invalidatableContent()
                .padding(.top, 1)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) { RefreshButton() }
    }
}

struct MediumUsageView: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(summary.isFromEarlierMonth ? "上月剩余流量" : "本月剩余流量")
                Spacer()
                Text(summary.freshness)
                    .invalidatableContent()
                    // 右上角留给刷新按钮。
                    .padding(.trailing, 22)
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline) {
                AmountText(amount: summary.remaining, size: 42)
                    .invalidatableContent()
                Spacer()
                Text("共 \(summary.total.text)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            RemainingBar(fraction: summary.remainingFraction, isLow: summary.isLow, height: 8)
                .padding(.top, 2)

            Spacer(minLength: 6)

            HStack(alignment: .top) {
                column("今天用了", summary.today)
                Spacer()
                column("每天可用", summary.perDay)
                Spacer()
                column("重置还有", "\(summary.daysUntilReset) 天")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { RefreshButton() }
    }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}

/// 小组件右上角的刷新按钮。点别的地方会打开 App。
struct RefreshButton: View {
    var color = Theme.blue

    var body: some View {
        Button(intent: RefreshUsageIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .widgetAccentable()
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("刷新")
        // 手指能点的范围比图标大，往角上挪一点，不挡住文字。
        .offset(x: 13, y: -13)
    }
}

// MARK: 锁屏

/// 锁屏上的长方形小组件。
struct LockScreenUsageView: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary.isFromEarlierMonth ? "上月剩 \(summary.remaining.text)" : "还剩 \(summary.remaining.text)")
                .font(.system(size: 17, weight: .semibold))
            bar
            Text(summary.isStale ? summary.freshness : "今天 \(summary.today) · \(summary.daysUntilReset) 天后重置")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 锁屏上系统会去掉颜色，所以用深浅来区分。
    private var bar: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.25))
                Capsule().fill(Color.primary)
                    .frame(width: max(6, space.size.width * summary.remainingFraction))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// 锁屏上的圆形小组件。数据不是刚读到的时候，上面有个感叹号。
struct LockScreenRingView: View {
    let summary: UsageSummary

    var body: some View {
        Gauge(value: summary.remainingFraction) {
            Text("剩余流量")
        } currentValueLabel: {
            VStack(spacing: -1) {
                if summary.isStale {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                        .accessibilityLabel("旧数据")
                }
                Text(summary.remaining.number)
                    .font(.system(size: 16, weight: .semibold))
                Text(summary.remaining.unit)
                    .font(.system(size: 9))
            }
            .minimumScaleFactor(0.6)
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

/// 还没登录，或者一次都没读到过数据。
struct WidgetMessageView: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("我的流量")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 16, weight: .semibold))
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
