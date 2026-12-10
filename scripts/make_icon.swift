import AppKit

// Renders the LuckyStock app icon into an .iconset folder.
// Mark: the menu-bar island (capsule) threaded by one candlestick. Body passes in front of the
// bottom edge, the wick tucks behind the top edge. Gaps are real transparency, as in design/logo.

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

/// Draws the mark in a 200×200 design grid (y down) into `rect` of a y-up context.
func drawMark(_ ctx: CGContext, in rect: CGRect, color: CGColor) {
    let s = rect.width / 200
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: s, y: -s)
    let ring: CGFloat = 9, gap: CGFloat = 5
    let x: CGFloat = 126, bw: CGFloat = 34, ww: CGFloat = 9
    let cap = CGPath(roundedRect: CGRect(x: 16, y: 72, width: 168, height: 56), cornerWidth: 28, cornerHeight: 28, transform: nil)
    ctx.setStrokeColor(color); ctx.setFillColor(color)

    // Ring, with the candle's cross-shaped gap clipped out (pure geometry, no erase blends).
    let wl = x - ww / 2 - gap, wr = x + ww / 2 + gap, bl = x - bw / 2 - gap, br = x + bw / 2 + gap
    let bt = 94 - gap, bb = 154 + gap
    let cross = CGMutablePath()
    cross.addLines(between: [CGPoint(x: wl, y: 0), CGPoint(x: wr, y: 0), CGPoint(x: wr, y: bt), CGPoint(x: br, y: bt),
                             CGPoint(x: br, y: bb), CGPoint(x: wr, y: bb), CGPoint(x: wr, y: 200), CGPoint(x: wl, y: 200),
                             CGPoint(x: wl, y: bb), CGPoint(x: bl, y: bb), CGPoint(x: bl, y: bt), CGPoint(x: wl, y: bt)])
    cross.closeSubpath()
    ctx.saveGState()
    let clip = CGMutablePath(); clip.addRect(CGRect(x: -10, y: -10, width: 220, height: 220)); clip.addPath(cross)
    ctx.addPath(clip); ctx.clip(using: .evenOdd)
    ctx.setLineWidth(ring); ctx.addPath(cap); ctx.strokePath()
    ctx.restoreGState()

    // Top edge runs back over the wick; the wick breaks around it.
    ctx.fill(CGRect(x: x - 24, y: 72 - ring / 2, width: 48, height: ring))
    let bandTop = 72 - ring / 2 - gap, bandBot = 72 + ring / 2 + gap
    ctx.fill(CGRect(x: x - ww / 2, y: 26, width: ww, height: bandTop - 26))
    ctx.fill(CGRect(x: x - ww / 2, y: bandBot, width: ww, height: 176 - bandBot))
    ctx.fill(CGRect(x: x - bw / 2, y: 94, width: bw, height: 60))
    ctx.restoreGState()
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let ctx = g.cgContext
    // macOS icon grid: 824/1024 tile with ~185/1024 corner radius.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let r = tile.width * 0.225
    ctx.setFillColor(CGColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1))
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: r, cornerHeight: r, transform: nil)); ctx.fillPath()
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.10)); ctx.setLineWidth(max(1, s * 0.002))
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 0.5, dy: 0.5), cornerWidth: r, cornerHeight: r, transform: nil)); ctx.strokePath()
    let markSize = tile.width * 0.68
    drawMark(ctx, in: CGRect(x: tile.midX - markSize / 2, y: tile.midY - markSize / 2, width: markSize, height: markSize),
             color: CGColor(gray: 1, alpha: 1))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try! render(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
    try! render(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
}
