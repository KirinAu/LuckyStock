import Foundation
import SwiftUI
import Observation

@MainActor
@Observable
final class ChartModel {
    var symbol: String = ""
    var period: ChartPeriod = .day
    var candles: [Candle] = []
    var dailyCandles: [Candle] = []
    var minutes: [MinutePoint] = []
    var intraday: [IntradayBar] = []
    var indicators = IndicatorSet()
    var dailyIndicators = IndicatorSet()
    var loading = false
    var error: String?

    // Chart viewport
    var visibleCount: Double = 90
    var endOffset: Double = 0  // bars hidden at the right end

    private var loadTask: Task<Void, Never>?
    private var refreshTimer: Timer?

    init() {
        if let raw = UserDefaults.standard.string(forKey: "chartPeriod"), let p = ChartPeriod(rawValue: raw) { period = p }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.reload(silent: true) }
        }
    }

    func select(symbol: String) {
        guard symbol != self.symbol else { return }
        self.symbol = symbol
        candles = []; minutes = []; dailyCandles = []; intraday = []
        indicators = IndicatorSet(); dailyIndicators = IndicatorSet()
        endOffset = 0
        loadTask?.cancel()
        loadTask = Task { await reload(silent: await showCached(symbol)) }
    }

    func setPeriod(_ p: ChartPeriod) {
        guard p != period else { return }
        period = p
        UserDefaults.standard.set(p.rawValue, forKey: "chartPeriod")
        endOffset = 0
        loadTask?.cancel()
        loadTask = Task { await reload(silent: await showCached(symbol)) }
    }

    /// Draws the locally saved history right away; returns whether the current period had any.
    private func showCached(_ sym: String) async -> Bool {
        let h = HistoryStore.shared
        let per = period
        let daily = await h.cached(sym, .day)
        let (dInd, other, oInd): (IndicatorSet, [Candle], IndicatorSet) = await Task.detached(priority: .userInitiated) {
            let other = per == .week || per == .month ? await h.cached(sym, per) : []
            return (IndicatorSet.compute(daily), other, other.isEmpty ? IndicatorSet() : IndicatorSet.compute(other))
        }.value
        let bars = per == .minute && sym.hasPrefix("us") ? await h.cachedIntraday(sym) : []
        let pts = per == .minute && !sym.hasPrefix("us") ? await h.cachedMinutes(sym) : []
        guard sym == symbol, per == period, !Task.isCancelled else { return false }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if !daily.isEmpty, dailyCandles.isEmpty { dailyCandles = daily; dailyIndicators = dInd }
            switch per {
            case .day: if !daily.isEmpty { candles = daily; indicators = dInd }
            case .week, .month: if !other.isEmpty { candles = other; indicators = oInd }
            case .minute: if !bars.isEmpty, intraday.isEmpty { intraday = bars }; if !pts.isEmpty, minutes.isEmpty { minutes = pts }
            }
        }
        switch per {
        case .day: return !daily.isEmpty
        case .week, .month: return !other.isEmpty
        case .minute: return !bars.isEmpty || !pts.isEmpty
        }
    }

    func reload(silent: Bool) async {
        let sym = symbol
        guard !sym.isEmpty else { return }
        var fc = AppStore.shared.quotes[sym]?.feedCode
        if fc == nil, sym.hasPrefix("us") {
            // US klines need the exchange suffix (e.g. AAPL.OQ) that only the quote feed provides.
            fc = (try? await MarketService.quotes([sym]))?[sym]?.feedCode
        }
        if !silent { loading = true }
        defer { if !silent { loading = false } }
        do {
            // Daily data is always kept for the indicator panel and AI.
            let daily = try await HistoryStore.shared.candles(sym, feedCode: fc, period: .day)
            guard sym == symbol else { return }
            var t = Transaction(); t.disablesAnimations = true
            if daily != dailyCandles {
                let ind = await Task.detached(priority: .userInitiated) { IndicatorSet.compute(daily) }.value
                guard sym == symbol else { return }
                withTransaction(t) {
                    dailyCandles = daily
                    dailyIndicators = ind
                }
            }
            switch period {
            case .day:
                if candles != daily { withTransaction(t) { candles = daily; indicators = dailyIndicators } }
            case .week, .month:
                let per = period
                let (c, ind) = try await Task.detached(priority: .userInitiated) {
                    let c = try await HistoryStore.shared.candles(sym, feedCode: fc, period: per)
                    return (c, IndicatorSet.compute(c))
                }.value
                guard sym == symbol else { return }
                if candles != c { withTransaction(t) { candles = c; indicators = ind } }
            case .minute:
                if sym.hasPrefix("us") {
                    var bars = await Task.detached(priority: .userInitiated) {
                        (try? await MarketService.intraday24h(sym)) ?? []
                    }.value
                    guard sym == symbol else { return }
                    // Chart sources lag by a minute or more; pin the last bar to the newest trade.
                    if let e = AppStore.shared.extQuotes[sym], let px = e.extPrice, let at = e.extTime,
                       let last = bars.indices.last, at >= bars[last].time, at.timeIntervalSince(bars[last].time) < 600 {
                        bars[last].close = px
                        bars[last].high = max(bars[last].high, px)
                        bars[last].low = min(bars[last].low, px)
                        bars[last].interpolated = false
                    }
                    if bars != intraday {
                        withTransaction(t) { intraday = bars }
                        await HistoryStore.shared.saveIntraday(sym, bars)
                    }
                } else {
                    let m = (try? await MarketService.minutes(symbol: sym, feedCode: fc)) ?? []
                    guard sym == symbol else { return }
                    if m != minutes {
                        withTransaction(t) { minutes = m }
                        await HistoryStore.shared.saveMinutes(sym, m)
                    }
                }
            }
            if error != nil { error = nil }
        } catch {
            if !silent { self.error = error.localizedDescription }
        }
    }

    // MARK: Viewport helpers

    var visibleRange: Range<Int> {
        let n = candles.count
        guard n > 0 else { return 0..<0 }
        let count = Int(min(Double(n), max(20, visibleCount)))
        let end = max(count, n - Int(endOffset))
        return max(0, end - count)..<min(n, end)
    }

    func zoom(by factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        visibleCount = min(Double(max(candles.count, 30)), max(20, visibleCount * factor))
        clampOffset()
    }

    func pan(bars: Double) {
        endOffset += bars
        clampOffset()
    }

    private func clampOffset() {
        let maxOff = max(0, Double(candles.count) - visibleCount)
        endOffset = min(maxOff, max(0, endOffset))
    }
}
