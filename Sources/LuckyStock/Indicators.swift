import Foundation

/// Technical indicators computed from candles. Arrays align with candle indices; nil where undefined.
struct IndicatorSet {
    var ma5: [Double?] = []
    var ma10: [Double?] = []
    var ma20: [Double?] = []
    var ma60: [Double?] = []
    var bollUpper: [Double?] = []
    var bollMid: [Double?] = []
    var bollLower: [Double?] = []
    var dif: [Double?] = []
    var dea: [Double?] = []
    var macd: [Double?] = []
    var k: [Double?] = []
    var d: [Double?] = []
    var j: [Double?] = []
    var rsi6: [Double?] = []
    var rsi12: [Double?] = []
    var rsi24: [Double?] = []
    var atr14: [Double?] = []
    var volMA5: [Double?] = []

    static func compute(_ c: [Candle]) -> IndicatorSet {
        var s = IndicatorSet()
        let close = c.map(\.close)
        s.ma5 = sma(close, 5)
        s.ma10 = sma(close, 10)
        s.ma20 = sma(close, 20)
        s.ma60 = sma(close, 60)
        s.volMA5 = sma(c.map(\.volume), 5)

        // BOLL(20, 2)
        s.bollMid = s.ma20
        s.bollUpper = Array(repeating: nil, count: c.count)
        s.bollLower = Array(repeating: nil, count: c.count)
        if c.count >= 20 {
            for i in 19..<c.count {
                guard let m = s.ma20[i] else { continue }
                let win = close[(i - 19)...i]
                let variance = win.reduce(0) { $0 + ($1 - m) * ($1 - m) } / 20
                let sd = variance.squareRoot()
                s.bollUpper[i] = m + 2 * sd
                s.bollLower[i] = m - 2 * sd
            }
        }

        // MACD(12, 26, 9)
        let e12 = ema(close, 12), e26 = ema(close, 26)
        var dif: [Double] = []
        for i in 0..<c.count { dif.append(e12[i] - e26[i]) }
        let dea = ema(dif, 9)
        s.dif = dif.map { Optional($0) }
        s.dea = dea.map { Optional($0) }
        s.macd = zip(dif, dea).map { Optional(2 * ($0 - $1)) }
        if c.count > 0 {
            for i in 0..<min(c.count, 26) { s.dif[i] = nil; s.dea[i] = nil; s.macd[i] = nil }
        }

        // KDJ(9, 3, 3)
        var kv = 50.0, dv = 50.0
        s.k = Array(repeating: nil, count: c.count)
        s.d = s.k; s.j = s.k
        for i in 0..<c.count {
            let lo = max(0, i - 8)
            let hh = c[lo...i].map(\.high).max() ?? c[i].high
            let ll = c[lo...i].map(\.low).min() ?? c[i].low
            let rsv = hh == ll ? 50 : (c[i].close - ll) / (hh - ll) * 100
            kv = (2 * kv + rsv) / 3
            dv = (2 * dv + kv) / 3
            if i >= 8 {
                s.k[i] = kv; s.d[i] = dv; s.j[i] = 3 * kv - 2 * dv
            }
        }

        s.rsi6 = rsi(close, 6)
        s.rsi12 = rsi(close, 12)
        s.rsi24 = rsi(close, 24)

        // ATR(14)
        s.atr14 = Array(repeating: nil, count: c.count)
        var trs: [Double] = []
        for i in 0..<c.count {
            let pc = i > 0 ? c[i - 1].close : c[i].open
            trs.append(max(c[i].high - c[i].low, abs(c[i].high - pc), abs(c[i].low - pc)))
        }
        var atr = 0.0
        for i in 0..<c.count {
            if i < 14 { atr += trs[i]; if i == 13 { atr /= 14; s.atr14[i] = atr } }
            else { atr = (atr * 13 + trs[i]) / 14; s.atr14[i] = atr }
        }
        return s
    }

    static func sma(_ v: [Double], _ n: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: v.count)
        guard v.count >= n else { return out }
        var sum = 0.0
        for i in 0..<v.count {
            sum += v[i]
            if i >= n { sum -= v[i - n] }
            if i >= n - 1 { out[i] = sum / Double(n) }
        }
        return out
    }

    static func ema(_ v: [Double], _ n: Int) -> [Double] {
        guard let first = v.first else { return [] }
        let k = 2.0 / Double(n + 1)
        var out = [first]
        out.reserveCapacity(v.count)
        for i in 1..<max(1, v.count) where i < v.count {
            out.append(v[i] * k + out[i - 1] * (1 - k))
        }
        return out
    }

    static func rsi(_ v: [Double], _ n: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: v.count)
        guard v.count > n else { return out }
        var gain = 0.0, loss = 0.0
        for i in 1...n {
            let ch = v[i] - v[i - 1]
            if ch > 0 { gain += ch } else { loss -= ch }
        }
        gain /= Double(n); loss /= Double(n)
        out[n] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss)
        if v.count > n + 1 {
            for i in (n + 1)..<v.count {
                let ch = v[i] - v[i - 1]
                gain = (gain * Double(n - 1) + max(ch, 0)) / Double(n)
                loss = (loss * Double(n - 1) + max(-ch, 0)) / Double(n)
                out[i] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss)
            }
        }
        return out
    }
}

/// A signal-oriented snapshot of the latest indicator values, used by the panel and the LLM prompt.
struct TechSnapshot {
    enum Bias { case bull, bear, neutral }

    struct Row: Identifiable {
        var id: String { key }
        var key: String
        var value: String
        var note: String
        var bias: Bias
    }

    var rows: [Row] = []
    var score: Int = 0  // -100…100 composite

    static func build(candles c: [Candle], ind s: IndicatorSet, lang: AppLanguage) -> TechSnapshot {
        guard let last = c.last, c.count > 1 else { return TechSnapshot() }
        let i = c.count - 1
        let L = Loc(lang)
        var rows: [Row] = []
        var score = 0
        func f(_ v: Double?, _ digits: Int = 2) -> String { v.map { String(format: "%.\(digits)f", $0) } ?? "—" }

        // MA alignment
        if let m5 = s.ma5[i], let m10 = s.ma10[i], let m20 = s.ma20[i] {
            let bull = m5 > m10 && m10 > m20
            let bear = m5 < m10 && m10 < m20
            let b: Bias = bull ? .bull : bear ? .bear : .neutral
            score += bull ? 20 : bear ? -20 : 0
            rows.append(Row(key: L.t("MA 排列", "MA Alignment"),
                            value: "\(f(m5)) / \(f(m10)) / \(f(m20))",
                            note: bull ? L.t("多头排列", "Bullish stack") : bear ? L.t("空头排列", "Bearish stack") : L.t("交织", "Mixed"),
                            bias: b))
        }
        if let m60 = s.ma60[i] {
            let above = last.close > m60
            score += above ? 10 : -10
            rows.append(Row(key: "MA60", value: f(m60),
                            note: above ? L.t("价格在上方", "Price above") : L.t("价格在下方", "Price below"),
                            bias: above ? .bull : .bear))
        }
        if let dif = s.dif[i], let dea = s.dea[i], let pd = s.dif[i - 1], let pe = s.dea[i - 1] {
            let golden = pd <= pe && dif > dea
            let dead = pd >= pe && dif < dea
            let b: Bias = dif > dea ? .bull : .bear
            score += golden ? 20 : dead ? -20 : (dif > dea ? 8 : -8)
            rows.append(Row(key: "MACD", value: "DIF \(f(dif, 3)) · DEA \(f(dea, 3))",
                            note: golden ? L.t("金叉", "Golden cross") : dead ? L.t("死叉", "Death cross") : (dif > dea ? L.t("多方占优", "Bulls lead") : L.t("空方占优", "Bears lead")),
                            bias: b))
        }
        if let r = s.rsi6[i] ?? s.rsi12[i] {
            let b: Bias = r > 80 ? .bear : r < 20 ? .bull : r >= 50 ? .bull : .bear
            score += r > 80 ? -12 : r < 20 ? 12 : (r >= 50 ? 5 : -5)
            rows.append(Row(key: "RSI(6/12/24)", value: "\(f(s.rsi6[i], 1)) / \(f(s.rsi12[i], 1)) / \(f(s.rsi24[i], 1))",
                            note: r > 80 ? L.t("超买", "Overbought") : r < 20 ? L.t("超卖", "Oversold") : (r >= 50 ? L.t("偏强", "Firm") : L.t("偏弱", "Soft")),
                            bias: (r > 80 || r < 20) ? (r > 80 ? .bear : .bull) : b))
        }
        if let k = s.k[i], let d = s.d[i], let j = s.j[i] {
            let b: Bias = j > 100 ? .bear : j < 0 ? .bull : (k > d ? .bull : .bear)
            score += j > 100 ? -8 : j < 0 ? 8 : (k > d ? 6 : -6)
            rows.append(Row(key: "KDJ", value: "\(f(k, 1)) / \(f(d, 1)) / \(f(j, 1))",
                            note: j > 100 ? L.t("超买区", "Overbought") : j < 0 ? L.t("超卖区", "Oversold") : (k > d ? L.t("K 上穿 D", "K above D") : L.t("K 下穿 D", "K below D")),
                            bias: b))
        }
        if let u = s.bollUpper[i], let lo = s.bollLower[i], let m = s.bollMid[i] {
            let pos = (last.close - lo) / max(u - lo, 1e-9)
            let b: Bias = pos > 0.95 ? .bear : pos < 0.05 ? .bull : (last.close >= m ? .bull : .bear)
            score += last.close >= m ? 6 : -6
            rows.append(Row(key: "BOLL(20,2)", value: "\(f(u)) / \(f(m)) / \(f(lo))",
                            note: L.t("位置 \(Int(pos * 100))%", "Position \(Int(pos * 100))%"),
                            bias: b))
        }
        if let atr = s.atr14[i] {
            let pct = atr / last.close * 100
            rows.append(Row(key: "ATR(14)", value: f(atr), note: L.t("波动 \(String(format: "%.2f", pct))%", "Volatility \(String(format: "%.2f", pct))%"), bias: .neutral))
        }
        if let vm = s.volMA5[i], vm > 0 {
            let ratio = last.volume / vm
            let b: Bias = ratio > 1.5 ? (last.isUp ? .bull : .bear) : .neutral
            score += ratio > 1.5 ? (last.isUp ? 6 : -6) : 0
            rows.append(Row(key: L.t("量比(5日)", "Vol / MA5"), value: String(format: "%.2fx", ratio),
                            note: ratio > 1.5 ? L.t("放量", "Expanding") : ratio < 0.7 ? L.t("缩量", "Contracting") : L.t("平量", "Normal"),
                            bias: b))
        }
        if let m20 = s.ma20[i] {
            let bias20 = (last.close - m20) / m20 * 100
            rows.append(Row(key: L.t("乖离率 BIAS20", "BIAS20"), value: String(format: "%+.2f%%", bias20),
                            note: abs(bias20) > 10 ? L.t("偏离过大", "Stretched") : L.t("正常", "Normal"),
                            bias: bias20 > 10 ? .bear : bias20 < -10 ? .bull : .neutral))
        }
        // 20-period change
        if c.count > 20 {
            let ch = (last.close - c[i - 20].close) / c[i - 20].close * 100
            score += ch > 0 ? 6 : -6
            rows.append(Row(key: L.t("20 周期涨跌", "20-bar Change"), value: String(format: "%+.2f%%", ch),
                            note: ch > 0 ? L.t("上行趋势", "Uptrend") : L.t("下行趋势", "Downtrend"),
                            bias: ch > 0 ? .bull : .bear))
        }
        return TechSnapshot(rows: rows, score: max(-100, min(100, score)))
    }
}
