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
        NavigationStack {
            page
                .navigationTitle("我的流量")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { menu }
                }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .login: LoginView(model: model)
            case .diagnostics: DiagnosticsView(report: model.state.report)
            #if DEBUG
            case .code: CodeView.demo(model)
            #endif
            }
        }
        .alert("清除账号和记录？", isPresented: $asksToClear) {
            Button("清除", role: .destructive) { clearFailed = !model.clearEverything() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会删掉手机里保存的账号、密码和流量记录。Pepephone 那边的账号不受影响。")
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
        .sensoryFeedback(.success, trigger: model.refreshCount)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { BackgroundRefresh.schedule() }
            guard phase == .active else { return }
            Task { await model.appear() }
        }
        #if DEBUG
        .onAppear { sheet = UserDefaults.standard.string(forKey: "sheet").flatMap(Sheet.init(rawValue:)) }
        #endif
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.isDemo {
                    Text("模拟数据")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let warning = model.state.warning {
                    WarningCard(text: warning) { sheet = .diagnostics }
                }
                if let summary = model.state.summary {
                    usage(summary)
                } else {
                    emptyCard
                }
                if model.state.hasAccount {
                    alertCard
                }
            }
            .padding(16)
        }
        #if DEBUG
        .defaultScrollAnchor(UserDefaults.standard.string(forKey: "scroll") == "bottom" ? .bottom : .top)
        #endif
        .background { backdrop }
        .refreshable { await model.refresh() }
        .safeAreaInset(edge: .bottom) { mainButton }
    }

    @ViewBuilder
    private func usage(_ summary: UsageSummary) -> some View {
        WaterBall(summary: summary, isMoving: scenePhase == .active && !isStill)
            .padding(.top, 4)
        VStack(spacing: 3) {
            Text("已用 \(summary.used.text)")
                .font(.headline)
            Text(statusText(summary))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)

        if !summary.parts.isEmpty {
            PartsCard(summary: summary)
        }
        HStack(spacing: 12) {
            Tile(icon: "arrow.down.circle.fill", color: Theme.blue, title: "今天用了", value: summary.today)
            Tile(icon: "gauge.with.needle.fill", color: Theme.teal, title: "每天可用", value: summary.perDay)
            Tile(icon: "calendar", color: Theme.indigo, title: "重置还有", value: "\(summary.daysUntilReset) 天")
        }
        .fixedSize(horizontal: false, vertical: true)
        if let outlook = summary.outlook {
            OutlookCard(outlook: outlook)
        }
        UsageChartCard(summary: summary, span: firstSpan)
        if summary.months.count > 1 {
            MonthsCard(months: summary.months)
        }
    }

    /// 截图时让水面停住，不然模拟器会被拖得很慢。
    private var isStill: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "still")
        #else
        return false
        #endif
    }

    private var firstSpan: UsageChartCard.Span {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "chart") == "month" { return .month }
        #endif
        return .week
    }

    private func statusText(_ summary: UsageSummary) -> String {
        if model.isBusy { return "正在读取…" }
        return summary.isFromEarlierMonth ? "这个月的还没读到 · \(summary.freshness)" : summary.freshness
    }

    /// 顶上淡淡的颜色，快用完时变红。
    private var backdrop: some View {
        let color = model.state.summary?.isLow == true ? Theme.red : Theme.blue
        return LinearGradient(colors: [color.opacity(0.28), color.opacity(0)], startPoint: .top, endPoint: .center)
            .background(Theme.page)
            .ignoresSafeArea()
    }

    private var menu: some View {
        Menu {
            if model.state.hasAccount {
                Button("换账号 / 重新登录", systemImage: "person.crop.circle") { sheet = .login }
            }
            Button("查看出错原因", systemImage: "info.circle") { sheet = .diagnostics }
            if model.state.hasAccount {
                Button("清除账号和记录", systemImage: "trash", role: .destructive) { asksToClear = true }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("更多")
        .disabled(model.isBusy)
    }

    private var mainButton: some View {
        Button {
            if !model.state.hasAccount || model.state.needsLoginPage {
                sheet = .login
            } else {
                Task { await model.refresh() }
            }
        } label: {
            Group {
                if model.isBusy {
                    ProgressView()
                } else if model.state.hasAccount {
                    Label("刷新", systemImage: "arrow.clockwise")
                } else {
                    Text("登录")
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(Theme.buttonBlue)
        .disabled(model.isBusy)
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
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
}
