import AppKit
import SwiftUI
import Observation

@MainActor
@Observable
final class UIState {
    var showSettings = false
    var settingsTab: SettingsTab = .watchlist
    var showSearch = false
    var showAI = false          // right panel shows the AI report
    var listTab: ListTab = .watchlist

    enum ListTab: Hashable { case watchlist, holdings }
}

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()
    let ui = UIState()
    private var window: NSWindow?

    func show(settings: Bool = false) {
        if window == nil { build() }
        if settings { withAnimation(Motion.spring) { ui.showSettings = true } }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.minSize = NSSize(width: 1180, height: 740)
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(Theme.bg)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.title = "LuckyStock"
        w.contentView = NSHostingView(rootView: MainView().environment(AppStore.shared).environment(ui))
        w.center()
        w.setFrameAutosaveName("LuckyStockMain2")
        window = w
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

// MARK: - Root

struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                TopBar()
                Hairline()
                HStack(spacing: 0) {
                    WatchlistPanel().frame(width: 290)
                    Hairline(vertical: true)
                    CenterPanel().frame(maxWidth: .infinity)
                    Hairline(vertical: true)
                    RightPanel().frame(width: ui.showAI ? 420 : 320)
                }
            }
            .ignoresSafeArea()

            if ui.showSearch {
                Color.black.opacity(0.5).ignoresSafeArea()
                    .onTapGesture { withAnimation(Motion.spring) { ui.showSearch = false } }
                    .transition(.opacity)
                VStack {
                    SearchPalette()
                        .padding(.top, 110)
                    Spacer()
                }
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: -8)),
                                        removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
                .zIndex(3)
            }

            if ui.showSettings {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture { withAnimation(Motion.spring) { ui.showSettings = false } }
                    .transition(.opacity)
                SettingsView()
                    .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity),
                                            removal: .scale(scale: 0.98).combined(with: .opacity)))
                    .zIndex(4)
            }
        }
        .animation(Motion.spring, value: ui.showSettings)
        .animation(Motion.spring, value: ui.showSearch)
        .preferredColorScheme(.dark)
        .frame(minWidth: 1180, minHeight: 740)
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        let L = store.L
        ZStack {
            WindowDragArea()
            HStack(spacing: 0) {
                Color.clear.frame(width: 78) // traffic lights
                HStack(spacing: 8) {
                    LogoMark().frame(width: 26, height: 26)
                    Text("LuckyStock").font(Typo.ui(14, .semibold)).foregroundStyle(Theme.text1)
                }
                .fixedSize()
                Hairline(vertical: true).frame(height: 18).padding(.horizontal, 18)
                IndexStrip()
                    .layoutPriority(-1)
                Spacer(minLength: 12)
                SessionStatus()
                Hairline(vertical: true).frame(height: 18).padding(.horizontal, 14)
                Button { withAnimation(Motion.spring) { ui.showSearch = true } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11.5, weight: .medium))
                        Text(L.t("搜索股票", "Search")).font(Typo.ui(12))
                        Spacer(minLength: 10)
                        Text("⌘K").font(Typo.ui(10.5, .medium)).foregroundStyle(Theme.text3)
                    }
                    .foregroundStyle(Theme.text2)
                    .padding(.horizontal, 10).frame(width: 190, height: 28)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut("k", modifiers: .command)
                IconButton(icon: "gearshape") { withAnimation(Motion.spring) { ui.showSettings = true } }
                    .padding(.leading, 6)
                    .keyboardShortcut(",", modifiers: .command)
            }
            .padding(.trailing, 14)
        }
        .frame(height: 48)
        .background(Theme.bg)
    }
}

/// Brand mark: the menu-bar island threaded by a candlestick (same geometry as scripts/make_icon.swift).
struct LogoMark: View {
    var color: Color = .white
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 200
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(CGRect(x: x * k, y: y * k, width: w * k, height: h * k))
            }
            let ring: CGFloat = 9, gap: CGFloat = 5, x: CGFloat = 126, bw: CGFloat = 34, ww: CGFloat = 9
            ctx.drawLayer { l in
                let cap = Path(roundedRect: CGRect(x: 16 * k, y: 72 * k, width: 168 * k, height: 56 * k), cornerRadius: 28 * k)
                l.stroke(cap, with: .color(color), lineWidth: ring * k)
                l.blendMode = .clear
                l.fill(r(x - ww / 2 - gap, 26 - gap, ww + 2 * gap, 150 + 2 * gap), with: .color(.black))
                l.fill(r(x - bw / 2 - gap, 94 - gap, bw + 2 * gap, 60 + 2 * gap), with: .color(.black))
                l.blendMode = .normal
                l.fill(r(x - ww / 2, 26, ww, 150), with: .color(color))
                l.fill(r(x - bw / 2, 94, bw, 60), with: .color(color))
                l.blendMode = .clear
                l.fill(r(x - ww / 2 - gap - 2, 72 - ring / 2 - gap, ww + 2 * gap + 4, ring + 2 * gap), with: .color(.black))
                l.blendMode = .normal
                l.fill(r(x - 24, 72 - ring / 2, 48, ring), with: .color(color))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct IndexStrip: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let names: [String: (String, String)] = [
            "usIXIC": ("纳斯达克", "Nasdaq"), "usINX": ("标普500", "S&P 500"), "usDJI": ("道琼斯", "Dow"),
            "hkHSI": ("恒生指数", "Hang Seng"), "sh000001": ("上证指数", "SSE"),
        ]
        ViewThatFits(in: .horizontal) {
            strip(AppStore.indexSymbols, names)
            strip(Array(AppStore.indexSymbols.prefix(4)), names)
            strip(Array(AppStore.indexSymbols.prefix(3)), names)
            strip(Array(AppStore.indexSymbols.prefix(2)), names)
        }
    }

    private func strip(_ syms: [String], _ names: [String: (String, String)]) -> some View {
        HStack(spacing: 22) {
            ForEach(syms, id: \.self) { sym in
                let q = store.indexQuotes[sym]
                let n = names[sym] ?? (sym, sym)
                HStack(spacing: 7) {
                    Text(store.L.t(n.0, n.1)).font(Typo.ui(11.5)).foregroundStyle(Theme.text2)
                    Text(q.map { String(format: "%.2f", $0.price) } ?? "--").font(Typo.num(11.5)).foregroundStyle(Theme.text1)
                    Text(q.map { Fmt.percent($0.changePercent) } ?? "").font(Typo.num(11.5)).foregroundStyle(store.color(for: q?.change ?? 0))
                }
                .fixedSize()
            }
        }
        .lineLimit(1)
    }
}

struct SessionStatus: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let s = store.usSession
        let tag = SessionTag(session: s)
        let fmt: DateFormatter = {
            let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = USSession.et; return f
        }()
        HStack(spacing: 8) {
            LiveDot(color: s == .closed ? Theme.text3 : tag.color)
            Text(store.L.t("美股", "US")).font(Typo.ui(11.5)).foregroundStyle(Theme.text2)
            Text(s.label(store.L)).font(Typo.ui(11.5, .semibold)).foregroundStyle(tag.color)
            Text(fmt.string(from: store.now) + " ET").font(Typo.num(11.5)).foregroundStyle(Theme.text3)
        }
        .fixedSize()
        .animation(Motion.smooth, value: s)
    }
}

// MARK: - Watchlist

struct WatchlistPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Namespace private var selNS

    var body: some View {
        let L = store.L
        let items = ui.listTab == .watchlist ? store.watchlist : store.holdings
        VStack(spacing: 0) {
            HStack(alignment: .bottom) {
                UnderlineTabs(items: [UIState.ListTab.watchlist, .holdings], selection: ui.listTab,
                              label: { $0 == .watchlist ? L.t("自选", "Watchlist") + " \(store.watchlist.count)" : L.t("持仓", "Positions") + " \(store.holdings.count)" },
                              size: 13) { t in withAnimation(Motion.spring) { ui.listTab = t } }
                Spacer()
                IconButton(icon: "plus", size: 24) { withAnimation(Motion.spring) { ui.showSearch = true } }
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 16).padding(.top, 14)
            Hairline()

            HStack {
                Text(L.t("名称", "Symbol"))
                Spacer()
                Text(L.t("最新价", "Last")).frame(width: 76, alignment: .trailing)
                Text(L.t("涨跌幅", "Chg%")).frame(width: 70, alignment: .trailing)
            }
            .font(Typo.caption).foregroundStyle(Theme.text3)
            .padding(.horizontal, 16).frame(height: 30)

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        WatchRow(item: item, selected: store.selectedSymbol == item.symbol, ns: selNS)
                            .onTapGesture { withAnimation(Motion.spring) { store.selectedSymbol = item.symbol; ui.showAI = false } }
                            .contextMenu {
                                let onIsland = store.isOnIsland(item.symbol)
                                Button(onIsland ? L.t("从灵动岛移除", "Remove from island") : L.t("在灵动岛显示", "Show on island")) {
                                    withAnimation(Motion.snappy) { store.toggleIsland(item.symbol) }
                                }
                                .disabled(!onIsland && store.islandSymbols.count >= AppStore.islandLimit)
                                Divider()
                                Button(L.t("编辑持仓", "Edit position")) {
                                    ui.settingsTab = .watchlist
                                    withAnimation(Motion.spring) { ui.showSettings = true }
                                }
                                Button(L.t("移除自选", "Remove"), role: .destructive) { store.remove(item.symbol) }
                            }
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                    if items.isEmpty {
                        Text(ui.listTab == .holdings ? L.t("暂无持仓，在设置中录入数量和成本", "No positions yet. Add shares & cost in Settings.") : L.t("按 ⌘K 添加股票", "Press ⌘K to add symbols"))
                            .font(Typo.label).foregroundStyle(Theme.text3)
                            .padding(.top, 40)
                    }
                }
            }

            Hairline()
            HStack(spacing: 6) {
                Circle().fill(store.networkError == nil ? Theme.green : Theme.red).frame(width: 5, height: 5)
                Text(store.networkError == nil ? L.t("实时连接", "Live") : L.t("连接异常", "Offline"))
                Spacer()
                if let t = store.lastUpdated { Text(t, style: .time).font(Typo.num(10.5)) }
            }
            .font(Typo.caption).foregroundStyle(Theme.text3)
            .padding(.horizontal, 16).frame(height: 32)
        }
        .background(Theme.bg)
    }
}

struct WatchRow: View {
    var item: WatchItem
    var selected: Bool
    var ns: Namespace.ID
    @Environment(AppStore.self) private var store
    @State private var hover = false

    var body: some View {
        let d = store.display(item.symbol)
        let col = store.color(for: d?.change ?? 0)
        let isUS = item.market == .us
        // Fixed-width price and badge columns so every row lines up; only the name column flexes.
        HStack(spacing: 8) {
            TickerAvatar(text: isUS ? item.code : item.name, symbol: item.symbol, size: 24)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(isUS ? item.code : item.name)
                        .font(Typo.ui(13, .semibold)).foregroundStyle(Theme.text1).lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .layoutPriority(1)
                    if !isUS { MarketBadge(market: item.market) }
                    if let s = d?.session, d?.isExtended == true { SessionTag(session: s) }
                }
                Text(isUS ? item.name : item.code)
                    .font(Typo.caption).foregroundStyle(Theme.text3).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                Text(d.map { Fmt.price($0.price, symbol: item.symbol) } ?? "--")
                    .font(Typo.num(13, .semibold)).foregroundStyle(Theme.text1)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .modifier(TickFlash(value: d?.price))
                if let rc = d?.regularClose {
                    Text(store.L.t("收 ", "Cls ") + Fmt.price(rc, symbol: item.symbol))
                        .font(Typo.num(10)).foregroundStyle(Theme.text3)
                } else if item.isHolding, let d {
                    let pnl = (d.price - item.cost) * item.shares
                    Text(Fmt.money(pnl, currency: item.market.currency))
                        .font(Typo.num(10)).foregroundStyle(store.color(for: pnl).opacity(0.85))
                }
            }
            .frame(width: 70, alignment: .trailing)
            ChangeBadge(percent: d?.percent ?? 0, color: (d?.change ?? 0) == 0 ? Theme.raised : col, compact: true)
                .frame(width: 62)
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
        .background {
            ZStack(alignment: .leading) {
                if selected {
                    Rectangle().fill(Theme.raised).matchedGeometryEffect(id: "selbg", in: ns)
                    Rectangle().fill(Theme.text1).frame(width: 2).matchedGeometryEffect(id: "selbar", in: ns)
                } else if hover {
                    Rectangle().fill(Theme.panel)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.snappy) { hover = h } }
    }
}

// MARK: - ⌘K search palette

struct SearchPalette: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var task: Task<Void, Never>?
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    var body: some View {
        let L = store.L
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text2)
                TextField(L.t("输入代码或名称，如 AAPL、特斯拉、00700", "Ticker or name, e.g. AAPL, Tesla"), text: $query)
                    .textFieldStyle(.plain).font(Typo.ui(16)).foregroundStyle(Theme.text1)
                    .focused($focused)
                    .onSubmit { if results.indices.contains(highlighted) { pick(results[highlighted]) } }
                    .onChange(of: query) { _, q in run(q) }
                Text("esc").font(Typo.ui(10.5, .medium)).foregroundStyle(Theme.text3)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(.horizontal, 18).frame(height: 56)

            if !results.isEmpty {
                Hairline()
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                        let added = store.watchlist.contains { $0.symbol == r.symbol }
                        let m = Market(rawValue: String(r.symbol.prefix(2))) ?? .us
                        Button { pick(r) } label: {
                            HStack(spacing: 12) {
                                TickerAvatar(text: m == .us ? String(r.symbol.dropFirst(2)) : r.name, symbol: r.symbol, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m == .us ? String(r.symbol.dropFirst(2)) : r.name).font(Typo.ui(13, .semibold)).foregroundStyle(Theme.text1)
                                    Text(m == .us ? r.name : String(r.symbol.dropFirst(2))).font(Typo.caption).foregroundStyle(Theme.text3)
                                }
                                MarketBadge(market: m)
                                Spacer()
                                Text(added ? L.t("已添加", "Added") : L.t("添加", "Add"))
                                    .font(Typo.ui(11.5, .medium))
                                    .foregroundStyle(added ? Theme.text3 : Theme.text1)
                                Image(systemName: added ? "checkmark" : "plus").font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(added ? Theme.text3 : Theme.text1)
                            }
                            .padding(.horizontal, 12).frame(height: 46)
                            .background(i == highlighted ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { if $0 { highlighted = i } }
                    }
                }
                .padding(6)
            } else if query.isEmpty {
                Hairline()
                HStack(spacing: 8) {
                    Text(L.t("热门", "Popular")).font(Typo.caption).foregroundStyle(Theme.text3)
                    ForEach(["NVDA", "TSLA", "AAPL", "PLTR", "AMD", "COIN"], id: \.self) { t in
                        Button { query = t } label: {
                            Text(t).font(Typo.ui(11.5, .medium)).foregroundStyle(Theme.text2)
                                .padding(.horizontal, 9).frame(height: 24)
                                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }.buttonStyle(PressableStyle())
                    }
                    Spacer()
                }
                .padding(.horizontal, 18).frame(height: 48)
            }
        }
        .frame(width: 600)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 40, y: 20)
        .onAppear { focused = true }
        .onExitCommand { withAnimation(Motion.spring) { ui.showSearch = false } }
        .animation(Motion.spring, value: results)
    }

    private func pick(_ r: SearchResult) {
        store.add(r)
        store.selectedSymbol = r.symbol
        withAnimation(Motion.spring) { ui.showSearch = false }
    }

    private func run(_ q: String) {
        task?.cancel()
        highlighted = 0
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { results = []; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            var r = (try? await MarketService.search(q)) ?? []
            // US-first ordering.
            r = r.filter { $0.symbol.hasPrefix("us") } + r.filter { !$0.symbol.hasPrefix("us") }
            guard !Task.isCancelled else { return }
            results = Array(r.prefix(8))
        }
    }
}
