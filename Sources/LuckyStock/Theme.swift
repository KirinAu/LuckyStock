import SwiftUI
import AppKit

// MARK: - Tokens
// Exchange-grade dark theme: near-black canvas, hairline structure, white as the only accent.

enum Theme {
    // Canvas & surfaces
    static let bg      = Color(hex: 0x070708)
    static let panel   = Color(hex: 0x0D0D0F)
    static let raised  = Color(hex: 0x151518)
    static let hover   = Color(hex: 0x1A1A1E)
    static let field   = Color(hex: 0x141417)
    static let line    = Color.white.opacity(0.07)
    static let lineStrong = Color.white.opacity(0.12)

    // Text
    static let text1 = Color(hex: 0xEDEDF0)
    static let text2 = Color(hex: 0x8E8E96)
    static let text3 = Color(hex: 0x5C5C64)

    // Market
    static let green = Color(hex: 0x2EBD85)
    static let red   = Color(hex: 0xF6465D)
    static let flat  = Color(hex: 0x8E8E96)
    static let amber = Color(hex: 0xF0B90B)

    // Chart series (muted, distinguishable)
    static let ma5  = Color(hex: 0xF0B90B)
    static let ma10 = Color(hex: 0x5B9DFF)
    static let ma20 = Color(hex: 0xC77DFF)
    static let ma60 = Color(hex: 0x9AA0A6)

    // Back-compat aliases used by the island
    static var stroke: Color { line }
    static var card: Color { raised }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

// MARK: - Type scale (SF Pro, tabular figures for numbers)

enum Typo {
    static func num(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    static let label = Font.system(size: 11, weight: .regular)
    static let caption = Font.system(size: 10.5, weight: .regular)
}

// MARK: - Structure

struct Hairline: View {
    var vertical = false
    var color: Color = Theme.line
    var body: some View {
        Rectangle().fill(color)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

struct SectionHeader<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center) {
            Text(title).font(Typo.ui(12, .semibold)).foregroundStyle(Theme.text1)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) { self.title = title; self.trailing = EmptyView() }
}

struct KVRow: View {
    var key: String
    var value: String
    var valueColor: Color = Theme.text1
    var body: some View {
        HStack {
            Text(key).font(Typo.label).foregroundStyle(Theme.text2)
            Spacer(minLength: 8)
            Text(value).font(Typo.num(12)).foregroundStyle(valueColor).lineLimit(1)
        }
        .frame(height: 26)
    }
}

// MARK: - Controls

/// Text tabs with a sliding underline (OKX style).
struct UnderlineTabs<T: Hashable>: View {
    var items: [T]
    var selection: T
    var label: (T) -> String
    var size: CGFloat = 13
    var spacing: CGFloat = 18
    var onSelect: (T) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(items, id: \.self) { it in
                let sel = it == selection
                Button { onSelect(it) } label: {
                    VStack(spacing: 6) {
                        Text(label(it))
                            .font(Typo.ui(size, sel ? .semibold : .regular))
                            .foregroundStyle(sel ? Theme.text1 : Theme.text2)
                        ZStack {
                            Capsule().fill(Color.clear).frame(height: 2)
                            if sel {
                                Capsule().fill(Theme.text1).frame(width: 16, height: 2)
                                    .matchedGeometryEffect(id: "u", in: ns)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Compact text toggles (MA / BOLL / VOL …). Selected = white text on raised surface.
struct PillTabs<T: Hashable>: View {
    var items: [T]
    var selection: T
    var label: (T) -> String
    var onSelect: (T) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { it in
                let sel = it == selection
                Button { onSelect(it) } label: {
                    Text(label(it))
                        .font(Typo.ui(11.5, sel ? .semibold : .regular))
                        .foregroundStyle(sel ? Theme.text1 : Theme.text2)
                        .padding(.horizontal, 9).frame(height: 24)
                        .background {
                            if sel {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.hover)
                                    .matchedGeometryEffect(id: "p", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ToggleText: View {
    var title: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typo.ui(11.5, on ? .semibold : .regular))
                .foregroundStyle(on ? Theme.text1 : Theme.text3)
                .padding(.horizontal, 7).frame(height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

struct PrimaryButton: View {
    var title: String
    var icon: String? = nil
    var fullWidth = false
    var height: CGFloat = 34
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(Typo.ui(12.5, .semibold))
            }
            .foregroundStyle(Color.black)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 16).frame(height: height)
            .background(Color.white.opacity(hover ? 0.88 : 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Motion.snappy) { hover = h } }
    }
}

struct SecondaryButton: View {
    var title: String
    var icon: String? = nil
    var height: CGFloat = 30
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 10.5, weight: .semibold)) }
                Text(title).font(Typo.ui(12, .medium))
            }
            .foregroundStyle(Theme.text1)
            .padding(.horizontal, 12).frame(height: height)
            .background(hover ? Theme.hover : Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Motion.snappy) { hover = h } }
    }
}

struct IconButton: View {
    var icon: String
    var size: CGFloat = 28
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(hover ? Theme.text1 : Theme.text2)
                .frame(width: size, height: size)
                .background(hover ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Motion.snappy) { hover = h } }
    }
}

/// Input field styling.
struct FieldStyle: ViewModifier {
    var mono = false
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(mono ? .system(size: 12.5, design: .monospaced) : Typo.ui(12.5))
            .foregroundStyle(Theme.text1)
            .focused($focused)
            .padding(.horizontal, 12).frame(height: 36)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? Color.white.opacity(0.45) : Theme.line, lineWidth: 1))
            .animation(Motion.snappy, value: focused)
    }
}

extension View {
    func fieldStyle(mono: Bool = false) -> some View { modifier(FieldStyle(mono: mono)) }
}

// MARK: - Market atoms

struct Sparkline: View {
    var values: [Double]
    var color: Color
    var baseline: Double? = nil
    var lineWidth: CGFloat = 1.3
    var fill = true

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            var lo = values.min()!, hi = values.max()!
            if let b = baseline { lo = min(lo, b); hi = max(hi, b) }
            let range = max(hi - lo, 1e-9)
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: CGFloat(i) / CGFloat(values.count - 1) * size.width,
                        y: size.height - CGFloat((values[i] - lo) / range) * (size.height - 2) - 1)
            }
            var path = Path()
            path.move(to: pt(0))
            for i in 1..<values.count { path.addLine(to: pt(i)) }
            if fill {
                var area = path
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: 0, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.22), color.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            if let b = baseline {
                let y = size.height - CGFloat((b - lo) / range) * (size.height - 2) - 1
                var bl = Path(); bl.move(to: CGPoint(x: 0, y: y)); bl.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(bl, with: .color(.white.opacity(0.14)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
            }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Filled change box, OKX style.
struct ChangeBadge: View {
    var percent: Double
    var color: Color
    var compact = false

    var body: some View {
        Text(Fmt.percent(percent))
            .font(Typo.num(compact ? 11.5 : 12.5, .semibold))
            .foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: compact ? 62 : 74, height: compact ? 24 : 28)
            .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct MarketBadge: View {
    var market: Market
    var body: some View {
        Text(market.badge)
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(Theme.text2)
            .padding(.horizontal, 3.5).frame(height: 13)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

/// Tiny session marker for US extended hours.
struct SessionTag: View {
    var session: USSession
    var compact = true
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: session.icon).font(.system(size: compact ? 7.5 : 9, weight: .semibold))
            Text(compact ? session.short(store.L) : session.label(store.L))
                .font(.system(size: compact ? 9 : 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 4 : 6).frame(height: compact ? 14 : 18)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
    }
    var color: Color {
        switch session {
        case .overnight: return Color(hex: 0x8B9CFF)
        case .pre: return Theme.amber
        case .post: return Color(hex: 0xFF9F5A)
        case .regular: return Theme.green
        case .pause, .closed: return Theme.text2
        }
    }
}

/// Monochrome ticker avatar.
// MARK: - Interaction

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 8
    var color: Color = Color.white.opacity(0.05)
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(hover ? color : .clear))
            .onHover { h in withAnimation(Motion.snappy) { hover = h } }
    }
}

extension View {
    func hoverHighlight(_ r: CGFloat = 8) -> some View { modifier(HoverHighlight(cornerRadius: r)) }
}

/// Lets an area of a full-size-content window drag the window (title bar replacement).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
    }
}

/// Pulsing live dot. The pulse runs in the render server via Core Animation,
/// so it costs no SwiftUI re-evaluation per frame.
struct LiveDot: View {
    var color: Color
    var body: some View {
        ZStack {
            PulseRing(color: NSColor(color)).frame(width: 12, height: 12)
            Circle().fill(color).frame(width: 6, height: 6)
        }
        .frame(width: 12, height: 12)
    }
}

private struct PulseRing: NSViewRepresentable {
    var color: NSColor
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let ring = CALayer()
        ring.frame = CGRect(x: 0, y: 0, width: 12, height: 12)
        ring.cornerRadius = 6
        ring.backgroundColor = color.withAlphaComponent(0.4).cgColor
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.4; scale.toValue = 1.0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0; fade.toValue = 0.0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 1.6
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(group, forKey: "pulse")
        v.layer?.addSublayer(ring)
        context.coordinator.ring = ring
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        context.coordinator.ring?.backgroundColor = color.withAlphaComponent(0.4).cgColor
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var ring: CALayer? }
}

/// Brief up/down color flash behind a number when it changes (the number itself is not animated).
struct TickFlash: ViewModifier {
    var value: Double?
    @Environment(AppStore.self) private var store
    @State private var color: Color = .clear
    @State private var opacity: Double = 0

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 3)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color.opacity(opacity)))
            .padding(.horizontal, -3)
            .onChange(of: value) { old, new in
                guard let old, let new, old != new else { return }
                color = new > old ? store.upColor : store.downColor
                opacity = 0.35
                withAnimation(.easeOut(duration: 0.9)) { opacity = 0 }
            }
    }
}
