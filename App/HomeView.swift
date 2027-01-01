import SwiftUI

struct HomeView: View {
    private enum Sheet: String, Identifiable {
        case login, diagnostics
        #if DEBUG
        case code
        #endif
        var id: String { rawValue }
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var model = HomeModel()
    @State private var sheet: Sheet?
    @State private var asksToClear = false
    @State private var clearFailed = false
    @State private var alertsFailed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                if let warning = model.state.warning {
                    WarningCard(text: warning) { sheet = .diagnostics }
                }
                if let summary = model.state.summary {
                    RemainingCard(summary: summary)
                    tiles(summary)
                    if let outlook = summary.outlook {
                        OutlookCard(outlook: outlook)
                    }
                    WeekCard(summary: summary)
                } else {
                    emptyCard
                }
                if model.state.hasAccount {
                    alertCard
                }
                buttons
                    .padding(.top, 8)
            }
            .padding(16)
        }
        .background(Theme.page)
        .refreshable { await model.refresh() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .login: LoginView(model: model)
            case .diagnostics: DiagnosticsView(report: model.state.report)
            #if DEBUG
            case .code: CodeView.demo(model)
            #endif
            }
        }
        .alert("提醒没有打开", isPresented: $alertsFailed) {
            Button("好") {}
        } message: {
            Text("请到 iPhone 的「设置」→「通知」→「我的流量」里允许通知，再回来打开这个开关。")
        }
        .alert("没有清除干净", isPresented: $clearFailed) {
            Button("好") {}
        } message: {
            Text("请再试一次。还是不行的话，重启手机后再清除。")
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { BackgroundRefresh.schedule() }
            guard phase == .active else { return }
            Task { await model.appear() }
        }
        #if DEBUG
        .onAppear { sheet = UserDefaults.standard.string(forKey: "sheet").flatMap(Sheet.init(rawValue:)) }
        #endif
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("我的流量")
                .font(.title.bold())
            Spacer()
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    private var statusText: String {
        if model.isDemo {
            return ["模拟数据", model.state.summary?.freshness].compactMap { $0 }.joined(separator: " · ")
        }
        if model.isBusy { return "正在读取…" }
        return model.state.summary?.freshness ?? ""
    }

    private func tiles(_ summary: UsageSummary) -> some View {
        HStack(spacing: 12) {
            Tile(title: "今天用了", value: summary.today)
            Tile(title: "每天可用", value: summary.perDay)
            Tile(title: "重置还有", value: "\(summary.daysUntilReset) 天")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var alertCard: some View {
        Toggle(isOn: Binding(get: { model.alertsOn },
                             set: { isOn in Task { alertsFailed = !(await model.setAlerts(isOn)) } })) {
            VStack(alignment: .leading, spacing: 4) {
                Text("流量提醒")
                    .font(.headline)
                Text("剩下不到一成，或者今天用得特别多时，发通知告诉你。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(Theme.blue)
        .card()
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.state.hasAccount ? "还没有流量数据" : "先登录 Pepephone 账号")
                .font(.headline)
            Text(model.state.hasAccount
                ? "点下面的「刷新」读取一次。"
                : "登录以后，这里会显示这个月还剩多少流量。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .card()
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            if model.state.hasAccount {
                Button {
                    if model.state.needsLoginPage {
                        sheet = .login
                    } else {
                        Task { await model.refresh() }
                    }
                } label: {
                    if model.isBusy {
                        ProgressView().tint(.white)
                    } else {
                        Text("刷新")
                    }
                }
                .buttonStyle(WideButtonStyle(isPrimary: true))

                Button("换账号 / 重新登录") { sheet = .login }
                    .buttonStyle(WideButtonStyle(isPrimary: false))
                Button("清除账号和记录") { asksToClear = true }
                    .buttonStyle(WideButtonStyle(isPrimary: false))
                    .confirmationDialog("清除账号和记录？", isPresented: $asksToClear, titleVisibility: .visible) {
                        Button("清除", role: .destructive) { clearFailed = !model.clearEverything() }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("会删掉手机里保存的账号、密码和每天的流量记录。Pepephone 那边的账号不受影响。")
                    }
            } else {
                Button("登录") { sheet = .login }
                    .buttonStyle(WideButtonStyle(isPrimary: true))
            }
            Button("查看出错原因") { sheet = .diagnostics }
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .disabled(model.isBusy)
    }
}

// MARK: 卡片

private struct RemainingCard: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.isFromEarlierMonth ? "上月剩余流量（这个月的还没读到）" : "本月剩余流量")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            AmountText(amount: summary.remaining, size: 64)
            RemainingBar(fraction: summary.remainingFraction, isLow: summary.isLow, height: 12)
                .padding(.top, 4)
                .padding(.bottom, 12)
            HStack {
                Text("已用 \(summary.used.text)")
                Spacer()
                Text("共 \(summary.total.text)")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if !summary.parts.isEmpty {
                Divider()
                    .padding(.vertical, 12)
                parts
            }
        }
        .card()
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(summary.parts) { part in
                HStack {
                    Text(part.title)
                    Spacer()
                    Text(part.text)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            if summary.hasCarriedOver {
                Text("先扣上月留下的，到这个月底没用完就没有了。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct Tile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// 照现在的用法够不够用到月底。
private struct OutlookCard: View {
    let outlook: UsageSummary.Outlook

    var body: some View {
        Label {
            Text(outlook.text)
        } icon: {
            switch outlook {
            case .enough:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .runsOut:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .needsDays:
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .card(padding: 14)
    }
}

private struct WeekCard: View {
    let summary: UsageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("最近 7 天")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            WeekChart(bars: summary.bars)
            VStack(alignment: .leading, spacing: 4) {
                if let note = summary.todayNote {
                    Text(note)
                }
                Text("从你开始用这个 App 那天起记录。横线表示那天没有记录。")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .card()
    }
}

private struct WarningCard: View {
    let text: String
    let showReason: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(text)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .font(.subheadline)
            Button("查看出错原因", action: showReason)
                .font(.subheadline.bold())
        }
        .card()
    }
}

// MARK: 样式

private struct WideButtonStyle: ButtonStyle {
    let isPrimary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(isPrimary ? Theme.buttonBlue : Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

private extension View {
    func card(padding: CGFloat = 18) -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
}
