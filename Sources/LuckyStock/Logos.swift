import AppKit
import SwiftUI
import Observation

/// Company logos from financialmodelingprep's public image endpoint (no key; US, HK and A shares).
/// Cached on disk; a miss is remembered for a week so we don't keep asking.
@MainActor
@Observable
final class LogoStore {
    static let shared = LogoStore()

    struct Logo {
        var image: NSImage
        /// Opaque artwork (own background) fills the circle; transparent artwork sits on a backdrop.
        var opaque: Bool
        /// For transparent artwork: true when the ink is dark and needs a light backdrop.
        var darkInk: Bool
    }

    private(set) var logos: [String: Logo] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private var misses: [String: Date]

    private static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LuckyStock/logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() {
        misses = (UserDefaults.standard.dictionary(forKey: "logoMisses") as? [String: Date]) ?? [:]
    }

    /// FMP ticker for a LuckyStock symbol: usAAPL → AAPL, hk00700 → 0700.HK, sh600519 → 600519.SS.
    nonisolated static func remoteTicker(_ symbol: String) -> String? {
        let code = String(symbol.dropFirst(2))
        switch symbol.prefix(2) {
        case "us": return code.uppercased().replacingOccurrences(of: ".", with: "-")
        case "hk":
            let n = String(code.drop(while: { $0 == "0" }))
            return String(repeating: "0", count: max(0, 4 - n.count)) + n + ".HK"
        case "sh": return code + ".SS"
        case "sz": return code + ".SZ"
        default: return nil
        }
    }

    func logo(for symbol: String) -> Logo? {
        if let l = logos[symbol] { return l }
        load(symbol)
        return nil
    }

    private func load(_ symbol: String) {
        guard !inFlight.contains(symbol), let ticker = Self.remoteTicker(symbol) else { return }
        if let m = misses[symbol], Date().timeIntervalSince(m) < 7 * 86400 { return }
        inFlight.insert(symbol)
        let file = Self.dir.appendingPathComponent(ticker + ".png")
        Task {
            let result: (Data, Bool, Bool)? = await Task.detached(priority: .utility) {
                var data = try? Data(contentsOf: file)
                if data == nil, let url = URL(string: "https://financialmodelingprep.com/image-stock/\(ticker).png"),
                   let (d, resp) = try? await URLSession.shared.data(from: url),
                   (resp as? HTTPURLResponse)?.statusCode == 200, d.count > 200 {
                    try? d.write(to: file, options: .atomic)
                    data = d
                }
                guard let data, let rep = NSBitmapImageRep(data: data) else { return nil }
                let (opaque, dark) = Self.analyze(rep)
                return (data, opaque, dark)
            }.value
            inFlight.remove(symbol)
            if let (data, opaque, dark) = result, let img = NSImage(data: data) {
                logos[symbol] = Logo(image: img, opaque: opaque, darkInk: dark)
            } else {
                misses[symbol] = Date()
                UserDefaults.standard.set(misses, forKey: "logoMisses")
            }
        }
    }

    /// Samples the bitmap: are the corners opaque, and is the visible ink dark?
    nonisolated private static func analyze(_ rep: NSBitmapImageRep) -> (opaque: Bool, darkInk: Bool) {
        let w = rep.pixelsWide, h = rep.pixelsHigh
        guard w > 2, h > 2 else { return (false, false) }
        func px(_ x: Int, _ y: Int) -> NSColor? { rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) }
        let m = max(1, w / 20)
        let corners = [(m, m), (w - 1 - m, m), (m, h - 1 - m), (w - 1 - m, h - 1 - m)]
        let opaque = corners.allSatisfy { (px($0.0, $0.1)?.alphaComponent ?? 0) > 0.9 }
        var lum = 0.0, n = 0.0
        let step = max(1, w / 24)
        for y in stride(from: 0, to: h, by: step) {
            for x in stride(from: 0, to: w, by: step) {
                guard let c = px(x, y), c.alphaComponent > 0.5 else { continue }
                lum += 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
                n += 1
            }
        }
        return (opaque, n > 0 && lum / n < 0.35)
    }
}

/// Round company logo, falling back to the first letter while loading or when none exists.
struct TickerAvatar: View {
    var text: String
    var symbol: String? = nil
    var size: CGFloat = 30

    var body: some View {
        let logo = symbol.flatMap { LogoStore.shared.logo(for: $0) }
        ZStack {
            if let logo {
                if logo.opaque {
                    Image(nsImage: logo.image).resizable().interpolation(.high).scaledToFill()
                } else {
                    Circle().fill(logo.darkInk ? Color.white : Theme.raised)
                    Image(nsImage: logo.image).resizable().interpolation(.high).scaledToFit()
                        .padding(size * 0.18)
                }
            } else {
                Circle().fill(Theme.raised)
                Text(String(text.prefix(1)))
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.text1)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
        .animation(Motion.smooth, value: logo != nil)
    }
}
