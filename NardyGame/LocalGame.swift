import SwiftUI

/// A game on this device: against the bot or two players on one phone. The same flow as in the Android game
/// (GameController.kt): opening roll, choose a checker and its target, undo and redo, "Done", matches, saves.
enum LMode: String, Codable { case bot, human }
enum LPhase { case opening, roll, move, bot, over }

struct LMatch: Codable {
    var len = 1
    var score = [0, 0]
    var crawford = false
    var crawUsed = false
}

struct LSave: Codable, Identifiable {
    var id = UUID()
    var mode: LMode
    var variant: NVariant
    var level: Int
    var cubeOn: Bool
    var match: LMatch
    var lastWinner: Int?
    var s: NStatePayload
    var turnStart: NStatePayload?
    var steps: [NStatePayload]
    var prevTurns: [NStatePayload]
    var rolls: [[Int]]
    var phase: String
    var savedAt = Date()
}

enum LStore {
    private static let autoKey = "local.auto.v1", savesKey = "local.saves.v1"
    static var auto: LSave? {
        get { UserDefaults.standard.data(forKey: autoKey).flatMap { try? JSONDecoder().decode(LSave.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: autoKey) }
    }
    static var saves: [LSave] {
        get { UserDefaults.standard.data(forKey: savesKey).flatMap { try? JSONDecoder().decode([LSave].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: savesKey) }
    }
}

struct LDialog: Identifiable {
    struct Item: Identifiable { let id = UUID(); let label: String; var primary = false; let run: () -> Void }
    let id = UUID()
    var caption: String? = nil
    var title: String? = nil
    var dice: [Int]? = nil
    var body: String? = nil
    var sub: String? = nil
    var buttons: [Item]
}

final class LocalGame: ObservableObject {
    let mode: LMode
    let variant: NVariant
    let level: Int
    let cubeOn: Bool
    @Published var match: LMatch
    @Published var s: NGState
    @Published var phase: LPhase = .opening
    @Published var sel: Int? = nil              // own path index of the chosen checker, -1 = from the bar
    @Published var hint: (from: Int, to: Int)? = nil
    @Published var anim: NMoveAnim? = nil
    @Published var dialog: LDialog? = nil
    @Published var toast: String? = nil
    @Published var thinking = false
    @Published private(set) var steps: [NGState] = []
    @Published private(set) var redoList: [NGState] = []
    @Published private(set) var rolls: [[Int]] = []  // [player, a, b]
    @Published private(set) var lastMove: NMove? = nil
    private var prevTurns: [NGState] = []
    private var turnStart: NGState? = nil
    private var lastWinner: Int? = nil
    private var gen = 0
    let roller = DiceRoller()

    init(mode: LMode, variant: NVariant, level: Int, matchLen: Int, cube: Bool) {
        self.mode = mode; self.variant = variant; self.level = level
        cubeOn = cube && NEngine.cfg(variant).cube
        match = LMatch(len: matchLen)
        s = NEngine.newGame(variant)
    }

    init(save j: LSave) {
        mode = j.mode; variant = j.variant; level = j.level; cubeOn = j.cubeOn; match = j.match
        lastWinner = j.lastWinner
        s = j.s.toState()
        turnStart = j.turnStart?.toState()
        steps = j.steps.map { $0.toState() }
        prevTurns = j.prevTurns.map { $0.toState() }
        rolls = j.rolls
        restored = j.phase
    }
    private var restored: String? = nil
    private var started = false

    /// Called when the game screen appears.
    func begin() {
        guard !started else { return }
        started = true
        guard let p = restored else { openGame(); return }
        if p == "next" { openGame() }
        else if p == "move" && !s.dice.isEmpty { phase = .move; autoSelect(); if legal.isEmpty { autoPass() } }
        else { s.dice = []; s.left = []; beginTurn() }
    }

    // MARK: Small helpers

    var legal: [NStep] { phase == .move ? cachedLegal() : [] }
    private var legalFor: NGState? = nil
    private var legalList: [NStep] = []
    private func cachedLegal() -> [NStep] {
        if legalFor !== s { legalFor = s; legalList = s.dice.isEmpty ? [] : NEngine.legalSteps(s) }
        return legalList
    }
    func isBot(_ p: Int) -> Bool { mode == .bot && p == 1 }
    func name(_ p: Int) -> String { mode == .bot ? k(p == 0 ? "you" : "bot") : k(p == 0 ? "white" : "black") }
    var cubeAllowed: Bool { cubeOn && !match.crawford }
    private func after(_ sec: Double, _ run: @escaping (LocalGame) -> Void) {
        let g = gen
        DispatchQueue.main.asyncAfter(deadline: .now() + sec) { [weak self] in
            guard let self = self, self.gen == g else { return }
            run(self)
        }
    }
    func say(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in if self?.toast == text { self?.toast = nil } }
    }
    func stop() { gen += 1; roller.cancel(); anim = nil }

    private func rewarded(_ then: @escaping () -> Void) { Task { @MainActor in Ads.rewardedHint(then) } }
    private func betweenGames(_ then: @escaping () -> Void) { Task { @MainActor in Ads.afterGame(then: then) } }

    // MARK: New game

    func openGame() {
        gen += 1
        roller.cancel()
        let c = NEngine.cfg(variant)
        s = NEngine.newGame(variant)
        steps = []; redoList = []; prevTurns = []; rolls = []
        sel = nil; hint = nil; lastMove = nil; turnStart = nil; anim = nil; thinking = false
        phase = .opening
        if c.prevWinner, let w = lastWinner {
            s.turn = w
            dialog = LDialog(body: k("prevStarts", ["p": name(w)]), buttons: [.init(label: k("ok"), primary: true) { [weak self] in self?.beginTurn() }])
            return
        }
        var a = 0, b = 0
        repeat { a = NEngine.fairDie(); b = NEngine.fairDie() } while a == b
        s.turn = a > b ? 0 : 1
        Sfx.shared.play("dice")
        dialog = LDialog(caption: k("opening"), title: k("firstMove", ["p": name(s.turn)]), dice: [a, b],
                         body: k(c.useOpening ? "useOpening" : "rerollOpening"),
                         buttons: [.init(label: k("ok"), primary: true) { [weak self] in
            guard let self = self else { return }
            guard c.useOpening else { self.beginTurn(); return }
            let f = self.s.turn == 0 ? (a, b) : (b, a)
            self.s = NEngine.setDice(self.s.copy(), f.0, f.1)
            self.rolls.append([self.s.turn, f.0, f.1])
            if self.isBot(self.s.turn) { self.phase = .bot; self.botPlay() }
            else { self.turnStart = self.s.copy(); self.phase = .move; self.autoSelect() }
        }])
    }

    private func beginTurn() {
        sel = nil; hint = nil; steps = []; redoList = []; turnStart = nil
        if isBot(s.turn) { phase = .bot; after(0.65) { $0.botTurn() } } else { phase = .roll }
    }

    // MARK: The player

    func roll() {
        guard phase == .roll, roller.faces == nil else { return }
        let a = NEngine.fairDie(), b = NEngine.fairDie()
        if mode == .bot { NardyStats.shared.recordRoll(isBot: false, a, b) }
        rolls.append([s.turn, a, b])
        let g = gen
        roller.roll { [weak self] in
            guard let self = self, self.gen == g else { return }
            self.s = NEngine.setDice(self.s.copy(), a, b)
            self.turnStart = self.s.copy()
            self.phase = .move
            self.lastMove = nil
            self.autoSelect()
            self.autosave()
            if self.legal.isEmpty { self.autoPass() }
        }
    }

    private func autoSelect() {
        let f = Set(legal.map { $0.from })
        sel = f.count == 1 ? f.first : nil
    }

    private func autoPass() {
        say(k("noMovesPass"))
        let st = s
        after(1.5) { g in if g.s === st && g.phase == .move && g.legal.isEmpty { g.confirm() } }
    }

    private func fly(_ old: NGState, _ new: NGState, _ sec: Double) {
        Sfx.shared.play("move")
        guard let a = NMoveAnim.between(old, new, old.turn, sec) else { return }
        anim = a
        after(a.duration) { g in if g.anim == a { g.anim = nil } }
    }

    private func apply(_ st: NStep) {
        steps.append(s)
        redoList = []
        let old = s
        s = st.state
        sel = nil; hint = nil
        fly(old, s, 0.34)
        if NEngine.winner(s) >= 0 { finishGame(); return }
        autoSelect()
    }

    /// "Done": the turn goes to the other side.
    func confirm() {
        guard phase == .move, legal.isEmpty else { return }
        if let t = turnStart { prevTurns.append(t.copy()); if prevTurns.count > 30 { prevTurns.removeFirst() } }
        s = NEngine.endTurn(s)
        beginTurn()
        autosave()
    }

    enum Tap { case point(Int), bar, off }

    func tap(_ t: Tap) {
        guard phase == .move, anim == nil, dialog == nil else { return }
        let lg = legal
        if case .off = t {
            if let f = sel, let st = lg.filter({ $0.from == f && $0.to == 24 }).min(by: { $0.die < $1.die }) { apply(st); return }
            let offs = lg.filter { $0.to == 24 }
            if Set(offs.map { $0.from }).count == 1, let st = offs.min(by: { $0.die < $1.die }) { apply(st); return }
            Sfx.shared.play("err")
            return
        }
        var from = -1, isPoint = false
        if case .point(let b) = t { from = NEngine.pathOf(variant, s.turn, b); isPoint = true }
        if let f = sel, isPoint, let st = lg.first(where: { $0.from == f && $0.to == from }) { apply(st); return }
        if lg.contains(where: { $0.from == from }) { sel = sel == from ? nil : from; hint = nil }
        else if sel != nil { sel = nil }
        else { Sfx.shared.play("err") }
    }

    var canUndo: Bool { anim == nil && ((phase == .move && !steps.isEmpty) || ((phase == .move || phase == .roll) && !prevTurns.isEmpty && roller.faces == nil)) }
    var canRedo: Bool { anim == nil && phase == .move && !redoList.isEmpty }

    func undo() {
        guard canUndo else { return }
        if phase == .move && !steps.isEmpty {
            redoList.append(s); s = steps.removeLast(); sel = nil; hint = nil; autoSelect()
            return
        }
        let back: () -> Void = { [weak self] in
            guard let self = self, !self.prevTurns.isEmpty, self.phase == .move || self.phase == .roll else { return }
            let e = self.prevTurns.removeLast().copy()
            e.cube = self.s.cube; e.cubeOwner = self.s.cubeOwner
            self.s = e; self.turnStart = e.copy()
            self.steps = []; self.redoList = []; self.hint = nil; self.lastMove = nil; self.phase = .move
            self.autoSelect(); self.autosave()
        }
        if mode == .bot { rewarded(back) } else { back() }
    }

    func redo() {
        guard canRedo else { return }
        steps.append(s); s = redoList.removeLast(); sel = nil; hint = nil; autoSelect()
        if NEngine.winner(s) >= 0 { finishGame() }
    }

    var canHint: Bool { phase == .move && !legal.isEmpty && !thinking && anim == nil }
    func askHint() {
        guard canHint else { return }
        rewarded { [weak self] in
            guard let self = self, self.canHint else { return }
            let cur = self.s, g = self.gen, copy = cur.copy(), single = self.match.len == 1
            self.thinking = true
            DispatchQueue.global(qos: .userInitiated).async {
                let st = NEngine.aiChoose(copy, 3, single: single).first
                DispatchQueue.main.async {
                    guard self.gen == g else { return }
                    self.thinking = false
                    guard self.s === cur, let st = st else { return }
                    self.sel = st.from; self.hint = (st.from, st.to)
                }
            }
        }
    }

    // MARK: The bot

    private func botTurn() {
        guard phase == .bot else { return }
        if cubeAllowed && NEngine.canOffer(s, 1, false) && NEngine.botShouldDouble(s, 1, level) {
            let n = s.cube * 2
            dialog = LDialog(title: "×\(n)", body: k("botOffers", ["n": n]), buttons: [
                .init(label: k("take"), primary: true) { [weak self] in guard let self = self else { return }; self.s = self.s.copy(); self.s.cube = n; self.s.cubeOwner = 0; self.botRoll() },
                .init(label: k("drop")) { [weak self] in guard let self = self else { return }; self.endGame(1, self.s.cube, "rDrop") }
            ])
            return
        }
        botRoll()
    }

    private func botRoll() {
        let a = NEngine.fairDie(), b = NEngine.fairDie()
        NardyStats.shared.recordRoll(isBot: true, a, b)
        rolls.append([1, a, b])
        let g = gen
        roller.roll { [weak self] in
            guard let self = self, self.gen == g else { return }
            self.s = NEngine.setDice(self.s.copy(), a, b)
            self.botPlay()
        }
    }

    private func botPlay() {
        let start = s.copy(), g = gen, lv = level, t0 = Date(), single = match.len == 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let seq = NEngine.aiChoose(start, lv, single: single).map { $0.state }
            DispatchQueue.main.async {
                guard let self = self, self.gen == g else { return }
                if seq.isEmpty { self.say(k("noMovesPass")) }
                self.after(max(0, (seq.isEmpty ? 1.5 : 0.65) + t0.timeIntervalSinceNow)) { $0.botSteps(seq) }
            }
        }
    }

    private func botSteps(_ list: [NGState]) {
        guard phase == .bot else { return }
        guard let next = list.first else {
            s = NEngine.endTurn(s)
            beginTurn()
            autosave()
            return
        }
        let old = s
        s = next
        lastMove = next.lastMove
        fly(old, next, 0.42)
        if NEngine.winner(next) >= 0 { finishGame(); return }
        after(list.count > 1 ? 0.95 : 0.6) { $0.botSteps(Array(list.dropFirst())) }
    }

    // MARK: Doubling cube

    var canDouble: Bool { phase == .roll && roller.faces == nil && cubeAllowed && NEngine.canOffer(s, s.turn, false) }
    func offerDouble() {
        guard canDouble else { return }
        let p = s.turn, o = 1 - p, n = s.cube * 2
        let take: () -> Void = { [weak self] in guard let self = self else { return }; self.s = self.s.copy(); self.s.cube = n; self.s.cubeOwner = o; self.autosave() }
        if mode == .bot {
            if NEngine.botShouldTake(s, 1, level) { take(); say(k("botTook", ["n": n])) } else { say(k("botDropped")); endGame(0, s.cube, "rDrop") }
        } else {
            dialog = LDialog(title: "×\(n)", body: k("offerDouble", ["p": name(p), "n": n]), sub: name(o) + "?", buttons: [
                .init(label: k("take"), primary: true, run: take),
                .init(label: k("drop")) { [weak self] in guard let self = self else { return }; self.endGame(p, self.s.cube, "rDrop") }
            ])
        }
    }

    // MARK: End of the game and of the match

    private func finishGame() {
        let w = NEngine.winner(s)
        if w == 2 { endGame(2, 0, "drawWhy"); return }
        let base = NEngine.winScore(s, w)
        endGame(w, base * s.cube, s.mother >= 0 ? "rMother" : "r\(base)")
    }

    private func endGame(_ w: Int, _ pts: Int, _ how: String) {
        phase = .over
        if w < 2 { lastWinner = w; match.score[w] += pts }
        let over = match.score.contains { $0 >= match.len }
        if w < 2 {
            if match.crawford { match.crawford = false; match.crawUsed = true }
            else if !over && !match.crawUsed && match.len > 1 && match.score.contains(match.len - 1) { match.crawford = true }
            if mode == .bot { NardyStats.shared.recordResult(variant: variant, level: level, won: w == 0) }
        }
        after(0.4) { _ in Sfx.shared.play(w == 1 && self.mode == .bot ? "lose" : "win") }
        var head = w == 2 ? k("draw") : mode == .bot ? k(w == 0 ? "win" : "lose") : k("wins", ["p": name(w)])
        if over && match.len > 1 { head = mode == .bot ? k(w == 0 ? "matchWon" : "matchLost") : k("matchWins", ["p": name(w)]) }
        let cube = how.hasPrefix("rDrop") || s.cube == 1 || w == 2 ? "" : " × \(s.cube)"
        let sub = match.len > 1 ? k("score", ["a": match.score[0], "b": match.score[1]]) + " · " + k("matchTo", ["n": match.len]) + (match.crawford ? "\n" + k("crawford") : "") : nil
        let done = over || match.len == 1
        LStore.auto = done ? nil : snapshot()
        after(1.0) { g in
            g.dialog = LDialog(title: head, body: k(how) + cube + (pts > 0 ? "  +\(pts)" : ""), sub: sub, buttons: [
                .init(label: k(done ? "again" : "nextGame"), primary: true) { [weak g] in g?.betweenGames { if done { g?.match = LMatch(len: g?.match.len ?? 1); g?.lastWinner = nil }; g?.openGame() } },
                .init(label: k("menu")) { [weak g] in g?.betweenGames { g?.leave = true } }
            ])
        }
    }
    @Published var leave = false

    // MARK: Saves

    private func snapshot() -> LSave {
        LSave(mode: mode, variant: variant, level: level, cubeOn: cubeOn, match: match, lastWinner: lastWinner, s: NStatePayload(s),
              turnStart: turnStart.map { NStatePayload($0) }, steps: phase == .move ? steps.map { NStatePayload($0) } : [],
              prevTurns: prevTurns.suffix(10).map { NStatePayload($0) }, rolls: rolls,
              phase: phase == .move ? "move" : phase == .over ? "next" : "roll")
    }
    func autosave() { if phase != .over && phase != .opening && !Shots.active { LStore.auto = snapshot() } }
    var canSave: Bool { (phase == .move || phase == .roll) && roller.faces == nil }
    func save() {
        guard canSave else { return }
        var l = LStore.saves
        if l.count >= 10 { say(k("saveFull")); return }
        l.insert(snapshot(), at: 0)
        LStore.saves = l
        say("💾 " + k("saved"))
    }

    // MARK: Texts and the board

    var status: String {
        switch phase {
        case .roll: return mode == .bot ? k("youRoll") : k("rollPrompt", ["p": name(s.turn)])
        case .move:
            let tail = !legal.isEmpty ? k(mode == .bot ? "youPick" : "pick") : k(s.left.isEmpty ? "allUsed" : "noMoves")
            return mode == .bot ? tail : name(s.turn) + " — " + tail
        case .bot: return k("botMoves")
        default: return ""
        }
    }

    var boardSnapshot: NardyBoardSnapshot {
        let v = variant, me = s.turn, lg = anim == nil ? legal : []
        var points = [NardyPointStack](repeating: NardyPointStack(), count: 24)
        for b in 0..<24 {
            let i0 = NEngine.pathOf(v, 0, b), i1 = NEngine.pathOf(v, 1, b)
            points[b] = NardyPointStack(n0: s.pos[0][i0], n1: s.pos[1][i1], pin0: s.pin[0][i0] != 0, pin1: s.pin[1][i1] != 0)
        }
        let cfg = NEngine.cfg(v)
        var n = NardyBoardSnapshot(points: points, bar0: s.bar[0], bar1: s.bar[1], off0: s.off[0], off1: s.off[1], mySeat: me,
                                   movablePoints: Set(lg.filter { $0.from >= 0 }.map { NEngine.boardOf(v, me, $0.from) }), movableBar: lg.contains { $0.from == -1 },
                                   showCube: cubeOn, cube: s.cube, cubeOwner: s.cubeOwner, sameDirection: cfg.same, hintPoint: nil, anim: anim)
        if let f = sel, anim == nil {
            n.selected = f == -1 ? -1 : NEngine.boardOf(v, me, f)
            for st in lg where st.from == f { if st.to == 24 { n.offTarget = true } else { n.targets.insert(NEngine.boardOf(v, me, st.to)) } }
            if let h = hint, h.from == f, h.to < 24 { n.hintTarget = NEngine.boardOf(v, me, h.to) }
        }
        if let m = lastMove, m.from >= 0, m.to < 24 { n.lastFrom = NEngine.boardOf(v, m.p, m.from); n.lastTo = NEngine.boardOf(v, m.p, m.to) }
        return n
    }

    #if DEBUG
    func demo() {
        started = true
        s = Shots.midGame(variant); phase = .move; steps = [s]
        if let f = legal.last?.from { sel = f }
    }
    #endif
}
