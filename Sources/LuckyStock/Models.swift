import Foundation

enum Market: String, Codable, CaseIterable {
    case sh, sz, bj, hk, us

    var badge: String {
        switch self {
        case .sh: return "SH"
        case .sz: return "SZ"
        case .bj: return "BJ"
        case .hk: return "HK"
        case .us: return "US"
        }
    }

    var currency: String {
        switch self {
        case .hk: return "HKD"
        case .us: return "USD"
        default: return "CNY"
        }
    }

    var isAShare: Bool { self == .sh || self == .sz || self == .bj }
}

/// A symbol in Tencent notation, e.g. "sh600519", "hk00700", "usAAPL".
struct WatchItem: Codable, Identifiable, Hashable {
    var symbol: String
    var name: String
    /// Number of shares held. 0 = watch only.
    var shares: Double = 0
    /// Average cost per share.
    var cost: Double = 0

    var id: String { symbol }
    var isHolding: Bool { shares > 0 }

    var market: Market {
        Market(rawValue: String(symbol.prefix(2))) ?? .sh
    }

    var code: String { String(symbol.dropFirst(2)) }
}

struct Quote: Equatable {
    var symbol: String
    var name: String
    /// Raw code from the feed, e.g. "AAPL.OQ" (needed for US klines).
    var feedCode: String
    var price: Double
    var prevClose: Double
    var open: Double
    var high: Double
    var low: Double
    var volume: Double      // shares (A shares converted from lots)
    var amount: Double      // in currency units
    var change: Double
    var changePercent: Double
    var turnover: Double?
    var pe: Double?
    var pb: Double?
    var amplitude: Double?
    var marketCap: Double?  // in currency units
    var high52: Double?
    var low52: Double?
    var limitUp: Double?
    var limitDown: Double?
    var time: String
    var currency: String

    var isUp: Bool { change >= 0 }
}

struct Candle: Identifiable, Equatable, Codable {
    var id: Int { index }
    var index: Int
    var date: String
    var open: Double
    var close: Double
    var high: Double
    var low: Double
    var volume: Double

    var isUp: Bool { close >= open }
}

struct MinutePoint: Identifiable, Equatable, Codable {
    var id: Int { index }
    var index: Int
    var time: String
    var price: Double
    var volume: Double   // per-minute volume
    var avgPrice: Double
}

enum ChartPeriod: String, CaseIterable, Identifiable {
    case minute, day, week, month
    var id: String { rawValue }
}

enum SubIndicator: String, CaseIterable, Identifiable {
    case volume, macd, kdj, rsi
    var id: String { rawValue }
    var title: String {
        switch self {
        case .volume: return "VOL"
        case .macd: return "MACD"
        case .kdj: return "KDJ"
        case .rsi: return "RSI"
        }
    }
}

struct SearchResult: Identifiable, Hashable {
    var symbol: String
    var name: String
    var type: String
    var id: String { symbol }
}

struct LLMConfig: Codable, Equatable {
    var baseURL: String = "https://api.openai.com/v1"
    var model: String = "gpt-4o-mini"
    var temperature: Double = 0.4
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case zh, en
    var id: String { rawValue }
    var label: String { self == .zh ? "简体中文" : "English" }
}

enum ColorConvention: String, Codable, CaseIterable, Identifiable {
    case redUp, greenUp
    var id: String { rawValue }
}

enum AIAutoScope: String, Codable, CaseIterable, Identifiable {
    case off, holdings, watchlist
    var id: String { rawValue }
}

/// How holdings totals are shown: per currency, or everything converted into one currency.
enum PortfolioCurrency: String, Codable, CaseIterable, Identifiable {
    case separate, cny, usd, hkd
    var id: String { rawValue }
    var code: String? {
        switch self { case .separate: nil; case .cny: "CNY"; case .usd: "USD"; case .hkd: "HKD" }
    }
}

enum IslandMode: String, Codable, CaseIterable, Identifiable {
    case rotate, portfolio
    var id: String { rawValue }
}

// MARK: - US extended hours

enum USSession: String, Equatable, Codable {
    case overnight, pre, regular, post, pause, closed

    static let et = TimeZone(identifier: "America/New_York")!

    /// Session for a given instant under the 23/5 schedule (Nasdaq / NYSE Arca, since 2026-12-06):
    /// overnight 21:00–04:00, pre 04:00–09:30, regular 09:30–16:00, post 16:00–20:00, industry-wide pause 20:00–21:00.
    /// The week opens Sunday 21:00 and closes Friday 20:00 ET.
    static func at(_ date: Date = Date()) -> USSession {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = et
        let c = cal.dateComponents([.weekday, .hour, .minute], from: date)
        let wd = c.weekday ?? 2           // 1 = Sunday
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        switch m {
        case 240..<570:  return (2...6).contains(wd) ? .pre : .closed
        case 570..<960:  return (2...6).contains(wd) ? .regular : .closed
        case 960..<1200: return (2...6).contains(wd) ? .post : .closed
        case 1200..<1260: return (2...5).contains(wd) ? .pause : .closed      // Mon–Thu 20:00–21:00 pause
        case 1260...:    return (1...5).contains(wd) ? .overnight : .closed   // Sun–Thu from 21:00
        default:         return (2...6).contains(wd) ? .overnight : .closed   // Mon–Fri until 04:00
        }
    }

    var isExtended: Bool { self == .pre || self == .post || self == .overnight }
    /// Sessions in which the latest non-regular print is the price to show.
    var showsExtendedPrice: Bool { isExtended || self == .pause }

    func label(_ L: Loc) -> String {
        switch self {
        case .overnight: return L.t("夜盘", "Overnight")
        case .pre: return L.t("盘前", "Pre-market")
        case .regular: return L.t("盘中", "Regular")
        case .post: return L.t("盘后", "After-hours")
        case .pause: return L.t("暂停", "Paused")
        case .closed: return L.t("休市", "Closed")
        }
    }

    func short(_ L: Loc) -> String {
        switch self {
        case .overnight: return L.t("夜", "ON")
        case .pre: return L.t("前", "PRE")
        case .regular: return L.t("盘", "REG")
        case .post: return L.t("后", "AH")
        case .pause: return L.t("停", "PSE")
        case .closed: return L.t("休", "CL")
        }
    }

    var icon: String {
        switch self {
        case .overnight: return "moon.stars.fill"
        case .pre: return "sunrise.fill"
        case .regular: return "sun.max.fill"
        case .post: return "sunset.fill"
        case .pause: return "pause.circle.fill"
        case .closed: return "moon.zzz.fill"
        }
    }
}

/// Latest US trade outside / inside regular hours (Robinhood / Nasdaq).
struct ExtQuote {
    var symbol: String          // Tencent notation, e.g. usAAPL
    var lastRegular: Double     // last regular-session trade
    var prevClose: Double       // previous regular close (for regular session change)
    var extPrice: Double?       // last pre/post/overnight trade
    var extTime: Date?
    var bid: Double?
    var ask: Double?
    var updated: Date
}

extension ExtQuote: Equatable {
    /// Ignores `updated` so unchanged quotes don't invalidate views.
    static func == (a: ExtQuote, b: ExtQuote) -> Bool {
        a.symbol == b.symbol && a.lastRegular == b.lastRegular && a.prevClose == b.prevClose &&
        a.extPrice == b.extPrice && a.extTime == b.extTime && a.bid == b.bid && a.ask == b.ask
    }
}

struct IntradayBar: Identifiable, Equatable, Codable {
    var id: Int { index }
    var index: Int
    var time: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double
    var session: USSession
    var interpolated: Bool
}
