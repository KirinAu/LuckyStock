import Foundation

/// Tencent public quote endpoints. Covers A shares, HK and US.
enum MarketService {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 10
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) LuckyStock/1.0",
                                   "Referer": "https://gu.qq.com/"]
        return URLSession(configuration: c)
    }()

    private static let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))

    enum ServiceError: LocalizedError {
        case badResponse, empty
        var errorDescription: String? {
            switch self {
            case .badResponse: return "Bad response"
            case .empty: return "No data"
            }
        }
    }

    // MARK: Quotes

    @concurrent static func quotes(_ symbols: [String]) async throws -> [String: Quote] {
        guard !symbols.isEmpty else { return [:] }
        let url = URL(string: "https://qt.gtimg.cn/q=" + symbols.joined(separator: ","))!
        let (data, _) = try await session.data(from: url)
        let text = String(data: data, encoding: gbk) ?? String(decoding: data, as: UTF8.self)
        var result: [String: Quote] = [:]
        for line in text.split(separator: ";") {
            guard let eq = line.firstIndex(of: "="),
                  let q1 = line.firstIndex(of: "\""),
                  let q2 = line.lastIndex(of: "\""), q1 < q2 else { continue }
            let key = line[line.startIndex..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.hasPrefix("v_") else { continue }
            let symbol = String(key.dropFirst(2))
            let fields = line[line.index(after: q1)..<q2].split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            if let q = parseQuote(symbol: symbol, f: fields) { result[symbol] = q }
        }
        return result
    }

    private static func parseQuote(symbol: String, f: [String]) -> Quote? {
        guard f.count > 45 else { return nil }
        func d(_ i: Int) -> Double? {
            guard i < f.count, let v = Double(f[i].trimmingCharacters(in: .whitespaces)) else { return nil }
            return v
        }
        let market = Market(rawValue: String(symbol.prefix(2))) ?? .sh
        let price = d(3) ?? 0
        let prev = d(4) ?? 0
        var volume = d(6) ?? 0
        var amount = d(37) ?? 0
        var cap = d(45)
        var high52: Double?, low52: Double?, pb: Double?, limitUp: Double?, limitDown: Double?
        switch market {
        case .sh, .sz, .bj:
            volume *= 100          // lots → shares
            amount *= 10_000       // 万 → yuan
            pb = d(46)
            limitUp = d(47); limitDown = d(48)
            high52 = d(67); low52 = d(68)
        case .hk, .us:
            high52 = d(48); low52 = d(49)
        }
        cap = cap.map { $0 * 100_000_000 } // 亿 → units
        let pe = d(39)
        return Quote(
            symbol: symbol,
            name: f[1],
            feedCode: f[2],
            price: price,
            prevClose: prev,
            open: d(5) ?? 0,
            high: d(33) ?? price,
            low: d(34) ?? price,
            volume: volume,
            amount: amount,
            change: d(31) ?? (price - prev),
            changePercent: d(32) ?? (prev > 0 ? (price - prev) / prev * 100 : 0),
            turnover: d(38),
            pe: (pe ?? 0) == 0 ? nil : pe,
            pb: (pb ?? 0) == 0 ? nil : pb,
            amplitude: d(43),
            marketCap: (cap ?? 0) == 0 ? nil : cap,
            high52: (high52 ?? 0) == 0 ? nil : high52,
            low52: (low52 ?? 0) == 0 ? nil : low52,
            limitUp: limitUp,
            limitDown: limitDown,
            time: f.count > 30 ? f[30] : "",
            currency: market.currency
        )
    }

    /// Exchange rates to CNY.
    @concurrent static func fxToCNY() async -> [String: Double] {
        var out: [String: Double] = ["CNY": 1]
        guard let url = URL(string: "https://qt.gtimg.cn/q=whUSDCNY,whHKDCNY"),
              let (data, _) = try? await session.data(from: url) else { return out }
        let text = String(data: data, encoding: gbk) ?? ""
        for line in text.split(separator: ";") {
            let parts = line.split(separator: "~").map(String.init)
            guard parts.count > 3, let rate = Double(parts[3]) else { continue }
            if line.contains("USDCNY") { out["USD"] = rate }
            if line.contains("HKDCNY") { out["HKD"] = rate }
        }
        return out
    }

    // MARK: K line

    static func klineParam(symbol: String, feedCode: String?) -> String {
        if symbol.hasPrefix("us"), let fc = feedCode, fc.contains(".") {
            return "us" + fc
        }
        return symbol
    }

    @concurrent static func candles(symbol: String, feedCode: String?, period: ChartPeriod, count: Int = 320) async throws -> [Candle] {
        var feedCode = feedCode
        if symbol.hasPrefix("us"), feedCode?.contains(".") != true {
            feedCode = (try? await quotes([symbol]))?[symbol]?.feedCode
        }
        let p = klineParam(symbol: symbol, feedCode: feedCode)
        let per = period == .week ? "week" : period == .month ? "month" : "day"
        let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=\(p),\(per),,,\(count),qfq")!
        let (data, _) = try await session.data(from: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = root["data"] as? [String: Any],
              let node = (dataDict[p] ?? dataDict.values.first) as? [String: Any] else { throw ServiceError.badResponse }
        let rows = (node["qfq" + per] as? [Any]) ?? (node[per] as? [Any]) ?? []
        var out: [Candle] = []
        out.reserveCapacity(rows.count)
        for row in rows {
            guard let r = row as? [Any], r.count >= 6 else { continue }
            func v(_ i: Int) -> Double {
                if let s = r[i] as? String { return Double(s) ?? 0 }
                if let n = r[i] as? NSNumber { return n.doubleValue }
                return 0
            }
            let date = (r[0] as? String) ?? ""
            var vol = v(5)
            if symbol.hasPrefix("sh") || symbol.hasPrefix("sz") || symbol.hasPrefix("bj") {
                // Stocks report lots; indices report shares already (huge values).
                if vol < 5_000_000_000 { vol *= 100 }
            }
            out.append(Candle(index: out.count, date: date, open: v(1), close: v(2), high: v(3), low: v(4), volume: vol))
        }
        if out.isEmpty { throw ServiceError.empty }
        return out
    }

    // MARK: Minute

    @concurrent static func minutes(symbol: String, feedCode: String?) async throws -> [MinutePoint] {
        let p = klineParam(symbol: symbol, feedCode: feedCode)
        let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/minute/query?code=\(p)")!
        let (data, _) = try await session.data(from: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = root["data"] as? [String: Any],
              let node = (dataDict[p] ?? dataDict.values.first) as? [String: Any],
              let inner = node["data"] as? [String: Any],
              let rows = inner["data"] as? [String] else { throw ServiceError.badResponse }
        var out: [MinutePoint] = []
        var lastCumVol = 0.0
        var lastCumAmt = 0.0
        for row in rows {
            let parts = row.split(separator: " ").map(String.init)
            guard parts.count >= 3, let price = Double(parts[1]), let cumVol = Double(parts[2]) else { continue }
            let cumAmt = parts.count > 3 ? (Double(parts[3]) ?? 0) : 0
            let vol = max(0, cumVol - lastCumVol)
            lastCumVol = cumVol
            lastCumAmt = cumAmt
            var avg = price
            if cumVol > 0 && cumAmt > 0 {
                let mult: Double = (symbol.hasPrefix("sh") || symbol.hasPrefix("sz") || symbol.hasPrefix("bj")) ? 100 : 1
                avg = cumAmt / (cumVol * mult)
                // Guard against unit mismatches (indices etc.)
                if avg <= 0 || abs(avg - price) / price > 0.2 { avg = out.last?.avgPrice ?? price }
            }
            let t = parts[0]
            let time = t.count == 4 ? "\(t.prefix(2)):\(t.suffix(2))" : t
            out.append(MinutePoint(index: out.count, time: time, price: price, volume: vol, avgPrice: avg))
        }
        _ = lastCumAmt
        if out.isEmpty { throw ServiceError.empty }
        return out
    }

    // MARK: Search

    @concurrent static func search(_ query: String) async throws -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://smartbox.gtimg.cn/s3/?v=2&q=\(enc)&t=all") else { return [] }
        let (data, _) = try await session.data(from: url)
        var text = String(decoding: data, as: UTF8.self)
        guard let a = text.firstIndex(of: "\""), let b = text.lastIndex(of: "\""), a < b else { return [] }
        text = String(text[text.index(after: a)..<b])
        // Decode \uXXXX escapes via JSON.
        if let jd = ("\"" + text.replacingOccurrences(of: "\"", with: "\\\"") + "\"").data(using: .utf8),
           let decoded = try? JSONDecoder().decode(String.self, from: jd) {
            text = decoded
        }
        guard text != "N" else { return [] }
        var out: [SearchResult] = []
        for entry in text.split(separator: "^") {
            let f = entry.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 5 else { continue }
            let mkt = f[0], code = f[1], name = f[2], type = f[4]
            guard ["sh", "sz", "bj", "hk", "us"].contains(mkt) else { continue }
            guard type.hasPrefix("GP") || ["ZS", "ETF", "LOF", "KJ", "FJ"].contains(type) else { continue }
            var sym = mkt + code
            if mkt == "us" {
                let base = code.split(separator: ".").first.map(String.init) ?? code
                if base.isEmpty { continue }
                sym = "us" + base.uppercased()
            }
            if !out.contains(where: { $0.symbol == sym }) {
                out.append(SearchResult(symbol: sym, name: name, type: type))
            }
            if out.count >= 12 { break }
        }
        return out
    }

    // MARK: US extended hours (Robinhood public market data, Nasdaq fallback)

    static func usTicker(_ symbol: String) -> String {
        String(symbol.dropFirst(2)).uppercased()
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    /// Fast ISO-8601 parser for "YYYY-MM-DDTHH:MM:SS[.fff…](Z|±HH:MM)".
    /// ISO8601DateFormatter goes through ICU and was the top main-thread hotspot.
    static func parseDate(_ str: String?) -> Date? {
        guard let str else { return nil }
        var u = Array(str.utf8)
        guard u.count >= 19, u[4] == 45, u[7] == 45, u[10] == 84 || u[10] == 32, u[13] == 58, u[16] == 58 else {
            return str.isEmpty ? nil : (iso.date(from: str) ?? isoPlain.date(from: str))
        }
        func num(_ a: Int, _ n: Int) -> Int? {
            var v = 0
            for i in a..<(a + n) { let d = Int(u[i]) - 48; guard (0...9).contains(d) else { return nil }; v = v * 10 + d }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
              let h = num(11, 2), let mi = num(14, 2), let se = num(17, 2) else { return nil }
        var i = 19, frac = 0.0, scale = 0.1
        if i < u.count, u[i] == 46 {
            i += 1
            while i < u.count, (48...57).contains(u[i]) { frac += Double(u[i] - 48) * scale; scale /= 10; i += 1 }
        }
        var offset = 0
        if i < u.count, u[i] == 43 || u[i] == 45 {
            let sign = u[i] == 45 ? -1 : 1
            u.append(contentsOf: [48, 48, 48, 48, 48, 48])
            let oh = num(i + 1, 2) ?? 0
            let om = u[i + 3] == 58 ? (num(i + 4, 2) ?? 0) : (num(i + 3, 2) ?? 0)
            offset = sign * (oh * 3600 + om * 60)
        }
        // Days from civil (Howard Hinnant), proleptic Gregorian, UTC.
        let yy = mo <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        let secs = days * 86400 + h * 3600 + mi * 60 + se - offset
        return Date(timeIntervalSince1970: Double(secs) + frac)
    }

    @concurrent static func extQuotes(_ symbols: [String]) async -> [String: ExtQuote] {
        let us = symbols.filter { $0.hasPrefix("us") }
        guard !us.isEmpty else { return [:] }
        var out: [String: ExtQuote] = [:]
        let map = Dictionary(us.map { (usTicker($0), $0) }, uniquingKeysWith: { a, _ in a })
        let list = map.keys.joined(separator: ",")
        if let url = URL(string: "https://api.robinhood.com/marketdata/quotes/?symbols=\(list)&bounds=24_5"),
           let (data, _) = try? await session.data(from: url),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let results = root["results"] as? [Any] {
            for r in results {
                guard let o = r as? [String: Any], let t = o["symbol"] as? String, let sym = map[t] else { continue }
                func d(_ k: String) -> Double? { (o[k] as? String).flatMap(Double.init) }
                guard let last = d("last_trade_price") else { continue }
                out[sym] = ExtQuote(symbol: sym,
                                    lastRegular: last,
                                    prevClose: d("adjusted_previous_close") ?? d("previous_close") ?? last,
                                    extPrice: d("last_non_reg_trade_price") ?? d("last_extended_hours_trade_price"),
                                    extTime: parseDate(o["venue_last_non_reg_trade_time"] as? String),
                                    bid: d("bid_price"), ask: d("ask_price"),
                                    updated: Date())
            }
        }
        // Fallback: Nasdaq per symbol for anything Robinhood did not return.
        let missing = us.filter { out[$0] == nil }.prefix(12)
        await withTaskGroup(of: ExtQuote?.self) { g in
            for sym in missing { g.addTask { await nasdaqQuote(sym) } }
            for await q in g { if let q { out[q.symbol] = q } }
        }
        return out
    }

    @concurrent private static func nasdaqQuote(_ symbol: String) async -> ExtQuote? {
        let t = usTicker(symbol)
        for cls in ["stocks", "etf"] {
            guard let url = URL(string: "https://api.nasdaq.com/api/quote/\(t)/info?assetclass=\(cls)") else { continue }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, _) = try? await session.data(for: req),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let p = d["primaryData"] as? [String: Any] else { continue }
            func num(_ v: Any?) -> Double? {
                guard let s = v as? String else { return nil }
                return Double(s.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: ""))
            }
            guard let price = num(p["lastSalePrice"]) else { continue }
            let sec = d["secondaryData"] as? [String: Any]
            let regular = num(sec?["lastSalePrice"])
            let status = (d["marketStatus"] as? String ?? "").lowercased()
            let isOpen = status.contains("open") && !status.contains("pre") && !status.contains("after")
            // Nasdaq has no overnight prints: outside pre/after it reports the regular close as "Closed".
            let isExt = status.contains("pre") || status.contains("after")
            let base = regular ?? price
            return ExtQuote(symbol: symbol,
                            lastRegular: isOpen ? price : base,
                            prevClose: base - (num(sec?["netChange"]) ?? 0),
                            extPrice: isExt ? price : nil,
                            extTime: isExt ? Date() : nil,
                            bid: num(p["bidPrice"]), ask: num(p["askPrice"]), updated: Date())
        }
        return nil
    }

    /// Rolling 24h of 5-minute bars incl. overnight, pre, regular and post sessions.
    @concurrent static func intraday24h(_ symbol: String) async throws -> [IntradayBar] {
        let t = usTicker(symbol)
        guard let url = URL(string: "https://api.robinhood.com/marketdata/historicals/\(t)/?interval=5minute&span=day&bounds=24_7") else { throw ServiceError.badResponse }
        let (data, _) = try await session.data(from: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["historicals"] as? [[String: Any]] else { throw ServiceError.badResponse }
        var out: [IntradayBar] = []
        for r in rows {
            func d(_ k: String) -> Double { (r[k] as? String).flatMap(Double.init) ?? 0 }
            guard let time = parseDate(r["begins_at"] as? String) else { continue }
            let vol = (r["volume"] as? NSNumber)?.doubleValue ?? 0
            out.append(IntradayBar(index: out.count, time: time, open: d("open_price"), high: d("high_price"), low: d("low_price"),
                                   close: d("close_price"), volume: vol, session: USSession.at(time),
                                   interpolated: (r["interpolated"] as? Bool) ?? false))
        }
        if out.isEmpty { throw ServiceError.empty }
        return await mergeNasdaqOvernight(symbol, into: out)
    }

    /// Nasdaq's CDN drops the shared connection when many chart requests arrive at once,
    /// so requests go out one at a time and results are cached briefly.
    private static let nasdaqSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpMaximumConnectionsPerHost = 1
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                                   "Accept": "application/json, text/plain, */*"]
        return URLSession(configuration: c)
    }()

    @concurrent private static func nasdaqPoints(_ t: String) async -> [(Date, Double)] {
        if let hit = await NasdaqGate.shared.cached(t) { return hit }
        await NasdaqGate.shared.acquire()
        if let hit = await NasdaqGate.shared.cached(t) { await NasdaqGate.shared.release(); return hit }
        var points: [(Date, Double)] = []
        let classes = await NasdaqGate.shared.classOrder(t)
        attempts: for attempt in 0..<2 {
            for cls in classes {
                guard let url = URL(string: "https://api.nasdaq.com/api/quote/\(t)/chart?assetclass=\(cls)") else { continue }
                let data: Data
                do { (data, _) = try await nasdaqSession.data(from: url) } catch {
                    if attempt == 0 { try? await Task.sleep(for: .milliseconds(600)) }
                    continue attempts
                }
                guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let d = root["data"] as? [String: Any],
                      let chart = d["chart"] as? [[String: Any]], !chart.isEmpty else { continue }
                for p in chart {
                    guard let x = (p["x"] as? NSNumber)?.doubleValue, let y = (p["y"] as? NSNumber)?.doubleValue else { continue }
                    // Nasdaq encodes ET wall-clock time as if it were UTC.
                    let wall = Date(timeIntervalSince1970: x / 1000)
                    points.append((wall.addingTimeInterval(-Double(USSession.et.secondsFromGMT(for: wall))), y))
                }
                await NasdaqGate.shared.remember(t, cls: cls)
                break attempts
            }
            break
        }
        await NasdaqGate.shared.store(t, points)
        await NasdaqGate.shared.release()
        return points
    }

    /// Robinhood leaves the current overnight session as interpolated placeholders; fill it with Nasdaq's 1-minute prints.
    @concurrent private static func mergeNasdaqOvernight(_ symbol: String, into bars: [IntradayBar]) async -> [IntradayBar] {
        let points = await nasdaqPoints(usTicker(symbol))
        guard !points.isEmpty else { return bars }
        var out = bars
        let firstPoint = points.first!.0
        // Fill interpolated bars covered by Nasdaq data.
        for i in out.indices where out[i].interpolated && out[i].time.addingTimeInterval(300) > firstPoint {
            let slice = points.filter { $0.0 >= out[i].time && $0.0 < out[i].time.addingTimeInterval(300) }.map(\.1)
            guard let o = slice.first, let c = slice.last else { continue }
            out[i].open = o; out[i].close = c
            out[i].high = slice.max()!; out[i].low = slice.min()!
            out[i].interpolated = false
        }
        // Carry forward across empty 5-minute buckets inside the Nasdaq range.
        for i in out.indices where out[i].interpolated && out[i].time > firstPoint && i > 0 && !out[i - 1].interpolated {
            let c = out[i - 1].close
            out[i].open = c; out[i].close = c; out[i].high = c; out[i].low = c
            out[i].interpolated = false
        }
        // Append newer buckets past Robinhood's last bar.
        if var t0 = out.last?.time.addingTimeInterval(300) {
            while let lastPoint = points.last?.0, t0 <= lastPoint {
                let slice = points.filter { $0.0 >= t0 && $0.0 < t0.addingTimeInterval(300) }.map(\.1)
                let prev = out.last!.close
                let o = slice.first ?? prev, c = slice.last ?? prev
                out.append(IntradayBar(index: out.count, time: t0, open: o, high: slice.max() ?? prev, low: slice.min() ?? prev,
                                       close: c, volume: 0, session: USSession.at(t0), interpolated: false))
                t0 = t0.addingTimeInterval(300)
            }
        }
        // Keep a rolling 24h window.
        if out.count > 288 { out = Array(out.suffix(288)) }
        for i in out.indices { out[i].index = i }
        return out
    }
}

/// Serializes Nasdaq requests and caches recent chart points per ticker.
actor NasdaqGate {
    static let shared = NasdaqGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var cache: [String: (at: Date, points: [(Date, Double)])] = [:]
    private var assetClass: [String: String] = [:]

    func acquire() async {
        if busy { await withCheckedContinuation { waiters.append($0) } } else { busy = true }
    }
    func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
    func cached(_ t: String) -> [(Date, Double)]? {
        guard let c = cache[t], Date().timeIntervalSince(c.at) < 15 else { return nil }
        return c.points
    }
    func store(_ t: String, _ points: [(Date, Double)]) { cache[t] = (Date(), points) }
    func classOrder(_ t: String) -> [String] { assetClass[t] == "etf" ? ["etf", "stocks"] : ["stocks", "etf"] }
    func remember(_ t: String, cls: String) { assetClass[t] = cls }
}
