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
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("style") private var style = AppStyle.sea
    @Namespace private var space

    @State private var model = HomeModel()
    @State private var sea = Sea()
    @State private var path: [Detail] = []
    /// 「深海」里往下滚到水面以下了，顶上的标题要换成白色。
    @State private var isUnderWater = false
    @State private var sheet: Sheet?
    @State private var asksToClear = false
    @State private var clearFailed = false
    @State private var alertsFailed = false

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { screen in
                page(top: screen.safeAreaInsets.top)
            }
            .background { backdrop }
            .toolbar { toolbar }
            .toolbarColorScheme(barScheme, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Detail.self) { detail in
                if let summary = model.state.summary {
                    DetailPage(detail: detail, summary: summary, style: style, isNight: isNight,
                               isMoving: scenePhase == .active && !isStill)
                        .navigationTransition(.zoom(sourceID: detail, in: space))
                }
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
        .sensoryFeedback(.selection, trigger: style)
        .onChange(of: model.refreshCount) { _, _ in sea.splash(at: 0.5) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { BackgroundRefresh.schedule() }
            guard phase == .active else { return }
            Task { await model.appear() }
        }
        #if DEBUG
        .onAppear {
            sheet = UserDefaults.standard.string(forKey: "sheet").flatMap(Sheet.init(rawValue:))
            path = UserDefaults.standard.string(forKey: "open").flatMap(Detail.init(rawValue:)).map { [$0] } ?? []
        }
        #endif
    }

    // MARK: 页面

    private func page(top: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                hero(top: top)
                if let warning = model.state.warning {
                    WarningCard(text: warning) { sheet = .diagnostics }
                        .entrance(1)
                }
                if let summary = model.state.summary {
                    cards(summary)
                } else {
                    emptyCard
                        .entrance(1)
                }
                if model.state.hasAccount {
                    alertCard
                        .entrance(6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            // 换风格时整页重新进场。
            .id(style)
            .transition(.opacity)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            sea.scroll = offset
            let isUnder = surface - offset < 84
            if isUnder != isUnderWater { isUnderWater = isUnder }
        }
        #if DEBUG
        .defaultScrollAnchor(UserDefaults.standard.string(forKey: "scroll") == "bottom" ? .bottom : .top)
        #endif
        .refreshable { await model.refresh() }
        .safeAreaInset(edge: .bottom) { mainButton }
        .animation(.smooth(duration: 0.5), value: style)
        .look(style.look)
        .environment(\.colorScheme, style == .tiles ? systemScheme : .dark)
    }

    @ViewBuilder
    private func hero(top: CGFloat) -> some View {
        switch style {
        case .sea:
            SeaHero(summary: model.state.summary, status: status)
                .padding(.top, max(0, surface - top + 22))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { place in
                    // 左右各有 16 点的边距。
                    sea.splash(at: Double(place.x / 408))
                }
                .sensoryFeedback(.impact(weight: .light), trigger: isUnderWater)
        case .tiles:
            if let summary = model.state.summary {
                TilesHero(summary: summary, status: status, space: space)
                    .padding(.top, 6)
            }
        case .rings:
            RingsHero(summary: model.state.summary, status: status, space: space)
                .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func cards(_ summary: UsageSummary) -> some View {
        // 「彩色方块」把这些画在方块里了。
        if style != .tiles {
            if !summary.parts.isEmpty {
                PartsCard(summary: summary)
                    .entrance(2)
            }
            if style == .sea {
                TileRow(summary: summary, space: space)
                    .entrance(3)
            } else if let outlook = summary.outlook {
                OutlookCard(outlook: outlook)
                    .entrance(3)
            }
        }
        UsageChartCard(summary: summary, span: firstSpan)
            .entrance(4)
        if summary.months.count > 1 {
            MonthsCard(months: summary.months)
                .entrance(5)
        }
    }

    private var status: String {
        var text = model.isBusy ? "正在读取…" : model.state.summary?.freshness ?? ""
        if !model.isBusy, model.state.summary?.isFromEarlierMonth == true { text = "这个月的还没读到 · \(text)" }
        return model.isDemo ? "模拟数据 · \(text)" : text
    }

    // MARK: 背景

    /// 水面离屏幕顶上多远。流量用得越多，海面越低。
    private var surface: CGFloat {
        222 + 170 * (1 - CGFloat(model.state.summary?.remainingFraction ?? 1))
    }

    private var isNight: Bool { systemScheme == .dark }
    private var isLow: Bool { model.state.summary?.isLow == true }

    private var backdrop: some View {
        ZStack {
            switch style {
            case .sea:
                // 万一画不出海，也有个底色，白字不会看不见。
                LinearGradient(colors: [Color(hex: 0x1F74D6), Color(hex: 0x06225F)], startPoint: .top, endPoint: .bottom)
                SeaView(sea: sea, surface: surface, isNight: isNight, isLow: isLow,
                        isMoving: scenePhase == .active && path.isEmpty && !isStill)
                    .transition(.opacity)
            case .tiles:
                Theme.page
                    .transition(.opacity)
            case .rings:
                RingsBackdrop(color: isLow ? Rings.alarm[0] : Rings.remaining[0])
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.5), value: style)
    }

    /// 截图时让海停住，不然模拟器会被拖得很慢。关掉动态效果的人看到的也是不动的海。
    private var isStill: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "still") { return true }
        #endif
        return reduceMotion
    }

    private var firstSpan: UsageChartCard.Span {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "chart") == "month" { return .month }
        #endif
        return .week
    }

    // MARK: 顶上和底下

    private var hasDarkTop: Bool {
        switch style {
        case .sea: return isUnderWater || isNight || isLow
        case .tiles: return isNight
        case .rings: return true
        }
    }

    private var barScheme: ColorScheme { hasDarkTop ? .dark : .light }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Text("我的流量")
                .font(.title.bold())
                .foregroundStyle(hasDarkTop ? Color.white : Color(hex: 0x0B2A55))
                .animation(.smooth(duration: 0.25), value: hasDarkTop)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("换风格", selection: $style) {
                    ForEach(AppStyle.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
            } label: {
                Image(systemName: "paintpalette")
            }
            .accessibilityLabel("换风格")
        }
        ToolbarItem(placement: .topBarTrailing) { menu }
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
                        .tint(style.look.buttonInk)
                } else if model.state.hasAccount {
                    Label("刷新", systemImage: "arrow.clockwise")
                } else {
                    Text("登录")
                }
            }
            .font(.headline)
            .foregroundStyle(style.look.buttonInk)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(style.look.button)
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
        .tint(.green)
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
