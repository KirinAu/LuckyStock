import Foundation
import Security
import SwiftUI

// MARK: - Localization

struct Loc {
    let lang: AppLanguage
    init(_ lang: AppLanguage) { self.lang = lang }
    func t(_ zh: String, _ en: String) -> String { lang == .zh ? zh : en }
}

// MARK: - Keychain

enum Keychain {
    // Kept from the StockBar days so existing API keys keep working.
    private static let service = "com.stockbar.app"

    static func set(_ value: String, for account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ account: String) -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
}

// MARK: - Formatting

enum Fmt {
    static func price(_ v: Double, symbol: String? = nil) -> String {
        let digits: Int
        if v >= 1000 { digits = 2 }
        else if v >= 1 { digits = (symbol?.hasPrefix("hk") == true) ? 3 : 2 }
        else { digits = 3 }
        return String(format: "%.\(digits)f", v)
    }

    static func percent(_ v: Double, signed: Bool = true) -> String {
        signed ? String(format: "%+.2f%%", v) : String(format: "%.2f%%", v)
    }

    static func signed(_ v: Double, digits: Int = 2) -> String {
        String(format: "%+.\(digits)f", v)
    }

    static func big(_ v: Double, lang: AppLanguage) -> String {
        let a = abs(v)
        let sign = v < 0 ? "-" : ""
        if lang == .zh {
            if a >= 1e12 { return sign + String(format: "%.2f万亿", a / 1e12) }
            if a >= 1e8 { return sign + String(format: "%.2f亿", a / 1e8) }
            if a >= 1e4 { return sign + String(format: "%.2f万", a / 1e4) }
            return sign + String(format: "%.0f", a)
        } else {
            if a >= 1e12 { return sign + String(format: "%.2fT", a / 1e12) }
            if a >= 1e9 { return sign + String(format: "%.2fB", a / 1e9) }
            if a >= 1e6 { return sign + String(format: "%.2fM", a / 1e6) }
            if a >= 1e3 { return sign + String(format: "%.1fK", a / 1e3) }
            return sign + String(format: "%.0f", a)
        }
    }

    static func money(_ v: Double, currency: String) -> String {
        let sym: String
        switch currency {
        case "USD": sym = "$"
        case "HKD": sym = "HK$"
        default: sym = "¥"
        }
        let a = abs(v)
        let s = a >= 100_000 ? String(format: "%.0f", a) : String(format: "%.2f", a)
        let grouped = group(s)
        return (v < 0 ? "-" : "") + sym + grouped
    }

    private static func group(_ s: String) -> String {
        let parts = s.split(separator: ".", maxSplits: 1)
        var intPart = String(parts[0])
        var out = ""
        while intPart.count > 3 {
            out = "," + intPart.suffix(3) + out
            intPart = String(intPart.dropLast(3))
        }
        out = intPart + out
        return parts.count > 1 ? out + "." + parts[1] : out
    }
}

// MARK: - Motion (all UI motion is non-linear)

enum Motion {
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
    static let bouncy = Animation.spring(response: 0.5, dampingFraction: 0.68)
    static let snappy = Animation.snappy(duration: 0.28, extraBounce: 0.02)
    static let smooth = Animation.smooth(duration: 0.45)
    static let island = Animation.spring(response: 0.48, dampingFraction: 0.78, blendDuration: 0.1)
    static let gentle = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.6) // easeOutQuint
}
