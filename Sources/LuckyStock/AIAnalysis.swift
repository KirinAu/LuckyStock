import SwiftUI
import Observation

@MainActor
@Observable
final class AIStore {
    static let shared = AIStore()
    struct Entry: Codable {
        var text = ""
        var running = false
        var thinking = ""       // reasoning-model chain of thought, shown while waiting
        var started = Date()
        var error: String?
        var date: Date?
        var lang: AppLanguage = .zh
        var auto = false        // produced by the market-open run

        enum CodingKeys: String, CodingKey { case text, date, lang, auto }
    }
    var entries: [String: Entry] = [:]
    /// Symbols still waiting in today's market-open batch.
    var autoQueue: [String] = []
    private var tasks: [String: Task<Void, Never>] = [:]
    private var autoTask: Task<Void, Never>?

    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LuckyStock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ai-reports.json")
    }()

    init() {
        if let d = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: d) {
            entries = saved
        }
    }

    private func persist() {
        let done = entries.filter { !$0.value.running && $0.value.date != nil && !$0.value.text.isEmpty }
        if let d = try? JSONEncoder().encode(done) { try? d.write(to: Self.fileURL, options: .atomic) }
    }

    /// Manual run for the selected symbol, using the chart's already-loaded daily data.
    func run(item: WatchItem, model: ChartModel) {
        let candles = model.dailyCandles, ind = model.dailyIndicators
        tasks[item.symbol]?.cancel()
        tasks[item.symbol] = Task { await analyze(item: item, candles: candles, ind: ind, auto: false) }
    }

    func stop(_ sym: String) {
        tasks[sym]?.cancel()
        entries[sym]?.running = false
        autoQueue.removeAll { $0 == sym }
    }

    private func analyze(item: WatchItem, candles: [Candle], ind: IndicatorSet, auto: Bool) async {
        let store = AppStore.shared
        let lang = store.language
        let sym = item.symbol
        entries[sym] = Entry(running: true, lang: lang, auto: auto)
        let snap = TechSnapshot.build(candles: candles, ind: ind, lang: .en)
        var prompt = AnalysisPrompt.user(item: item, quote: store.quotes[sym], candles: candles, snapshot: snap, ind: ind)
        if let e = store.extendedLine(sym) {
            prompt += "\nUS session now: \(store.usSession.rawValue). Latest extended-hours trade (pre/post/overnight): \(e.price) (\(Fmt.signed(e.change)), \(Fmt.percent(e.percent)) vs regular close).\n"
            prompt += "Weigh the extended-hours move explicitly in the Trading Plan.\n"
        }
        if auto { prompt += "\nThis analysis runs at the US regular-session open; focus on today's session.\n" }
        do {
            for try await chunk in LLMService.streamChunks(config: store.llm, apiKey: store.apiKey, system: AnalysisPrompt.system(lang), user: prompt) {
                switch chunk {
                case .content(let s): entries[sym]?.text += s
                case .reasoning(let s): entries[sym]?.thinking += s
                }
            }
            entries[sym]?.running = false
            entries[sym]?.date = Date()
            persist()
        } catch is CancellationError {
            entries[sym]?.running = false
        } catch {
            entries[sym]?.running = false
            entries[sym]?.error = error.localizedDescription
        }
    }

    // MARK: Market-open auto run

    private static let etDay: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = USSession.et; return f
    }()

    /// Called on every quote tick. Runs once per US trading day, the first time the regular session is seen
    /// (at 09:30 ET, or later that day if the app wasn't open at the bell). All other runs are manual.
    func checkAutoRun() {
        let store = AppStore.shared
        guard store.aiAutoScope != .off, !store.apiKey.isEmpty, autoTask == nil,
              store.usSession == .regular else { return }
        let today = Self.etDay.string(from: Date())
        guard UserDefaults.standard.string(forKey: "aiLastAutoRun") != today else { return }
        let items = store.aiAutoScope == .holdings ? store.holdings : store.watchlist
        guard !items.isEmpty else { return }
        UserDefaults.standard.set(today, forKey: "aiLastAutoRun")
        autoQueue = items.map(\.symbol)
        autoTask = Task {
            // One at a time: keeps API usage gentle and the UI responsive.
            for item in items {
                guard !Task.isCancelled, autoQueue.contains(item.symbol) else { continue }
                if entries[item.symbol]?.running == true { autoQueue.removeAll { $0 == item.symbol }; continue }
                let sym = item.symbol
                let data: ([Candle], IndicatorSet)? = await Task.detached(priority: .utility) {
                    guard let c = try? await MarketService.candles(symbol: sym, feedCode: nil, period: .day, count: 320),
                          c.count > 20 else { return nil }
                    return (c, IndicatorSet.compute(c))
                }.value
                if let (c, ind) = data {
                    let t = Task { await analyze(item: item, candles: c, ind: ind, auto: true) }
                    tasks[sym] = t
                    await t.value
                }
                autoQueue.removeAll { $0 == sym }
            }
            autoQueue = []
            autoTask = nil
        }
    }
}

struct AISummaryCard: View {
    var item: WatchItem
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    private var ai: AIStore { AIStore.shared }

    var body: some View {
        let L = store.L
        let entry = ai.entries[item.symbol]
        let parsed = AnalysisPrompt.parse(entry?.text ?? "")
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: L.t("AI 研判", "AI Analysis")) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkle").font(.system(size: 9, weight: .bold))
                    Text(store.apiKey.isEmpty ? L.t("未配置", "Not set")
                         : (entry?.auto == true && entry?.running == false ? L.t("开盘自动 · ", "Open run · ") : "") + store.llm.model).lineLimit(1)
                }
                .font(Typo.caption).foregroundStyle(Theme.text3)
            }

            if let entry, parsed.verdict != nil || entry.running {
                Button { withAnimation(Motion.spring) { ui.showAI = true } } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verdictText(parsed.verdict)).font(Typo.ui(22, .semibold)).foregroundStyle(verdictColor(parsed.verdict))
                                .contentTransition(.opacity)
                            if let c = parsed.confidence {
                                Text(L.t("置信度 ", "Confidence ") + "\(c)%").font(Typo.num(11.5)).foregroundStyle(Theme.text2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text3)
                        }
                        ConfidenceBar(value: Double(parsed.confidence ?? 0) / 100, color: verdictColor(parsed.verdict))
                        if let s = parsed.summary {
                            Text(s).font(Typo.label).foregroundStyle(Theme.text2).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !parsed.factors.isEmpty {
                            HStack(spacing: 8) {
                                ForEach(parsed.factors) { f in
                                    VStack(spacing: 4) {
                                        DivergingBar(score: f.score)
                                        Text(FactorRadar.label(f.key, L)).font(.system(size: 9)).foregroundStyle(Theme.text3)
                                    }
                                }
                            }
                        }
                        HStack {
                            KVRow(key: L.t("支撑", "Support"), value: parsed.support ?? "—")
                            Hairline(vertical: true).frame(height: 14).padding(.horizontal, 10)
                            KVRow(key: L.t("压力", "Resistance"), value: parsed.resistance ?? "—")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animation(Motion.spring, value: parsed.verdict)
            } else {
                Text(store.apiKey.isEmpty
                     ? L.t("配置任意 OpenAI 兼容模型后，可一键生成多空研判：结论、置信度、支撑压力与交易计划。", "Connect any OpenAI-compatible model to get a bull/bear verdict, confidence, levels and a trading plan.")
                     : L.t("结合实时报价、盘前盘后、K 线与技术指标，生成多空研判。", "Combines live & extended-hours quotes, candles and indicators into a bull/bear verdict."))
                    .font(Typo.label).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
                if store.apiKey.isEmpty {
                    PrimaryButton(title: L.t("配置模型", "Connect model"), fullWidth: true) {
                        ui.settingsTab = .ai
                        withAnimation(Motion.spring) { ui.showSettings = true }
                    }
                } else {
                    PrimaryButton(title: L.t("生成分析", "Analyze"), icon: "sparkles", fullWidth: true) {
                        ai.run(item: item, model: ChartModel.shared)
                        withAnimation(Motion.spring) { ui.showAI = true }
                    }
                    .disabled(ChartModel.shared.dailyCandles.isEmpty)
                }
            }
        }
    }

    private func verdictText(_ v: AnalysisResult.Verdict?) -> String {
        let L = store.L
        switch v {
        case .bullish: return L.t("看多", "Bullish")
        case .bearish: return L.t("看空", "Bearish")
        case .neutral: return L.t("中性", "Neutral")
        case nil: return L.t("分析中…", "Analyzing…")
        }
    }
    private func verdictColor(_ v: AnalysisResult.Verdict?) -> Color {
        v == .bullish ? store.upColor : v == .bearish ? store.downColor : Theme.text1
    }
}

struct ConfidenceBar: View {
    var value: Double
    var color: Color
    @State private var shown: Double = 0
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule().fill(color).frame(width: g.size.width * shown)
            }
        }
        .frame(height: 4)
        .onAppear { withAnimation(Motion.gentle.delay(0.1)) { shown = value } }
        .onChange(of: value) { _, v in withAnimation(Motion.gentle) { shown = v } }
    }
}

struct AIReportView: View {
    var item: WatchItem
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    private var ai: AIStore { AIStore.shared }

    var body: some View {
        let L = store.L
        let entry = ai.entries[item.symbol]
        let parsed = AnalysisPrompt.parse(entry?.text ?? "")
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IconButton(icon: "chevron.left", size: 26) { withAnimation(Motion.spring) { ui.showAI = false } }
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.t("AI 研判", "AI Analysis")).font(Typo.ui(13, .semibold)).foregroundStyle(Theme.text1)
                    Text("\(item.market == .us ? item.code : item.name) · \(store.llm.model)").font(Typo.caption).foregroundStyle(Theme.text3).lineLimit(1)
                }
                Spacer()
                if entry?.running == true {
                    SecondaryButton(title: L.t("停止", "Stop"), icon: "stop.fill", height: 26) { ai.stop(item.symbol) }
                } else if !store.apiKey.isEmpty {
                    SecondaryButton(title: entry == nil ? L.t("生成", "Run") : L.t("重新生成", "Re-run"), icon: "arrow.clockwise", height: 26) {
                        ai.run(item: item, model: ChartModel.shared)
                    }
                }
            }
            .padding(.horizontal, 12).frame(height: 52)
            Hairline()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    if store.apiKey.isEmpty {
                        Text(L.t("尚未配置模型。", "No model configured.")).font(Typo.label).foregroundStyle(Theme.text2)
                        PrimaryButton(title: L.t("配置模型", "Connect model"), fullWidth: true) {
                            ui.settingsTab = .ai
                            withAnimation(Motion.spring) { ui.showSettings = true }
                        }
                    } else if entry?.running != true, ai.autoQueue.contains(item.symbol) {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.mini)
                            Text(L.t("开盘自动分析排队中（还有 \(ai.autoQueue.count) 只）", "Queued for the market-open run (\(ai.autoQueue.count) left)"))
                                .font(Typo.label).foregroundStyle(Theme.text2)
                        }
                    } else if let entry {
                        if entry.running && entry.text.isEmpty {
                            ThinkingCard(started: entry.started, thinking: entry.thinking)
                                .transition(.opacity)
                        }
                        ReportVisuals(item: item, result: parsed, running: entry.running)
                        if let e = entry.error {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.red)
                                Text(e).foregroundStyle(Theme.text1).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(Typo.label)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        if !parsed.body.isEmpty {
                            ReportCard(title: L.t("研报正文", "Full report"), trailing: parsed.horizon.map { L.t("周期 ", "Horizon ") + $0 }) {
                                MarkdownBody(text: parsed.body)
                            }
                            .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                        if entry.running { TypingCursor() }
                        if let d = entry.date {
                            Text((entry.auto ? L.t("开盘自动分析 · ", "Market-open run · ") : L.t("手动生成 · ", "Manual · "))
                                 + d.formatted(date: Calendar.current.isDateInToday(d) ? .omitted : .abbreviated, time: .shortened)
                                 + L.t(" · 不构成投资建议", " · Not investment advice"))
                                .font(Typo.caption).foregroundStyle(Theme.text3)
                        }
                    } else {
                        Text(L.t("点击右上角「生成」开始分析。", "Tap Run to start.")).font(Typo.label).foregroundStyle(Theme.text2)
                    }
                }
                .padding(16)
                .animation(Motion.spring, value: parsed.factors.count)
                .animation(Motion.spring, value: parsed.hasScenarios)
                .animation(Motion.spring, value: parsed.body.isEmpty)
            }
        }
    }
}

/// Charts for the structured part of the analysis. Each card appears as soon as its header line has streamed in.
struct ReportVisuals: View {
    var item: WatchItem
    var result: AnalysisResult
    var running: Bool
    @Environment(AppStore.self) private var store

    var body: some View {
        let L = store.L
        let v = result.verdict
        let color: Color = v == .bullish ? store.upColor : v == .bearish ? store.downColor : Theme.text1
        let title: String = {
            switch v {
            case .bullish: return L.t("看多", "Bullish")
            case .bearish: return L.t("看空", "Bearish")
            case .neutral: return L.t("中性", "Neutral")
            case nil: return L.t("分析中…", "Analyzing…")
            }
        }()
        let price = store.display(item.symbol)?.price
        let candles = ChartModel.shared.dailyCandles

        VStack(spacing: 12) {
            ReportCard(title: L.t("多空结论", "Verdict"), trailing: result.horizon.map { L.t("周期 ", "Horizon ") + $0 }) {
                VerdictGauge(score: gaugeScore, confidence: result.confidence, title: title, color: color, running: v == nil)
                    .frame(maxWidth: .infinity)
                if let s = result.summary {
                    Text(s).font(Typo.ui(12.5, .medium)).foregroundStyle(Theme.text1)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }

            if !result.factors.isEmpty {
                ReportCard(title: L.t("因子评分", "Factor scores"), trailing: L.t("50 为中性", "50 = neutral")) {
                    FactorRadar(factors: result.factors)
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            } else if running { ShimmerBlock(height: 172) }

            if result.supportValue != nil || result.resistanceValue != nil || !result.plan.isEmpty, candles.count > 5 {
                ReportCard(title: L.t("关键价位", "Key levels"), trailing: L.t("近 60 日 · ", "60D · ") + {
                    switch result.planSide {
                    case .long: return L.t("做多计划", "long plan")
                    case .short: return L.t("做空计划", "short plan")
                    default: return L.t("情景推演", "projection")
                    }
                }()) {
                    PriceMap(candles: candles, price: price, result: result, symbol: item.symbol)
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            } else if running { ShimmerBlock(height: 190) }

            if result.hasScenarios {
                ReportCard(title: L.t("情景概率", "Scenarios"), trailing: L.t("目标价 · 相对现价", "Target · vs last")) {
                    ScenarioBars(result: result, price: price, symbol: item.symbol)
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }

            if !result.plan.isEmpty {
                ReportCard(title: L.t("交易计划", "Trade plan"), trailing: {
                    switch result.planSide {
                    case .long: return L.t("做多 · 跌破止损离场", "Long · exit below stop")
                    case .short: return L.t("做空 · 涨破止损离场", "Short · exit above stop")
                    case .inconsistent: return L.t("⚠︎ 价位方向不一致", "⚠︎ Levels inconsistent")
                    case nil: return nil
                    }
                }()) {
                    PlanStrip(result: result, symbol: item.symbol)
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
    }

    /// Needle position follows the verdict: side from the call, distance from confidence (50% → just past
    /// the middle, 100% → the end). Factor scores only nudge a neutral call, so the needle never contradicts the label.
    private var gaugeScore: Double {
        let c = Double(result.confidence ?? 50)
        let reach = 20 + c * 0.8              // 20…100
        switch result.verdict {
        case .bullish: return reach
        case .bearish: return -reach
        default:
            guard !result.factors.isEmpty else { return 0 }
            let avg = result.factors.map(\.score).reduce(0, +) / Double(result.factors.count)
            return max(-18, min(18, (avg - 50) * 1.2))
        }
    }
}

struct VerdictBlock: View {
    var result: AnalysisResult
    var running: Bool
    @Environment(AppStore.self) private var store
    @State private var pulse = false

    var body: some View {
        let L = store.L
        let v = result.verdict
        let color: Color = v == .bullish ? store.upColor : v == .bearish ? store.downColor : Theme.text1
        let title: String = {
            switch v {
            case .bullish: return L.t("看多", "Bullish")
            case .bearish: return L.t("看空", "Bearish")
            case .neutral: return L.t("中性", "Neutral")
            case nil: return L.t("分析中", "Analyzing")
            }
        }()
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("结论", "Verdict")).font(Typo.caption).foregroundStyle(Theme.text3)
                    HStack(spacing: 8) {
                        Text(title).font(Typo.ui(30, .semibold)).foregroundStyle(color)
                            .opacity(running ? (pulse ? 0.45 : 1) : 1)
                            .contentTransition(.opacity)
                        if v != nil {
                            Image(systemName: v == .bullish ? "arrow.up.right" : v == .bearish ? "arrow.down.right" : "arrow.left.and.right")
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(color)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(L.t("置信度", "Confidence")).font(Typo.caption).foregroundStyle(Theme.text3)
                    Text(result.confidence.map { "\($0)%" } ?? "—").font(Typo.num(22, .semibold)).foregroundStyle(Theme.text1)
                }
            }
            ConfidenceBar(value: Double(result.confidence ?? 0) / 100, color: color)
            VStack(spacing: 0) {
                KVRow(key: L.t("支撑位", "Support"), value: result.support ?? "—", valueColor: store.downColor)
                Hairline()
                KVRow(key: L.t("压力位", "Resistance"), value: result.resistance ?? "—", valueColor: store.upColor)
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
        .animation(Motion.bouncy, value: result.verdict)
        .onAppear { if running { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } } }
        .onChange(of: running) { _, r in withAnimation(r ? .easeInOut(duration: 0.8).repeatForever() : Motion.spring) { pulse = r } }
    }
}

struct MarkdownBody: View {
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let s):
                    Text(inline(s)).font(Typo.ui(12.5, .semibold)).foregroundStyle(Theme.text1)
                        .padding(.top, 10)
                case .bullet(let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Theme.text3).frame(width: 3.5, height: 3.5).offset(y: -2)
                        Text(inline(s)).font(Typo.ui(12)).foregroundStyle(Theme.text1.opacity(0.85)).lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .para(let s):
                    Text(inline(s)).font(Typo.ui(12)).foregroundStyle(Theme.text2)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    enum Block { case heading(String), bullet(String), para(String) }

    private var blocks: [Block] {
        text.components(separatedBy: "\n").compactMap { raw in
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l == "---" { return nil }
            if l.hasPrefix("#") { return .heading(l.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)) }
            if l.hasPrefix("- ") || l.hasPrefix("* ") || l.hasPrefix("• ") { return .bullet(String(l.dropFirst(2))) }
            if let f = l.first, f.isNumber, l.dropFirst().hasPrefix(". ") { return .bullet(String(l.dropFirst(3))) }
            return .para(l)
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct TypingCursor: View {
    @State private var on = false
    var body: some View {
        RoundedRectangle(cornerRadius: 1).fill(Theme.text1)
            .frame(width: 7, height: 13)
            .opacity(on ? 1 : 0.15)
            .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever()) { on = true } }
    }
}
