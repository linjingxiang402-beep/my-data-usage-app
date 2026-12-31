import SwiftUI

/// 小组件的画面。放在 Shared 里，这样测试能直接把它们画成图片检查。
struct SmallUsageView: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.isFromEarlierMonth ? "上月剩余" : "本月剩余")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            AmountText(amount: summary.remaining, size: 36)
            RemainingBar(fraction: summary.remainingFraction, isLow: summary.isLow, height: 8)
                .padding(.top, 4)
            Spacer(minLength: 4)
            Text("今天 \(summary.today)")
                .font(.system(size: 13))
            Text("\(summary.daysUntilReset) 天后重置")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if summary.isStale {
                Text(summary.freshness)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline) {
                AmountText(amount: summary.remaining, size: 42)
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
