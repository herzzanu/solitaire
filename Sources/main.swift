import Cocoa
import Sparkle

let appName = "Solitaire"

/// 125 -> "2:05"
func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}
let saveKey = "savedGame.v1"

/// Light grey status bar at the bottom: "Score: 0    Time: 0".
final class StatusBar: NSView {
    let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = NSColor(calibratedWhite: 0.15, alpha: 1)
        label.alignment = .right
        label.autoresizingMask = [.width]
        label.frame = NSRect(x: 10, y: 3, width: frame.width - 22, height: 16)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.92, alpha: 1).setFill()
        bounds.fill()
        NSColor(calibratedWhite: 0.70, alpha: 1).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}

/// In-game message panel (win, no more moves) floating over the board.
/// The last (rightmost) button is the default (Return); with several, the first is Cancel (Esc).
final class GamePanel: NSView {
    enum Kind { case win, stuck }
    private(set) var kind: Kind?
    private let title = NSTextField(labelWithString: "")
    private let info = NSTextField(labelWithString: "")
    private var buttons: [NSButton] = []

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 128))
        isHidden = true
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.1, alpha: 0.9).cgColor
        layer?.cornerRadius = 14
        let sh = NSShadow()
        sh.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.45)
        sh.shadowBlurRadius = 16
        sh.shadowOffset = NSSize(width: 0, height: -4)
        shadow = sh
        appearance = NSAppearance(named: .darkAqua)
        autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]

        title.font = NSFont.boldSystemFont(ofSize: 22)
        title.textColor = .white
        info.font = NSFont.systemFont(ofSize: 13)
        info.textColor = NSColor(calibratedWhite: 1, alpha: 0.8)
        for l in [title, info] {
            l.alignment = .center
            l.autoresizingMask = [.width]
            addSubview(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Show centered in `area` (superview coordinates), fading in.
    /// Return presses the button at `defaultIndex` (default: last); Escape presses the first, if that's another one.
    func show(_ kind: Kind, title: String, info: String, buttons specs: [(String, Selector)],
              defaultIndex: Int? = nil, target: AnyObject, in area: NSRect) {
        self.kind = kind
        self.title.stringValue = title
        self.info.stringValue = info
        buttons.forEach { $0.removeFromSuperview() }
        buttons = specs.map { NSButton(title: $0.0, target: target, action: $0.1) }
        let gap: CGFloat = 10
        for b in buttons {
            b.bezelStyle = .rounded
            b.sizeToFit()
            b.frame.size.width = max(b.frame.width + 12, 90)
        }
        let def = defaultIndex ?? buttons.count - 1
        if buttons.indices.contains(def) { buttons[def].keyEquivalent = "\r" }
        if buttons.count > 1, def != 0 { buttons[0].keyEquivalent = "\u{1b}" }
        let row = buttons.reduce(-gap) { $0 + $1.frame.width + gap }
        let textW = max(self.title.attributedStringValue.size().width, self.info.attributedStringValue.size().width)
        let w = (max(240, row + 40, textW + 48)).rounded()
        frame = NSRect(x: (area.midX - w / 2).rounded(), y: (area.midY - 64).rounded(), width: w, height: 128)
        self.title.frame = NSRect(x: 0, y: 86, width: w, height: 28)
        self.info.frame = NSRect(x: 0, y: 62, width: w, height: 18)
        var x = ((w - row) / 2).rounded()
        for b in buttons {
            b.setFrameOrigin(NSPoint(x: x, y: 16))
            addSubview(b)
            x += b.frame.width + gap
        }
        alphaValue = 0
        isHidden = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            animator().alphaValue = 1
        }, completionHandler: nil)
    }

    func hide() {
        kind = nil
        isHidden = true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var board: BoardView!
    var status: StatusBar!
    let panel = GamePanel()
    var game: Game!
    var timer: Timer?

    var drawOneItem: NSMenuItem!
    var drawThreeItem: NSMenuItem!
    var scoringItems: [Scoring: NSMenuItem] = [:]
    // Silent auto-update: checks daily, installs on quit (settings in Info.plist).
    let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        var restored = false
        if let data = UserDefaults.standard.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(SavedGame.self, from: data),
           let g = Game(saved: saved) {
            game = g
            restored = !g.won
            if g.won { g.newGame() }
        } else {
            game = Game()
        }

        buildMenu()

        let barHeight: CGFloat = 22
        let content = NSRect(x: 0, y: 0, width: 900, height: 660 + barHeight)
        window = NSWindow(contentRect: content, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = appName
        window.backgroundColor = BoardView.feltColor
        window.contentMinSize = NSSize(width: 560, height: 420)
        window.collectionBehavior = [.fullScreenPrimary]
        window.center()
        window.setFrameAutosaveName("MainWindow")

        let root = NSView(frame: content)
        board = BoardView(game: game)
        board.frame = NSRect(x: 0, y: barHeight, width: content.width, height: content.height - barHeight)
        board.autoresizingMask = [.width, .height]
        status = StatusBar(frame: NSRect(x: 0, y: 0, width: content.width, height: barHeight))
        status.autoresizingMask = [.width]
        root.addSubview(board)
        root.addSubview(status)
        root.wantsLayer = true
        root.addSubview(panel)
        window.contentView = root

        board.onChange = { [weak self] in self?.gameChanged() }
        board.onWin = { [weak self] in self?.showWin() }
        board.onNewGameKey = { [weak self] in self?.newGame(nil) }

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(board)
        board.refresh()
        if restored { board.showRestored() } else { board.showNewDeal() }
        updateMenus()
        updateStatus()
        save()

        // Time asleep doesn't count.
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        let t = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { save() }

    func applicationDidResignActive(_ notification: Notification) { save() }

    // MARK: State

    private var lastTick = Date()
    private var pendingSeconds: TimeInterval = 0
    private var asleep = false

    @objc func willSleep(_ n: Notification) { asleep = true }
    @objc func didWake(_ n: Notification) { asleep = false; lastTick = Date() }

    /// Count real elapsed time (the timer itself can fire late, e.g. under App Nap).
    /// Sleep is excluded via the sleep/wake notifications; very long gaps are capped as a fallback.
    @objc func tick() {
        let now = Date()
        let delta = now.timeIntervalSince(lastTick)
        lastTick = now
        guard !asleep else { return }
        pendingSeconds += min(delta, 300)
        let before = game.elapsed
        while pendingSeconds >= 1 {
            pendingSeconds -= 1
            game.tick()
        }
        if game.elapsed != before {
            updateStatus()
            if game.elapsed % 5 == 0 { save() }
        }
    }

    func gameChanged() {
        if panel.kind == .stuck { panel.hide() }
        updateStatus()
        save()
    }

    func save() {
        guard let game = game, let data = try? JSONEncoder().encode(game.saved) else { return }
        UserDefaults.standard.set(data, forKey: saveKey)
    }

    func updateStatus() {
        let time = "Time: \(clock(game.elapsed))"
        let s = game.board.score
        switch game.settings.scoring {
        case .standard: status.label.stringValue = "Score: \(s)        \(time)"
        case .vegas: status.label.stringValue = "Score: \(dollars(s))        \(time)"
        case .none: status.label.stringValue = time
        }
    }

    func dollars(_ s: Int) -> String { "\(s < 0 ? "-" : "")$\(abs(s))" }

    func updateMenus() {
        drawOneItem.state = game.settings.drawThree ? .off : .on
        drawThreeItem.state = game.settings.drawThree ? .on : .off
        for (s, item) in scoringItems { item.state = s == game.settings.scoring ? .on : .off }
    }

    // MARK: Actions

    @objc func newGame(_ sender: Any?) {
        window.attachedSheet.map { window.endSheet($0) }
        panel.hide()
        game.newGame()
        board.showNewDeal()
        updateStatus()
        save()
    }

    @objc func undoMove(_ sender: Any?) {
        board.undo()
    }

    @objc func autoPlay(_ sender: Any?) {
        board.runAutoplay()
    }

    @objc func showHint(_ sender: Any?) {
        guard !board.busy, !game.won, window.attachedSheet == nil else { return }
        let hint = game.hint()
        guard hint == .none else {
            panel.hide()
            board.showHint(hint)
            return
        }
        var buttons: [(String, Selector)] = [("Keep Playing", #selector(dismissPanel(_:)))]
        if game.canUndo { buttons.append(("Undo", #selector(undoMove(_:)))) }
        buttons.append(("New Game", #selector(newGame(_:))))
        panel.show(.stuck, title: "No more moves", info: "There are no more useful moves in this game.",
                   buttons: buttons, defaultIndex: 0, target: self, in: board.frame)
    }

    @objc func dismissPanel(_ sender: Any?) { panel.hide() }

    @objc func setDrawOne(_ sender: Any?) { change { $0.drawThree = false } }
    @objc func setDrawThree(_ sender: Any?) { change { $0.drawThree = true } }
    @objc func setScoring(_ sender: NSMenuItem) {
        guard let s = scoringItems.first(where: { $0.value === sender })?.key else { return }
        change { $0.scoring = s }
    }

    /// Changing an option starts a new game; ask first if a game is in progress.
    func change(_ edit: (inout Settings) -> Void) {
        var s = game.settings
        edit(&s)
        guard s != game.settings else { return }
        window.attachedSheet.map { window.endSheet($0) }
        if game.started && !game.won {
            let alert = NSAlert()
            alert.messageText = "Start a new game?"
            alert.informativeText = "Changing this option will end the current game."
            alert.addButton(withTitle: "New Game")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        panel.hide()
        game.apply(settings: s)
        board.showNewDeal()
        updateMenus()
        updateStatus()
        save()
    }

    func showWin() {
        var info = "Time \(clock(game.elapsed))"
        if game.settings.scoring == .standard { info = "Score \(game.board.score)  ·  " + info }
        if game.settings.scoring == .vegas { info = "Score \(dollars(game.board.score))  ·  " + info }
        panel.show(.win, title: "You won!", info: info,
                   buttons: [("Play Again", #selector(newGame(_:)))], target: self, in: board.frame)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undoMove(_:)): return game.canUndo && !board.busy
        case #selector(autoPlay(_:)), #selector(showHint(_:)): return !game.won && !board.busy
        default: return true
        }
    }

    // MARK: Menu

    func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "").target = updater
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let gameItem = NSMenuItem()
        let gameMenu = NSMenu(title: "Game")
        gameMenu.addItem(withTitle: "New Game", action: #selector(newGame(_:)), keyEquivalent: "n").target = self
        gameMenu.addItem(withTitle: "Undo", action: #selector(undoMove(_:)), keyEquivalent: "z").target = self
        let hintItem = gameMenu.addItem(withTitle: "Hint", action: #selector(showHint(_:)), keyEquivalent: "h")
        hintItem.keyEquivalentModifierMask = []
        hintItem.target = self
        gameMenu.addItem(withTitle: "Move Cards to Foundations", action: #selector(autoPlay(_:)), keyEquivalent: "f").target = self
        gameMenu.addItem(.separator())
        drawOneItem = gameMenu.addItem(withTitle: "Draw One", action: #selector(setDrawOne(_:)), keyEquivalent: "")
        drawOneItem.target = self
        drawThreeItem = gameMenu.addItem(withTitle: "Draw Three", action: #selector(setDrawThree(_:)), keyEquivalent: "")
        drawThreeItem.target = self
        gameMenu.addItem(.separator())
        for (s, title) in [(Scoring.standard, "Standard Scoring"), (.vegas, "Vegas Scoring"), (.none, "No Scoring")] {
            let item = gameMenu.addItem(withTitle: title, action: #selector(setScoring(_:)), keyEquivalent: "")
            item.target = self
            scoringItems[s] = item
        }
        gameItem.submenu = gameMenu
        main.addItem(gameItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        let fs = windowMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
