import SwiftUI

extension ChartModel {
    static let shared = ChartModel()
}

// MARK: - Center

struct CenterPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    private var model: ChartModel { ChartModel.shared }
    @State private var options = ChartOptions()

    var body: some View {
        Group {
            if let sym = store.selectedSymbol, let item = store.watchlist.first(where: { $0.symbol == sym }) {
                VStack(spacing: 0) {
                    InstrumentHeader(item: item)
                        .id(sym)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    Hairline()
                    ChartToolbar(item: item, options: $options)
                    Hairline()
                    chart(item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.leading, 14).padding(.top, 10).padding(.bottom, 8)
                    Hairline()
                    PositionsPanel()
                        .frame(height: 218)
                }
                .animation(Motion.spring, value: sym)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line").font(.system(size: 34, weight: .ultraLight)).foregroundStyle(Theme.text3)
                    Text(store.L.t("按 ⌘K 添加你关注的股票", "Press ⌘K to add a symbol")).font(Typo.ui(13)).foregroundStyle(Theme.text2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.bg)
        .onAppear { if let s = store.selectedSymbol { model.select(symbol: s) } }
        .onChange(of: store.selectedSymbol) { _, s in if let s { model.select(symbol: s) } }
    }

    @ViewBuilder
    private func chart(_ item: WatchItem) -> some View {
        let L = store.L
        ZStack {
            // Watermark
            Text(item.market == .us ? item.code : item.name)
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.025))
                .allowsHitTesting(false)

            if model.period == .minute {
                if item.market == .us {
                    if model.intraday.isEmpty && !model.loading {
                        placeholder(L.t("暂无 24 小时数据", "No 24h data"))
                    } else {
                        Intraday24Chart(bars: model.intraday, prevClose: store.quotes[item.symbol]?.prevClose ?? store.extQuotes[item.symbol]?.prevClose ?? 0,
                                        regularClose: store.quotes[item.symbol]?.price)
                    }
                } else if model.minutes.isEmpty && !model.loading {
                    placeholder(L.t("暂无分时数据（可能未开盘）", "No intraday data (market may be closed)"))
                } else {
                    MinuteChart(points: model.minutes, prevClose: store.quotes[item.symbol]?.prevClose ?? model.minutes.first?.price ?? 0, symbol: item.symbol)
                }
            } else if !model.candles.isEmpty {
                KLineChart(model: model, options: options)
            } else if let e = model.error {
                placeholder(e)
            }
            if model.loading { LoadingBar().transition(.opacity) }
        }
        .animation(Motion.smooth, value: model.loading)
    }

    private func placeholder(_ s: String) -> some View {
        Text(s).font(Typo.label).foregroundStyle(Theme.text3).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoadingBar: View {
    @State private var x: CGFloat = -1
    var body: some View {
        VStack {
            GeometryReader { g in
                Capsule().fill(LinearGradient(colors: [.clear, Theme.text1.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * 0.3, height: 1.5)
                    .offset(x: x * g.size.width)
            }
            .frame(height: 1.5)
            Spacer()
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) { x = 1 } }
    }
}

// MARK: - Instrument header

struct InstrumentHeader: View {
    var item: WatchItem
    @Environment(AppStore.self) private var store

    var body: some View {
        let L = store.L
        let q = store.quotes[item.symbol]
        let d = store.display(item.symbol)
        let isUS = item.market == .us
        // For US the big number is always the regular-session price; extended hours go on their own line.
        let mainPrice: Double? = isUS ? (store.usSession == .regular ? d?.price : q?.price ?? d?.price) : q?.price
        let mainChange: Double = isUS ? (store.usSession == .regular ? (d?.change ?? 0) : (q?.change ?? 0)) : (q?.change ?? 0)
        let mainPct: Double = isUS ? (store.usSession == .regular ? (d?.percent ?? 0) : (q?.changePercent ?? 0)) : (q?.changePercent ?? 0)
        let col = store.color(for: mainChange)

        HStack(alignment: .center, spacing: 0) {
            HStack(spacing: 12) {
                TickerAvatar(text: isUS ? item.code : item.name, symbol: item.symbol, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(isUS ? item.code : item.name).font(Typo.ui(17, .semibold)).foregroundStyle(Theme.text1)
                        MarketBadge(market: item.market)
                    }
                    Text(isUS ? item.name : item.code).font(Typo.label).foregroundStyle(Theme.text2).lineLimit(1)
                }
            }
            .fixedSize()

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(mainPrice.map { Fmt.price($0, symbol: item.symbol) } ?? "--")
                        .font(Typo.num(28, .semibold)).foregroundStyle(col)
                    Text(Fmt.signed(mainChange, digits: item.market == .hk ? 3 : 2)).font(Typo.num(13, .medium)).foregroundStyle(col)
                    Text(Fmt.percent(mainPct)).font(Typo.num(13, .medium)).foregroundStyle(col)
                }
                if isUS {
                    extendedLine
                } else {
                    Text(q?.time ?? "").font(Typo.caption).foregroundStyle(Theme.text3)
                }
            }
            .fixedSize()
            .padding(.leading, 24)

            Spacer(minLength: 16)

            if let q {
                ViewThatFits(in: .horizontal) {
                    statsGrid(q, cols: 4)
                    statsGrid(q, cols: 3)
                    statsGrid(q, cols: 2)
                    Color.clear.frame(width: 1)
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 84)
    }

    @ViewBuilder
    private var extendedLine: some View {
        let L = store.L
        let sess = store.usSession
        if let e = store.extendedLine(item.symbol) {
            let col = store.color(for: e.change)
            let label: USSession = sess.isExtended ? sess : (e.time.map { USSession.at($0) } ?? .post)
            let tf: DateFormatter = {
                let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; f.timeZone = USSession.et; return f
            }()
            HStack(spacing: 8) {
                SessionTag(session: label, compact: false)
                Text(Fmt.price(e.price, symbol: item.symbol)).font(Typo.num(12.5, .semibold)).foregroundStyle(Theme.text1)
                    .modifier(TickFlash(value: e.price))
                Text(Fmt.signed(e.change)).font(Typo.num(12)).foregroundStyle(col)
                Text(Fmt.percent(e.percent)).font(Typo.num(12)).foregroundStyle(col)
                if let t = e.time { Text(tf.string(from: t) + " ET").font(Typo.num(10.5)).foregroundStyle(Theme.text3) }
            }
            .fixedSize()
        } else {
            HStack(spacing: 6) {
                SessionTag(session: sess, compact: false)
                Text(L.t("暂无盘前盘后成交", "No extended-hours trades")).font(Typo.caption).foregroundStyle(Theme.text3)
            }
        }
    }

    private func statsGrid(_ q: Quote, cols: Int) -> some View {
        let L = store.L
        let cells: [(String, String, Color)] = [
            (L.t("今开", "Open"), Fmt.price(q.open, symbol: item.symbol), Theme.text1),
            (L.t("最高", "High"), Fmt.price(q.high, symbol: item.symbol), store.upColor),
            (L.t("成交量", "Volume"), Fmt.big(q.volume, lang: store.language), Theme.text1),
            (L.t("市值", "Mkt cap"), q.marketCap.map { Fmt.big($0, lang: store.language) } ?? "—", Theme.text1),
            (L.t("昨收", "Prev"), Fmt.price(q.prevClose, symbol: item.symbol), Theme.text1),
            (L.t("最低", "Low"), Fmt.price(q.low, symbol: item.symbol), store.downColor),
            (L.t("成交额", "Turnover"), Fmt.big(q.amount, lang: store.language), Theme.text1),
            (L.t("市盈率", "P/E"), q.pe.map { String(format: "%.2f", $0) } ?? "—", Theme.text1),
        ]
        let top = Array(cells[0..<cols]), bottom = Array(cells[4..<(4 + cols)])
        return Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 8) {
            GridRow { ForEach(top.indices, id: \.self) { i in stat(top[i].0, top[i].1, top[i].2) } }
            GridRow { ForEach(bottom.indices, id: \.self) { i in stat(bottom[i].0, bottom[i].1, bottom[i].2) } }
        }
        .fixedSize()
    }

    private func stat(_ k: String, _ v: String, _ c: Color = Theme.text1) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(Typo.caption).foregroundStyle(Theme.text3)
            Text(v).font(Typo.num(12, .medium)).foregroundStyle(c).lineLimit(1)
        }
        .frame(minWidth: 62, alignment: .leading)
    }
}

// MARK: - Chart toolbar

struct ChartToolbar: View {
    var item: WatchItem
    @Binding var options: ChartOptions
    @Environment(AppStore.self) private var store
    private var model: ChartModel { ChartModel.shared }

    var body: some View {
        let L = store.L
        HStack(spacing: 0) {
            PillTabs(items: ChartPeriod.allCases, selection: model.period, label: { p in
                switch p {
                case .minute: return item.market == .us ? "24H" : L.t("分时", "1D")
                case .day: return L.t("日K", "1D")
                case .week: return L.t("周K", "1W")
                case .month: return L.t("月K", "1M")
                }
            }) { p in withAnimation(Motion.spring) { model.setPeriod(p) } }

            if model.period != .minute {
                Hairline(vertical: true).frame(height: 14).padding(.horizontal, 12)
                ToggleText(title: "MA", on: options.showMA) { withAnimation(Motion.snappy) { options.showMA.toggle() } }
                ToggleText(title: "BOLL", on: options.showBoll) { withAnimation(Motion.snappy) { options.showBoll.toggle() } }
                if options.showMA {
                    HStack(spacing: 10) {
                        legend("MA5", Theme.ma5); legend("MA10", Theme.ma10); legend("MA20", Theme.ma20); legend("MA60", Theme.ma60)
                    }
                    .padding(.leading, 10)
                    .transition(.opacity)
                }
            } else if item.market == .us {
                Hairline(vertical: true).frame(height: 14).padding(.horizontal, 12)
                HStack(spacing: 12) {
                    sessionLegend(.overnight); sessionLegend(.pre); sessionLegend(.regular); sessionLegend(.post)
                }
            }
            Spacer()
            if model.period != .minute {
                PillTabs(items: SubIndicator.allCases, selection: options.sub, label: { $0.title }) { s in
                    withAnimation(Motion.spring) { options.sub = s }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(c).frame(width: 8, height: 2)
            Text(t).font(Typo.ui(10.5)).foregroundStyle(Theme.text3)
        }
    }

    private func sessionLegend(_ s: USSession) -> some View {
        HStack(spacing: 4) {
            Image(systemName: s.icon).font(.system(size: 9)).foregroundStyle(SessionTag(session: s).color)
            Text(s.label(store.L)).font(Typo.ui(10.5)).foregroundStyle(Theme.text3)
        }
    }
}

// MARK: - Positions table

struct PositionsPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        let L = store.L
        let totals = store.portfolioTotals
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 22) {
                Text(L.t("持仓", "Positions")).font(Typo.ui(13, .semibold)).foregroundStyle(Theme.text1)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(totals) { t in
                        let p = t.summary, c = t.currency
                        HStack(spacing: 22) {
                            summary(L.t("总资产", "Equity") + " (\(c))", Fmt.money(p.value, currency: c), Theme.text1)
                            summary(L.t("今日盈亏", "Today"), Fmt.money(p.dayPnL, currency: c) + "  " + Fmt.percent(p.dayPercent), store.color(for: p.dayPnL))
                            summary(L.t("持仓盈亏", "Unrealized"), Fmt.money(p.pnl, currency: c) + "  " + Fmt.percent(p.pnlPercent), store.color(for: p.pnl))
                        }
                    }
                }
                Spacer()
                SecondaryButton(title: L.t("管理持仓", "Manage"), icon: "slider.horizontal.3", height: 26) {
                    ui.settingsTab = .watchlist
                    withAnimation(Motion.spring) { ui.showSettings = true }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10).frame(minHeight: 46)
            Hairline()

            HStack(spacing: 0) {
                col(L.t("代码", "Symbol"), .leading).frame(maxWidth: .infinity, alignment: .leading)
                col(L.t("数量", "Qty")).frame(width: 70, alignment: .trailing)
                col(L.t("成本", "Avg cost")).frame(width: 84, alignment: .trailing)
                col(L.t("现价", "Last")).frame(width: 84, alignment: .trailing)
                col(L.t("市值", "Value")).frame(width: 110, alignment: .trailing)
                col(L.t("今日盈亏", "Day P&L")).frame(width: 100, alignment: .trailing)
                col(L.t("持仓盈亏", "Unrealized")).frame(width: 120, alignment: .trailing)
                col(L.t("占比", "Weight")).frame(width: 110, alignment: .trailing)
            }
            .padding(.horizontal, 20).frame(height: 28)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(store.holdings) { h in row(h, total: store.portfolio.value) }
                    if store.holdings.isEmpty {
                        Text(L.t("还没有持仓。点「管理持仓」录入数量和成本价。", "No positions. Use Manage to add quantity & cost."))
                            .font(Typo.label).foregroundStyle(Theme.text3).padding(.top, 30)
                    }
                }
            }
        }
        .background(Theme.bg)
    }

    private func summary(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: 6) {
            Text(k).font(Typo.caption).foregroundStyle(Theme.text3)
            Text(v).font(Typo.num(12, .medium)).foregroundStyle(c)
        }
    }

    private func col(_ t: String, _ a: Alignment = .trailing) -> some View {
        Text(t).font(Typo.caption).foregroundStyle(Theme.text3)
    }

    private func row(_ h: WatchItem, total: Double) -> some View {
        let d = store.display(h.symbol)
        let price = d?.price ?? 0
        let value = price * h.shares
        let pnl = (price - h.cost) * h.shares
        let pnlPct = h.cost > 0 ? (price - h.cost) / h.cost * 100 : 0
        let day = (d?.change ?? 0) * h.shares
        let rate = store.fx[h.market.currency] ?? 1
        let weight = total > 0 ? value * rate / total : 0
        let cur = h.market.currency
        return Button {
            withAnimation(Motion.spring) { store.selectedSymbol = h.symbol }
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(h.market == .us ? h.code : h.name).font(Typo.ui(12.5, .semibold)).foregroundStyle(Theme.text1)
                    if let s = d?.session, d?.isExtended == true { SessionTag(session: s) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(format: "%g", h.shares)).frame(width: 70, alignment: .trailing)
                Text(Fmt.price(h.cost)).frame(width: 84, alignment: .trailing)
                Text(Fmt.price(price, symbol: h.symbol)).frame(width: 84, alignment: .trailing)
                Text(Fmt.money(value, currency: cur)).frame(width: 110, alignment: .trailing)
                Text(Fmt.money(day, currency: cur)).foregroundStyle(store.color(for: day)).frame(width: 100, alignment: .trailing)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Fmt.money(pnl, currency: cur))
                    Text(Fmt.percent(pnlPct)).font(Typo.num(10))
                }
                .foregroundStyle(store.color(for: pnl)).frame(width: 120, alignment: .trailing)
                HStack(spacing: 6) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(Theme.text2).frame(width: g.size.width * weight)
                        }
                    }
                    .frame(width: 44, height: 3)
                    Text(String(format: "%.1f%%", weight * 100)).frame(width: 44, alignment: .trailing)
                }
                .frame(width: 110, alignment: .trailing)
            }
            .font(Typo.num(12))
            .foregroundStyle(Theme.text1)
            .padding(.horizontal, 20).frame(height: 40)
            .background(store.selectedSymbol == h.symbol ? Theme.panel : .clear)
            .contentShape(Rectangle())
            .hoverHighlight(0)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Right panel

struct RightPanel: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        ZStack {
            if ui.showAI, let sym = store.selectedSymbol, let item = store.watchlist.first(where: { $0.symbol == sym }) {
                AIReportView(item: item)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .trailing).combined(with: .opacity)))
            } else if let sym = store.selectedSymbol, let item = store.watchlist.first(where: { $0.symbol == sym }) {
                OverviewPanel(item: item)
                    .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .background(Theme.bg)
        .animation(Motion.spring, value: ui.showAI)
    }
}

struct OverviewPanel: View {
    var item: WatchItem
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    private var model: ChartModel { ChartModel.shared }

    var body: some View {
        let L = store.L
        let q = store.quotes[item.symbol]
        let snap = TechSnapshot.build(candles: model.dailyCandles, ind: model.dailyIndicators, lang: store.language)
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                AISummaryCard(item: item)
                    .padding(16)
                Hairline()

                // Sentiment
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: L.t("技术面多空", "Technical Sentiment")) {
                        Text(L.t("日线 · 规则评分", "Daily · rule-based")).font(Typo.caption).foregroundStyle(Theme.text3)
                    }
                    SentimentBar(score: snap.score)
                }
                .padding(16)
                Hairline()

                // Key metrics
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: L.t("关键指标", "Key Metrics"))
                        .padding(.bottom, 4)
                    if item.market == .us, let ex = store.extQuotes[item.symbol], let b = ex.bid, let a = ex.ask, b > 0, a > 0 {
                        KVRow(key: L.t("买一 / 卖一", "Bid / Ask"), value: "\(Fmt.price(b)) / \(Fmt.price(a))")
                        KVRow(key: L.t("价差", "Spread"), value: String(format: "%.2f (%.2f%%)", a - b, (a - b) / a * 100))
                    }
                    KVRow(key: L.t("市盈率 (TTM)", "P/E (TTM)"), value: q?.pe.map { String(format: "%.2f", $0) } ?? "—")
                    if item.market.isAShare { KVRow(key: L.t("市净率", "P/B"), value: q?.pb.map { String(format: "%.2f", $0) } ?? "—") }
                    KVRow(key: L.t("总市值", "Market cap"), value: q?.marketCap.map { Fmt.big($0, lang: store.language) } ?? "—")
                    KVRow(key: L.t("换手率", "Turnover"), value: q?.turnover.map { String(format: "%.2f%%", $0) } ?? "—")
                    KVRow(key: L.t("振幅", "Day range"), value: q?.amplitude.map { String(format: "%.2f%%", $0) } ?? "—")
                    KVRow(key: L.t("52 周最高", "52W high"), value: q?.high52.map { Fmt.price($0) } ?? "—")
                    KVRow(key: L.t("52 周最低", "52W low"), value: q?.low52.map { Fmt.price($0) } ?? "—")
                    if let q, let h = q.high52, let l = q.low52, h > l {
                        RangeBar(low: l, high: h, value: store.display(item.symbol)?.price ?? q.price)
                            .padding(.top, 6)
                    }
                }
                .padding(16)
                Hairline()

                // Signals
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: L.t("技术信号", "Signals"))
                        .padding(.bottom, 8)
                    if snap.rows.isEmpty {
                        Text(L.t("加载中…", "Loading…")).font(Typo.label).foregroundStyle(Theme.text3)
                    }
                    ForEach(snap.rows) { r in
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.key).font(Typo.ui(12)).foregroundStyle(Theme.text1)
                                Text(r.value).font(Typo.num(10.5)).foregroundStyle(Theme.text3).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            HStack(spacing: 5) {
                                Circle().fill(biasColor(r.bias)).frame(width: 5, height: 5)
                                Text(r.note).font(Typo.ui(11.5, .medium)).foregroundStyle(biasColor(r.bias))
                            }
                        }
                        .frame(height: 42)
                        if r.id != snap.rows.last?.id { Hairline() }
                    }
                }
                .padding(16)
            }
        }
    }

    private func biasColor(_ b: TechSnapshot.Bias) -> Color {
        switch b {
        case .bull: return store.upColor
        case .bear: return store.downColor
        case .neutral: return Theme.text2
        }
    }
}

struct SentimentBar: View {
    var score: Int
    @Environment(AppStore.self) private var store
    @State private var shown: Double = 0.5

    var body: some View {
        let L = store.L
        let bull = Double(score + 100) / 200
        VStack(spacing: 8) {
            HStack {
                Text(L.t("多 ", "Bull ") + "\(Int((bull * 100).rounded()))%").font(Typo.num(12, .semibold)).foregroundStyle(store.upColor)
                Spacer()
                Text(score >= 30 ? L.t("偏多", "Bullish") : score <= -30 ? L.t("偏空", "Bearish") : L.t("中性", "Neutral"))
                    .font(Typo.ui(12, .semibold)).foregroundStyle(Theme.text1)
                Spacer()
                Text("\(100 - Int((bull * 100).rounded()))%" + L.t(" 空", " Bear")).font(Typo.num(12, .semibold)).foregroundStyle(store.downColor)
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(store.upColor).frame(width: max(4, (g.size.width - 3) * shown))
                    RoundedRectangle(cornerRadius: 2).fill(store.downColor)
                }
            }
            .frame(height: 5)
        }
        .onAppear { withAnimation(Motion.gentle) { shown = bull } }
        .onChange(of: score) { _, _ in withAnimation(Motion.gentle) { shown = Double(score + 100) / 200 } }
    }
}

struct RangeBar: View {
    var low: Double, high: Double, value: Double
    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let t = CGFloat(min(1, max(0, (value - low) / (high - low))))
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.raised).frame(height: 3)
                    Capsule().fill(Theme.text2).frame(width: g.size.width * t, height: 3)
                    Circle().fill(Theme.text1).frame(width: 9, height: 9).offset(x: g.size.width * t - 4.5)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 10)
            HStack {
                Text(Fmt.price(low)).font(Typo.num(10)).foregroundStyle(Theme.text3)
                Spacer()
                Text(String(format: "%.0f%%", min(1, max(0, (value - low) / (high - low))) * 100)).font(Typo.num(10)).foregroundStyle(Theme.text2)
                Spacer()
                Text(Fmt.price(high)).font(Typo.num(10)).foregroundStyle(Theme.text3)
            }
        }
    }
}
