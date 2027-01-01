import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = points * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let f = CGFloat(n) / 512
    NSGraphicsContext.current!.cgContext.scaleBy(x: f, y: f)
    let square = NSBezierPath(
      roundedRect: NSRect(x: 40, y: 40, width: 432, height: 432), xRadius: 98, yRadius: 98)
    NSGradient(starting: NSColor(calibratedWhite: 0.96, alpha: 1), ending: .white)?.draw(
      in: square, angle: 90)
    let stroke = NSBezierPath()
    stroke.move(to: NSPoint(x: 133, y: 246))
    stroke.line(to: NSPoint(x: 223, y: 158))
    stroke.line(to: NSPoint(x: 380, y: 340))
    stroke.lineWidth = 72
    stroke.lineCapStyle = .round
    stroke.lineJoinStyle = .round
    NSColor.systemBlue.setStroke()
    stroke.stroke()
    let upper = NSBezierPath()
    upper.move(to: NSPoint(x: 314, y: 264))
    upper.line(to: NSPoint(x: 380, y: 340))
    upper.lineWidth = 72
    upper.lineCapStyle = .round
    NSColor(calibratedRed: 0.53, green: 0.37, blue: 0.99, alpha: 1).setStroke()
    upper.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
  }
}
