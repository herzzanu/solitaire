import Cocoa
import QuartzCore

/// The table: renders the game with one CALayer per card and handles all mouse input.
/// Layout is computed in "board units" (card = 100 x 140) and scaled to the view.
final class BoardView: NSView {
    static let cw: CGFloat = 100, ch: CGFloat = CardArt.size.height, gap: CGFloat = 18
    static let top: CGFloat = 16
    static let tabY: CGFloat = top + ch + 22
    static let boardWidth: CGFloat = 7 * cw + 8 * gap
    static let minBoardHeight: CGFloat = 620
    static let feltColor = NSColor(calibratedRed: 0.05, green: 0.47, blue: 0.20, alpha: 1)

    let game: Game
    var onChange: (() -> Void)?
    var onWin: (() -> Void)?
    var onNewGameKey: (() -> Void)?

    private let root = CALayer()
    private var cardLayers: [CALayer] = []
    private var slotLayers: [Pile: CALayer] = [:]
    private var frames = [CGRect](repeating: .zero, count: 52)
    private var zs = [CGFloat](repeating: 0, count: 52)
    private let art = CardArt()
    private var scale: CGFloat = 1
    private var originX: CGFloat = 0
    private var boardHeight: CGFloat = BoardView.minBoardHeight
    private var drag: Drag?
    private(set) var busy = false
    private var generation = 0
    private var arrangeToken = 0
    private var celebrating = false

    private struct Drag {
        let from: Pile
        let index: Int
        let cards: [Int]
        let start: CGPoint
        var moved = false
        var delta = CGPoint.zero
    }

    init(game: Game) {
        self.game = game
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 660))
        root.isGeometryFlipped = true
        root.backgroundColor = BoardView.feltColor.cgColor
        root.actions = ["sublayers": NSNull(), "bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer = root
        wantsLayer = true
        layerContentsRedrawPolicy = .never

        if #available(macOS 10.14, *) {
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.colors = [NSColor(calibratedRed: 0.10, green: 0.56, blue: 0.26, alpha: 1).cgColor,
                           BoardView.feltColor.cgColor]
            glow.startPoint = CGPoint(x: 0.5, y: 0.45)
            glow.endPoint = CGPoint(x: 1.15, y: 1.25)
            glow.zPosition = -10
            glow.actions = ["bounds": NSNull(), "position": NSNull()]
            root.addSublayer(glow)
            glowLayer = glow
        }

        var slots: [Pile] = [.stock]
        slots += (0..<4).map { Pile.foundation($0) }
        slots += (0..<7).map { Pile.tableau($0) }
        for p in slots {
            let l = CALayer()
            l.contentsGravity = .resize
            l.zPosition = 0
            l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            root.addSublayer(l)
            slotLayers[p] = l
        }
        for _ in 0..<52 {
            let l = CALayer()
            l.contentsGravity = .resize
            l.shadowColor = NSColor.black.cgColor
            l.shadowOpacity = 0.28
            l.shadowRadius = 1.2
            l.shadowOffset = CGSize(width: 0, height: 1)
            l.actions = ["contents": NSNull(), "zPosition": NSNull(), "shadowPath": NSNull()]
            root.addSublayer(l)
            cardLayers.append(l)
        }
    }

    private var glowLayer: CALayer?

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Geometry

    private func updateGeometry() {
        let w = max(bounds.width, 1), h = max(bounds.height, 1)
        scale = max(0.25, min(w / BoardView.boardWidth, h / BoardView.minBoardHeight))
        originX = ((w - BoardView.boardWidth * scale) / 2).rounded()
        boardHeight = h / scale
        if art.pixelScale == 0 { art.prepare(pixelScale: pixelScale) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glowLayer?.frame = bounds
        CATransaction.commit()
    }

    private var pixelScale: CGFloat { scale * (window?.backingScaleFactor ?? 2) }

    /// Re-render card images once the size has settled (resizes, full screen, zoom).
    /// Until then the existing images are simply stretched.
    private func scheduleArtRender() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(renderArt), object: nil)
        perform(#selector(renderArt), with: nil, afterDelay: 0.3)
    }

    @objc private func renderArt() {
        guard art.prepare(pixelScale: pixelScale) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateSlots()
        for c in 0..<52 { cardLayers[c].contents = celebrating ? face(c) : image(c) }
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateGeometry()
        if !inLiveResize { scheduleArtRender() }
        refresh()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        scheduleArtRender()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        root.contentsScale = window?.backingScaleFactor ?? 2
        updateGeometry()
        renderArt()
        refresh()
    }

    /// Redraw everything in place (no animation).
    func refresh() {
        drag = nil
        if celebrating { placeRing(animated: false) } else { arrange(animated: false) }
    }

    private func toView(_ r: CGRect) -> CGRect {
        CGRect(x: originX + r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
    }

    private func boardPoint(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: (p.x - originX) / scale, y: p.y / scale)
    }

    private func slotRect(_ p: Pile) -> CGRect {
        let cw = BoardView.cw, g = BoardView.gap, ch = BoardView.ch
        switch p {
        case .stock: return CGRect(x: g, y: BoardView.top, width: cw, height: ch)
        case .waste: return CGRect(x: 2 * g + cw, y: BoardView.top, width: cw, height: ch)
        case .foundation(let i): return CGRect(x: g + CGFloat(3 + i) * (cw + g), y: BoardView.top, width: cw, height: ch)
        case .tableau(let i): return CGRect(x: g + CGFloat(i) * (cw + g), y: BoardView.tabY, width: cw, height: ch)
        }
    }

    private func computeLayout() {
        let b = game.board
        var z: CGFloat = 1

        let s = slotRect(.stock)
        for (k, c) in b.stock.enumerated() {
            let d = CGFloat(k / 8)
            frames[c] = s.offsetBy(dx: d * 1.5, dy: d * 1)
            zs[c] = z; z += 1
        }

        let w = slotRect(.waste)
        let n = b.waste.count
        let fan = game.settings.drawThree ? min(max(b.wasteFan, 1), n) : min(1, n)
        for (k, c) in b.waste.enumerated() {
            let i = k - (n - fan)
            frames[c] = w.offsetBy(dx: i > 0 ? CGFloat(i) * 20 : 0, dy: 0)
            zs[c] = z; z += 1
        }

        for f in 0..<4 {
            for c in b.foundations[f] {
                frames[c] = slotRect(.foundation(f))
                zs[c] = z; z += 1
            }
        }

        let avail = boardHeight - BoardView.tabY - 10
        for t in 0..<7 {
            let col = b.tableau[t]
            let down = CGFloat(col.filter { !b.faceUp[$0] }.count)
            let up = CGFloat(col.count) - down
            var offDown: CGFloat = 9, offUp: CGFloat = 31
            if up > 1 {
                let need = BoardView.ch + down * offDown + (up - 1) * offUp
                if need > avail { offUp = max(12, (avail - BoardView.ch - down * offDown) / (up - 1)) }
                if offUp == 12 && down > 0 { offDown = 5 }
            }
            var r = slotRect(.tableau(t))
            for c in col {
                frames[c] = r
                zs[c] = z; z += 1
                r.origin.y += b.faceUp[c] ? offUp : offDown
            }
        }
    }

    private func place(_ l: CALayer, _ r: CGRect) {
        l.bounds = CGRect(origin: .zero, size: r.size)
        l.position = CGPoint(x: r.midX, y: r.midY)
        l.setAffineTransform(.identity)
        l.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: r.size),
                              cornerWidth: CardArt.cornerRadius * scale, cornerHeight: CardArt.cornerRadius * scale, transform: nil)
    }

    private func face(_ c: Int) -> CGImage? {
        c < art.faces.count ? art.faces[c] : nil
    }

    private func image(_ c: Int) -> CGImage? {
        game.board.faceUp[c] ? face(c) : art.back
    }

    private func updateSlots() {
        for (p, l) in slotLayers {
            place(l, toView(slotRect(p)))
            l.shadowPath = nil
            if case .stock = p, game.board.stock.isEmpty {
                l.contents = game.canRecycle ? art.recycle : (game.board.waste.isEmpty ? art.slot : art.noRecycle)
            } else {
                l.contents = art.slot
            }
        }
    }

    /// Move every card layer to where the model says it belongs.
    func arrange(animated: Bool, duration: CFTimeInterval = 0.17) {
        clearHint()
        computeLayout()
        arrangeToken += 1
        let token = arrangeToken
        var moving: [Int] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateSlots()
        for c in 0..<52 {
            let l = cardLayers[c]
            l.contents = image(c)
            let target = toView(frames[c])
            let isMoved = abs(l.position.x - target.midX) > 0.5 || abs(l.position.y - target.midY) > 0.5
                || l.bounds.size != target.size || !CGAffineTransformIsIdentity(l.affineTransform())
            if animated && isMoved {
                moving.append(c)
                l.zPosition = 1000 + zs[c]
            } else {
                l.zPosition = zs[c]
                place(l, target)
            }
        }
        CATransaction.commit()

        guard !moving.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        CATransaction.setCompletionBlock { [weak self] in
            guard let self = self, token == self.arrangeToken else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for c in moving { self.cardLayers[c].zPosition = self.zs[c] }
            CATransaction.commit()
        }
        for c in moving { place(cardLayers[c], toView(frames[c])) }
        CATransaction.commit()
    }

    // MARK: Game flow

    /// Show a freshly dealt game with the deal animation.
    func showNewDeal() {
        generation += 1
        celebrating = false
        drag = nil
        busy = true
        let gen = generation
        computeLayout()
        arrangeToken += 1

        let order: [Int] = (0..<7).flatMap { row in (row..<7).map { game.board.tableau[$0][row] } }
        let stockRect = toView(slotRect(.stock))

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateSlots()
        for c in 0..<52 {
            let l = cardLayers[c]
            l.contents = art.back
            if let k = order.firstIndex(of: c) {
                place(l, stockRect.offsetBy(dx: 4.5 * scale, dy: 3 * scale))
                l.zPosition = 500 + CGFloat(order.count - k)
            } else {
                place(l, toView(frames[c]))
                l.zPosition = zs[c]
            }
        }
        CATransaction.commit()

        let stagger = 0.045
        for (k, c) in order.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(k) * stagger) { [weak self] in
                guard let self = self, gen == self.generation else { return }
                let l = self.cardLayers[c]
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                l.zPosition = 1000 + CGFloat(k)
                CATransaction.commit()
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.22)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
                CATransaction.setCompletionBlock {
                    guard gen == self.generation else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    l.contents = self.image(c)
                    CATransaction.commit()
                }
                self.place(l, self.toView(self.frames[c]))
                CATransaction.commit()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(order.count) * stagger + 0.3) { [weak self] in
            guard let self = self, gen == self.generation else { return }
            self.busy = false
            self.arrange(animated: false)
        }
    }

    /// Show a restored game without animation.
    func showRestored() {
        generation += 1
        busy = false
        celebrating = false
        arrange(animated: false)
    }

    func undo() {
        guard !busy, drag == nil, game.undo() else { return }
        arrange(animated: true)
        onChange?()
    }

    private func changed() {
        arrange(animated: true)
        onChange?()
        if game.won {
            celebrate()
        } else if game.canAutoFinish {
            runAutoplay()
        }
    }

    /// Send every playable card to the foundations, one at a time.
    func runAutoplay() {
        guard !busy, drag == nil, !game.won else { return }
        busy = true
        let gen = generation
        func step() {
            guard gen == generation else { return }
            if let m = game.nextAutoMove(), game.move(from: m.from, index: m.index, to: m.to) {
                arrange(animated: true, duration: 0.16)
                onChange?()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { step() }
            } else {
                busy = false
                if game.won { celebrate() }
            }
        }
        step()
    }

    // MARK: Win celebration (cards sweep into a fan ring)

    private func ringOrder() -> [Int] {
        var order: [Int] = []
        for r in 0..<13 { for f in 0..<4 where r < game.board.foundations[f].count { order.append(game.board.foundations[f][12 - r]) } }
        return order
    }

    private func ringPose(_ k: Int, of n: Int) -> (CGPoint, CGFloat) {
        let cx = bounds.midX, cy = bounds.midY
        let radius = min(bounds.width, bounds.height) * 0.30
        let a = -CGFloat.pi / 2 + 2 * .pi * CGFloat(k) / CGFloat(max(n, 1))
        return (CGPoint(x: cx + radius * cos(a), y: cy + radius * sin(a)), a + .pi / 2)
    }

    private func placeRing(animated: Bool) {
        let order = ringOrder()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateSlots()
        for (k, c) in order.enumerated() {
            let l = cardLayers[c]
            let (pos, angle) = ringPose(k, of: order.count)
            l.contents = face(c)
            l.bounds = CGRect(x: 0, y: 0, width: BoardView.cw * scale, height: BoardView.ch * scale)
            l.shadowPath = CGPath(roundedRect: l.bounds, cornerWidth: CardArt.cornerRadius * scale, cornerHeight: CardArt.cornerRadius * scale, transform: nil)
            l.position = pos
            l.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            l.zPosition = 2000 + CGFloat(k)
        }
        CATransaction.commit()
    }

    private func celebrate() {
        guard !celebrating else { return }
        celebrating = true
        busy = true
        let gen = generation
        let order = ringOrder()
        let stagger = 0.035
        for (k, c) in order.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 + Double(k) * stagger) { [weak self] in
                guard let self = self, gen == self.generation else { return }
                let l = self.cardLayers[c]
                let (pos, angle) = self.ringPose(k, of: order.count)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                l.zPosition = 2000 + CGFloat(k)
                CATransaction.commit()
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.55)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
                l.position = pos
                l.setAffineTransform(CGAffineTransform(rotationAngle: angle))
                CATransaction.commit()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 + Double(order.count) * stagger + 0.7) { [weak self] in
            guard let self = self, gen == self.generation else { return }
            self.onWin?()
        }
    }

    // MARK: Hint highlight

    private var hintLayers: [CALayer] = []

    /// Briefly flash the suggested card(s) and where they go.
    func showHint(_ hint: Game.Hint) {
        guard drag == nil else { return }
        clearHint()
        computeLayout()
        var rects: [CGRect] = []
        switch hint {
        case .move(let from, let index, let to):
            let c = game.cards(in: from)
            guard index < c.count else { return }
            rects.append(frames[c[index]].union(frames[c[c.count - 1]]))
            rects.append(game.cards(in: to).last.map { frames[$0] } ?? slotRect(to))
        case .draw:
            rects.append(game.board.stock.last.map { frames[$0] } ?? slotRect(.stock))
        case .none:
            return
        }
        let glow = NSColor(calibratedRed: 1.0, green: 0.85, blue: 0.1, alpha: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for r in rects {
            let l = CALayer()
            l.frame = toView(r).insetBy(dx: -3, dy: -3)
            l.cornerRadius = CardArt.cornerRadius * scale + 3
            l.borderWidth = 3
            l.borderColor = glow.cgColor
            l.backgroundColor = glow.withAlphaComponent(0.22).cgColor
            l.zPosition = 9000
            l.opacity = 0
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 1, 1, 0.2, 1, 1, 0]
            a.keyTimes = [0, 0.1, 0.35, 0.5, 0.65, 0.9, 1]
            a.duration = 1.8
            a.fillMode = .forwards
            a.isRemovedOnCompletion = false
            l.add(a, forKey: "flash")
            root.addSublayer(l)
            hintLayers.append(l)
        }
        CATransaction.commit()
        let layers = hintLayers
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
            layers.forEach { $0.removeFromSuperlayer() }
        }
    }

    private func clearHint() {
        hintLayers.forEach { $0.removeFromSuperlayer() }
        hintLayers = []
    }

    // MARK: Mouse

    private func topCard(at p: CGPoint) -> Int? {
        var best: Int?
        for c in 0..<52 where frames[c].contains(p) {
            if best == nil || zs[c] > zs[best!] { best = c }
        }
        return best
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        guard !busy, !game.won else { return }
        let p = boardPoint(e)
        guard let c = topCard(at: p), let loc = game.locate(c) else {
            if slotRect(.stock).contains(p), game.clickStock() { changed() }
            return
        }
        if case .stock = loc.pile {
            if game.clickStock() { changed() }
            return
        }
        if e.clickCount >= 2 {
            let pileCards = game.cards(in: loc.pile)
            if !loc.pile.isFoundation, loc.index == pileCards.count - 1, game.board.faceUp[c],
               let f = game.foundationTarget(for: c), game.move(from: loc.pile, index: loc.index, to: f) {
                changed()
            }
            return
        }
        guard game.canPick(from: loc.pile, index: loc.index) else { return }
        drag = Drag(from: loc.pile, index: loc.index, cards: Array(game.cards(in: loc.pile)[loc.index...]), start: p)
    }

    override func mouseDragged(with e: NSEvent) {
        guard var d = drag else { return }
        let p = boardPoint(e)
        d.delta = CGPoint(x: p.x - d.start.x, y: p.y - d.start.y)
        if !d.moved && hypot(d.delta.x, d.delta.y) < 3 / scale { return }
        d.moved = true
        drag = d
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (k, c) in d.cards.enumerated() {
            let l = cardLayers[c]
            let r = toView(frames[c].offsetBy(dx: d.delta.x, dy: d.delta.y))
            l.position = CGPoint(x: r.midX, y: r.midY)
            l.zPosition = 5000 + CGFloat(k)
        }
        CATransaction.commit()
    }

    override func mouseUp(with e: NSEvent) {
        guard let d = drag else { return }
        drag = nil
        guard d.moved else { return }
        if let target = dropTarget(for: d), game.move(from: d.from, index: d.index, to: target) {
            changed()
        } else {
            arrange(animated: true, duration: 0.2)
        }
    }

    private func dropTarget(for d: Drag) -> Pile? {
        let lead = frames[d.cards[0]].offsetBy(dx: d.delta.x, dy: d.delta.y)
        var candidates: [Pile] = (0..<7).map { Pile.tableau($0) }
        if d.cards.count == 1 { candidates += (0..<4).map { Pile.foundation($0) } }
        var best: Pile?
        var bestArea: CGFloat = 0
        for p in candidates where p != d.from {
            var r = slotRect(p)
            if let top = game.cards(in: p).last { r = frames[top] }
            let i = r.intersection(lead)
            guard !i.isNull, i.width > 0, i.height > 0 else { continue }
            let area = i.width * i.height
            if area > bestArea, game.canPlace(d.cards[0], count: d.cards.count, on: p) {
                best = p
                bestArea = area
            }
        }
        return best
    }

    override func rightMouseDown(with e: NSEvent) {
        guard !busy, drag == nil, !game.won else { return }
        runAutoplay()
    }

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 120 { onNewGameKey?() } else { super.keyDown(with: e) }   // F2
    }
}
