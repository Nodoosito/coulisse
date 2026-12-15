// Draws the four 2880×1800 product visuals for nodoo.studio/applications/coulisse/.
// Usage: swift scripts/dmg/visuals.swift <shots dir> <app icon .icns> <out dir> [fr|en]
// fr (default) for the French site, en for Gumroad and promotion: take the shots with the app in that language
// (open -a Coulisse.app --args -AppleLanguages '(en)').
// The shots are 2x snapshots taken with the Debug build: scripts/hb-cmd snapshot settings|icon-window --out …
import AppKit

let args = CommandLine.arguments
let english = args.count > 4 && args[4] == "en"
let shots = URL(fileURLWithPath: args[1]), iconPath = args[2], outDir = URL(fileURLWithPath: args[3])
let W: CGFloat = 1440, H: CGFloat = 900, scale: CGFloat = 2

let gold = NSColor(srgbRed: 0.89, green: 0.66, blue: 0.18, alpha: 1)
let ink = NSColor(srgbRed: 0.96, green: 0.94, blue: 0.85, alpha: 1)
let soft = NSColor(srgbRed: 0.80, green: 0.75, blue: 0.85, alpha: 1)

struct Shot { let file: String; let crop: NSRect?; let zoom: CGFloat; let origin: NSPoint } // origin: top-left, points
struct Visual { let name: String; let title: [(String, Bool)]; let subtitle: String; let shots: [Shot] }

func image(_ file: String) -> NSBitmapImageRep {
    NSBitmapImageRep(data: try! Data(contentsOf: shots.appendingPathComponent(file)))!
}

func draw(_ shot: Shot) {
    let rep = image(shot.file)
    let full = NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)
    let crop = shot.crop ?? full // pixels, origin top-left
    let size = NSSize(width: crop.width / 2 * shot.zoom, height: crop.height / 2 * shot.zoom)
    let rect = NSRect(x: shot.origin.x, y: H - shot.origin.y - size.height, width: size.width, height: size.height)
    let radius: CGFloat = 12 * shot.zoom
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
    shadow.shadowBlurRadius = 40
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    shadow.set()
    NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let cg = rep.cgImage!.cropping(to: CGRect(x: crop.minX, y: crop.minY, width: crop.width, height: crop.height))!
    NSGraphicsContext.current!.cgContext.interpolationQuality = .high
    NSGraphicsContext.current!.cgContext.draw(cg, in: rect)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 1
    path.stroke()
}

func text(_ s: NSAttributedString, at p: NSPoint, width: CGFloat) -> CGFloat {
    let r = s.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin])
    s.draw(with: NSRect(x: p.x, y: H - p.y - ceil(r.height), width: width, height: ceil(r.height)), options: [.usesLineFragmentOrigin])
    return ceil(r.height)
}

func render(_ v: Visual) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(colors: [NSColor(srgbRed: 0.11, green: 0.04, blue: 0.20, alpha: 1), NSColor(srgbRed: 0.05, green: 0.02, blue: 0.09, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -60)
    // Warm stage light, top left, as in the icon.
    NSGradient(colors: [gold.withAlphaComponent(0.22), gold.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 160, y: H - 60), radius: 0, toCenter: NSPoint(x: 160, y: H - 60), radius: 620, options: [])
    // Text column.
    let icon = NSImage(contentsOfFile: iconPath)!
    icon.draw(in: NSRect(x: 52, y: H - 210 - 104, width: 104, height: 104))
    let word = NSAttributedString(string: "COULISSE", attributes: [.font: NSFont.systemFont(ofSize: 26, weight: .bold), .foregroundColor: ink, .kern: 5])
    _ = text(word, at: NSPoint(x: 160, y: 247), width: 400)
    let title = NSMutableAttributedString()
    for (part, accent) in v.title {
        title.append(NSAttributedString(string: part, attributes: [.font: NSFont.systemFont(ofSize: 54, weight: .bold), .foregroundColor: accent ? gold : ink]))
    }
    let para = NSMutableParagraphStyle(); para.lineHeightMultiple = 0.98
    title.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: title.length))
    let th = text(title, at: NSPoint(x: 64, y: 340), width: 470)
    let sub = NSAttributedString(string: v.subtitle, attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .regular), .foregroundColor: soft])
    let sh = text(sub, at: NSPoint(x: 64, y: 340 + th + 26), width: 450)
    NSGradient(colors: [gold, NSColor(srgbRed: 0.78, green: 0.16, blue: 0.25, alpha: 1)])!
        .draw(in: NSRect(x: 64, y: H - (340 + th + 26 + sh + 34) - 4, width: 90, height: 4), angle: 0)
    for shot in v.shots { draw(shot) }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(v.name))
}

let french = [
    Visual(name: "ecran-1.png", title: [("Votre barre des menus, ", false), ("enfin rangée.", true)],
           subtitle: "Ce qui ne sert pas passe en coulisse, et revient d’un clic. Même sous l’encoche.",
           shots: [Shot(file: "general.png", crop: NSRect(x: 0, y: 0, width: 1280, height: 528), zoom: 1.25, origin: NSPoint(x: 590, y: 150)),
                   Shot(file: "fenetre2x.png", crop: nil, zoom: 1.45, origin: NSPoint(x: 820, y: 545))]),
    Visual(name: "ecran-2.png", title: [("Des icônes qui reviennent ", false), ("au bon moment.", true)],
           subtitle: "Profils selon l’écran ou la batterie, règles par app, et des suggestions d’après vos clics.",
           shots: [Shot(file: "icones2x.png", crop: NSRect(x: 0, y: 0, width: 1280, height: 1036), zoom: 1.25, origin: NSPoint(x: 590, y: 126))]),
    Visual(name: "ecran-3.png", title: [("Une barre ", false), ("à vos couleurs.", true)],
           subtitle: "Cinq styles pour l’icône Coulisse, l’espacement des icônes et une teinte derrière la barre.",
           shots: [Shot(file: "appearance.png", crop: nil, zoom: 1.25, origin: NSPoint(x: 590, y: 190))]),
    Visual(name: "ecran-4.png", title: [("Réglée ", false), ("à votre façon.", true)],
           subtitle: "Masquage automatique de 2 s à 5 min, raccourcis clavier et recherche dans toutes les icônes.",
           shots: [Shot(file: "general.png", crop: NSRect(x: 0, y: 536, width: 1280, height: 904), zoom: 1.25, origin: NSPoint(x: 590, y: 171))]),
]
let englishVisuals = [
    Visual(name: "ecran-1.png", title: [("Your menu bar, ", false), ("finally tidy.", true)],
           subtitle: "What you don’t need goes backstage, and comes back in one click. Even under the notch.",
           // The English icon window is wider: smaller zoom so it stays inside the canvas.
           shots: [french[0].shots[0], Shot(file: "fenetre2x.png", crop: nil, zoom: 1.3, origin: NSPoint(x: 764, y: 545))]),
    Visual(name: "ecran-2.png", title: [("Icons that come back ", false), ("right when you need them.", true)],
           subtitle: "Profiles for your display or battery, per-app rules, and suggestions based on your clicks.",
           shots: french[1].shots),
    Visual(name: "ecran-3.png", title: [("A menu bar ", false), ("in your colors.", true)],
           subtitle: "Five styles for the Coulisse icon, icon spacing, and a tint behind the bar.",
           shots: french[2].shots),
    Visual(name: "ecran-4.png", title: [("Set up ", false), ("your way.", true)],
           subtitle: "Auto-hide from 2 s to 5 min, keyboard shortcuts, and search across every icon.",
           shots: french[3].shots),
]
let visuals = english ? englishVisuals : french
for v in visuals { render(v) }
print("ok")
