import SwiftUI
import AppKit

// MARK: - Mouse / scroll capture

struct ChartInteraction: NSViewRepresentable {
    var onHover: (CGPoint?) -> Void
    var onScroll: (CGFloat, CGFloat, Bool) -> Void   // dx, dy, precise
    var onMagnify: (CGFloat) -> Void
    var onDrag: (CGFloat) -> Void

    func makeNSView(context: Context) -> InteractionView {
        let v = InteractionView()
        v.handlers = self
        return v
    }
    func updateNSView(_ v: InteractionView, context: Context) { v.handlers = self }

    final class InteractionView: NSView {
        var handlers: ChartInteraction?
        private var lastDragX: CGFloat?

        override var isFlipped: Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        override func mouseMoved(with e: NSEvent) { handlers?.onHover(convert(e.locationInWindow, from: nil)) }
        override func mouseExited(with e: NSEvent) { handlers?.onHover(nil) }
        override func mouseDown(with e: NSEvent) { lastDragX = convert(e.locationInWindow, from: nil).x }
        override func mouseUp(with e: NSEvent) { lastDragX = nil }
        override func mouseDragged(with e: NSEvent) {
            let p = convert(e.locationInWindow, from: nil)
            if let lx = lastDragX { handlers?.onDrag(p.x - lx) }
            lastDragX = p.x
            handlers?.onHover(p)
        }
        override func scrollWheel(with e: NSEvent) {
            handlers?.onScroll(e.scrollingDeltaX, e.scrollingDeltaY, e.hasPreciseScrollingDeltas)
        }
        override func magnify(with e: NSEvent) { handlers?.onMagnify(e.magnification) }
    }
}

// MARK: - Candlestick chart

struct ChartOptions: Equatable {
    var showMA = true
    var showBoll = false
    var sub: SubIndicator = .volume
}

struct KLineChart: View {
    var model: ChartModel
    var options: ChartOptions
    @Environment(AppStore.self) private var store
    @State private var hover: CGPoint?

    private let axisW: CGFloat = 62
    private let dateH: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let range = model.visibleRange
            let c = model.candles
            let ind = model.indicators
            let plotW = size.width - axisW
            let mainH = (size.height - dateH) * 0.7
            let subTop = mainH + dateH
            let subH = size.height - subTop
            let n = max(range.count, 1)
            let barW = plotW / CGFloat(n)
            let hoverIdx: Int? = hover.flatMap { p in
                guard p.x >= 0, p.x < plotW, !range.isEmpty else { return nil }
                return min(range.upperBound - 1, range.lowerBound + Int(p.x / barW))
            }
            let infoIdx = hoverIdx ?? (range.isEmpty ? nil : range.upperBound - 1)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    guard !range.isEmpty else { return }
                    drawMain(ctx: ctx, c: c, ind: ind, range: range, plotW: plotW, h: mainH, barW: barW, axisX: plotW)
                    drawDates(ctx: ctx, c: c, range: range, y: mainH, barW: barW)
                    drawSub(ctx: ctx, c: c, ind: ind, range: range, top: subTop, h: subH, barW: barW, axisX: plotW)
                    if let p = hover, let hi = hoverIdx {
                        drawCrosshair(ctx: ctx, p: p, idx: hi, range: range, c: c, ind: ind, plotW: plotW, mainH: mainH, size: size, barW: barW)
                    }
                }
                if let i = infoIdx, i < c.count {
                    infoBar(i: i, c: c, ind: ind)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }
                subLegend(i: infoIdx, ind: ind, c: c)
                    .offset(x: 4, y: subTop + 2)
                    .allowsHitTesting(false)

                ChartInteraction(
                    onHover: { hover = $0 },
                    onScroll: { dx, dy, precise in
                        // Ignore zero-delta momentum/phase events.
                        guard abs(dx) > 0.5 || abs(dy) > 0.5 else { return }
                        if abs(dx) > abs(dy) {
                            model.pan(bars: Double(dx / max(barW, 1)) * (precise ? 1 : 3))
                        } else {
                            let step = precise ? Double(min(abs(dy), 30)) * 0.006 : 0.08
                            model.zoom(by: dy > 0 ? 1 - step : 1 + step)
                        }
                    },
                    onMagnify: { m in model.zoom(by: 1 - Double(m)) },
                    onDrag: { dx in model.pan(bars: Double(dx / max(barW, 1))) }
                )
            }
        }
    }

    // MARK: Drawing

    private func priceBounds(_ c: [Candle], _ ind: IndicatorSet, _ r: Range<Int>) -> (Double, Double) {
        var lo = Double.greatestFiniteMagnitude, hi = -Double.greatestFiniteMagnitude
        for i in r {
            lo = min(lo, c[i].low); hi = max(hi, c[i].high)
            if options.showMA {
                for arr in [ind.ma5, ind.ma10, ind.ma20, ind.ma60] { if let v = arr[safe: i] ?? nil { lo = min(lo, v); hi = max(hi, v) } }
            }
            if options.showBoll {
                if let v = ind.bollUpper[safe: i] ?? nil { hi = max(hi, v) }
                if let v = ind.bollLower[safe: i] ?? nil { lo = min(lo, v) }
            }
        }
        let pad = (hi - lo) * 0.06
        return (lo - pad, hi + pad)
    }

    private func drawMain(ctx: GraphicsContext, c: [Candle], ind: IndicatorSet, range: Range<Int>, plotW: CGFloat, h: CGFloat, barW: CGFloat, axisX: CGFloat) {
        let (lo, hi) = priceBounds(c, ind, range)
        let span = max(hi - lo, 1e-9)
        func y(_ v: Double) -> CGFloat { CGFloat((hi - v) / span) * h }

        // Grid + axis labels
        for k in 0...4 {
            let gy = h * CGFloat(k) / 4
            var g = Path(); g.move(to: CGPoint(x: 0, y: gy)); g.addLine(to: CGPoint(x: plotW, y: gy))
            ctx.stroke(g, with: .color(Theme.line), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            let v = hi - span * Double(k) / 4
            ctx.draw(Text(Fmt.price(v)).font(.system(size: 10).monospacedDigit()).foregroundColor(Theme.text3),
                     at: CGPoint(x: axisX + 6, y: min(max(gy, 7), h - 7)), anchor: .leading)
        }

        let up = store.upColor, down = store.downColor
        let bodyW = max(1, barW * 0.68)
        var upWicks = Path(), downWicks = Path(), upBodies = Path(), downBodies = Path()
        for i in range {
            let k = c[i]
            let x = (CGFloat(i - range.lowerBound) + 0.5) * barW
            let top = y(max(k.open, k.close)), bot = y(min(k.open, k.close))
            let rect = CGRect(x: x - bodyW / 2, y: top, width: bodyW, height: max(1, bot - top))
            if k.isUp {
                upWicks.move(to: CGPoint(x: x, y: y(k.high))); upWicks.addLine(to: CGPoint(x: x, y: y(k.low)))
                upBodies.addRect(rect)
            } else {
                downWicks.move(to: CGPoint(x: x, y: y(k.high))); downWicks.addLine(to: CGPoint(x: x, y: y(k.low)))
                downBodies.addRect(rect)
            }
        }
        ctx.stroke(upWicks, with: .color(up), lineWidth: 1)
        ctx.stroke(downWicks, with: .color(down), lineWidth: 1)
        ctx.fill(upBodies, with: .color(up))
        ctx.fill(downBodies, with: .color(down))

        func line(_ arr: [Double?], _ color: Color, _ w: CGFloat = 1.2, dash: [CGFloat] = []) {
            var p = Path(); var started = false
            for i in range {
                guard let v = arr[safe: i] ?? nil else { started = false; continue }
                let pt = CGPoint(x: (CGFloat(i - range.lowerBound) + 0.5) * barW, y: y(v))
                if started { p.addLine(to: pt) } else { p.move(to: pt); started = true }
            }
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round, dash: dash))
        }
        if options.showBoll {
            line(ind.bollUpper, Theme.text2.opacity(0.7), 1, dash: [3, 3])
            line(ind.bollMid, Theme.text3, 1)
            line(ind.bollLower, Theme.text2.opacity(0.7), 1, dash: [3, 3])
        }
        if options.showMA {
            line(ind.ma5, Theme.ma5)
            line(ind.ma10, Theme.ma10)
            line(ind.ma20, Theme.ma20)
            line(ind.ma60, Theme.ma60)
        }

        // Last price line
        if let last = c[safe: range.upperBound - 1] {
            let ly = y(last.close)
            var p = Path(); p.move(to: CGPoint(x: 0, y: ly)); p.addLine(to: CGPoint(x: plotW, y: ly))
            let col = last.isUp ? up : down
            ctx.stroke(p, with: .color(col.opacity(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
            let label = CGRect(x: axisX + 1, y: ly - 8, width: axisW - 2, height: 16)
            ctx.fill(Path(roundedRect: label, cornerRadius: 4), with: .color(col))
            ctx.draw(Text(Fmt.price(last.close)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white),
                     at: CGPoint(x: label.midX, y: label.midY))
        }

        // Range high / low markers
        if let hiI = range.max(by: { c[$0].high < c[$1].high }), let loI = range.min(by: { c[$0].low < c[$1].low }) {
            let hx = (CGFloat(hiI - range.lowerBound) + 0.5) * barW
            let lx = (CGFloat(loI - range.lowerBound) + 0.5) * barW
            let left = hx > plotW * 0.75
            ctx.draw(Text((left ? "\(Fmt.price(c[hiI].high)) ─" : "─ \(Fmt.price(c[hiI].high))")).font(.system(size: 9.5)).foregroundColor(Theme.text2),
                     at: CGPoint(x: hx, y: y(c[hiI].high) - 1), anchor: left ? .bottomTrailing : .bottomLeading)
            let left2 = lx > plotW * 0.75
            ctx.draw(Text((left2 ? "\(Fmt.price(c[loI].low)) ─" : "─ \(Fmt.price(c[loI].low))")).font(.system(size: 9.5)).foregroundColor(Theme.text2),
                     at: CGPoint(x: lx, y: y(c[loI].low) + 1), anchor: left2 ? .topTrailing : .topLeading)
        }
    }

    private func drawDates(ctx: GraphicsContext, c: [Candle], range: Range<Int>, y: CGFloat, barW: CGFloat) {
        let n = range.count
        let step = max(1, n / 5)
        var i = range.lowerBound + step / 2
        while i < range.upperBound {
            let x = (CGFloat(i - range.lowerBound) + 0.5) * barW
            ctx.draw(Text(c[i].date).font(.system(size: 9.5).monospacedDigit()).foregroundColor(Theme.text3),
                     at: CGPoint(x: x, y: y + dateH / 2))
            i += step
        }
    }

    private func drawSub(ctx: GraphicsContext, c: [Candle], ind: IndicatorSet, range: Range<Int>, top: CGFloat, h: CGFloat, barW: CGFloat, axisX: CGFloat) {
        let innerTop = top + 16
        let innerH = h - 18
        var sep = Path(); sep.move(to: CGPoint(x: 0, y: top)); sep.addLine(to: CGPoint(x: axisX, y: top))
        ctx.stroke(sep, with: .color(Theme.line), lineWidth: 1)
        let up = store.upColor, down = store.downColor

        func xAt(_ i: Int) -> CGFloat { (CGFloat(i - range.lowerBound) + 0.5) * barW }
        func lines(_ series: [([Double?], Color)], lo: Double, hi: Double, refs: [Double] = []) {
            let span = max(hi - lo, 1e-9)
            func y(_ v: Double) -> CGFloat { innerTop + CGFloat((hi - v) / span) * innerH }
            for r in refs {
                var p = Path(); p.move(to: CGPoint(x: 0, y: y(r))); p.addLine(to: CGPoint(x: axisX, y: y(r)))
                ctx.stroke(p, with: .color(.white.opacity(0.08)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                ctx.draw(Text(String(format: "%.0f", r)).font(.system(size: 9)).foregroundColor(Theme.text3), at: CGPoint(x: axisX + 6, y: y(r)), anchor: .leading)
            }
            for (arr, color) in series {
                var p = Path(); var started = false
                for i in range {
                    guard let v = arr[safe: i] ?? nil else { started = false; continue }
                    let pt = CGPoint(x: xAt(i), y: y(v))
                    if started { p.addLine(to: pt) } else { p.move(to: pt); started = true }
                }
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
            }
        }

        switch options.sub {
        case .volume:
            let maxV = range.map { c[$0].volume }.max() ?? 1
            for i in range {
                let hgt = CGFloat(c[i].volume / max(maxV, 1)) * innerH
                let rect = CGRect(x: xAt(i) - max(1, barW * 0.34), y: innerTop + innerH - hgt, width: max(1, barW * 0.68), height: hgt)
                ctx.fill(Path(rect), with: .color((c[i].isUp ? up : down).opacity(0.5)))
            }
            ctx.draw(Text(Fmt.big(maxV, lang: store.language)).font(.system(size: 9)).foregroundColor(Theme.text3),
                     at: CGPoint(x: axisX + 6, y: innerTop + 4), anchor: .leading)
        case .macd:
            var lo = 0.0, hi = 0.0
            for i in range { for a in [ind.dif, ind.dea, ind.macd] { if let v = a[safe: i] ?? nil { lo = min(lo, v); hi = max(hi, v) } } }
            let span = max(hi - lo, 1e-9)
            func y(_ v: Double) -> CGFloat { innerTop + CGFloat((hi - v) / span) * innerH }
            for i in range {
                guard let m = ind.macd[safe: i] ?? nil else { continue }
                let y0 = y(0), y1 = y(m)
                let rect = CGRect(x: xAt(i) - max(0.5, barW * 0.2), y: min(y0, y1), width: max(1, barW * 0.4), height: max(0.5, abs(y1 - y0)))
                ctx.fill(Path(rect), with: .color((m >= 0 ? up : down).opacity(0.8)))
            }
            lines([(ind.dif, Theme.ma5), (ind.dea, Theme.ma10)], lo: lo, hi: hi)
        case .kdj:
            lines([(ind.k, Theme.ma5), (ind.d, Theme.ma10), (ind.j, Theme.ma20)], lo: -10, hi: 110, refs: [20, 80])
        case .rsi:
            lines([(ind.rsi6, Theme.ma5), (ind.rsi12, Theme.ma10), (ind.rsi24, Theme.ma20)], lo: 0, hi: 100, refs: [30, 70])
        }
    }

    private func drawCrosshair(ctx: GraphicsContext, p: CGPoint, idx: Int, range: Range<Int>, c: [Candle], ind: IndicatorSet, plotW: CGFloat, mainH: CGFloat, size: CGSize, barW: CGFloat) {
        let x = (CGFloat(idx - range.lowerBound) + 0.5) * barW
        var v = Path(); v.move(to: CGPoint(x: x, y: 0)); v.addLine(to: CGPoint(x: x, y: size.height))
        ctx.stroke(v, with: .color(Theme.text2.opacity(0.6)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
        if p.y < mainH {
            var hz = Path(); hz.move(to: CGPoint(x: 0, y: p.y)); hz.addLine(to: CGPoint(x: plotW, y: p.y))
            ctx.stroke(hz, with: .color(Theme.text2.opacity(0.6)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
            let (lo, hi) = priceBounds(c, ind, range)
            let price = hi - Double(p.y / mainH) * (hi - lo)
            let label = CGRect(x: plotW + 1, y: p.y - 8, width: axisW - 2, height: 16)
            ctx.fill(Path(roundedRect: label, cornerRadius: 3), with: .color(Theme.hover))
            ctx.draw(Text(Fmt.price(price)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(Theme.text1),
                     at: CGPoint(x: label.midX, y: label.midY))
        }
        let date = c[idx].date
        let dl = CGRect(x: min(max(0, x - 38), plotW - 76), y: mainH + 1, width: 76, height: dateH - 2)
        ctx.fill(Path(roundedRect: dl, cornerRadius: 3), with: .color(Theme.hover))
        ctx.draw(Text(date).font(.system(size: 9.5, weight: .semibold).monospacedDigit()).foregroundColor(Theme.text1), at: CGPoint(x: dl.midX, y: dl.midY))
    }

    // MARK: Overlays

    private func infoBar(i: Int, c: [Candle], ind: IndicatorSet) -> some View {
        let k = c[i]
        let prev = i > 0 ? c[i - 1].close : k.open
        let pct = prev > 0 ? (k.close - prev) / prev * 100 : 0
        let col = store.color(for: k.close - prev)
        let L = store.L
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Text(k.date).foregroundStyle(Theme.text3)
                kv(L.t("开", "O"), Fmt.price(k.open), col)
                kv(L.t("高", "H"), Fmt.price(k.high), col)
                kv(L.t("低", "L"), Fmt.price(k.low), col)
                kv(L.t("收", "C"), Fmt.price(k.close), col)
                Text(Fmt.percent(pct)).foregroundStyle(col)
            }
            if options.showMA {
                HStack(spacing: 10) {
                    maLabel("MA5", ind.ma5[safe: i] ?? nil, Theme.ma5)
                    maLabel("MA10", ind.ma10[safe: i] ?? nil, Theme.ma10)
                    maLabel("MA20", ind.ma20[safe: i] ?? nil, Theme.ma20)
                    maLabel("MA60", ind.ma60[safe: i] ?? nil, Theme.ma60)
                }
            }
        }
        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
    }

    private func kv(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: 3) { Text(k).foregroundStyle(Theme.text3); Text(v).foregroundStyle(c) }
    }

    private func maLabel(_ name: String, _ v: Double?, _ color: Color) -> some View {
        Text("\(name) \(v.map { Fmt.price($0) } ?? "—")").foregroundStyle(color)
    }

    @ViewBuilder
    private func subLegend(i: Int?, ind: IndicatorSet, c: [Candle]) -> some View {
        let f: (Double?) -> String = { $0.map { String(format: "%.2f", $0) } ?? "—" }
        HStack(spacing: 10) {
            Text(options.sub.title).foregroundStyle(Theme.text2).fontWeight(.semibold)
            if let i {
                switch options.sub {
                case .volume:
                    Text(Fmt.big(c[safe: i]?.volume ?? 0, lang: store.language)).foregroundStyle(Theme.text2)
                case .macd:
                    Text("DIF \(f(ind.dif[safe: i] ?? nil))").foregroundStyle(Theme.ma5)
                    Text("DEA \(f(ind.dea[safe: i] ?? nil))").foregroundStyle(Theme.ma10)
                    Text("MACD \(f(ind.macd[safe: i] ?? nil))").foregroundStyle(Theme.text2)
                case .kdj:
                    Text("K \(f(ind.k[safe: i] ?? nil))").foregroundStyle(Theme.ma5)
                    Text("D \(f(ind.d[safe: i] ?? nil))").foregroundStyle(Theme.ma10)
                    Text("J \(f(ind.j[safe: i] ?? nil))").foregroundStyle(Theme.ma20)
                case .rsi:
                    Text("RSI6 \(f(ind.rsi6[safe: i] ?? nil))").foregroundStyle(Theme.ma5)
                    Text("RSI12 \(f(ind.rsi12[safe: i] ?? nil))").foregroundStyle(Theme.ma10)
                    Text("RSI24 \(f(ind.rsi24[safe: i] ?? nil))").foregroundStyle(Theme.ma20)
                }
            }
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
    }
}

// MARK: - Intraday (minute) chart

struct MinuteChart: View {
    var points: [MinutePoint]
    var prevClose: Double
    var symbol: String
    @Environment(AppStore.self) private var store
    @State private var hover: CGPoint?

    private let axisW: CGFloat = 62

    private var expected: Int {
        if symbol.hasPrefix("hk") { return 331 }
        if symbol.hasPrefix("us") { return 391 }
        return 241
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let plotW = size.width - axisW
            let mainH = (size.height - 18) * 0.72
            let volTop = mainH + 18
            let volH = size.height - volTop
            let total = max(expected, points.count)
            let step = plotW / CGFloat(max(total - 1, 1))
            let prices = points.map(\.price) + [prevClose]
            let maxDev = max(prices.map { abs($0 - prevClose) }.max() ?? 0, prevClose * 0.002)
            let hi = prevClose + maxDev * 1.08, lo = prevClose - maxDev * 1.08
            let hoverIdx: Int? = hover.flatMap { p in
                guard !points.isEmpty, p.x >= 0, p.x <= plotW else { return nil }
                return min(points.count - 1, max(0, Int((p.x / step).rounded())))
            }

            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    func y(_ v: Double) -> CGFloat { CGFloat((hi - v) / max(hi - lo, 1e-9)) * mainH }
                    for k in 0...4 {
                        let gy = mainH * CGFloat(k) / 4
                        var g = Path(); g.move(to: CGPoint(x: 0, y: gy)); g.addLine(to: CGPoint(x: plotW, y: gy))
                        ctx.stroke(g, with: .color(k == 2 ? Theme.lineStrong : Theme.line), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        let v = hi - (hi - lo) * Double(k) / 4
                        let pct = (v - prevClose) / prevClose * 100
                        ctx.draw(Text(Fmt.price(v)).font(.system(size: 10).monospacedDigit()).foregroundColor(store.color(for: v - prevClose).opacity(0.8)),
                                 at: CGPoint(x: plotW + 6, y: min(max(gy, 7), mainH - 7) - (k == 4 ? 0 : 0)), anchor: .leading)
                        if k != 2 {
                            ctx.draw(Text(Fmt.percent(pct)).font(.system(size: 9).monospacedDigit()).foregroundColor(Theme.text3),
                                     at: CGPoint(x: 4, y: min(max(gy, 7), mainH - 7)), anchor: .leading)
                        }
                    }
                    guard points.count > 1 else { return }
                    let last = points.last!
                    let col = store.color(for: last.price - prevClose)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y(points[0].price)))
                    for p in points.dropFirst() { path.addLine(to: CGPoint(x: CGFloat(p.index) * step, y: y(p.price))) }
                    var area = path
                    area.addLine(to: CGPoint(x: CGFloat(last.index) * step, y: mainH))
                    area.addLine(to: CGPoint(x: 0, y: mainH))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [col.opacity(0.18), col.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: mainH)))
                    ctx.stroke(path, with: .color(col), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    var avg = Path()
                    avg.move(to: CGPoint(x: 0, y: y(points[0].avgPrice)))
                    for p in points.dropFirst() { avg.addLine(to: CGPoint(x: CGFloat(p.index) * step, y: y(p.avgPrice))) }
                    ctx.stroke(avg, with: .color(Theme.ma5.opacity(0.85)), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                    // pulse dot
                    let lp = CGPoint(x: CGFloat(last.index) * step, y: y(last.price))
                    ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 3, y: lp.y - 3, width: 6, height: 6)), with: .color(col))

                    let maxV = points.map(\.volume).max() ?? 1
                    for p in points {
                        let h = CGFloat(p.volume / max(maxV, 1)) * (volH - 4)
                        let prev = p.index > 0 ? points[p.index - 1].price : prevClose
                        ctx.fill(Path(CGRect(x: CGFloat(p.index) * step - max(0.5, step * 0.35), y: volTop + volH - h, width: max(1, step * 0.7), height: h)),
                                 with: .color((p.price >= prev ? store.upColor : store.downColor).opacity(0.5)))
                    }
                    if let hi = hoverIdx, let hp = hover {
                        let x = CGFloat(points[hi].index) * step
                        var v = Path(); v.move(to: CGPoint(x: x, y: 0)); v.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(v, with: .color(Theme.text2.opacity(0.6)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                        let py = y(points[hi].price)
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: py - 3.5, width: 7, height: 7)), with: .color(Theme.text1))
                        _ = hp
                    }
                }
                if let i = hoverIdx ?? (points.isEmpty ? nil : points.count - 1) {
                    let p = points[i]
                    let col = store.color(for: p.price - prevClose)
                    HStack(spacing: 10) {
                        Text(p.time).foregroundStyle(Theme.text2)
                        Text(Fmt.price(p.price, symbol: symbol)).foregroundStyle(col)
                        Text(Fmt.percent((p.price - prevClose) / prevClose * 100)).foregroundStyle(col)
                        Text(store.L.t("均价 ", "Avg ") + Fmt.price(p.avgPrice, symbol: symbol)).foregroundStyle(Theme.ma5)
                        Text(store.L.t("量 ", "Vol ") + Fmt.big(p.volume, lang: store.language)).foregroundStyle(Theme.text2)
                    }
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .padding(.leading, 60)
                    .allowsHitTesting(false)
                }
                ChartInteraction(onHover: { hover = $0 }, onScroll: { _, _, _ in }, onMagnify: { _ in }, onDrag: { _ in })
            }
        }
    }
}

// MARK: - US 24h chart (overnight · pre · regular · post)

struct Intraday24Chart: View {
    var bars: [IntradayBar]
    var prevClose: Double
    var regularClose: Double?
    @Environment(AppStore.self) private var store
    @State private var hover: CGPoint?

    private let axisW: CGFloat = 62
    private let timeH: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let plotW = size.width - axisW
            let mainH = (size.height - timeH) * 0.76
            let volTop = mainH + timeH
            let volH = size.height - volTop
            let n = max(bars.count, 2)
            let step = plotW / CGFloat(n - 1)
            let base = regularClose ?? prevClose
            let real = bars.filter { !$0.interpolated }
            let prices = (real.isEmpty ? bars : real).flatMap { [$0.high, $0.low] } + (base > 0 ? [base] : [])
            let lo0 = prices.min() ?? 0, hi0 = prices.max() ?? 1
            let pad = max((hi0 - lo0) * 0.08, hi0 * 0.001)
            let lo = lo0 - pad, hi = hi0 + pad
            let hoverIdx: Int? = hover.flatMap { p in
                guard !bars.isEmpty, p.x >= 0, p.x <= plotW else { return nil }
                return min(bars.count - 1, max(0, Int((p.x / step).rounded())))
            }
            let tf: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = USSession.et; return f }()

            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    guard bars.count > 1 else { return }
                    func y(_ v: Double) -> CGFloat { CGFloat((hi - v) / max(hi - lo, 1e-9)) * mainH }
                    func x(_ i: Int) -> CGFloat { CGFloat(i) * step }

                    // Session bands + labels
                    var start = 0
                    for i in 1...bars.count {
                        if i == bars.count || bars[i].session != bars[start].session {
                            let s = bars[start].session
                            let x0 = x(start) - (start == 0 ? 0 : step / 2)
                            let x1 = i == bars.count ? plotW : x(i) - step / 2
                            let tint: Color = s == .regular ? Color.white.opacity(0.0) : SessionTag(session: s).color.opacity(s == .closed ? 0.0 : 0.045)
                            ctx.fill(Path(CGRect(x: x0, y: 0, width: x1 - x0, height: size.height)), with: .color(tint))
                            if start > 0 {
                                var sep = Path(); sep.move(to: CGPoint(x: x0, y: 0)); sep.addLine(to: CGPoint(x: x0, y: size.height))
                                ctx.stroke(sep, with: .color(Theme.line), lineWidth: 1)
                            }
                            if x1 - x0 > 54 {
                                ctx.draw(Text(s.label(store.L)).font(.system(size: 10, weight: .medium)).foregroundColor(SessionTag(session: s).color.opacity(0.85)),
                                         at: CGPoint(x: x0 + 8, y: 10), anchor: .leading)
                            }
                            start = i
                        }
                    }

                    // Grid + axis
                    for k in 0...4 {
                        let gy = mainH * CGFloat(k) / 4
                        var g = Path(); g.move(to: CGPoint(x: 0, y: gy)); g.addLine(to: CGPoint(x: plotW, y: gy))
                        ctx.stroke(g, with: .color(Theme.line), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        let v = hi - (hi - lo) * Double(k) / 4
                        ctx.draw(Text(Fmt.price(v)).font(.system(size: 10).monospacedDigit()).foregroundColor(Theme.text3),
                                 at: CGPoint(x: plotW + 6, y: min(max(gy, 7), mainH - 7)), anchor: .leading)
                    }
                    if base > 0 {
                        let by = y(base)
                        var b = Path(); b.move(to: CGPoint(x: 0, y: by)); b.addLine(to: CGPoint(x: plotW, y: by))
                        ctx.stroke(b, with: .color(Theme.text2.opacity(0.5)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                    }

                    // Price line, colored per segment vs regular close
                    let last = bars.last!
                    let col = store.color(for: last.close - base)
                    var path = Path()
                    path.move(to: CGPoint(x: x(0), y: y(bars[0].close)))
                    for b in bars.dropFirst() { path.addLine(to: CGPoint(x: x(b.index), y: y(b.close))) }
                    // Solid only where there were real trades; placeholders are drawn dashed and dim.
                    var solid = Path(), dashed = Path()
                    for b in bars.dropFirst() {
                        let p0 = CGPoint(x: x(b.index - 1), y: y(bars[b.index - 1].close))
                        let p1 = CGPoint(x: x(b.index), y: y(b.close))
                        if b.interpolated { dashed.move(to: p0); dashed.addLine(to: p1) } else { solid.move(to: p0); solid.addLine(to: p1) }
                    }
                    var area = path
                    area.addLine(to: CGPoint(x: x(last.index), y: mainH))
                    area.addLine(to: CGPoint(x: 0, y: mainH))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [col.opacity(0.16), col.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: mainH)))
                    ctx.stroke(solid, with: .color(col), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    ctx.stroke(dashed, with: .color(Theme.text3), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    let lp = CGPoint(x: x(last.index), y: y(last.close))
                    ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 3, y: lp.y - 3, width: 6, height: 6)), with: .color(col))
                    let label = CGRect(x: plotW + 1, y: lp.y - 8, width: axisW - 2, height: 16)
                    ctx.fill(Path(roundedRect: label, cornerRadius: 3), with: .color(col))
                    ctx.draw(Text(Fmt.price(last.close)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white), at: CGPoint(x: label.midX, y: label.midY))

                    // Time axis
                    let every = max(1, bars.count / 6)
                    var i = every / 2
                    while i < bars.count {
                        ctx.draw(Text(tf.string(from: bars[i].time)).font(.system(size: 9.5).monospacedDigit()).foregroundColor(Theme.text3),
                                 at: CGPoint(x: x(i), y: mainH + timeH / 2))
                        i += every
                    }

                    // Volume
                    // Scale volume to the 97th percentile so the closing auction does not flatten everything else.
                    let vols = bars.map(\.volume).filter { $0 > 0 }.sorted()
                    let maxV = max(vols.isEmpty ? 1 : vols[min(vols.count - 1, Int(Double(vols.count) * 0.97))], 1)
                    for b in bars where b.volume > 0 {
                        let h = CGFloat(min(b.volume / maxV, 1)) * (volH - 4)
                        ctx.fill(Path(CGRect(x: x(b.index) - max(0.5, step * 0.35), y: volTop + volH - h, width: max(1, step * 0.7), height: h)),
                                 with: .color((b.close >= b.open ? store.upColor : store.downColor).opacity(0.5)))
                    }

                    if let hi = hoverIdx {
                        let hx = x(hi)
                        var v = Path(); v.move(to: CGPoint(x: hx, y: 0)); v.addLine(to: CGPoint(x: hx, y: size.height))
                        ctx.stroke(v, with: .color(Theme.text2.opacity(0.6)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                        let py = y(bars[hi].close)
                        ctx.fill(Path(ellipseIn: CGRect(x: hx - 3.5, y: py - 3.5, width: 7, height: 7)), with: .color(Theme.text1))
                    }
                }
                if let i = hoverIdx ?? (bars.isEmpty ? nil : bars.count - 1) {
                    let b = bars[i]
                    let ch = base > 0 ? b.close - base : 0
                    let col = store.color(for: ch)
                    let df: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MM/dd HH:mm"; f.timeZone = USSession.et; return f }()
                    HStack(spacing: 10) {
                        Text(df.string(from: b.time) + " ET").foregroundStyle(Theme.text3)
                        Text(b.session.label(store.L)).foregroundStyle(SessionTag(session: b.session).color)
                        Text(Fmt.price(b.close)).foregroundStyle(Theme.text1)
                        if base > 0 { Text(Fmt.percent(ch / base * 100)).foregroundStyle(col) }
                        Text(store.L.t("量 ", "Vol ") + Fmt.big(b.volume, lang: store.language)).foregroundStyle(Theme.text3)
                    }
                    .font(Typo.num(10.5))
                    .padding(.leading, 4).padding(.top, 22)
                    .allowsHitTesting(false)
                }
                ChartInteraction(onHover: { hover = $0 }, onScroll: { _, _, _ in }, onMagnify: { _ in }, onDrag: { _ in })
            }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
