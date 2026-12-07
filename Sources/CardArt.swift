import Cocoa

/// Draws cards with Core Graphics at the exact pixel size needed (crisp at any window size).
/// Faces come from bundled PNGs; back and empty slots are drawn here. Top-left origin.
final class CardArt {
    static let size = CGSize(width: 100, height: 145.2)    // matches the 500 x 726 card images
    static let design = CGSize(width: 100, height: 140)
    static let cornerRadius: CGFloat = 3.5
    static let red = NSColor(calibratedRed: 0.80, green: 0.06, blue: 0.12, alpha: 1)
    static let black = NSColor(calibratedWhite: 0.07, alpha: 1)
    static let rankNames = ["", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]

    private(set) var pixelScale: CGFloat = 0
    private(set) var faces: [CGImage] = []
    private(set) var back: CGImage?
    private(set) var slot: CGImage?
    private(set) var recycle: CGImage?
    private(set) var noRecycle: CGImage?

    /// Re-renders when the pixel scale changes. Returns true if images changed.
    @discardableResult
    func prepare(pixelScale s: CGFloat) -> Bool {
        let s = max(0.5, (s * 4).rounded() / 4)   // quantise to avoid needless re-renders
        guard s != pixelScale else { return false }
        pixelScale = s
        faces = (0..<52).map { c in CardArt.render(scale: s) { CardArt.drawFace(c, $0) } }
        back = CardArt.render(scale: s) { CardArt.drawBack($0) }
        slot = CardArt.render(scale: s) { CardArt.drawSlot($0, mark: 0) }
        recycle = CardArt.render(scale: s) { CardArt.drawSlot($0, mark: 1) }
        noRecycle = CardArt.render(scale: s) { CardArt.drawSlot($0, mark: 2) }
        return true
    }

    static func render(scale: CGFloat, size: CGSize = CardArt.size, _ draw: (CGContext) -> Void) -> CGImage {
        let w = max(1, Int((size.width * scale).rounded()))
        let h = max(1, Int((size.height * scale).rounded()))
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(w) / size.width, y: -CGFloat(h) / size.height)
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(ctx)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    // MARK: Suit shapes (unit square, y down)

    static func suitPath(_ suit: Int, in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        func heart(_ map: (CGFloat, CGFloat) -> CGPoint) {
            p.move(to: map(0.5, 1.0))
            p.addCurve(to: map(0.0, 0.33), control1: map(0.36, 0.86), control2: map(0.0, 0.62))
            p.addCurve(to: map(0.27, 0.02), control1: map(0.0, 0.14), control2: map(0.13, 0.02))
            p.addCurve(to: map(0.5, 0.18), control1: map(0.39, 0.02), control2: map(0.47, 0.09))
            p.addCurve(to: map(0.73, 0.02), control1: map(0.53, 0.09), control2: map(0.61, 0.02))
            p.addCurve(to: map(1.0, 0.33), control1: map(0.87, 0.02), control2: map(1.0, 0.14))
            p.addCurve(to: map(0.5, 1.0), control1: map(1.0, 0.62), control2: map(0.64, 0.86))
            p.closeSubpath()
        }
        func stem(from y0: CGFloat) {
            p.move(to: pt(0.5, y0))
            p.addQuadCurve(to: pt(0.26, 1.0), control: pt(0.47, 0.9))
            p.addLine(to: pt(0.74, 1.0))
            p.addQuadCurve(to: pt(0.5, y0), control: pt(0.53, 0.9))
            p.closeSubpath()
        }
        switch suit {
        case 1: // hearts
            heart(pt)
        case 2: // diamonds
            p.move(to: pt(0.5, 0))
            p.addQuadCurve(to: pt(0.9, 0.5), control: pt(0.68, 0.27))
            p.addQuadCurve(to: pt(0.5, 1), control: pt(0.68, 0.73))
            p.addQuadCurve(to: pt(0.1, 0.5), control: pt(0.32, 0.73))
            p.addQuadCurve(to: pt(0.5, 0), control: pt(0.32, 0.27))
            p.closeSubpath()
        case 0: // spades: upside-down heart + stem
            heart { x, y in pt(x, 0.8 * (1 - y)) }
            stem(from: 0.55)
        default: // clubs
            let rr: CGFloat = 0.225
            for (cx, cy) in [(0.5, 0.25), (0.26, 0.6), (0.74, 0.6)] as [(CGFloat, CGFloat)] {
                p.addEllipse(in: CGRect(x: r.minX + (cx - rr) * r.width, y: r.minY + (cy - rr * 0.88) * r.height,
                                        width: 2 * rr * r.width, height: 2 * rr * 0.88 * r.height))
            }
            p.addEllipse(in: CGRect(x: r.minX + 0.38 * r.width, y: r.minY + 0.42 * r.height,
                                    width: 0.24 * r.width, height: 0.22 * r.height))
            stem(from: 0.58)
        }
        return p
    }

    static func fillSuit(_ suit: Int, center: CGPoint, height: CGFloat, flipped: Bool, _ ctx: CGContext) {
        let w = height * 0.86
        let r = CGRect(x: -w / 2, y: -height / 2, width: w, height: height)
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        if flipped { ctx.rotate(by: .pi) }
        ctx.addPath(suitPath(suit, in: r))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: Card face

    static let pips: [Int: [(CGFloat, CGFloat)]] = [
        2: [(1, 0), (1, 6)],
        3: [(1, 0), (1, 3), (1, 6)],
        4: [(0, 0), (2, 0), (0, 6), (2, 6)],
        5: [(0, 0), (2, 0), (1, 3), (0, 6), (2, 6)],
        6: [(0, 0), (2, 0), (0, 3), (2, 3), (0, 6), (2, 6)],
        7: [(0, 0), (2, 0), (1, 1.5), (0, 3), (2, 3), (0, 6), (2, 6)],
        8: [(0, 0), (2, 0), (1, 1.5), (0, 3), (2, 3), (1, 4.5), (0, 6), (2, 6)],
        9: [(0, 0), (2, 0), (0, 2), (2, 2), (1, 3), (0, 4), (2, 4), (0, 6), (2, 6)],
        10: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2), (0, 4), (2, 4), (1, 5), (0, 6), (2, 6)],
    ]

    static func cardPath(inset: CGFloat = 0.5, radius: CGFloat = cornerRadius) -> CGPath {
        CGPath(roundedRect: CGRect(origin: .zero, size: design).insetBy(dx: inset, dy: inset),
               cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Our own drawings use a 100 x 140 design space, stretched to the real card size.
    private static func designSpace(_ ctx: CGContext) {
        ctx.scaleBy(x: 1, y: size.height / design.height)
    }

    // MARK: Face images ("Vector Playing Cards" by Byron Knoll, CC0)

    /// Folder holding the card PNGs. Defaults to the app bundle's Resources/cards.
    static var imageDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("cards")

    static func imageName(_ card: Int) -> String {
        let suits = ["spades", "hearts", "diamonds", "clubs"]
        let ranks = ["", "ace", "2", "3", "4", "5", "6", "7", "8", "9", "10", "jack", "queen", "king"]
        return "\(ranks[Cards.rank(card)])_of_\(suits[Cards.suit(card)]).png"
    }

    /// Decoded on demand (only when the card size changes) rather than cached,
    /// so the full-size images don't sit in memory.
    static func sourceImage(_ card: Int) -> CGImage? {
        guard let dir = imageDirectory,
              let src = CGImageSourceCreateWithURL(dir.appendingPathComponent(imageName(card)) as CFURL, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func drawFace(_ card: Int, _ ctx: CGContext) {
        if let img = sourceImage(card) {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(img, in: CGRect(origin: .zero, size: size))
            ctx.restoreGState()
            return
        }
        // Fallback: draw the card ourselves.
        ctx.saveGState()
        defer { ctx.restoreGState() }
        designSpace(ctx)
        let suit = Cards.suit(card), rank = Cards.rank(card)
        let color = Cards.isRed(card) ? red : black

        ctx.addPath(cardPath())
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.addPath(cardPath())
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.42, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()

        ctx.setFillColor(color.cgColor)
        drawIndex(rank, suit, color, ctx)
        ctx.saveGState()
        ctx.translateBy(x: size.width, y: size.height)
        ctx.rotate(by: .pi)
        drawIndex(rank, suit, color, ctx)
        ctx.restoreGState()

        ctx.setFillColor(color.cgColor)
        switch rank {
        case 1:
            fillSuit(suit, center: CGPoint(x: 50, y: 70), height: suit == 0 ? 52 : 44, flipped: false, ctx)
        case 2...10:
            let xs: [CGFloat] = [31, 50, 69], top: CGFloat = 24, step: CGFloat = 92 / 6
            for (cx, cy) in pips[rank]! {
                let y = top + cy * step
                fillSuit(suit, center: CGPoint(x: xs[Int(cx)], y: y), height: 21, flipped: cy > 3, ctx)
            }
        default:
            drawCourt(rank, suit, color, ctx)
        }
    }

    static func font(_ size: CGFloat) -> NSFont {
        NSFont(name: "TimesNewRomanPS-BoldMT", size: size) ?? NSFont(name: "Georgia-Bold", size: size) ?? NSFont.boldSystemFont(ofSize: size)
    }

    static func drawIndex(_ rank: Int, _ suit: Int, _ color: NSColor, _ ctx: CGContext) {
        let ten = rank == 10
        let s = NSAttributedString(string: rankNames[rank], attributes: [
            .font: font(ten ? 16 : 18), .foregroundColor: color, .kern: ten ? -1.2 : 0,
        ])
        let sz = s.size()
        s.draw(at: CGPoint(x: 11.5 - sz.width / 2 + (ten ? 0.6 : 0), y: 3))
        ctx.setFillColor(color.cgColor)
        fillSuit(suit, center: CGPoint(x: 11.5, y: 33.5), height: 12, flipped: false, ctx)
    }

    static func drawCourt(_ rank: Int, _ suit: Int, _ color: NSColor, _ ctx: CGContext) {
        let frame = CGRect(x: 23, y: 18, width: 54, height: 104)
        let tint = Cards.isRed(suit * 13)
            ? NSColor(calibratedRed: 0.99, green: 0.93, blue: 0.86, alpha: 1)
            : NSColor(calibratedRed: 0.90, green: 0.93, blue: 0.98, alpha: 1)
        let gold = NSColor(calibratedRed: 0.80, green: 0.62, blue: 0.20, alpha: 1)

        ctx.setFillColor(tint.cgColor)
        ctx.fill(frame)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.2)
        ctx.stroke(frame)
        ctx.setStrokeColor(gold.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(frame.insetBy(dx: 3, dy: 3))

        // diagonal divider, like a double-headed court card
        ctx.setStrokeColor(color.withAlphaComponent(0.25).cgColor)
        ctx.setLineWidth(0.8)
        ctx.move(to: CGPoint(x: frame.minX + 3, y: frame.maxY - 3))
        ctx.addLine(to: CGPoint(x: frame.maxX - 3, y: frame.minY + 3))
        ctx.strokePath()

        ctx.setFillColor(color.cgColor)
        fillSuit(suit, center: CGPoint(x: frame.minX + 11, y: frame.minY + 13), height: 12, flipped: false, ctx)
        fillSuit(suit, center: CGPoint(x: frame.maxX - 11, y: frame.maxY - 13), height: 12, flipped: true, ctx)

        for flipped in [false, true] {
            ctx.saveGState()
            if flipped {
                ctx.translateBy(x: 100, y: 140)
                ctx.rotate(by: .pi)
            }
            let s = NSAttributedString(string: rankNames[rank], attributes: [
                .font: font(28), .foregroundColor: color,
            ])
            let sz = s.size()
            s.draw(at: CGPoint(x: 50 - sz.width / 2 - 4, y: 66 - sz.height - 4))
            ctx.restoreGState()
        }
    }

    // MARK: Back & slots

    /// Retro dotted-weave back (our own design, in the spirit of classic card backs).
    static func drawBack(_ ctx: CGContext) {
        ctx.saveGState(); defer { ctx.restoreGState() }; designSpace(ctx)
        let navy = NSColor(calibratedRed: 0.09, green: 0.22, blue: 0.55, alpha: 1)
        let dot = NSColor(calibratedRed: 0.62, green: 0.75, blue: 0.98, alpha: 1)

        ctx.addPath(cardPath())
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.addPath(cardPath())
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.42, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()

        let inner = CGRect(origin: .zero, size: design).insetBy(dx: 5, dy: 5)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: inner, cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.clip()
        ctx.setFillColor(navy.cgColor)
        ctx.fill(inner)

        // staggered dot weave
        ctx.setFillColor(dot.cgColor)
        let step: CGFloat = 4.6, r: CGFloat = 1.05
        var row = 0
        var y = inner.minY + 2
        while y < inner.maxY {
            var x = inner.minX + 2 + (row % 2 == 0 ? 0 : step / 2)
            while x < inner.maxX {
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                x += step
            }
            y += step / 2
            row += 1
        }
        ctx.restoreGState()

        // double frame line
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.4)
        ctx.stroke(inner.insetBy(dx: 3.5, dy: 3.5))
        ctx.setStrokeColor(navy.cgColor)
        ctx.setLineWidth(0.8)
        ctx.stroke(inner.insetBy(dx: 5.5, dy: 5.5))
    }

    /// mark: 0 plain, 1 recycle ring, 2 cross (no more passes)
    static func drawSlot(_ ctx: CGContext, mark: Int) {
        ctx.saveGState(); defer { ctx.restoreGState() }; designSpace(ctx)
        let path = cardPath(inset: 1.5, radius: cornerRadius)
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.10).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.30).cgColor)
        ctx.setLineWidth(2)
        ctx.strokePath()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.45).cgColor)
        ctx.setLineWidth(6)
        if mark == 1 {
            ctx.addEllipse(in: CGRect(x: 28, y: 48, width: 44, height: 44))
            ctx.strokePath()
        } else if mark == 2 {
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 32, y: 52)); ctx.addLine(to: CGPoint(x: 68, y: 88))
            ctx.move(to: CGPoint(x: 68, y: 52)); ctx.addLine(to: CGPoint(x: 32, y: 88))
            ctx.strokePath()
        }
    }
}
