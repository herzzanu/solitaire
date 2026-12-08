import Cocoa

// Renders the app icon (1024 px PNG) using the game's own card art.
// Usage: makeicon out.png [preview.png [cardsDir]]
let out = CommandLine.arguments[1]
if CommandLine.arguments.count > 3 { CardArt.imageDirectory = URL(fileURLWithPath: CommandLine.arguments[3]) }

let icon = CardArt.render(scale: 1, size: CGSize(width: 1024, height: 1024)) { ctx in
    let bg = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: bg, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: NSColor(white: 0, alpha: 0.35).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(BoardView.feltColor.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    func card(_ draw: (CGContext) -> Void, x: CGFloat, y: CGFloat, angle: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: angle)
        ctx.scaleBy(x: 3.9, y: 3.9)
        ctx.translateBy(x: -50, y: -70)
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: NSColor(white: 0, alpha: 0.4).cgColor)
        draw(ctx)
        ctx.restoreGState()
    }
    card({ CardArt.drawBack($0) }, x: 420, y: 530, angle: -0.22)
    card({ CardArt.drawFace(0, $0) }, x: 600, y: 500, angle: 0.14)   // ace of spades
}

let rep = NSBitmapImageRep(cgImage: icon)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))

// Optional: a preview sheet of every card face + back, for checking the art.
if CommandLine.arguments.count > 2 {
    let sheet = CardArt.render(scale: 2, size: CGSize(width: 13 * 106 + 6, height: 5 * 151 + 6)) { ctx in
        ctx.setFillColor(BoardView.feltColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 13 * 106 + 6, height: 5 * 151 + 6))
        for c in 0..<53 {
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(c % 13) * 106 + 6, y: CGFloat(c / 13) * 151 + 6)
            if c < 52 { CardArt.drawFace(c, ctx) } else { CardArt.drawBack(ctx) }
            ctx.restoreGState()
        }
    }
    try! NSBitmapImageRep(cgImage: sheet).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
