import AppKit
let scale: CGFloat = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2])!) : 1
let W: CGFloat = 600, H: CGFloat = 380
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W*scale), pixelsHigh: Int(H*scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let g = NSGradient(colors: [NSColor(srgbRed: 0.97, green: 0.96, blue: 0.99, alpha: 1), NSColor(srgbRed: 0.91, green: 0.89, blue: 0.97, alpha: 1)])!
g.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)
// arrow between icons (icons centred at x=160 and x=440, y from top 175)
let y = H - 175
let p = NSBezierPath()
p.move(to: NSPoint(x: 245, y: y)); p.line(to: NSPoint(x: 345, y: y))
p.move(to: NSPoint(x: 330, y: y + 13)); p.line(to: NSPoint(x: 347, y: y)); p.line(to: NSPoint(x: 330, y: y - 13))
p.lineWidth = 5; p.lineCapStyle = .round; p.lineJoinStyle = .round
NSColor(srgbRed: 0.36, green: 0.13, blue: 0.71, alpha: 0.85).setStroke(); p.stroke()
func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ yTop: CGFloat, _ alpha: CGFloat) {
  let para = NSMutableParagraphStyle(); para.alignment = .center
  let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(srgbRed: 0.17, green: 0.10, blue: 0.30, alpha: alpha), .paragraphStyle: para]
  (s as NSString).draw(in: NSRect(x: 0, y: H - yTop - size * 1.4, width: W, height: size * 1.5), withAttributes: a)
}
text("Glissez Coulisse dans Applications", 17, .semibold, 290, 0.9)
text("Drag Coulisse to Applications", 13, .regular, 316, 0.6)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
