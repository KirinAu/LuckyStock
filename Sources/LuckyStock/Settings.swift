import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case watchlist, ai, general
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .watchlist: return "list.bullet.rectangle"
        case .ai: return "sparkles"
        case .general: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Namespace private var navNS

    var body: some View {
        let L = store.L
        HStack(spacing: 0) {
            // Navigation
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("设置", "Settings")).font(Typo.ui(15, .semibold)).foregroundStyle(Theme.text1)
                    .padding(.horizontal, 10).padding(.bottom, 14)
                ForEach(SettingsTab.allCases) { t in
                    let sel = ui.settingsTab == t
                    Button { withAnimation(Motion.spring) { ui.settingsTab = t } } label: {
                        HStack(spacing: 9) {
                            Image(systemName: t.icon).font(.system(size: 12, weight: .medium)).frame(width: 16)
                            Text(title(t)).font(Typo.ui(12.5, sel ? .semibold : .regular))
                            Spacer()
                        }
                        .foregroundStyle(sel ? Theme.text1 : Theme.text2)
                        .padding(.horizontal, 10).frame(height: 32)
                        .background {
                            if sel { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.hover).matchedGeometryEffect(id: "nav", in: navNS) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("LuckyStock " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")).font(Typo.caption).foregroundStyle(Theme.text3).padding(.horizontal, 10)
            }
            .padding(.vertical, 20).padding(.horizontal, 10)
            .frame(width: 190)
            .background(Theme.bg)

            Hairline(vertical: true)

            VStack(spacing: 0) {
                HStack {
                    Text(title(ui.settingsTab)).font(Typo.ui(15, .semibold)).foregroundStyle(Theme.text1)
                    Spacer()
                    IconButton(icon: "xmark", size: 26) { withAnimation(Motion.spring) { ui.showSettings = false } }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 24).frame(height: 58)
                Hairline()
                ZStack {
                    switch ui.settingsTab {
                    case .watchlist: WatchlistSettings().transition(tabTransition)
                    case .ai: AISettings().transition(tabTransition)
                    case .general: GeneralSettings().transition(tabTransition)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
            }
            .background(Theme.panel)
        }
        .frame(width: 820, height: 580)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.7), radius: 50, y: 24)
    }

    private var tabTransition: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity)
    }

    private func title(_ t: SettingsTab) -> String {
        let L = store.L
        switch t {
        case .watchlist: return L.t("自选与持仓", "Watchlist & Positions")
        case .ai: return L.t("AI 模型", "AI Model")
        case .general: return L.t("通用", "General")
        }
    }
}

// MARK: - Watchlist & positions

struct WatchlistSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var dragging: String?

    var body: some View {
        let L = store.L
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(L.t("代码", "Symbol")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("持股数量", "Quantity")).frame(width: 130, alignment: .leading)
                Text(L.t("成本价", "Avg cost")).frame(width: 130, alignment: .leading)
                Text(L.t("现价", "Last")).frame(width: 80, alignment: .trailing)
                Text(L.t("灵动岛", "Island")).frame(width: 64, alignment: .center)
                Color.clear.frame(width: 44)
            }
            .font(Typo.caption).foregroundStyle(Theme.text3)
            .padding(.horizontal, 24).frame(height: 34)
            Hairline()

            // Plain stack instead of List: List rows are selectable/draggable, which makes
            // macOS hold the first click on a text field to decide between select, drag and edit.
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(store.watchlist) { item in
                        HoldingRow(item: item, dragging: $dragging)
                            .opacity(dragging == item.symbol ? 0.35 : 1)
                            .onDrop(of: [.text], delegate: ReorderDrop(target: item.symbol, dragging: $dragging, store: store))
                    }
                }
            }

            Hairline()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("拖动排序 · 数量为 0 表示仅自选", "Drag to reorder · quantity 0 = watch only"))
                    Text(store.islandIsCustom
                         ? L.t("灵动岛：已选 \(store.islandSymbols.count)/\(AppStore.islandLimit)，按列表顺序显示", "Island: \(store.islandSymbols.count)/\(AppStore.islandLimit) picked, in list order")
                         : L.t("灵动岛：未勾选时自动显示持仓（无持仓则显示自选）", "Island: none picked → shows holdings (or watchlist)"))
                        .contentTransition(.opacity)
                }
                .font(Typo.caption).foregroundStyle(Theme.text3)
                Spacer()
                SecondaryButton(title: L.t("添加股票", "Add symbol"), icon: "plus", height: 28) {
                    withAnimation(Motion.spring) { ui.showSettings = false; ui.showSearch = true }
                }
            }
            .padding(.horizontal, 24).frame(height: 52)
        }
    }
}

/// Moves the dragged row live as it passes over other rows.
struct ReorderDrop: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let store: AppStore

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target,
              let from = store.watchlist.firstIndex(where: { $0.symbol == d }),
              let to = store.watchlist.firstIndex(where: { $0.symbol == target }) else { return }
        withAnimation(Motion.snappy) {
            store.move(from: IndexSet(integer: from), to: to > from ? to + 1 : to)
        }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

struct HoldingRow: View {
    var item: WatchItem
    @Binding var dragging: String?
    @Environment(AppStore.self) private var store
    @State private var shares = ""
    @State private var cost = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                // Only the handle starts a drag, so clicks elsewhere go straight to the fields.
                Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(Theme.text3)
                    .frame(width: 18, height: 30).contentShape(Rectangle())
                    .onHover { inside in if inside { NSCursor.openHand.push() } else { NSCursor.pop() } }
                    .onDrag {
                        dragging = item.symbol
                        return NSItemProvider(object: item.symbol as NSString)
                    }
                TickerAvatar(text: item.market == .us ? item.code : item.name, symbol: item.symbol, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.market == .us ? item.code : item.name).font(Typo.ui(12.5, .semibold)).foregroundStyle(Theme.text1)
                    Text(item.market == .us ? item.name : item.code).font(Typo.caption).foregroundStyle(Theme.text3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Typing only edits local state; the store (and disk) is updated on Return / focus loss,
            // so each keystroke doesn't re-render the whole app.
            TextField("0", text: $shares).fieldStyle().frame(width: 112).frame(width: 130, alignment: .leading)
                .focused($focused).onSubmit(commit)
            TextField("0.00", text: $cost).fieldStyle().frame(width: 112).frame(width: 130, alignment: .leading)
                .focused($focused).onSubmit(commit)
            Text(store.display(item.symbol).map { Fmt.price($0.price, symbol: item.symbol) } ?? "--")
                .font(Typo.num(12.5)).foregroundStyle(Theme.text1)
                .frame(width: 80, alignment: .trailing)
            IslandToggle(symbol: item.symbol).frame(width: 64)
            IconButton(icon: "trash", size: 26) { store.remove(item.symbol) }
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 24).frame(height: 54)
        .overlay(alignment: .bottom) { Hairline() }
        .onAppear {
            shares = item.shares > 0 ? String(format: "%g", item.shares) : ""
            cost = item.cost > 0 ? String(format: "%g", item.cost) : ""
        }
        .onChange(of: focused) { _, f in if !f { commit() } }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let sh = Double(shares.trimmingCharacters(in: .whitespaces)) ?? 0
        let co = Double(cost.trimmingCharacters(in: .whitespaces)) ?? 0
        guard sh != item.shares || co != item.cost else { return }
        store.updateHolding(item.symbol, shares: sh, cost: co)
    }
}

// MARK: - AI

struct AISettings: View {
    @Environment(AppStore.self) private var store
    @State private var testing = false
    @State private var testResult: (Bool, String)?
    @State private var reveal = false

    private let presets: [(String, String, String)] = [
        ("OpenAI", "https://api.openai.com/v1", "gpt-4o-mini"),
        ("DeepSeek", "https://api.deepseek.com/v1", "deepseek-chat"),
        ("Qwen", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus"),
        ("Kimi", "https://api.moonshot.cn/v1", "moonshot-v1-8k"),
        ("OpenRouter", "https://openrouter.ai/api/v1", "anthropic/claude-sonnet-4.5"),
        ("Ollama", "http://localhost:11434/v1", "qwen2.5:7b"),
    ]

    var body: some View {
        @Bindable var store = store
        let L = store.L
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                field(L.t("服务商预设", "Provider preset"), hint: nil) {
                    HStack(spacing: 6) {
                        ForEach(presets, id: \.0) { p in
                            let sel = store.llm.baseURL == p.1
                            Button {
                                withAnimation(Motion.snappy) { store.llm.baseURL = p.1; store.llm.model = p.2; testResult = nil }
                            } label: {
                                Text(p.0).font(Typo.ui(12, sel ? .semibold : .regular))
                                    .foregroundStyle(sel ? Color.black : Theme.text2)
                                    .padding(.horizontal, 11).frame(height: 28)
                                    .background(sel ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                field("Base URL", hint: L.t("OpenAI 兼容接口，自动拼接 /chat/completions", "OpenAI-compatible; /chat/completions is appended")) {
                    TextField("https://api.openai.com/v1", text: $store.llm.baseURL).fieldStyle(mono: true)
                }
                field("API Key", hint: L.t("加密保存在 macOS 钥匙串", "Stored in the macOS Keychain")) {
                    HStack(spacing: 8) {
                        Group {
                            if reveal { TextField("sk-…", text: $store.apiKey).fieldStyle(mono: true) }
                            else { SecureField("sk-…", text: $store.apiKey).fieldStyle(mono: true) }
                        }
                        IconButton(icon: reveal ? "eye.slash" : "eye", size: 36) { reveal.toggle() }
                    }
                }
                field("Model ID", hint: L.t("例如 gpt-4o-mini · deepseek-chat · qwen-plus", "e.g. gpt-4o-mini · deepseek-chat · qwen-plus")) {
                    TextField("gpt-4o-mini", text: $store.llm.model).fieldStyle(mono: true)
                }
                field(L.t("温度", "Temperature"), hint: nil) {
                    HStack(spacing: 14) {
                        Slider(value: $store.llm.temperature, in: 0...1.2, step: 0.1).tint(.white).frame(width: 260)
                        Text(String(format: "%.1f", store.llm.temperature)).font(Typo.num(12)).foregroundStyle(Theme.text1)
                    }
                }
                HStack(spacing: 12) {
                    PrimaryButton(title: testing ? L.t("测试中…", "Testing…") : L.t("测试连接", "Test connection"), icon: "bolt.fill") {
                        testing = true; testResult = nil
                        Task {
                            let r = await LLMService.test(config: store.llm, apiKey: store.apiKey)
                            withAnimation(Motion.bouncy) {
                                testing = false
                                switch r {
                                case .success(let s): testResult = (true, s.isEmpty ? "OK" : String(s.prefix(40)))
                                case .failure(let e): testResult = (false, e.localizedDescription)
                                }
                            }
                        }
                    }
                    .disabled(testing || store.apiKey.isEmpty)
                    .opacity(store.apiKey.isEmpty ? 0.4 : 1)

                    if let (ok, msg) = testResult {
                        HStack(spacing: 6) {
                            Circle().fill(ok ? Theme.green : Theme.red).frame(width: 6, height: 6)
                            Text(msg).font(Typo.label).foregroundStyle(ok ? Theme.text1 : Theme.red).lineLimit(2)
                        }
                        .transition(.opacity.combined(with: .offset(x: -6)))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private func field<V: View>(_ title: String, hint: String?, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Typo.ui(12, .medium)).foregroundStyle(Theme.text1)
            content().frame(maxWidth: 520, alignment: .leading)
            if let hint { Text(hint).font(Typo.caption).foregroundStyle(Theme.text3) }
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let L = store.L
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                row(L.t("界面语言", "Language"), L.t("同时决定 AI 输出语言", "Also sets the AI output language")) {
                    PillTabs(items: AppLanguage.allCases, selection: store.language, label: { $0.label }) { v in withAnimation(Motion.spring) { store.language = v } }
                }
                row(L.t("涨跌配色", "Up / down colors"), L.t("美股习惯绿涨红跌，A 股习惯红涨绿跌", "US: green up · Asia: red up")) {
                    PillTabs(items: ColorConvention.allCases, selection: store.colorConvention,
                             label: { $0 == .redUp ? L.t("红涨绿跌", "Red up") : L.t("绿涨红跌", "Green up") }) { v in withAnimation(Motion.spring) { store.colorConvention = v } }
                }
                row(L.t("刷新频率", "Refresh rate"), L.t("行情与盘前盘后 / 夜盘报价轮询", "Quotes incl. extended & overnight")) {
                    PillTabs(items: [3.0, 5.0, 10.0, 30.0], selection: store.refreshInterval, label: { "\(Int($0))s" }) { v in withAnimation(Motion.spring) { store.refreshInterval = v } }
                }
                row(L.t("菜单栏灵动岛", "Menu bar island"), L.t("居中显示，悬停展开持仓", "Centered; hover to expand")) {
                    Toggle("", isOn: $store.showIsland).toggleStyle(.switch).tint(Theme.green).labelsHidden().controlSize(.small)
                }
                row(L.t("开盘自动 AI 分析", "AI analysis at the open"), L.t("每个美股交易日 09:30 ET 自动跑一次，其余时间手动", "Once per US trading day at 09:30 ET; otherwise manual")) {
                    PillTabs(items: AIAutoScope.allCases, selection: store.aiAutoScope, label: {
                        switch $0 {
                        case .off: return L.t("关闭", "Off")
                        case .holdings: return L.t("仅持仓", "Holdings")
                        case .watchlist: return L.t("全部自选", "Watchlist")
                        }
                    }) { v in withAnimation(Motion.spring) { store.aiAutoScope = v } }
                }
                row(L.t("持仓汇总", "Holdings totals"), L.t("按币种分开显示，或按实时汇率折合成一种货币", "Per currency, or converted at live rates")) {
                    PillTabs(items: PortfolioCurrency.allCases, selection: store.portfolioCurrency, label: {
                        switch $0 {
                        case .separate: return L.t("分币种", "Per currency")
                        case .cny: return L.t("折合 ¥", "In ¥")
                        case .usd: return L.t("折合 $", "In $")
                        case .hkd: return L.t("折合 HK$", "In HK$")
                        }
                    }) { v in withAnimation(Motion.spring) { store.portfolioCurrency = v } }
                }
                row(L.t("灵动岛内容", "Island content"), L.t("轮播自选，或今日持仓盈亏", "Rotate tickers or today's P&L")) {
                    PillTabs(items: IslandMode.allCases, selection: store.islandMode,
                             label: { $0 == .rotate ? L.t("轮播行情", "Tickers") : L.t("今日盈亏", "Today P&L") }) { v in withAnimation(Motion.spring) { store.islandMode = v } }
                }
                Text(L.t("数据来源：腾讯行情（A / 港 / 美股）、Robinhood 与 Nasdaq（美股盘前、盘后、夜盘）。行情可能存在延迟，AI 内容不构成投资建议。",
                         "Data: Tencent (CN/HK/US), Robinhood & Nasdaq (US pre/post/overnight). Quotes may be delayed. AI output is not investment advice."))
                    .font(Typo.caption).foregroundStyle(Theme.text3).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 18)
            }
            .padding(24)
        }
    }

    private func row<V: View>(_ title: String, _ sub: String, @ViewBuilder _ control: () -> V) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.ui(12.5, .medium)).foregroundStyle(Theme.text1)
                Text(sub).font(Typo.caption).foregroundStyle(Theme.text3)
            }
            Spacer()
            control()
        }
        .frame(height: 62)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Capsule switch that pins a symbol to the menu-bar island. Shakes when the island is full.
struct IslandToggle: View {
    var symbol: String
    @Environment(AppStore.self) private var store
    @State private var shake: CGFloat = 0

    var body: some View {
        let on = store.isOnIsland(symbol)
        Button {
            withAnimation(Motion.snappy) {
                if !store.toggleIsland(symbol) {
                    withAnimation(.linear(duration: 0.32)) { shake += 1 }
                }
            }
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? Color.white : Theme.raised)
                    .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.line, lineWidth: 1))
                Capsule().fill(on ? Color.black : Theme.text3)
                    .frame(width: 12, height: 6).padding(.horizontal, 4)
            }
            .frame(width: 30, height: 16)
            .modifier(ShakeEffect(travel: shake))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(store.L.t("在灵动岛显示", "Show on island"))
    }
}

struct ShakeEffect: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat { get { travel } set { travel = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 4 * sin(travel * .pi * 4), y: 0))
    }
}
