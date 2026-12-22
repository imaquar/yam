import AppKit

let directory = URL(fileURLWithPath: "build/YAM.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
    NSGradient(
      starting: NSColor(srgbRed: 0.22, green: 0.79, blue: 1, alpha: 1),
      ending: NSColor(srgbRed: 0.17, green: 0.26, blue: 0.93, alpha: 1))!.draw(in: tile, angle: -75)
    NSColor.white.setStroke()
    let envelope = NSBezierPath(
      roundedRect: NSRect(x: 228, y: 313, width: 568, height: 398), xRadius: 68, yRadius: 68)
    envelope.lineWidth = 44
    envelope.stroke()
    let y = NSBezierPath()
    y.move(to: NSPoint(x: 248, y: 668))
    y.line(to: NSPoint(x: 512, y: 474))
    y.line(to: NSPoint(x: 776, y: 668))
    y.move(to: NSPoint(x: 512, y: 474))
    y.line(to: NSPoint(x: 512, y: 314))
    y.lineWidth = 44
    y.lineJoinStyle = .round
    y.stroke()
    ctx.flushGraphics()
    NSGraphicsContext.current = nil
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: directory.appendingPathComponent(name))
  }
}
