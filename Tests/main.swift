import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String, line: Int = #line) {
    if !cond { failures += 1; print("FAIL line \(line): \(msg)") }
}

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func id(_ rank: Int, _ suit: Int) -> Int { suit * 13 + rank - 1 }  // suit 0 S,1 H,2 D,3 C

// Deal
do {
    let g = Game()
    var rng = SeededRNG(state: 1)
    g.newGame(using: &rng)
    check(Game.isValid(g.board), "valid deal")
    check(g.board.stock.count == 24, "24 in stock")
    for i in 0..<7 {
        check(g.board.tableau[i].count == i + 1, "col \(i) size")
        check(g.board.faceUp[g.board.tableau[i].last!], "col \(i) top up")
        check(g.board.tableau[i].dropLast().allSatisfy { !g.board.faceUp[$0] }, "col \(i) rest down")
    }
    check(g.board.score == 0 && !g.started, "fresh")
}

// Placement rules
do {
    let g = Game()
    var b = Board()
    b.tableau[0] = [id(8, 0)]; b.faceUp[id(8, 0)] = true          // 8♠
    b.foundations[0] = [id(1, 1)]                                   // A♥
    b.stock = Array(0..<52).filter { $0 != id(8, 0) && $0 != id(1, 1) }
    g.load(board: b)
    check(g.canPlace(id(7, 1), count: 1, on: .tableau(0)), "7♥ on 8♠")
    check(!g.canPlace(id(7, 3), count: 1, on: .tableau(0)), "7♣ not on 8♠")
    check(!g.canPlace(id(6, 1), count: 1, on: .tableau(0)), "6♥ not on 8♠")
    check(g.canPlace(id(13, 2), count: 1, on: .tableau(1)), "K on empty")
    check(!g.canPlace(id(12, 2), count: 1, on: .tableau(1)), "Q not on empty")
    check(g.canPlace(id(2, 1), count: 1, on: .foundation(0)), "2♥ on A♥")
    check(!g.canPlace(id(2, 2), count: 1, on: .foundation(0)), "2♦ not on A♥")
    check(g.canPlace(id(1, 0), count: 1, on: .foundation(1)), "A on empty foundation")
    check(!g.canPlace(id(2, 0), count: 1, on: .foundation(1)), "2 not on empty foundation")
    check(!g.canPlace(id(2, 1), count: 2, on: .foundation(0)), "no stacks to foundation")
}

// Moves, flip, scoring (standard)
do {
    let g = Game()
    var b = Board()
    b.tableau[0] = [id(5, 3), id(1, 0)]; b.faceUp[id(1, 0)] = true    // 5♣ (down), A♠ (up)
    b.tableau[1] = [id(9, 0)]; b.faceUp[id(9, 0)] = true               // 9♠
    b.waste = [id(8, 1)]; b.faceUp[id(8, 1)] = true                    // 8♥
    b.stock = Array(0..<52).filter { ![id(5, 3), id(1, 0), id(9, 0), id(8, 1)].contains($0) }
    g.load(board: b)
    check(g.move(from: .tableau(0), index: 1, to: .foundation(0)), "A♠ to foundation")
    check(g.board.faceUp[id(5, 3)], "auto flip")
    check(g.board.score == 15, "10 + 5 flip, got \(g.board.score)")
    check(g.move(from: .waste, index: 0, to: .tableau(1)), "8♥ on 9♠")
    check(g.board.score == 20, "waste->tableau +5")
    check(!g.move(from: .tableau(1), index: 0, to: .tableau(0)), "9♠ can't go on 5♣")
    check(g.move(from: .foundation(0), index: 0, to: .tableau(1)) == false, "A can't go on 8♥")
    check(g.undo() && g.board.score == 15 && g.board.waste == [id(8, 1)], "undo")
    check(g.undo() && g.board.score == 0 && !g.board.faceUp[id(5, 3)], "undo flip")
    check(!g.undo(), "nothing left")
    check(Game.isValid(g.board), "valid after undo")
}

// Stack move
do {
    let g = Game()
    var b = Board()
    b.tableau[0] = [id(9, 0), id(8, 1), id(7, 0)]                      // 9♠ 8♥ 7♠
    b.tableau[1] = [id(10, 2)]                                         // 10♦
    for c in b.tableau[0] + b.tableau[1] { b.faceUp[c] = true }
    b.stock = Array(0..<52).filter { !(b.tableau[0] + b.tableau[1]).contains($0) }
    g.load(board: b)
    check(!g.canPick(from: .stock, index: 0), "can't pick stock")
    check(g.move(from: .tableau(0), index: 0, to: .tableau(1)), "stack move")
    check(g.board.tableau[1].count == 4 && g.board.tableau[0].isEmpty, "stack landed")
}

// Draw three: fan + recycle + standard penalties
do {
    let g = Game(settings: Settings(drawThree: true, scoring: .standard))
    var rng = SeededRNG(state: 7)
    g.newGame(using: &rng)
    check(g.clickStock() && g.board.waste.count == 3 && g.board.wasteFan == 3, "draw 3")
    let order = g.board.waste
    while !g.board.stock.isEmpty { g.clickStock() }
    check(g.board.waste.count == 24 && g.board.wasteFan == 3, "all drawn (24 = 8x3)")
    check(g.clickStock() && g.board.stock.count == 24 && g.board.waste.isEmpty, "recycle")
    check(g.board.recycles == 1 && g.board.score == 0, "no penalty on first recycles")
    check(g.clickStock() && Array(g.board.waste) == order, "same order after recycle")
    check(g.board.waste.allSatisfy { g.board.faceUp[$0] } && g.board.stock.allSatisfy { !g.board.faceUp[$0] }, "faces")
}

// Draw one standard: -100 per recycle (floored at 0)
do {
    let g = Game(settings: Settings(drawThree: false, scoring: .standard))
    while !g.board.stock.isEmpty { g.clickStock() }
    check(g.board.wasteFan == 1, "fan 1")
    g.clickStock()
    check(g.board.score == 0, "floored at 0")
}

// Vegas limits
do {
    let g1 = Game(settings: Settings(drawThree: false, scoring: .vegas))
    check(g1.board.score == -52, "vegas start")
    while !g1.board.stock.isEmpty { g1.clickStock() }
    check(!g1.canRecycle && !g1.clickStock(), "vegas draw1: no recycle")

    let g3 = Game(settings: Settings(drawThree: true, scoring: .vegas))
    for _ in 0..<2 {
        while !g3.board.stock.isEmpty { g3.clickStock() }
        check(g3.clickStock(), "vegas draw3 recycle allowed")
    }
    while !g3.board.stock.isEmpty { g3.clickStock() }
    check(!g3.clickStock(), "vegas draw3: third recycle blocked")
}

// Waste fan decrements on play
do {
    let g = Game(settings: Settings(drawThree: true, scoring: .none))
    var b = Board()
    b.waste = [id(5, 0), id(6, 0), id(13, 1)]
    for c in b.waste { b.faceUp[c] = true }
    b.wasteFan = 3
    b.stock = Array(0..<52).filter { !b.waste.contains($0) }
    g.load(board: b)
    check(g.move(from: .waste, index: 2, to: .tableau(0)), "K to empty")
    check(g.board.wasteFan == 2, "fan 2")
    check(g.board.score == 0, "no scoring")
}

// Auto finish solves every all-face-up position; win bonus
do {
    for seed in 1...200 {
        var rng = SeededRNG(state: UInt64(seed))
        // Four face-up K..A runs alternating colour, one per column, using all 52 cards.
        var b = Board()
        var reds = [1, 2].shuffled(using: &rng), blacks = [0, 3].shuffled(using: &rng)
        let starts = [reds.removeLast(), blacks.removeLast(), reds.removeLast(), blacks.removeLast()]
        for (col, s0) in starts.enumerated() {
            var s = s0
            for r in stride(from: 13, through: 1, by: -1) {
                b.tableau[col].append(id(r, s))
                // alternate: switch to the other suit of the opposite colour pair in this column
                s = Cards.isRed(id(1, s)) ? (s == 1 ? 0 : 3) : (s == 0 ? 2 : 1)
            }
        }
        let all = b.tableau.flatMap { $0 }
        check(Set(all).count == 52, "auto-finish setup uses every card")
        for c in all { b.faceUp[c] = true }
        let g = Game(settings: Settings(drawThree: false, scoring: .standard))
        g.load(board: b)
        check(g.canAutoFinish, "can auto finish")
        var steps = 0
        while let m = g.nextAutoMove(), steps < 60 { g.move(from: m.from, index: m.index, to: m.to); steps += 1 }
        check(g.won, "seed \(seed) finished")
        check(!g.canUndo, "no undo after win")
    }
}

// Hints
do {
    func game(_ setup: (inout Board) -> Void) -> Game {
        var b = Board()
        setup(&b)
        let used = b.stock + b.waste + b.foundations.flatMap { $0 } + b.tableau.flatMap { $0 }
        b.stock = Array(0..<52).filter { !used.contains($0) }
        let g = Game(settings: Settings(drawThree: false, scoring: .standard))
        g.load(board: b)
        return g
    }
    // foundation first
    var g = game { b in
        b.tableau[0] = [id(1, 0)]; b.faceUp[id(1, 0)] = true
        b.tableau[1] = [id(9, 0)]; b.faceUp[id(9, 0)] = true
        b.waste = [id(8, 1)]; b.faceUp[id(8, 1)] = true
    }
    check(g.hint() == .move(from: .tableau(0), index: 0, to: .foundation(0)), "hint: ace up")
    // uncover beats waste
    g = game { b in
        b.tableau[0] = [id(5, 3), id(8, 1)]; b.faceUp[id(8, 1)] = true   // 5♣ down, 8♥ up
        b.tableau[1] = [id(9, 0)]; b.faceUp[id(9, 0)] = true             // 9♠
        b.tableau[2] = [id(10, 2)]; b.faceUp[id(10, 2)] = true           // 10♦
        b.waste = [id(9, 3)]; b.faceUp[id(9, 3)] = true                  // 9♣ (fits 10♦)
    }
    check(g.hint() == .move(from: .tableau(0), index: 1, to: .tableau(1)), "hint: uncover first, got \(g.hint())")
    // a lone 8♥ (nothing under it) is never shuffled onto 9♠; drawing is suggested instead
    g = game { b in
        b.tableau[0] = [id(8, 1)]; b.faceUp[id(8, 1)] = true
        b.tableau[1] = [id(9, 0)]; b.faceUp[id(9, 0)] = true
    }
    check(g.hint() == .draw, "hint: draw, got \(g.hint())")
    // blocked: no stock, nothing playable → none
    let g3 = Game(settings: Settings(drawThree: false, scoring: .standard))
    var b3 = Board()
    b3.tableau[0] = [id(9, 2), id(5, 0)]; b3.faceUp[id(5, 0)] = true    // 9♦ down, 5♠ up
    b3.tableau[1] = [id(9, 1), id(5, 3)]; b3.faceUp[id(5, 3)] = true    // 9♥ down, 5♣ up
    g3.load(board: b3)
    check(g3.hint() == .none, "hint: blocked, got \(g3.hint())")
    // stock only holds unplayable cards → none
    b3.stock = [id(7, 0)]
    g3.load(board: b3)
    check(g3.hint() == .none, "hint: useless stock, got \(g3.hint())")
    b3.stock = [id(4, 1)]   // 4♥ fits 5♠
    g3.load(board: b3)
    check(g3.hint() == .draw, "hint: useful stock")
    // every suggested move is legal (fuzz)
    for seed in 1...200 {
        var rng = SeededRNG(state: UInt64(seed) &* 7919)
        let g = Game(settings: Settings(drawThree: seed % 2 == 0, scoring: .standard))
        g.newGame(using: &rng)
        for _ in 0..<150 {
            switch g.hint() {
            case .move(let f, let i, let t): check(g.move(from: f, index: i, to: t), "hint move legal seed \(seed)")
            case .draw: check(g.clickStock(), "hint draw legal")
            case .none: break
            }
            if g.hint() == .none { break }
        }
    }
}

// Save round trip + validation
do {
    let g = Game()
    g.clickStock()
    let data = try! JSONEncoder().encode(g.saved)
    let s = try! JSONDecoder().decode(SavedGame.self, from: data)
    let g2 = Game(saved: s)
    check(g2 != nil && g2!.board == g.board && g2!.undoStack.count == 1, "round trip")
    var bad = s; bad.board.stock.removeLast()
    check(Game(saved: bad) == nil, "reject corrupt")
}

// Random play fuzz: invariants hold
do {
    for seed in 1...300 {
        var rng = SeededRNG(state: UInt64(seed) &* 31)
        let g = Game(settings: Settings(drawThree: seed % 2 == 0, scoring: [.standard, .vegas, .none][seed % 3]))
        g.newGame(using: &rng)
        for _ in 0..<400 {
            if Int.random(in: 0..<10, using: &rng) == 0 { g.undo(); continue }
            if let m = g.nextAutoMove(), Bool.random(using: &rng) { g.move(from: m.from, index: m.index, to: m.to); continue }
            var moved = false
            for from in Game.allPiles.shuffled(using: &rng) where !moved {
                let c = g.cards(in: from)
                for i in c.indices where g.canPick(from: from, index: i) {
                    for to in Game.allPiles where g.move(from: from, index: i, to: to) { moved = true; break }
                    if moved { break }
                }
            }
            if !moved { g.clickStock() }
            if !Game.isValid(g.board) { check(false, "invalid board seed \(seed)"); break }
            if g.settings.scoring == .standard && g.board.score < 0 { check(false, "negative std score"); break }
        }
    }
}

// Hint: Draw Three only counts cards that drawing brings to the top
do {
    // 5♠ (up) on 9♦ (down); only 4♥ would fit, everything else in the deck is useless.
    var b = Board()
    b.tableau[0] = [id(9, 2), id(5, 0)]; b.faceUp[id(5, 0)] = true
    b.foundations = [[], [], [], []]
    let useless = (0..<52).filter { ![id(9, 2), id(5, 0), id(4, 1)].contains($0) && (7...12).contains(Cards.rank($0)) }
    let rest = (0..<52).filter { ![id(9, 2), id(5, 0), id(4, 1)].contains($0) && !useless.contains($0) }
    // park the low cards and Kings face-down in column 1 (Kings could fill the empty columns)
    b.tableau[1] = rest
    let three = Array(useless.prefix(5))   // stock top is last
    // 4♥ second from the top of a 3-card group: never reaches the waste top
    b.stock = Array(useless.dropFirst(5)) + [three[0], id(4, 1), three[1]]
    b.tableau[2] = Array(three.dropFirst(2))
    let g = Game(settings: Settings(drawThree: true, scoring: .vegas))  // vegas draw3: 2 recycles
    g.load(board: b)
    check(Game.isValid(g.board), "d3 board valid")
    check(!g.cardsReachedByDrawing().contains(id(4, 1)), "d3: buried 4♥ unreachable")
    check(g.hint() == .none, "d3: stuck, got \(g.hint())")
    let g1 = Game(settings: Settings(drawThree: false, scoring: .standard))
    g1.load(board: b)
    check(g1.hint() == .draw, "d1: 4♥ reachable")
    // vegas draw one: waste cards can't come back
    var bw = b
    bw.waste = bw.stock; bw.stock = []
    for c in bw.waste { bw.faceUp[c] = true }
    bw.waste.removeAll { $0 == id(4, 1) }; bw.waste.insert(id(4, 1), at: 0)
    let gv = Game(settings: Settings(drawThree: false, scoring: .vegas))
    gv.load(board: bw)
    check(gv.hint() == .none, "vegas d1: no recycle, got \(gv.hint())")
}

// Undo keeps time penalties
do {
    let g = Game(settings: Settings(drawThree: false, scoring: .standard))
    var rng = SeededRNG(state: 5)
    g.newGame(using: &rng)
    var b = g.board; b.score = 100
    g.load(board: b)
    g.clickStock()
    for _ in 0..<60 { g.tick() }
    check(g.board.score == 88, "penalty -12, got \(g.board.score)")
    g.undo()
    check(g.board.score == 88, "undo keeps penalty, got \(g.board.score)")
    // survives save/load, full undo depth saved
    for _ in 0..<120 { g.clickStock() }
    let g2 = Game(saved: try! JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(g.saved)))!
    check(g2.undoStack.count == g.undoStack.count && g.undoStack.count > 50, "undo depth saved")
    for _ in 0..<20 { g2.tick() }
    let before = g2.board.score
    g2.undo()
    check(g2.board.score == before, "undo after reload keeps penalty")
}

print(failures == 0 ? "ALL TESTS PASSED" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
