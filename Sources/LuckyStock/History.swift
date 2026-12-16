import Foundation

/// Local price history per symbol, kept in ~/Library/Application Support/LuckyStock/history.
///
/// A symbol's full daily / weekly / monthly K lines are downloaded once (when it is added),
/// after which only the last few bars are fetched and merged. If the overlap no longer matches
/// (a dividend or split re-adjusts forward-adjusted prices) the whole series is fetched again.
/// The latest 24h / intraday chart is saved too, so a chart can be drawn before the network answers.
actor HistoryStore {
    static let shared = HistoryStore()

    /// Bars requested on a full download (A-shares return at most ~640 forward-adjusted days).
    static func fullCount(_ p: ChartPeriod) -> Int {
        switch p {
        case .day: return 2000
        case .week: return 900
        case .month, .minute: return 240
        }
    }
    /// Bars requested on an incremental update.
    private static let tailCount = 8
    /// Calls within this window reuse the last result instead of hitting the network.
    private static let minInterval: TimeInterval = 10

    private struct Key: Hashable { let symbol: String; let period: ChartPeriod }

    private var memory: [Key: [Candle]] = [:]
    private var synced: [Key: Date] = [:]
    private var inFlight: [Key: Task<[Candle], Error>] = [:]

    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LuckyStock/history", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private func file(_ symbol: String, _ name: String) -> URL {
        let safe = symbol.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("\(safe)-\(name).json")
    }

    // MARK: K lines

    /// Saved bars, without touching the network.
    func cached(_ symbol: String, _ period: ChartPeriod) -> [Candle] {
        let key = Key(symbol: symbol, period: period)
        if let m = memory[key] { return m }
        guard let d = try? Data(contentsOf: file(symbol, period.rawValue)),
              let c = try? JSONDecoder().decode([Candle].self, from: d) else { return [] }
        memory[key] = c
        return c
    }

    /// Saved bars brought up to date: a few bars when possible, the full series otherwise.
    func candles(_ symbol: String, feedCode: String?, period: ChartPeriod) async throws -> [Candle] {
        let key = Key(symbol: symbol, period: period)
        let have = cached(symbol, period)
        if !have.isEmpty, let t = synced[key], Date().timeIntervalSince(t) < Self.minInterval { return have }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { try await self.sync(key, have: have, feedCode: feedCode) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }

    private func sync(_ key: Key, have: [Candle], feedCode: String?) async throws -> [Candle] {
        var merged: [Candle]?
        if have.count > Self.tailCount {
            let tail = try await MarketService.candles(symbol: key.symbol, feedCode: feedCode, period: key.period, count: Self.tailCount)
            merged = Self.merge(have, tail)
        }
        let out: [Candle]
        if let merged {
            out = merged
        } else {
            out = try await MarketService.candles(symbol: key.symbol, feedCode: feedCode, period: key.period,
                                                  count: Self.fullCount(key.period))
        }
        synced[key] = Date()
        if out != have {
            memory[key] = out
            write(out, to: file(key.symbol, key.period.rawValue))
        }
        return out
    }

    /// Appends `tail` to `have` when the bars they share agree; nil means "download everything again".
    static func merge(_ have: [Candle], _ tail: [Candle]) -> [Candle]? {
        guard let first = tail.first, let start = have.lastIndex(where: { $0.date == first.date }) else { return nil }
        // Compare the shared bars, except the newest saved one, which may still have been forming.
        for (i, t) in tail.enumerated() {
            let j = start + i
            guard j < have.count - 1 else { break }
            let h = have[j]
            guard h.date == t.date, close(h.close, t.close), close(h.open, t.open) else { return nil }
        }
        var out = Array(have[..<start]) + tail
        for i in out.indices { out[i].index = i }
        return out
    }

    private static func close(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) <= max(abs(a), abs(b)) * 1e-4 + 1e-9
    }

    // MARK: Last intraday chart (for instant display only)

    func cachedIntraday(_ symbol: String) -> [IntradayBar] { load(symbol, "intraday", maxAge: 12 * 3600) ?? [] }
    func saveIntraday(_ symbol: String, _ bars: [IntradayBar]) { if !bars.isEmpty { save(bars, symbol, "intraday") } }
    func cachedMinutes(_ symbol: String) -> [MinutePoint] { load(symbol, "minute", maxAge: 12 * 3600) ?? [] }
    func saveMinutes(_ symbol: String, _ pts: [MinutePoint]) { if !pts.isEmpty { save(pts, symbol, "minute") } }

    private func load<T: Decodable>(_ symbol: String, _ name: String, maxAge: TimeInterval) -> T? {
        let url = file(symbol, name)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mod = attrs[.modificationDate] as? Date, Date().timeIntervalSince(mod) < maxAge,
              let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    private func save<T: Encodable>(_ v: T, _ symbol: String, _ name: String) {
        write(v, to: file(symbol, name))
    }

    private func write<T: Encodable>(_ v: T, to url: URL) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        try? d.write(to: url, options: .atomic)
    }

    // MARK: Watchlist lifecycle

    /// Downloads or tops up every K-line period for these symbols, one request at a time.
    func prefetch(_ symbols: [String]) async {
        for sym in symbols {
            for p in [ChartPeriod.day, .week, .month] {
                if Task.isCancelled { return }
                _ = try? await candles(sym, feedCode: nil, period: p)
            }
        }
    }

    /// Forgets everything saved for a symbol.
    func remove(_ symbol: String) {
        for p in ChartPeriod.allCases { memory[Key(symbol: symbol, period: p)] = nil; synced[Key(symbol: symbol, period: p)] = nil }
        let prefix = symbol.replacingOccurrences(of: "/", with: "_") + "-"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for f in files where f.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
    }

    /// Removes files of symbols no longer in the watchlist.
    func prune(keeping symbols: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for f in files {
            guard let dash = f.lastIndex(of: "-") else { continue }
            let sym = String(f[..<dash])
            if !symbols.contains(sym) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
        }
    }
}
