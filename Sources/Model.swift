import Foundation

// Card ids 0..<52. suit = id / 13 (0 spades, 1 hearts, 2 diamonds, 3 clubs), rank = id % 13 + 1 (1 = ace ... 13 = king).
enum Cards {
    static func suit(_ c: Int) -> Int { c / 13 }
    static func rank(_ c: Int) -> Int { c % 13 + 1 }
    static func isRed(_ c: Int) -> Bool { let s = suit(c); return s == 1 || s == 2 }
}

enum Pile: Hashable {
    case stock, waste, foundation(Int), tableau(Int)

    var isFoundation: Bool { if case .foundation = self { return true }; return false }
    var isTableau: Bool { if case .tableau = self { return true }; return false }
}

enum Scoring: String, Codable { case standard, vegas, none }

struct Settings: Codable, Equatable {
    var drawThree = false
    var scoring: Scoring = .standard
}

struct Board: Codable, Equatable {
    var stock: [Int] = []          // last = top
    var waste: [Int] = []          // last = top
    var foundations: [[Int]] = Array(repeating: [], count: 4)
    var tableau: [[Int]] = Array(repeating: [], count: 7)
    var faceUp: [Bool] = Array(repeating: false, count: 52)
    var score = 0
    var recycles = 0
    var wasteFan = 0               // draw-three: how many waste cards are fanned
}

struct SavedGame: Codable {
    var settings: Settings
    var board: Board
    var undo: [Board]
    var undoTimes: [Int]?          // elapsed at each undo snapshot (time penalties survive undo)
    var elapsed: Int
    var started: Bool
    var won: Bool
}

final class Game {
    private(set) var board = Board()
    private(set) var settings: Settings
    private(set) var undoStack: [Board] = []
    private var undoTimes: [Int] = []   // elapsed when each undo snapshot was taken
    private(set) var elapsed = 0
    private(set) var started = false
    private(set) var won = false

    static let maxUndo = 300

    init(settings: Settings = Settings()) {
        self.settings = settings
        newGame()
    }

    init?(saved: SavedGame) {
        guard Game.isValid(saved.board), saved.undo.allSatisfy(Game.isValid) else { return nil }
        settings = saved.settings
        board = saved.board
        undoStack = Array(saved.undo.suffix(Game.maxUndo))
        elapsed = max(0, saved.elapsed)
        let times = saved.undoTimes ?? []
        undoTimes = times.count == saved.undo.count
            ? Array(times.suffix(Game.maxUndo)) : Array(repeating: elapsed, count: undoStack.count)
        started = saved.started
        won = saved.won
    }

    var saved: SavedGame {
        SavedGame(settings: settings, board: board, undo: undoStack, undoTimes: undoTimes,
                  elapsed: elapsed, started: started, won: won)
    }

    static func isValid(_ b: Board) -> Bool {
        guard b.foundations.count == 4, b.tableau.count == 7, b.faceUp.count == 52 else { return false }
        let all = b.stock + b.waste + b.foundations.flatMap { $0 } + b.tableau.flatMap { $0 }
        return all.sorted() == Array(0..<52)
    }

    // MARK: Setup

    func newGame() {
        var rng = SystemRandomNumberGenerator()
        newGame(using: &rng)
    }

    func newGame<R: RandomNumberGenerator>(using rng: inout R) {
        var deck = Array(0..<52)
        deck.shuffle(using: &rng)
        var b = Board()
        for row in 0..<7 {
            for col in row..<7 { b.tableau[col].append(deck.removeLast()) }
        }
        for col in 0..<7 { b.faceUp[b.tableau[col].last!] = true }
        b.stock = deck
        b.score = settings.scoring == .vegas ? -52 : 0
        board = b
        undoStack = []
        undoTimes = []
        elapsed = 0
        started = false
        won = false
    }

    func apply(settings s: Settings) {
        settings = s
        newGame()
    }

    /// Start from an arbitrary board (used by tests).
    func load(board b: Board) {
        board = b
        undoStack = []
        undoTimes = []
        won = false
    }

    // MARK: Queries

    func cards(in p: Pile) -> [Int] {
        switch p {
        case .stock: return board.stock
        case .waste: return board.waste
        case .foundation(let i): return board.foundations[i]
        case .tableau(let i): return board.tableau[i]
        }
    }

    private func set(_ p: Pile, _ c: [Int]) {
        switch p {
        case .stock: board.stock = c
        case .waste: board.waste = c
        case .foundation(let i): board.foundations[i] = c
        case .tableau(let i): board.tableau[i] = c
        }
    }

    static let allPiles: [Pile] = [.stock, .waste] + (0..<4).map { Pile.foundation($0) } + (0..<7).map { Pile.tableau($0) }

    func locate(_ card: Int) -> (pile: Pile, index: Int)? {
        for p in Game.allPiles {
            if let i = cards(in: p).firstIndex(of: card) { return (p, i) }
        }
        return nil
    }

    var canUndo: Bool { !won && !undoStack.isEmpty }

    private var recycleLimit: Int? {
        settings.scoring == .vegas ? (settings.drawThree ? 2 : 0) : nil
    }

    var canRecycle: Bool {
        guard board.stock.isEmpty, !board.waste.isEmpty else { return false }
        if let limit = recycleLimit { return board.recycles < limit }
        return true
    }

    func canPick(from p: Pile, index: Int) -> Bool {
        let c = cards(in: p)
        guard !won, index >= 0, index < c.count else { return false }
        switch p {
        case .stock: return false
        case .waste, .foundation: return index == c.count - 1
        case .tableau: return board.faceUp[c[index]]
        }
    }

    func canPlace(_ card: Int, count: Int, on p: Pile) -> Bool {
        let c = cards(in: p)
        switch p {
        case .foundation:
            guard count == 1 else { return false }
            if let top = c.last {
                return Cards.suit(top) == Cards.suit(card) && Cards.rank(card) == Cards.rank(top) + 1
            }
            return Cards.rank(card) == 1
        case .tableau:
            if let top = c.last {
                return board.faceUp[top] && Cards.isRed(top) != Cards.isRed(card)
                    && Cards.rank(card) == Cards.rank(top) - 1
            }
            return Cards.rank(card) == 13
        default:
            return false
        }
    }

    func foundationTarget(for card: Int) -> Pile? {
        for f in 0..<4 where canPlace(card, count: 1, on: .foundation(f)) { return .foundation(f) }
        return nil
    }

    /// Next card that can go to a foundation (lowest rank first).
    func nextAutoMove() -> (from: Pile, index: Int, to: Pile)? {
        var best: (Pile, Int, Pile, Int)?
        for p in [Pile.waste] + (0..<7).map({ Pile.tableau($0) }) {
            let c = cards(in: p)
            guard let top = c.last, board.faceUp[top], let f = foundationTarget(for: top) else { continue }
            if best == nil || Cards.rank(top) < best!.3 { best = (p, c.count - 1, f, Cards.rank(top)) }
        }
        return best.map { ($0.0, $0.1, $0.2) }
    }

    enum Hint: Equatable {
        case move(from: Pile, index: Int, to: Pile)
        case draw
        case none
    }

    /// Suggest a helpful move, best first. Pointless shuffles are never suggested.
    func hint() -> Hint {
        guard !won else { return .none }
        let tabs = (0..<7).map { Pile.tableau($0) }

        // 1. Anything that can go up to a foundation.
        if let m = nextAutoMove() { return .move(from: m.from, index: m.index, to: m.to) }

        // 2. Tableau moves that uncover a face-down card.
        for from in tabs {
            let c = cards(in: from)
            guard let i = c.firstIndex(where: { board.faceUp[$0] }), i > 0 else { continue }
            for to in tabs where to != from && canPlace(c[i], count: c.count - i, on: to) {
                return .move(from: from, index: i, to: to)
            }
        }

        // 3. Drawn card onto a column (a King only if it will help, i.e. never onto an empty column by default).
        if let top = board.waste.last {
            for to in tabs where canPlace(top, count: 1, on: to) && !cards(in: to).isEmpty {
                return .move(from: .waste, index: board.waste.count - 1, to: to)
            }
            if Cards.rank(top) == 13, let empty = tabs.first(where: { cards(in: $0).isEmpty }) {
                return .move(from: .waste, index: board.waste.count - 1, to: empty)
            }
        }

        // 4. Empty a column (move a whole face-up column) when a buried King could use the space.
        let kingWaiting = board.waste.last.map { Cards.rank($0) == 13 } ?? false
            || tabs.contains { p in
                let c = cards(in: p)
                guard let i = c.firstIndex(where: { board.faceUp[$0] }) else { return false }
                return i > 0 && Cards.rank(c[i]) == 13
            }
        if kingWaiting {
            for from in tabs {
                let c = cards(in: from)
                guard let first = c.first, board.faceUp[first], Cards.rank(first) != 13 else { continue }
                for to in tabs where to != from && !cards(in: to).isEmpty && canPlace(first, count: c.count, on: to) {
                    return .move(from: from, index: 0, to: to)
                }
            }
        }

        // 5. Draw from the deck, if a card that drawing will bring to the top could be played somewhere.
        let playable = cardsReachedByDrawing().contains { card in
            foundationTarget(for: card) != nil || tabs.contains { canPlace(card, count: 1, on: $0) }
        }
        return playable ? .draw : .none
    }

    /// Cards that will show on top of the waste by drawing alone (recycling as the rules allow).
    /// In Draw Three only every third card comes up, so the rest can't be reached this way.
    func cardsReachedByDrawing() -> [Int] {
        let n = settings.drawThree ? 3 : 1
        var stock = board.stock, waste = board.waste, recycles = board.recycles
        var reached: [Int] = []
        var recycled = false
        while true {
            if stock.isEmpty {
                // After one recycle the order repeats, so a single extra pass covers every reachable card.
                guard !waste.isEmpty, !recycled else { break }
                if let limit = recycleLimit, recycles >= limit { break }
                stock = waste.reversed()
                waste = []
                recycles += 1
                recycled = true
                continue
            }
            for _ in 0..<min(n, stock.count) { waste.append(stock.removeLast()) }
            reached.append(waste.last!)
        }
        return reached
    }

    var canAutoFinish: Bool {
        !won && board.stock.isEmpty && board.waste.isEmpty
            && board.tableau.allSatisfy { $0.allSatisfy { board.faceUp[$0] } }
    }

    // MARK: Actions

    private func pushUndo() {
        undoStack.append(board)
        undoTimes.append(elapsed)
        if undoStack.count > Game.maxUndo {
            undoStack.removeFirst(undoStack.count - Game.maxUndo)
            undoTimes.removeFirst(undoTimes.count - Game.maxUndo)
        }
    }

    /// Time penalties for whole 10 s periods between two elapsed times.
    private static func timePenalty(from t0: Int, to t1: Int) -> Int { (t1 / 10 - t0 / 10) * 2 }

    private func standard(_ n: Int) {
        if settings.scoring == .standard { board.score = max(0, board.score + n) }
    }

    private func vegas(_ n: Int) {
        if settings.scoring == .vegas { board.score += n }
    }

    @discardableResult
    func move(from: Pile, index: Int, to: Pile) -> Bool {
        guard from != to, !(from.isFoundation && to.isFoundation), canPick(from: from, index: index) else { return false }
        let src = cards(in: from)
        let moving = Array(src[index...])
        guard canPlace(moving[0], count: moving.count, on: to) else { return false }

        pushUndo()
        started = true
        set(from, Array(src[..<index]))
        set(to, cards(in: to) + moving)

        if to.isFoundation { standard(10); vegas(5) }
        if case .waste = from, to.isTableau { standard(5) }
        if from.isFoundation, to.isTableau { standard(-15); vegas(-5) }
        if case .waste = from { board.wasteFan = board.waste.isEmpty ? 0 : max(1, board.wasteFan - 1) }
        if from.isTableau, let top = cards(in: from).last, !board.faceUp[top] {
            board.faceUp[top] = true
            standard(5)
        }
        checkWin()
        return true
    }

    /// Click on the stock: draw, or turn the waste over.
    @discardableResult
    func clickStock() -> Bool {
        guard !won else { return false }
        if !board.stock.isEmpty {
            pushUndo()
            started = true
            let n = min(settings.drawThree ? 3 : 1, board.stock.count)
            for _ in 0..<n {
                let c = board.stock.removeLast()
                board.faceUp[c] = true
                board.waste.append(c)
            }
            board.wasteFan = n
            return true
        }
        guard canRecycle else { return false }
        pushUndo()
        started = true
        board.stock = board.waste.reversed()
        for c in board.stock { board.faceUp[c] = false }
        board.waste = []
        board.wasteFan = 0
        board.recycles += 1
        if settings.drawThree {
            if board.recycles >= 3 { standard(-20) }
        } else {
            standard(-100)
        }
        return true
    }

    @discardableResult
    func undo() -> Bool {
        guard canUndo, let b = undoStack.popLast() else { return false }
        let t = undoTimes.popLast() ?? elapsed
        board = b
        // Undo takes back the move, not the time penalties charged since.
        standard(-Game.timePenalty(from: t, to: elapsed))
        return true
    }

    /// Called once per second.
    func tick() {
        guard started, !won else { return }
        elapsed += 1
        standard(-Game.timePenalty(from: elapsed - 1, to: elapsed))
    }

    private func checkWin() {
        guard board.foundations.allSatisfy({ $0.count == 13 }) else { return }
        won = true
        if settings.scoring == .standard, elapsed >= 30 { board.score += 700_000 / elapsed }
    }
}
