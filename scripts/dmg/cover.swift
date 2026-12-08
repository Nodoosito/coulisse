// Draws the 1280×720 cover used on Gumroad: scripts/dmg/cover.swift Coulisse.app out.png
import AppKit
let app = CommandLine.arguments[1], out = CommandLine.arguments[2]
let W: CGFloat = 1280, H: CGFloat = 720
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGradient(colors: [NSColor(srgbRed: 0.16, green: 0.06, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.36, green: 0.13, blue: 0.71, alpha: 1)])!
  .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -35)
// A menu bar strip at the top, with a few dots standing for icons.
NSColor(white: 1, alpha: 0.12).setFill()
NSBezierPath(rect: NSRect(x: 0, y: H - 44, width: W, height: 44)).fill()
NSColor(white: 1, alpha: 0.75).setFill()
for i in 0..<6 { NSBezierPath(roundedRect: NSRect(x: W - 60 - CGFloat(i) * 38, y: H - 30, width: 18, height: 16), xRadius: 4, yRadius: 4).fill() }
let icon = NSImage(contentsOfFile: app + "/Contents/Resources/AppIcon.icns")!
icon.size = NSSize(width: 360, height: 360)
icon.draw(in: NSRect(x: 110, y: (H - 44 - 360) / 2, width: 360, height: 360))
func text(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ y: CGFloat, _ a: CGFloat) {
  let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: NSColor(white: 1, alpha: a)]
  (s as NSString).draw(at: NSPoint(x: 540, y: y), withAttributes: attrs)
}
text("Coulisse", 96, .bold, 400, 1)
text("Rangez la barre des menus de votre Mac.", 34, .medium, 340, 0.95)
text("Tidy your Mac's menu bar.", 28, .regular, 296, 0.7)
text("Gratuit · prix libre · open source · macOS 27", 24, .medium, 200, 0.85)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
