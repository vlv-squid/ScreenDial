import AppKit

for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let n = size * factor
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(n) / 1024)
    t.concat()
    func shape(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat) -> NSBezierPath {
      NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    NSGradient(colors: [
      .init(srgbRed: 0.18, green: 0.85, blue: 0.94, alpha: 1), .systemBlue, .systemIndigo,
    ])!.draw(in: shape(92, 92, 840, 840, 190), angle: -60)
    NSColor.white.set()
    shape(390, 244, 244, 45, 22).fill()
    shape(483, 267, 58, 85, 10).fill()
    let rim = shape(218, 363, 588, 387, 60)
    rim.lineWidth = 47
    rim.stroke()
    shape(312, 538, 400, 36, 18).fill()
    let dial = shape(502, 490, 132, 132, 66)
    NSColor.systemBlue.set()
    dial.lineWidth = 24
    dial.stroke()
    NSColor.white.set()
    dial.fill()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(
        fileURLWithPath: CommandLine.arguments[1] + "/icon_\(size)x\(size)"
          + (factor == 2 ? "@2x" : "") + ".png"))
  }
}
