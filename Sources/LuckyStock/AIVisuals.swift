import SwiftUI

// Visual blocks for the AI report. All fed by AnalysisResult's structured header,
// which the model streams first, so the charts appear before the prose.

// MARK: - Card shell

struct ReportCard<Content: View>: View {
    var title: String
    var trailing: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(Typo.ui(11.5, .semibold)).foregroundStyle(Theme.text1)
                Spacer()
                if let trailing { Text(trailing).font(Typo.caption).foregroundStyle(Theme.text3) }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: - Verdict gauge

/// Semicircle from bearish (left) to bullish (right) with an animated needle.
struct VerdictGauge: View {
    var score: Double          // -100 … 100
    var confidence: Int?
    var title: String
    var color: Color
    var running: Bool
    @Environment(AppStore.self) private var store
    @State private var shown: Double = 0

    var body: some View {
        let L = store.L
        VStack(spacing: 2) {
            ZStack {
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height - 6)
                    let r = min(size.width / 2, size.height) - 10
                    // Track split into five segments, bearish -> bullish.
                    let segs: [Color] = [store.downColor, store.downColor.opacity(0.55), Theme.text3.opacity(0.6),
                                         store.upColor.opacity(0.55), store.upColor]
                    for (i, col) in segs.enumerated() {
                        let a0 = Angle.degrees(180 + Double(i) * 36 + 1.5)
                        let a1 = Angle.degrees(180 + Double(i + 1) * 36 - 1.5)
                        var p = Path()
                        p.addArc(center: c, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
                        ctx.stroke(p, with: .color(col.opacity(0.9)), style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                    }
                    // Ticks
                    for i in 0...10 {
                        let a = Angle.degrees(180 + Double(i) * 18).radians
                        let p1 = CGPoint(x: c.x + cos(a) * (r - 10), y: c.y + sin(a) * (r - 10))
                        let p2 = CGPoint(x: c.x + cos(a) * (r - (i % 5 == 0 ? 16 : 13)), y: c.y + sin(a) * (r - (i % 5 == 0 ? 16 : 13)))
                        var t = Path(); t.move(to: p1); t.addLine(to: p2)
                        ctx.stroke(t, with: .color(Theme.text3.opacity(0.7)), lineWidth: 1)
                    }
                    // Needle
                    let a = Angle.degrees(270 + shown * 0.9).radians
                    let tip = CGPoint(x: c.x + cos(a) * (r - 18), y: c.y + sin(a) * (r - 18))
                    var n = Path(); n.move(to: c); n.addLine(to: tip)
                    ctx.stroke(n, with: .color(Theme.text1), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)), with: .color(Theme.text1))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(Theme.panel))
                }
                .frame(height: 110)

                HStack {
                    Text(L.t("看空", "Bear")).foregroundStyle(store.downColor)
                    Spacer()
                    Text(L.t("看多", "Bull")).foregroundStyle(store.upColor)
                }
                .font(Typo.caption).frame(maxHeight: .infinity, alignment: .bottom).padding(.horizontal, 2)
            }
            .frame(height: 110)

            Text(title).font(Typo.ui(26, .semibold)).foregroundStyle(color)
                .opacity(running ? 0.5 : 1).contentTransition(.opacity)
            HStack(spacing: 6) {
                Text(L.t("置信度", "Confidence")).foregroundStyle(Theme.text3)
                Text(confidence.map { "\($0)%" } ?? "—").font(Typo.num(12, .semibold)).foregroundStyle(Theme.text1)
            }
            .font(Typo.caption)
        }
        .onAppear { withAnimation(Motion.bouncy.delay(0.1)) { shown = score } }
        .onChange(of: score) { _, v in withAnimation(Motion.bouncy) { shown = v } }
    }
}

// MARK: - Factor radar

struct FactorRadar: View {
    var factors: [AnalysisResult.Factor]
    @Environment(AppStore.self) private var store
    @State private var grow: Double = 0

    static func label(_ k: String, _ L: Loc) -> String {
        switch k {
        case "trend": return L.t("趋势", "Trend")
        case "momentum": return L.t("动量", "Momentum")
        case "volume": return L.t("量能", "Volume")
        case "valuation": return L.t("估值", "Valuation")
        case "sentiment": return L.t("情绪", "Sentiment")
        default: return k
        }
    }

    var body: some View {
        let L = store.L
        let avg = factors.isEmpty ? 50 : factors.map(\.score).reduce(0, +) / Double(factors.count)
        let tone = avg >= 55 ? store.upColor : avg <= 45 ? store.downColor : Theme.text1
        HStack(spacing: 14) {
            GeometryReader { g in
                let size = g.size
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 2 - 16
                let n = max(factors.count, 3)
                let pt: (Int, Double) -> CGPoint = { i, v in
                    let a = -Double.pi / 2 + Double(i) * 2 * .pi / Double(n)
                    return CGPoint(x: c.x + cos(a) * r * v, y: c.y + sin(a) * r * v)
                }
                ZStack {
                    Canvas { ctx, _ in
                        for ring in [0.25, 0.5, 0.75, 1.0] {
                            var p = Path()
                            for i in 0..<n { i == 0 ? p.move(to: pt(i, ring)) : p.addLine(to: pt(i, ring)) }
                            p.closeSubpath()
                            ctx.stroke(p, with: .color(ring == 0.5 ? Theme.text3.opacity(0.55) : Theme.line),
                                       style: StrokeStyle(lineWidth: 1, dash: ring == 0.5 ? [2, 2] : []))
                        }
                        for i in 0..<n {
                            var s = Path(); s.move(to: c); s.addLine(to: pt(i, 1))
                            ctx.stroke(s, with: .color(Theme.line), lineWidth: 1)
                        }
                        guard !factors.isEmpty else { return }
                        var poly = Path()
                        for (i, f) in factors.enumerated() {
                            let q = pt(i, f.score / 100 * grow)
                            i == 0 ? poly.move(to: q) : poly.addLine(to: q)
                        }
                        poly.closeSubpath()
                        ctx.fill(poly, with: .color(tone.opacity(0.18)))
                        ctx.stroke(poly, with: .color(tone), lineWidth: 1.5)
                        for (i, f) in factors.enumerated() {
                            let q = pt(i, f.score / 100 * grow)
                            ctx.fill(Path(ellipseIn: CGRect(x: q.x - 2.5, y: q.y - 2.5, width: 5, height: 5)), with: .color(tone))
                        }
                    }
                    ForEach(Array(factors.enumerated()), id: \.offset) { i, f in
                        let q = pt(i, 1.0 + 14 / max(r, 1))
                        Text(Self.label(f.key, L)).font(.system(size: 9.5)).foregroundStyle(Theme.text2)
                            .fixedSize().position(q)
                    }
                }
            }
            .frame(width: 150, height: 140)

            VStack(spacing: 7) {
                ForEach(factors) { f in
                    HStack(spacing: 8) {
                        Text(Self.label(f.key, L)).font(Typo.caption).foregroundStyle(Theme.text2).frame(width: 34, alignment: .leading)
                        DivergingBar(score: f.score)
                        Text("\(Int(f.score))").font(Typo.num(11, .semibold))
                            .foregroundStyle(f.score >= 55 ? store.upColor : f.score <= 45 ? store.downColor : Theme.text1)
                            .frame(width: 22, alignment: .trailing)
                    }
                }
            }
        }
        .onAppear { withAnimation(Motion.gentle.delay(0.15)) { grow = 1 } }
    }
}

/// Bar centered on 50: grows right (bullish) or left (bearish).
struct DivergingBar: View {
    var score: Double
    @Environment(AppStore.self) private var store
    @State private var shown: Double = 50
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, mid = w / 2
            let d = (shown - 50) / 50 * mid
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Rectangle().fill(Theme.text3.opacity(0.6)).frame(width: 1).offset(x: mid)
                Capsule().fill(d >= 0 ? store.upColor : store.downColor)
                    .frame(width: abs(d)).offset(x: d >= 0 ? mid : mid + d)
            }
        }
        .frame(height: 5)
        .onAppear { withAnimation(Motion.gentle.delay(0.2)) { shown = score } }
        .onChange(of: score) { _, v in withAnimation(Motion.gentle) { shown = v } }
    }
}

// MARK: - Price map

/// Recent closes with the model's key levels drawn across, and target dots at the right edge.
struct PriceMap: View {
    var candles: [Candle]
    var price: Double?
    var result: AnalysisResult
    var symbol: String
    @Environment(AppStore.self) private var store
    @State private var reveal: CGFloat = 0

    struct Level: Identifiable {
        var id: String { name }
        var name: String; var value: Double; var color: Color; var dash: Bool
    }

    private var levels: [Level] {
        let L = store.L
        var out: [Level] = []
        if let v = result.resistanceValue { out.append(.init(name: L.t("压力", "Resist."), value: v, color: store.upColor.opacity(0.8), dash: true)) }
        if let v = result.supportValue { out.append(.init(name: L.t("支撑", "Support"), value: v, color: store.downColor.opacity(0.8), dash: true)) }
        if let v = result.plan["entry"] { out.append(.init(name: L.t("入场", "Entry"), value: v, color: Theme.text1, dash: false)) }
        if let v = result.plan["stop"] { out.append(.init(name: L.t("止损", "Stop"), value: v, color: Theme.red, dash: false)) }
        if let v = result.plan["take"] { out.append(.init(name: L.t("止盈", "Take"), value: v, color: Theme.green, dash: false)) }
        return out
    }

    var body: some View {
        let closes = candles.suffix(60).map(\.close)
        let lv = levels
        let tg = [("bull", result.targets["bull"], store.upColor), ("base", result.targets["base"], Theme.text1),
                  ("bear", result.targets["bear"], store.downColor)].compactMap { k, v, c in v.map { (k, $0, c) } }
        let all = closes + lv.map(\.value) + tg.map(\.1) + [price].compactMap { $0 }
        let lo = (all.min() ?? 0), hi = (all.max() ?? 1)
        let pad = max((hi - lo) * 0.08, hi * 0.002)
        let yMin = lo - pad, yMax = hi + pad

        GeometryReader { g in
            let labelW: CGFloat = 76
            let plotW = g.size.width - labelW
            let h = g.size.height
            let futureW: CGFloat = 34
            let histW = plotW - futureW
            let y: (Double) -> CGFloat = { v in h - CGFloat((v - yMin) / max(yMax - yMin, 1e-9)) * h }
            let placed = Self.spread(lv.map { ($0, y($0.value)) }, minGap: 13, height: h)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    // Zone between support and resistance
                    if let s = result.supportValue, let r = result.resistanceValue {
                        let rect = CGRect(x: 0, y: min(y(s), y(r)), width: plotW, height: abs(y(s) - y(r)))
                        ctx.fill(Path(rect), with: .color(Theme.text1.opacity(0.03)))
                    }
                    for l in lv {
                        var p = Path(); p.move(to: CGPoint(x: 0, y: y(l.value))); p.addLine(to: CGPoint(x: plotW, y: y(l.value)))
                        ctx.stroke(p, with: .color(l.color.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: l.dash ? [3, 3] : []))
                    }
                    // Close line, revealed left to right
                    if closes.count > 1 {
                        var line = Path(), area = Path()
                        let step = histW / CGFloat(closes.count - 1)
                        for (i, c) in closes.enumerated() {
                            let p = CGPoint(x: CGFloat(i) * step, y: y(c))
                            if i == 0 { line.move(to: p); area.move(to: CGPoint(x: 0, y: h)); area.addLine(to: p) }
                            else { line.addLine(to: p); area.addLine(to: p) }
                        }
                        area.addLine(to: CGPoint(x: histW, y: h)); area.closeSubpath()
                        var clip = ctx
                        clip.clip(to: Path(CGRect(x: 0, y: 0, width: histW * reveal + 1, height: h)))
                        clip.fill(area, with: .linearGradient(Gradient(colors: [Theme.text1.opacity(0.10), .clear]),
                                                              startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                        clip.stroke(line, with: .color(Theme.text1.opacity(0.85)), lineWidth: 1.3)
                        // Fan from last close to each scenario target
                        if let last = closes.last, reveal >= 0.99 {
                            let p0 = CGPoint(x: histW, y: y(last))
                            for (_, v, col) in tg {
                                var f = Path(); f.move(to: p0); f.addLine(to: CGPoint(x: plotW - 4, y: y(v)))
                                ctx.stroke(f, with: .color(col.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                                ctx.fill(Path(ellipseIn: CGRect(x: plotW - 7, y: y(v) - 3, width: 6, height: 6)), with: .color(col))
                            }
                            ctx.fill(Path(ellipseIn: CGRect(x: p0.x - 3, y: p0.y - 3, width: 6, height: 6)), with: .color(Theme.text1))
                        }
                    }
                    // Divider between history and projection
                    var dv = Path(); dv.move(to: CGPoint(x: histW, y: 0)); dv.addLine(to: CGPoint(x: histW, y: h))
                    ctx.stroke(dv, with: .color(Theme.line), style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
                }
                .frame(width: plotW, height: h)

                ForEach(placed, id: \.0.id) { l, ly in
                    HStack(spacing: 4) {
                        Text(l.name).foregroundStyle(Theme.text3)
                        Text(Fmt.price(l.value, symbol: symbol)).font(Typo.num(10, .semibold)).foregroundStyle(l.color)
                    }
                    .font(.system(size: 9.5)).lineLimit(1).fixedSize()
                    .position(x: plotW + 6 + labelW / 2 - 4, y: ly)
                }
            }
        }
        .frame(height: 150)
        .onAppear { withAnimation(Motion.gentle.delay(0.1)) { reveal = 1 } }
    }

    /// Push labels apart vertically so they never overlap.
    static func spread(_ items: [(Level, CGFloat)], minGap: CGFloat, height: CGFloat) -> [(Level, CGFloat)] {
        var s = items.sorted { $0.1 < $1.1 }
        for i in s.indices { s[i].1 = min(max(s[i].1, 6), height - 6) }
        for i in s.indices.dropFirst() where s[i].1 - s[i - 1].1 < minGap { s[i].1 = s[i - 1].1 + minGap }
        if let last = s.last, last.1 > height - 6 {
            let shift = last.1 - (height - 6)
            for i in s.indices { s[i].1 -= shift }
        }
        return s
    }
}

// MARK: - Scenarios

struct ScenarioBars: View {
    var result: AnalysisResult
    var price: Double?
    var symbol: String
    @Environment(AppStore.self) private var store

    var body: some View {
        let L = store.L
        let rows: [(String, String, Color, String)] = [
            ("bull", L.t("乐观", "Bull"), store.upColor, "arrow.up.right"),
            ("base", L.t("基准", "Base"), Theme.text1, "arrow.right"),
            ("bear", L.t("悲观", "Bear"), store.downColor, "arrow.down.right"),
        ]
        VStack(spacing: 10) {
            // Stacked probability strip
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(rows, id: \.0) { k, _, col, _ in
                        let p = result.probs[k] ?? 0
                        Rectangle().fill(col.opacity(k == "base" ? 0.35 : 0.85))
                            .frame(width: max(0, (g.size.width - 4) * p / max(total, 1)))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)

            ForEach(rows, id: \.0) { k, name, col, icon in
                let t = result.targets[k]
                let p = result.probs[k]
                HStack(spacing: 10) {
                    Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(col)
                        .frame(width: 22, height: 22).background(col.opacity(0.12), in: Circle())
                    Text(name).font(Typo.ui(12, .medium)).foregroundStyle(Theme.text1).frame(width: 34, alignment: .leading)
                    Text(p.map { "\(Int($0))%" } ?? "—").font(Typo.num(11.5)).foregroundStyle(Theme.text2).frame(width: 36, alignment: .leading)
                    Spacer()
                    if let t {
                        Text(Fmt.price(t, symbol: symbol)).font(Typo.num(12.5, .semibold)).foregroundStyle(Theme.text1)
                        if let price, price > 0 {
                            let pct = (t - price) / price * 100
                            Text(Fmt.percent(pct)).font(Typo.num(11, .medium))
                                .foregroundStyle(pct >= 0 ? store.upColor : store.downColor)
                                .frame(width: 56, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var total: Double { ["bull", "base", "bear"].compactMap { result.probs[$0] }.reduce(0, +) }
}

// MARK: - Trade plan

struct PlanStrip: View {
    var result: AnalysisResult
    var symbol: String
    @Environment(AppStore.self) private var store

    var body: some View {
        let L = store.L
        let e = result.plan["entry"], s = result.plan["stop"], t = result.plan["take"]
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                cell(L.t("入场", "Entry"), e, Theme.text1)
                Hairline(vertical: true).frame(height: 30)
                cell(L.t("止损", "Stop"), s, Theme.red)
                Hairline(vertical: true).frame(height: 30)
                cell(L.t("止盈", "Take"), t, Theme.green)
            }
            if let e, let s, let t, abs(e - s) > 0 {
                let risk = abs(e - s), reward = abs(t - e)
                let rr = reward / risk
                GeometryReader { g in
                    let w = g.size.width
                    let rw = w * risk / (risk + reward)
                    HStack(spacing: 2) {
                        Rectangle().fill(Theme.red.opacity(0.75)).frame(width: max(rw - 1, 2))
                        Rectangle().fill(Theme.green.opacity(0.75))
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 6)
                HStack {
                    Text(L.t("风险 ", "Risk ") + Fmt.percent(-risk / e * 100)).foregroundStyle(Theme.red)
                    Spacer()
                    Text(L.t("盈亏比 ", "R:R ") + String(format: "1 : %.1f", rr))
                        .font(Typo.num(11.5, .semibold)).foregroundStyle(rr >= 2 ? Theme.green : rr >= 1 ? Theme.text1 : Theme.red)
                    Spacer()
                    Text(L.t("收益 ", "Reward ") + Fmt.percent(reward / e * 100)).foregroundStyle(Theme.green)
                }
                .font(Typo.num(10.5))
            }
        }
    }

    private func cell(_ k: String, _ v: Double?, _ c: Color) -> some View {
        VStack(spacing: 4) {
            Text(k).font(Typo.caption).foregroundStyle(Theme.text3)
            Text(v.map { Fmt.price($0, symbol: symbol) } ?? "—").font(Typo.num(14, .semibold)).foregroundStyle(v == nil ? Theme.text3 : c)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Skeleton while the header streams

struct ShimmerBlock: View {
    var height: CGFloat
    @State private var on = false
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .frame(height: height)
            .opacity(on ? 0.5 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { on = true } }
    }
}

// MARK: - Thinking indicator

/// Shown until the first answer token arrives: elapsed time plus the tail of the model's reasoning.
struct ThinkingCard: View {
    var started: Date
    var thinking: String
    @Environment(AppStore.self) private var store

    var body: some View {
        let L = store.L
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(thinking.isEmpty ? L.t("正在连接模型…", "Contacting model…") : L.t("模型思考中", "Model is reasoning"))
                    .font(Typo.ui(11.5, .medium)).foregroundStyle(Theme.text1)
                Spacer()
                TimelineView(.periodic(from: started, by: 1)) { ctx in
                    Text("\(Int(ctx.date.timeIntervalSince(started)))s").font(Typo.num(11)).foregroundStyle(Theme.text3)
                }
            }
            if !thinking.isEmpty {
                Text(String(thinking.suffix(220)).replacingOccurrences(of: "\n", with: " "))
                    .font(Typo.caption).foregroundStyle(Theme.text3).lineSpacing(2)
                    .lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
                    .mask(LinearGradient(colors: [.black.opacity(0.35), .black], startPoint: .top, endPoint: .bottom))
            }
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}
