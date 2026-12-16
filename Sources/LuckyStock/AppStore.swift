import Foundation
import SwiftUI
import Observation

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    // MARK: Persistent settings
    var watchlist: [WatchItem] { didSet { save() } }
    var language: AppLanguage { didSet { save() } }
    var colorConvention: ColorConvention { didSet { save() } }
    var refreshInterval: Double { didSet { save(); restartTimer() } }
    var islandMode: IslandMode { didSet { save() } }
    /// Symbols pinned to the island, in watchlist order. Empty = automatic (holdings, else watchlist).
    var islandSymbols: [String] { didSet { save() } }
    /// Which symbols get the automatic AI analysis at the US regular-session open.
    var aiAutoScope: AIAutoScope { didSet { save() } }
    var portfolioCurrency: PortfolioCurrency { didSet { save() } }
    var showIsland: Bool { didSet { save(); IslandController.shared.setVisible(showIsland) } }
    var llm: LLMConfig { didSet { save() } }
    var apiKey: String { didSet { Keychain.set(apiKey, for: "llm-api-key") } }

    // MARK: Live data
    var quotes: [String: Quote] = [:]
    var extQuotes: [String: ExtQuote] = [:]
    var indexQuotes: [String: Quote] = [:]
    var usSession: USSession = USSession.at()
    var now = Date()
    /// Rates to CNY; starts from the last fetched values so a failed fetch never falls back to stale constants.
    var fx: [String: Double] = (UserDefaults.standard.dictionary(forKey: "fxToCNY") as? [String: Double]) ?? ["CNY": 1, "USD": 6.7, "HKD": 0.85]

    func refreshFX() async {
        let fresh = await MarketService.fxToCNY()
        guard fresh.count > 1 else { return }  // fetch failed: keep the previous rates
        var merged = fx
        merged.merge(fresh) { _, new in new }
        if merged != fx {
            fx = merged
            UserDefaults.standard.set(merged, forKey: "fxToCNY")
        }
    }
    var sparklines: [String: [Double]] = [:]
    var lastUpdated: Date?
    var networkError: String?
    var selectedSymbol: String?

    private var timer: Timer?
    private var tick = 0

    var L: Loc { Loc(language) }

    private init() {
        let d = UserDefaults.standard
        func decode<T: Decodable>(_ key: String, _ fallback: T) -> T {
            guard let data = d.data(forKey: key), let v = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
            return v
        }
        var wl = decode("watchlist", AppStore.defaultWatchlist)
        // Migrate the first-run demo list to the US-focused default.
        if wl.map(\.symbol) == ["sh600519", "hk00700", "usAAPL", "sh000001", "usNVDA"] { wl = AppStore.defaultWatchlist }
        watchlist = wl
        language = decode("language", AppLanguage.zh)
        colorConvention = decode("colorConvention", .redUp)
        refreshInterval = decode("refreshInterval", 5.0)
        islandMode = decode("islandMode", .rotate)
        islandSymbols = decode("islandSymbols", [String]())
        aiAutoScope = decode("aiAutoScope", AIAutoScope.watchlist)
        portfolioCurrency = decode("portfolioCurrency", PortfolioCurrency.separate)
        showIsland = decode("showIsland", true)
        llm = decode("llm", LLMConfig())
        apiKey = Keychain.get("llm-api-key")
        selectedSymbol = watchlist.first?.symbol
    }

    static let defaultWatchlist: [WatchItem] = [
        WatchItem(symbol: "usAAPL", name: "苹果", shares: 50, cost: 300),
        WatchItem(symbol: "usNVDA", name: "英伟达", shares: 100, cost: 118),
        WatchItem(symbol: "usTSLA", name: "特斯拉"),
        WatchItem(symbol: "usMSFT", name: "微软"),
        WatchItem(symbol: "usGOOGL", name: "谷歌-A"),
        WatchItem(symbol: "usAMZN", name: "亚马逊"),
        WatchItem(symbol: "usMETA", name: "Meta Platforms"),
        WatchItem(symbol: "usQQQ", name: "纳指100ETF"),
    ]

    static let indexSymbols = ["usIXIC", "usINX", "usDJI", "hkHSI", "sh000001"]

    private func save() {
        let d = UserDefaults.standard
        func enc<T: Encodable>(_ v: T, _ key: String) {
            if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
        }
        enc(watchlist, "watchlist")
        enc(language, "language")
        enc(colorConvention, "colorConvention")
        enc(refreshInterval, "refreshInterval")
        enc(islandMode, "islandMode")
        enc(islandSymbols, "islandSymbols")
        enc(aiAutoScope, "aiAutoScope")
        enc(portfolioCurrency, "portfolioCurrency")
        enc(showIsland, "showIsland")
        enc(llm, "llm")
    }

    // MARK: Colors

    var upColor: Color { colorConvention == .redUp ? Theme.red : Theme.green }
    var downColor: Color { colorConvention == .redUp ? Theme.green : Theme.red }
    func color(for change: Double) -> Color {
        change > 0 ? upColor : change < 0 ? downColor : Theme.flat
    }

    // MARK: Display price (handles US extended hours)

    struct Display {
        var price: Double
        var change: Double
        var percent: Double
        var session: USSession?      // non-nil for US symbols
        var isExtended: Bool         // price comes from pre / post / overnight
        var regularClose: Double?
    }

    /// The price a user should see right now: regular price during market hours,
    /// otherwise the latest pre/post/overnight trade (change measured vs the regular close).
    func display(_ symbol: String) -> Display? {
        let q = quotes[symbol]
        guard symbol.hasPrefix("us") else {
            guard let q else { return nil }
            return Display(price: q.price, change: q.change, percent: q.changePercent, session: nil, isExtended: false, regularClose: nil)
        }
        let e = extQuotes[symbol]
        let sess = usSession
        if sess == .regular, let e {
            let ch = e.lastRegular - e.prevClose
            return Display(price: e.lastRegular, change: ch, percent: e.prevClose > 0 ? ch / e.prevClose * 100 : 0, session: sess, isExtended: false, regularClose: nil)
        }
        let close = q?.price ?? e?.lastRegular ?? 0
        if sess.showsExtendedPrice, let e, let ext = e.extPrice, close > 0, isFresh(e.extTime, for: sess) {
            let ch = ext - close
            // During the 20:00–21:00 pause, label the price with the session it actually traded in.
            let label = sess == .pause ? (e.extTime.map { USSession.at($0) } ?? .post) : sess
            return Display(price: ext, change: ch, percent: ch / close * 100, session: label, isExtended: true, regularClose: close)
        }
        if let q {
            return Display(price: q.price, change: q.change, percent: q.changePercent, session: sess, isExtended: false, regularClose: nil)
        }
        if let e {
            let ch = e.lastRegular - e.prevClose
            return Display(price: e.lastRegular, change: ch, percent: e.prevClose > 0 ? ch / e.prevClose * 100 : 0, session: sess, isExtended: false, regularClose: nil)
        }
        return nil
    }

    /// Extended trade is from the current session (not a stale print from a previous one).
    private func isFresh(_ t: Date?, for sess: USSession) -> Bool {
        guard let t else { return true }
        return now.timeIntervalSince(t) < 6 * 3600
    }

    /// Latest extended-hours print for a US symbol regardless of session (for the header).
    func extendedLine(_ symbol: String) -> (price: Double, change: Double, percent: Double, time: Date?)? {
        guard symbol.hasPrefix("us"), let e = extQuotes[symbol], let ext = e.extPrice else { return nil }
        let close = quotes[symbol]?.price ?? e.lastRegular
        guard close > 0 else { return nil }
        let ch = ext - close
        return (ext, ch, ch / close * 100, e.extTime)
    }

    // MARK: Portfolio

    var holdings: [WatchItem] { watchlist.filter(\.isHolding) }

    struct PortfolioSummary {
        var value: Double = 0
        var cost: Double = 0
        var dayPnL: Double = 0
        var pnl: Double { value - cost }
        var pnlPercent: Double { cost > 0 ? pnl / cost * 100 : 0 }
        var dayPercent: Double { (value - dayPnL) > 0 ? dayPnL / (value - dayPnL) * 100 : 0 }
    }

    struct CurrencyTotal: Identifiable {
        var currency: String
        var summary: PortfolioSummary
        var id: String { currency }
    }

    /// Holdings totals as chosen in settings: one row per currency, or one converted row.
    var portfolioTotals: [CurrencyTotal] {
        if let target = portfolioCurrency.code {
            let k = 1 / (fx[target] ?? 1)
            var s = portfolio
            s.value *= k; s.cost *= k; s.dayPnL *= k
            return [CurrencyTotal(currency: target, summary: s)]
        }
        var order: [String] = []
        var sums: [String: PortfolioSummary] = [:]
        for h in holdings {
            guard let d = display(h.symbol) else { continue }
            let c = h.market.currency
            if sums[c] == nil { order.append(c); sums[c] = PortfolioSummary() }
            sums[c]!.value += d.price * h.shares
            sums[c]!.cost += h.cost * h.shares
            sums[c]!.dayPnL += d.change * h.shares
        }
        // Largest position first (compared in CNY).
        return order.map { CurrencyTotal(currency: $0, summary: sums[$0]!) }
            .sorted { $0.summary.value * (fx[$0.currency] ?? 1) > $1.summary.value * (fx[$1.currency] ?? 1) }
    }

    /// Totals converted to CNY.
    var portfolio: PortfolioSummary {
        var s = PortfolioSummary()
        for h in holdings {
            guard let d = display(h.symbol) else { continue }
            let rate = fx[h.market.currency] ?? 1
            s.value += d.price * h.shares * rate
            s.cost += h.cost * h.shares * rate
            s.dayPnL += d.change * h.shares * rate
        }
        return s
    }

    // MARK: Watchlist edits

    func add(_ r: SearchResult) {
        guard !watchlist.contains(where: { $0.symbol == r.symbol }) else { return }
        withAnimation(Motion.spring) {
            watchlist.append(WatchItem(symbol: r.symbol, name: r.name))
        }
        Task { await refreshQuotes() }
        // Download its full history in the background so the chart opens instantly.
        Task.detached(priority: .utility) { await HistoryStore.shared.prefetch([r.symbol]) }
    }

    func remove(_ symbol: String) {
        withAnimation(Motion.spring) {
            watchlist.removeAll { $0.symbol == symbol }
            islandSymbols.removeAll { $0 == symbol }
            if selectedSymbol == symbol { selectedSymbol = watchlist.first?.symbol }
        }
        Task.detached(priority: .utility) { await HistoryStore.shared.remove(symbol) }
    }

    /// Tops up the saved history of every watched symbol (full download for ones not saved yet).
    func syncHistory() {
        let syms = watchlist.map(\.symbol)
        Task.detached(priority: .utility) {
            await HistoryStore.shared.prune(keeping: Set(syms))
            await HistoryStore.shared.prefetch(syms)
        }
    }

    func updateHolding(_ symbol: String, shares: Double, cost: Double) {
        guard let i = watchlist.firstIndex(where: { $0.symbol == symbol }) else { return }
        watchlist[i].shares = max(0, shares)
        watchlist[i].cost = max(0, cost)
    }

    func move(from: IndexSet, to: Int) {
        watchlist.move(fromOffsets: from, toOffset: to)
    }

    // MARK: Refresh

    func start() {
        Task {
            await refreshFX()
            await refreshQuotes()
            await refreshSparklines()
            syncHistory()
        }
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(2, refreshInterval), repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.tick += 1
                await self.refreshQuotes()
                AIStore.shared.checkAutoRun()
                // Rates every ~5 minutes; sparklines on the slower cadence.
                if self.tick % max(1, Int(300 / max(2, self.refreshInterval))) == 0 { await self.refreshFX() }
                if self.tick % 60 == 0 { await self.refreshSparklines() }
                // Hourly: keep every symbol's saved history current.
                if self.tick % max(1, Int(3600 / max(2, self.refreshInterval))) == 0 { self.syncHistory() }
            }
        }
    }

    func refreshQuotes() async {
        let syms = watchlist.map(\.symbol)
        guard !syms.isEmpty else { return }
        let t = Date()
        // `now` drives HH:mm labels and freshness checks; publish at most once a minute.
        if Int(t.timeIntervalSince1970 / 60) != Int(now.timeIntervalSince1970 / 60) { now = t }
        let sess = USSession.at(t)
        if sess != usSession { usSession = sess }
        async let extTask = MarketService.extQuotes(syms)
        // The two feeds are independent: a failed regular quote must not hold back the 23h price.
        var q: [String: Quote] = [:]
        var failure: String?
        do { q = try await MarketService.quotes(syms + AppStore.indexSymbols) }
        catch { failure = error.localizedDescription }
        let ext = await extTask
        // Data updates are applied instantly (no animation).
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx) {
            var newIndex = indexQuotes, newQuotes = quotes, newExt = extQuotes
            for (k, v) in q {
                if AppStore.indexSymbols.contains(k) { newIndex[k] = v }
                if syms.contains(k) { newQuotes[k] = v }
            }
            for (k, v) in ext { newExt[k] = AppStore.merge(old: newExt[k], new: v) }
            // Assign only on real change: every write notifies all observing views.
            if newIndex != indexQuotes { indexQuotes = newIndex }
            if newQuotes != quotes { quotes = newQuotes }
            if newExt != extQuotes { extQuotes = newExt }
            if failure == nil || !ext.isEmpty { lastUpdated = Date() }
            if networkError != failure { networkError = failure }
        }
        // Keep stored names in sync with the feed.
        for (i, item) in watchlist.enumerated() {
            if let n = q[item.symbol]?.name, !n.isEmpty, n != item.name, !item.symbol.hasPrefix("us") || item.name.isEmpty { watchlist[i].name = n }
        }
    }

    /// Never replace a newer extended-hours print with an older one or with none
    /// (a fallback source answering for a failed request has no overnight prints).
    static func merge(old: ExtQuote?, new: ExtQuote) -> ExtQuote {
        guard let old, let oldPx = old.extPrice, let oldT = old.extTime,
              new.updated.timeIntervalSince(oldT) < 6 * 3600 else { return new }
        if new.extPrice == nil || (new.extTime ?? .distantPast) < oldT {
            var m = new
            m.extPrice = oldPx
            m.extTime = oldT
            return m
        }
        return new
    }

    func refreshSparklines() async {
        await withTaskGroup(of: (String, [Double]).self) { group in
            for item in watchlist {
                let fc = quotes[item.symbol]?.feedCode
                group.addTask {
                    if item.symbol.hasPrefix("us"), let bars = try? await MarketService.intraday24h(item.symbol), bars.count > 5 {
                        return (item.symbol, bars.map(\.close))
                    }
                    if let m = try? await MarketService.minutes(symbol: item.symbol, feedCode: fc), m.count > 5 {
                        return (item.symbol, m.map(\.price))
                    }
                    let c = (try? await HistoryStore.shared.candles(item.symbol, feedCode: fc, period: .day)) ?? []
                    return (item.symbol, c.suffix(30).map(\.close))
                }
            }
            for await (sym, vals) in group where !vals.isEmpty {
                sparklines[sym] = vals
            }
        }
    }
}
