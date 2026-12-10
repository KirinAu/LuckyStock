import AppKit
import SwiftUI
import Observation

// MARK: - State

@MainActor
@Observable
final class IslandState {
    var expanded = false
    /// Width of the hardware notch (0 if none).
    var notchWidth: CGFloat = 0
    /// Menu bar height on the island's screen.
    var barHeight: CGFloat = 24
    var rotationIndex = 0

    var hasNotch: Bool { notchWidth > 0 }

    var collapsedSize: CGSize {
        let side: CGFloat = 132
        if hasNotch { return CGSize(width: notchWidth + side * 2, height: barHeight) }
        return CGSize(width: 268, height: barHeight)
    }

    func expandedSize(rows: Int) -> CGSize {
        let r = max(1, min(rows, 7))
        let top = hasNotch ? barHeight : 0
        return CGSize(width: 420, height: top + 108 + CGFloat(r) * 50 + 52)
    }
}

// MARK: - Panel

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandController {
    static let shared = IslandController()
    let state = IslandState()

    private var panel: IslandPanel?
    private var pollTimer: Timer?
    private var hoverStart: Date?
    private var leaveStart: Date?
    private let canvas = CGSize(width: 480, height: 640)

    func install() {
        let p = IslandPanel(contentRect: NSRect(origin: .zero, size: canvas),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        let host = FirstMouseHostingView(rootView: IslandRootView(state: state).environment(AppStore.shared))
        host.frame = NSRect(origin: .zero, size: canvas)
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        panel = p
        reposition()
        if AppStore.shared.showIsland { p.orderFrontRegardless() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reposition() }
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        pollTimer?.tolerance = 0.01
        Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.state.expanded else { return }
                withAnimation(Motion.island) { self.state.rotationIndex += 1 }
            }
        }
    }

    func setVisible(_ v: Bool) {
        guard let panel else { return }
        if v { reposition(); panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    private var screen: NSScreen? { NSScreen.screens.first }

    func reposition() {
        guard let panel, let screen else { return }
        let f = screen.frame
        var notch: CGFloat = 0
        if #available(macOS 12.0, *), let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notch = max(0, f.width - l.width - r.width)
        }
        state.notchWidth = notch
        let bar = f.maxY - screen.visibleFrame.maxY
        state.barHeight = bar > 10 ? min(bar, 40) : NSStatusBar.system.thickness
        panel.setFrame(NSRect(x: f.midX - canvas.width / 2, y: f.maxY - canvas.height, width: canvas.width, height: canvas.height), display: true)
    }

    /// Screen-space rect of the currently interactive island area.
    private func activeRect() -> NSRect {
        guard let panel else { return .zero }
        let store = AppStore.shared
        let size = state.expanded ? state.expandedSize(rows: store.islandRows.count) : state.collapsedSize
        let pf = panel.frame
        return NSRect(x: pf.midX - size.width / 2, y: pf.maxY - size.height, width: size.width, height: size.height)
    }

    private let pinnedOpen = ProcessInfo.processInfo.environment["LUCKYSTOCK_ISLAND_OPEN"] != nil

    private func poll() {
        guard let panel, panel.isVisible else { return }
        if pinnedOpen {
            if !state.expanded { state.expanded = true }
            panel.ignoresMouseEvents = false
            return
        }
        let mouse = NSEvent.mouseLocation
        let inside = activeRect().insetBy(dx: -2, dy: -2).contains(mouse)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        let now = Date()
        if inside {
            leaveStart = nil
            if !state.expanded {
                if hoverStart == nil { hoverStart = now }
                if now.timeIntervalSince(hoverStart!) > 0.18 {
                    withAnimation(Motion.island) { state.expanded = true }
                    hoverStart = nil
                }
            }
        } else {
            hoverStart = nil
            if state.expanded {
                if leaveStart == nil { leaveStart = now }
                if now.timeIntervalSince(leaveStart!) > 0.32 {
                    withAnimation(Motion.island) { state.expanded = false }
                    leaveStart = nil
                }
            }
        }
    }

    func collapse() {
        withAnimation(Motion.island) { state.expanded = false }
    }
}

extension AppStore {
    static let islandLimit = 7

    var islandIsCustom: Bool { !islandSymbols.isEmpty }

    /// Symbols the island shows: the user's picks (in watchlist order), else holdings, else the watchlist.
    var islandItems: [WatchItem] {
        if islandIsCustom {
            let set = Set(islandSymbols)
            let picked = watchlist.filter { set.contains($0.symbol) }
            if !picked.isEmpty { return picked }
        }
        let h = holdings
        return h.isEmpty ? watchlist : h
    }

    /// Rows in the expanded island.
    var islandRows: [WatchItem] { Array(islandItems.prefix(AppStore.islandLimit)) }

    func isOnIsland(_ symbol: String) -> Bool { islandSymbols.contains(symbol) }

    /// Returns false when the island is already full.
    @discardableResult
    func toggleIsland(_ symbol: String) -> Bool {
        if let i = islandSymbols.firstIndex(of: symbol) {
            islandSymbols.remove(at: i)
            return true
        }
        guard islandSymbols.count < AppStore.islandLimit else { return false }
        islandSymbols.append(symbol)
        return true
    }
}

// MARK: - Shape

/// Notch-like shape: flat top with concave top flares and rounded bottom corners.
struct IslandShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = topRadius, b = min(bottomRadius, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY), control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b), control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Views

struct IslandRootView: View {
    var state: IslandState
    @Environment(AppStore.self) private var store

    var body: some View {
        let expanded = state.expanded
        let size = expanded ? state.expandedSize(rows: store.islandRows.count) : state.collapsedSize
        let topR: CGFloat = expanded ? 14 : 7
        let botR: CGFloat = expanded ? 30 : state.barHeight / 2.2

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                IslandShape(topRadius: topR, bottomRadius: botR)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(expanded ? 0.55 : 0), radius: expanded ? 24 : 0, y: expanded ? 12 : 0)

                Group {
                    if expanded {
                        IslandExpandedView(state: state)
                            .padding(.horizontal, topR + 10)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).combined(with: .offset(y: -8))
                                    .animation(Motion.island.delay(0.06)),
                                removal: .opacity.animation(.easeOut(duration: 0.12))))
                    } else {
                        IslandCompactView(state: state)
                            .padding(.horizontal, topR + 8)
                            .transition(.asymmetric(
                                insertion: .opacity.animation(Motion.smooth.delay(0.12)),
                                removal: .opacity.animation(.easeOut(duration: 0.1))))
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
            }
            .frame(width: size.width, height: size.height)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

struct IslandCompactView: View {
    var state: IslandState
    @Environment(AppStore.self) private var store

    var body: some View {
        let items = store.islandItems
        Group {
            if store.islandMode == .portfolio && !store.holdings.isEmpty {
                portfolioCompact
            } else if items.isEmpty {
                Text(store.L.t("添加自选股", "Add a stock")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text2)
            } else {
                let item = items[state.rotationIndex % items.count]
                tickerCompact(item)
                    .id(item.symbol)
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.9)),
                        removal: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder
    private func tickerCompact(_ item: WatchItem) -> some View {
        let q = store.quotes[item.symbol]
        let d = store.display(item.symbol)
        let color = store.color(for: d?.change ?? 0)
        let ext = d?.isExtended == true ? d?.session : nil
        let name = HStack(spacing: 4) {
            Text(item.market == .us ? item.code : item.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
            if let ext { Image(systemName: ext.icon).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white.opacity(0.55)) }
        }
        let price = Text(d.map { Fmt.price($0.price, symbol: item.symbol) } ?? "--")
            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
        let pct = Text(d.map { Fmt.percent($0.percent) } ?? "--")
            .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(color)

        if state.hasNotch {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 6, height: 6).shadow(color: color, radius: 3)
                    name.lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: state.notchWidth)
                HStack(spacing: 6) { price; pct }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 6, height: 6).shadow(color: color, radius: 3)
                name.lineLimit(1)
                Spacer(minLength: 4)
                Sparkline(values: store.sparklines[item.symbol] ?? [], color: color, baseline: q?.prevClose, lineWidth: 1.1, fill: false)
                    .frame(width: 34, height: 12)
                price
                pct
            }
        }
    }

    private var portfolioCompact: some View {
        let t = store.portfolioTotals.first
        let p = t?.summary ?? AppStore.PortfolioSummary(), cur = t?.currency ?? "CNY"
        let color = store.color(for: p.dayPnL)
        let label = Text(store.L.t("今日", "Today")).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text2)
        let value = Text(Fmt.money(p.dayPnL, currency: cur)).font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(color)
        let pct = Text(Fmt.percent(p.dayPercent)).font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(color)
        return Group {
            if state.hasNotch {
                HStack(spacing: 0) {
                    HStack(spacing: 6) { Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 10, weight: .bold)).foregroundStyle(color); label }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: state.notchWidth)
                    HStack(spacing: 6) { value; pct }.frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                    label
                    Spacer(minLength: 4)
                    value
                    pct
                }
            }
        }
    }
}

struct IslandExpandedView: View {
    var state: IslandState
    @Environment(AppStore.self) private var store
    @State private var appeared = false

    var body: some View {
        let L = store.L
        let totals = store.portfolioTotals
        let rows = store.islandRows
        VStack(spacing: 0) {
            if state.hasNotch { Color.clear.frame(height: state.barHeight) }
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.holdings.isEmpty ? L.t("自选", "Watchlist") : L.t("持仓总值", "Portfolio"))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text2)
                    if !store.holdings.isEmpty {
                        ForEach(totals) { t in
                            Text(Fmt.money(t.summary.value, currency: t.currency))
                                .font(.system(size: totals.count > 1 ? 17 : 22, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                    } else {
                        Text("\(store.watchlist.count) " + L.t("只股票", "symbols"))
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    }
                }
                Spacer()
                if !store.holdings.isEmpty {
                    VStack(alignment: .trailing, spacing: 3) {
                        ForEach(totals) { t in
                            let p = t.summary
                            statLine(L.t("今日", "Today"), Fmt.money(p.dayPnL, currency: t.currency), Fmt.percent(p.dayPercent), store.color(for: p.dayPnL))
                            statLine(L.t("累计", "Total"), Fmt.money(p.pnl, currency: t.currency), Fmt.percent(p.pnlPercent), store.color(for: p.pnl))
                        }
                    }
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 10)
            .padding(.horizontal, 6)

            Rectangle().fill(Theme.stroke).frame(height: 1)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, item in
                    IslandRow(item: item)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 10)
                        .animation(Motion.spring.delay(0.04 * Double(idx) + 0.05), value: appeared)
                }
            }
            .padding(.vertical, 6)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                islandButton(L.t("打开看板", "Dashboard"), "rectangle.3.group") {
                    IslandController.shared.collapse()
                    MainWindowController.shared.show()
                }
                islandButton(L.t("设置", "Settings"), "slider.horizontal.3") {
                    IslandController.shared.collapse()
                    MainWindowController.shared.show(settings: true)
                }
                Spacer()
                if let t = store.lastUpdated {
                    Text(t, style: .time).font(.system(size: 10, design: .rounded).monospacedDigit()).foregroundStyle(Theme.text3)
                }
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text2)
                        .frame(width: 26, height: 26).background(Color.white.opacity(0.06), in: Circle())
                }.buttonStyle(PressableStyle())
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .onAppear { appeared = true }
    }

    private func statLine(_ label: String, _ value: String, _ pct: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(Theme.text3)
            Text(value).font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(color)
            Text(pct).font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(color.opacity(0.85))
        }
    }

    private func islandButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 11).frame(height: 26)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct IslandRow: View {
    var item: WatchItem
    @Environment(AppStore.self) private var store

    var body: some View {
        let q = store.quotes[item.symbol]
        let d = store.display(item.symbol)
        let color = store.color(for: d?.change ?? 0)
        Button {
            store.selectedSymbol = item.symbol
            IslandController.shared.collapse()
            MainWindowController.shared.show()
        } label: {
            HStack(spacing: 10) {
                TickerAvatar(text: item.market == .us ? item.code : item.name, symbol: item.symbol, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.market == .us ? item.code : item.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    HStack(spacing: 4) {
                        if let s = d?.session, d?.isExtended == true { SessionTag(session: s) } else { MarketBadge(market: item.market) }
                        Text(item.market == .us ? item.name : item.code).font(.system(size: 10)).foregroundStyle(Theme.text3).lineLimit(1)
                    }
                }
                .frame(width: 92, alignment: .leading)
                Sparkline(values: store.sparklines[item.symbol] ?? [], color: color, baseline: q?.prevClose)
                    .frame(height: 24)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(d.map { Fmt.price($0.price, symbol: item.symbol) } ?? "--")
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                    if item.isHolding, let d {
                        let pnl = (d.price - item.cost) * item.shares
                        Text(Fmt.money(pnl, currency: item.market.currency))
                            .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit()).foregroundStyle(store.color(for: pnl).opacity(0.9))
                    }
                }
                .frame(width: 82, alignment: .trailing)
                ChangeBadge(percent: d?.percent ?? 0, color: color, compact: true)
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .contentShape(Rectangle())
            .hoverHighlight(12)
        }
        .buttonStyle(PressableStyle())
    }
}
