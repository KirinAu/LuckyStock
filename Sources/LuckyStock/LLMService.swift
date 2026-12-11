import Foundation

/// OpenAI-compatible chat completions client with SSE streaming.
enum LLMService {
    enum LLMError: LocalizedError {
        case missingKey, badURL, http(Int, String)
        var errorDescription: String? {
            switch self {
            case .missingKey: return "API Key is empty"
            case .badURL: return "Invalid Base URL"
            case .http(let c, let m): return "HTTP \(c): \(m)"
            }
        }
    }

    static func endpoint(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        if b.hasSuffix("/chat/completions") { return URL(string: b) }
        return URL(string: b + "/chat/completions")
    }

    /// Reasoning models (DeepSeek R-series, Qwen QwQ, OpenRouter reasoning…) stream their chain of thought
    /// in `reasoning_content` / `reasoning` before any answer text. Surfaced so the UI isn't silent meanwhile.
    enum Chunk: Sendable { case content(String), reasoning(String) }

    static func stream(config: LLMConfig, apiKey: String, system: String, user: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let t = Task {
                do {
                    for try await c in streamChunks(config: config, apiKey: apiKey, system: system, user: user) {
                        if case .content(let s) = c { continuation.yield(s) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in t.cancel() }
        }
    }

    static func streamChunks(config: LLMConfig, apiKey: String, system: String, user: String) -> AsyncThrowingStream<Chunk, Error> {
        AsyncThrowingStream { continuation in
            // Detached so SSE parsing never runs on the main actor.
            let task = Task.detached {
                do {
                    guard !apiKey.isEmpty else { throw LLMError.missingKey }
                    guard let url = endpoint(config.baseURL) else { throw LLMError.badURL }
                    var req = URLRequest(url: url)
                    req.httpMethod = "POST"
                    req.timeoutInterval = 120
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let body: [String: Any] = [
                        "model": config.model,
                        "stream": true,
                        "temperature": config.temperature,
                        "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
                    ]
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var msg = ""
                        for try await line in bytes.lines { msg += line; if msg.count > 600 { break } }
                        throw LLMError.http(http.statusCode, extractError(msg))
                    }
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        let l = line.trimmingCharacters(in: .whitespaces)
                        guard l.hasPrefix("data:") else {
                            // Some providers ignore stream=true and return plain JSON.
                            if l.hasPrefix("{"), let text = nonStreamContent(l) { continuation.yield(.content(text)) }
                            continue
                        }
                        let payload = l.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let choices = obj["choices"] as? [[String: Any]],
                              let first = choices.first else { continue }
                        if let delta = first["delta"] as? [String: Any] {
                            if let c = delta["content"] as? String, !c.isEmpty { continuation.yield(.content(c)) }
                            else if let r = (delta["reasoning_content"] ?? delta["reasoning"]) as? String, !r.isEmpty {
                                continuation.yield(.reasoning(r))
                            }
                        } else if let msg = first["message"] as? [String: Any], let c = msg["content"] as? String {
                            continuation.yield(.content(c))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func nonStreamContent(_ s: String) -> String? {
        guard let d = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let ch = (o["choices"] as? [[String: Any]])?.first,
              let m = ch["message"] as? [String: Any] else { return nil }
        return m["content"] as? String
    }

    private static func extractError(_ s: String) -> String {
        if let d = s.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            if let e = o["error"] as? [String: Any], let m = e["message"] as? String { return m }
            if let m = o["message"] as? String { return m }
        }
        return String(s.prefix(240))
    }

    /// Minimal connectivity check used by the settings page.
    static func test(config: LLMConfig, apiKey: String) async -> Result<String, Error> {
        do {
            var out = ""
            for try await chunk in stream(config: config, apiKey: apiKey, system: "You are a helpful assistant.", user: "Reply with the single word: OK") {
                out += chunk
                if out.count > 40 { break }
            }
            return .success(out.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return .failure(error)
        }
    }
}

// MARK: - Analysis prompt & parsing

enum PlanSide { case long, short, inconsistent }

struct AnalysisResult {
    enum Verdict: String { case bullish, bearish, neutral }
    struct Factor: Identifiable { var id: String { key }; var key: String; var score: Double }
    var verdict: Verdict?
    var confidence: Int?
    var support: String?
    var resistance: String?
    var summary: String?
    var horizon: String?
    var factors: [Factor] = []          // 0…100, 50 = neutral
    var targets: [String: Double] = [:] // bull / base / bear
    var probs: [String: Double] = [:]   // bull / base / bear, percent
    var plan: [String: Double] = [:]    // entry / stop / take
    var body: String = ""

    var supportValue: Double? { AnalysisPrompt.firstNumber(support) }
    var resistanceValue: Double? { AnalysisPrompt.firstNumber(resistance) }
    var hasScenarios: Bool { !targets.isEmpty || !probs.isEmpty }
}

enum AnalysisPrompt {
    static let factorKeys = ["trend", "momentum", "volume", "valuation", "sentiment"]

    static func system(_ lang: AppLanguage) -> String {
        let langLine = lang == .zh ? "用简体中文回答（SUMMARY、HORIZON 与正文用中文，键名保持英文）。" : "Answer in English."
        return """
        You are a disciplined equity analyst combining technical and fundamental reading. \(langLine)
        Output format is STRICT. Start with exactly these header lines, one per line, no markdown, no extra text:
        VERDICT: BULLISH | BEARISH | NEUTRAL
        CONFIDENCE: <integer 0-100>
        SUMMARY: <one sentence thesis, max 40 chars in Chinese / 20 words in English>
        HORIZON: <holding horizon, e.g. 1-4 weeks>
        SUPPORT: <price>
        RESISTANCE: <price>
        SCORES: trend=<0-100>, momentum=<0-100>, volume=<0-100>, valuation=<0-100>, sentiment=<0-100>
        TARGETS: bull=<price>, base=<price>, bear=<price>
        PROB: bull=<int>, base=<int>, bear=<int>
        PLAN: entry=<price>, stop=<price>, take=<price>
        PLAN direction follows VERDICT: BULLISH = long (stop < entry < take); BEARISH = short (take < entry < stop); NEUTRAL = the side you would trade, or a long plan.
        Scores: 50 is neutral, above 50 bullish for that factor, below 50 bearish. PROB must sum to 100.
        All prices are plain numbers without currency symbols. Targets are for the stated horizon.
        Then a blank line, then a concise markdown report with these sections (use ### headings):
        Trend, Momentum, Volume & Volatility, Valuation, Key Risks, Trading Plan.
        Use bullet points, cite the actual numbers given, be specific and avoid filler. Under 300 words.
        End with a one-line disclaimer that this is not investment advice.
        """
    }

    static func user(item: WatchItem, quote: Quote?, candles: [Candle], snapshot: TechSnapshot, ind: IndicatorSet) -> String {
        var s = "Symbol: \(item.symbol) (\(item.name))\n"
        if let q = quote {
            s += "Price: \(q.price) \(q.currency), change \(Fmt.signed(q.change)) (\(Fmt.percent(q.changePercent)))\n"
            s += "Open \(q.open), High \(q.high), Low \(q.low), PrevClose \(q.prevClose)\n"
            if let v = q.pe { s += "PE(TTM): \(v)\n" }
            if let v = q.pb { s += "PB: \(v)\n" }
            if let v = q.marketCap { s += "Market cap: \(Fmt.big(v, lang: .en)) \(q.currency)\n" }
            if let v = q.turnover { s += "Turnover: \(v)%\n" }
            if let h = q.high52, let l = q.low52 { s += "52W range: \(l) – \(h)\n" }
        }
        if item.isHolding {
            s += "User holds \(item.shares) shares at avg cost \(item.cost).\n"
        }
        s += "\nTechnical snapshot (composite score \(snapshot.score) on -100..100):\n"
        for r in snapshot.rows { s += "- \(r.key): \(r.value) — \(r.note)\n" }
        s += "\nLast 30 daily bars (date, open, high, low, close, volume):\n"
        for c in candles.suffix(30) {
            s += "\(c.date), \(c.open), \(c.high), \(c.low), \(c.close), \(Int(c.volume))\n"
        }
        if candles.count >= 120 {
            let hi = candles.suffix(120).map(\.high).max() ?? 0
            let lo = candles.suffix(120).map(\.low).min() ?? 0
            s += "\n120-bar high \(hi), low \(lo).\n"
        }
        return s
    }

    static func parse(_ text: String) -> AnalysisResult {
        var r = AnalysisResult()
        var bodyLines: [String] = []
        var headerDone = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let upper = line.uppercased().replacingOccurrences(of: "*", with: "")
            if !headerDone {
                func key(_ k: String) -> Bool { upper.hasPrefix(k + ":") || upper.hasPrefix(k + "：") || upper.hasPrefix(k + " ") }
                if key("VERDICT") {
                    if upper.contains("BULL") { r.verdict = .bullish }
                    else if upper.contains("BEAR") { r.verdict = .bearish }
                    else if upper.contains("NEUTRAL") { r.verdict = .neutral }
                    continue
                }
                if key("CONFIDENCE") { r.confidence = Int(upper.filter(\.isNumber).prefix(3)).map { min(100, $0) }; continue }
                if key("SUPPORT") { r.support = value(after: line); continue }
                if key("RESISTANCE") { r.resistance = value(after: line); continue }
                if key("SUMMARY") { r.summary = value(after: line); continue }
                if key("HORIZON") { r.horizon = value(after: line); continue }
                if key("SCORES") {
                    let kv = pairs(line)
                    r.factors = factorKeys.compactMap { k in kv[k].map { .init(key: k, score: min(100, max(0, $0))) } }
                    continue
                }
                if key("TARGETS") { r.targets = pairs(line); continue }
                if key("PROB") { r.probs = pairs(line); continue }
                if key("PLAN") { r.plan = pairs(line); continue }
                if line.isEmpty { continue }
                headerDone = true
            }
            bodyLines.append(raw)
        }
        r.body = bodyLines.joined(separator: "\n")
        return r
    }

    /// "KEY: a=1.2, b=3" -> ["a": 1.2, "b": 3]
    private static func pairs(_ line: String) -> [String: Double] {
        guard let i = line.firstIndex(of: ":") ?? line.firstIndex(of: "：") else { return [:] }
        var out: [String: Double] = [:]
        for part in line[line.index(after: i)...].split(whereSeparator: { $0 == "," || $0 == "，" || $0 == ";" }) {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2, let v = firstNumber(String(kv[1])) else { continue }
            out[kv[0].trimmingCharacters(in: .whitespaces).lowercased()] = v
        }
        return out
    }

    static func firstNumber(_ s: String?) -> Double? {
        guard let s else { return nil }
        var buf = ""
        for ch in s {
            if ch.isNumber || (ch == "." && !buf.isEmpty) { buf.append(ch) }
            else if !buf.isEmpty { break }
        }
        return Double(buf)
    }

    private static func value(after line: String) -> String? {
        guard let i = line.firstIndex(of: ":") ?? line.firstIndex(of: "：") else { return nil }
        let v = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "*", with: "")
        return v.isEmpty ? nil : v
    }
}

extension AnalysisResult {
    /// Direction implied by the plan's prices: a short has its stop above entry and target below.
    var planSide: PlanSide? {
        guard let e = plan["entry"], let s = plan["stop"], let t = plan["take"] else { return nil }
        if s < e && e < t { return .long }
        if t < e && e < s { return .short }
        return .inconsistent
    }
}
