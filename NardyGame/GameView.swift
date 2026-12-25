import SwiftUI
import CryptoKit
import Security

// MARK: - Network payloads (host-authoritative, same pattern as Durak/Domino's
// NetworkGameEngine: only the host ever mutates `NGState`; it broadcasts the
// full state after every change, and a guest sends small move intents back.
// The doubling cube is vs-bot only in this build — see
// `NardyGameController.offerDouble()`. Dice VALUES, though, are never picked
// by either side alone: see `FairDice` below, a 1:1 port of Android's
// commit-reveal protocol in NetPlay.kt.)

struct NStatePayload: Codable {
    var variant: NVariant
    var pos0: [Int]; var pos1: [Int]
    var pin0: [Int]; var pin1: [Int]
    var frozen: [Int]
    var bar: [Int]
    var off: [Int]
    var turn: Int
    var dice: [Int]
    var left: [Int]
    var headUsed: Int
    var turnsTaken: [Int]
    var mother: Int
    var cube: Int
    var cubeOwner: Int
    // Carried alongside the state so a win by cube-drop (not detectable from
    // NGState alone) reaches the other device too.
    var winnerSeat: Int? = nil
    var winnerPoints: Int? = nil

    init(_ s: NGState) {
        variant = s.v
        pos0 = s.pos[0]; pos1 = s.pos[1]
        pin0 = s.pin[0]; pin1 = s.pin[1]
        frozen = s.frozen
        bar = s.bar
        off = s.off
        turn = s.turn
        dice = s.dice
        left = s.left
        headUsed = s.headUsed
        turnsTaken = s.turnsTaken
        mother = s.mother
        cube = s.cube
        cubeOwner = s.cubeOwner
    }

    func toState() -> NGState {
        NGState(v: variant, pos: [pos0, pos1], pin: [pin0, pin1], frozen: frozen, bar: bar, off: off,
                turn: turn, dice: dice, left: left, headUsed: headUsed, turnsTaken: turnsTaken,
                puzzle: false, lastMove: nil, mother: mother, cube: cube, cubeOwner: cubeOwner)
    }
}

struct NIntent: Codable {
    var from: Int
    var die: Int
}

struct NDiceCommit: Codable { var n: String; var hash: String }
struct NDiceSeed: Codable { var n: String; var seed: String }

struct NNetMessage: Codable {
    var deal: NStatePayload? = nil
    var intent: NIntent? = nil
    // Cube over network: the mover sends `cubeOffer`; since only the host
    // mutates shared state, a guest's decision travels back as `cubeDecision`
    // for the host to apply (see NardyGameController's network cube methods).
    var cubeOffer: Bool? = nil
    var cubeDecision: Bool? = nil
    // Fair dice (commit-reveal) — see `FairDice` and `NardyGameController`'s
    // roll methods for the three-message exchange these carry.
    var diceCommit: NDiceCommit? = nil
    var diceSeedAnswer: NDiceSeed? = nil
    var diceReveal: NDiceSeed? = nil
}

/// Fair dice for two phones (commit–reveal) — 1:1 port of Android's `FairDice`
/// object in NetPlay.kt. The roller commits to sha256(seedA); the other side
/// answers with its own seedB (chosen before it has seen seedA); the roller
/// then reveals seedA. Neither side can bias the result: the committer can't
/// change seedA after seeing seedB (the hash already locked it in), and the
/// answerer picked seedB before it ever saw seedA. dice = f(seedA, seedB, n).
/// `n` is a per-exchange nonce (a UUID here, rather than Android's monotonic
/// counter — the two platforms never play cross-protocol, so only uniqueness
/// within one match matters).
enum FairDice {
    static func seed() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha(_ s: String) -> String {
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Rejection-sampled against 252 (6*42) so every die face stays equally
    /// likely, exactly like the Kotlin original's `v < 252` guard.
    static func dice(_ seedA: String, _ seedB: String, _ n: String) -> (Int, Int) {
        var out: [Int] = []
        var round = 0
        while out.count < 2 {
            let input = "\(seedA):\(seedB):\(n):\(round)"
            let digest = SHA256.hash(data: Data(input.utf8))
            for byte in digest {
                let v = Int(byte)
                if v < 252 && out.count < 2 { out.append(v % 6 + 1) }
            }
            round += 1
        }
        return (out[0], out[1])
    }
}

/// Drives one match for every variant (long/short/tavla/plakoto/fevga) against
/// a bot, or over `MultiplayerManager` — seat 0 is always the local human in
/// single-player, or the host in multiplayer; seat 1 is the bot, or the guest.
final class NardyGameController: ObservableObject {
    @Published var state: NGState
    @Published var cubeOfferPending = false // vs-bot only: bot offered, human must respond
    @Published var incomingCubeOffer = false // network only: the opponent offered, this device's human must respond
    @Published var winnerSeat: Int? = nil {
        didSet {
            guard let w = winnerSeat, oldValue == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [localSeat] in Sfx.shared.play(w == localSeat ? "win" : "lose") }
        }
    }
    @Published var winnerPoints: Int = 0
    @Published var anim: NMoveAnim? = nil   // the checker that is moving now
    @Published var noMoves = false          // the roll gives no legal move: shown for a moment, then the turn passes
    @Published private(set) var busy = false // dice or a checker are moving, or the bot is playing
    let roller = DiceRoller()
    private var game = 0                    // changes with every new match, so that delayed steps of an old one stop
    @Published var isRollPending = false // network only: fair-dice commit/reveal exchange in flight

    /// The rules of the shared state: a guest always plays by the rules the host has chosen.
    var variant: NVariant { state.v }
    let botLevel: Int
    let multiplayer: MultiplayerManager?
    let localSeat: Int // 0 if single-player or host; 0 or 1 if multiplayer guest resolved to 1

    // Fair-dice exchange state (see `FairDice`): at most one of these is set
    // at a time, depending on whether this device committed (is rolling) or
    // is the one answering someone else's commit.
    private var myRollSeed: (n: String, seed: String)? = nil
    private var pendingAnswer: (n: String, hash: String, seed: String)? = nil

    init(variant: NVariant, botLevel: Int, multiplayer: MultiplayerManager? = nil, localSeat: Int = 0) {
        self.botLevel = botLevel
        self.multiplayer = multiplayer
        self.localSeat = localSeat
        self.state = NEngine.newGame(variant)
        setupReceiver()
        if multiplayer != nil && localSeat == 0 {
            broadcast()
        }
    }

    // MARK: - Turn queries

    func canRoll(seat: Int) -> Bool {
        state.turn == seat && state.dice.isEmpty && winnerSeat == nil && !cubeOfferPending && !isRollPending && !busy
    }

    func canOfferDouble(seat: Int) -> Bool {
        !busy && multiplayer == nil && seat == 0 && NEngine.canOffer(state, 0, false) && state.dice.isEmpty && winnerSeat == nil
    }

    /// Physical board points (0...23) the given seat may currently move a
    /// checker from, plus a synthetic "bar" entry when true is included.
    func movable(seat: Int) -> (points: Set<Int>, bar: Bool) {
        guard state.turn == seat, winnerSeat == nil, !state.dice.isEmpty, !busy else { return ([], false) }
        var pts = Set<Int>(); var bar = false
        for step in NEngine.legalSteps(state) {
            if step.from == -1 { bar = true }
            else { pts.insert(NEngine.boardOf(variant, seat, step.from)) }
        }
        return (pts, bar)
    }

    // MARK: - Rolling

    func requestRoll(seat: Int) {
        guard canRoll(seat: seat) else { return }
        if multiplayer == nil {
            performRoll()
        } else {
            guard seat == localSeat else { return }
            beginFairRoll()
        }
    }

    private func performRoll() {
        let a = NEngine.fairDie(); let b = NEngine.fairDie()
        NardyStats.shared.recordRoll(isBot: false, a, b)
        busy = true
        roller.roll { [weak self] in
            guard let self = self else { return }
            self.busy = false
            self.applyRolledDice(a, b)
        }
    }

    private func after(_ seconds: Double, _ run: @escaping (NardyGameController) -> Void) {
        let id = game
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, self.game == id else { return }
            run(self)
        }
    }

    private func applyRolledDice(_ a: Int, _ b: Int) {
        state = NEngine.setDice(state, a, b)
        guard NEngine.legalSteps(state).isEmpty else { return }
        noMoves = true
        busy = true
        after(1.6) { c in
            c.noMoves = false
            c.busy = false
            c.state = NEngine.endTurn(c.state)
            c.checkWinner()
            if c.multiplayer == nil { c.botTurnIfNeeded() } else { c.broadcast() }
        }
    }

    /// Shows the step between two states with a flying checker and its sound.
    private func animate(_ old: NGState, _ new: NGState, _ p: Int, _ seconds: Double) {
        guard let a = NMoveAnim.between(old, new, p, seconds) else { return }
        anim = a
        Sfx.shared.play("move")
        after(a.duration) { c in if c.anim == a { c.anim = nil } }
    }

    // MARK: - Fair dice over network (see `FairDice`)

    /// Kick off a commit-reveal exchange for this device's own roll. Whoever
    /// is NOT rolling answers automatically from `setupReceiver`'s `diceCommit`
    /// branch below.
    private func beginFairRoll() {
        guard !isRollPending else { return }
        isRollPending = true
        let seedA = FairDice.seed()
        let n = UUID().uuidString
        myRollSeed = (n, seedA)
        multiplayer?.send(NNetMessage(diceCommit: NDiceCommit(n: n, hash: FairDice.sha(seedA))))
    }

    /// Only the host ever mutates the shared `state` (same invariant as every
    /// other mutation in this controller) — whichever device finishes the
    /// commit-reveal exchange computes the identical (a, b) locally, but only
    /// the host applies it and broadcasts; the guest just waits for that.
    private func applyFairRoll(_ a: Int, _ b: Int) {
        guard localSeat == 0 else { return }
        roller.roll {}  // the values are already fixed and sent; the dice only tumble on the screen
        applyRolledDice(a, b)
        broadcast()
    }

    // MARK: - Doubling cube (vs bot only)

    func offerDouble() {
        guard canOfferDouble(seat: 0) else { return }
        if NEngine.botShouldTake(state, 1) {
            state.cube *= 2
            state.cubeOwner = 1
            objectWillChange.send()
        } else {
            endGameVsBot(winner: 0, points: state.cube)
        }
    }

    func respondToBotCubeOffer(accept: Bool) {
        guard cubeOfferPending else { return }
        cubeOfferPending = false
        if accept {
            state.cube *= 2
            state.cubeOwner = 0
            objectWillChange.send()
            playBotTurn()
        } else {
            endGameVsBot(winner: 1, points: state.cube)
        }
    }

    /// Records vs-bot stats once, from every path that can end such a game
    /// (an engine win, or either side dropping a cube offer).
    private func endGameVsBot(winner: Int, points: Int) {
        winnerSeat = winner
        winnerPoints = points
        NardyStats.shared.recordResult(variant: variant, level: botLevel, won: winner == 0)
    }

    // MARK: - Doubling cube over network (both seats; only the host mutates
    // shared state, so a non-host's decision is relayed back for the host to apply)

    func canOfferDoubleNetwork(seat: Int) -> Bool {
        multiplayer != nil && state.turn == seat && NEngine.canOffer(state, seat, false)
            && state.dice.isEmpty && winnerSeat == nil && !incomingCubeOffer
    }

    func offerDoubleNetwork(seat: Int) {
        guard canOfferDoubleNetwork(seat: seat) else { return }
        multiplayer?.send(NNetMessage(cubeOffer: true))
    }

    /// Called on whichever device is showing the "opponent offered to double" alert.
    func respondToNetworkCubeOffer(accept: Bool) {
        guard incomingCubeOffer else { return }
        incomingCubeOffer = false
        if localSeat == 0 {
            applyCubeDecision(accept: accept, offererSeat: 1)
        } else {
            multiplayer?.send(NNetMessage(cubeDecision: accept))
        }
    }

    /// Host-only: apply a cube accept/drop and broadcast the result.
    private func applyCubeDecision(accept: Bool, offererSeat: Int) {
        if accept {
            state.cube *= 2
            state.cubeOwner = 1 - offererSeat
            objectWillChange.send()
        } else {
            winnerSeat = offererSeat
            winnerPoints = state.cube
        }
        broadcast()
    }

    // MARK: - Human move

    /// `physical` is a board point 0...23, or -1 to enter from the bar.
    func tapPoint(_ physical: Int, seat: Int) {
        guard winnerSeat == nil, state.turn == seat, !state.dice.isEmpty else { return }
        let ownFrom = physical == -1 ? -1 : NEngine.pathOf(variant, seat, physical)
        guard !busy, anim == nil else { return }
        let candidates = NEngine.legalSteps(state).filter { $0.from == ownFrom }
        guard let chosen = candidates.sorted(by: { a, b in
            let aOff = a.to == 24; let bOff = b.to == 24
            if aOff != bOff { return aOff }
            return a.die < b.die
        }).first else { Sfx.shared.play("err"); return }

        if multiplayer == nil {
            applyAndContinue(chosen.state)
            botTurnIfNeeded()
        } else if localSeat == 0 {
            guard seat == 0 else { return }
            applyAndContinue(chosen.state)
            broadcast()
        } else {
            guard seat == localSeat else { return }
            multiplayer?.send(NNetMessage(intent: NIntent(from: ownFrom, die: chosen.die)))
        }
    }

    private func applyAndContinue(_ next: NGState) {
        animate(state, next, state.turn, 0.34)
        state = next
        if state.left.isEmpty || NEngine.isDraw(state) || NEngine.legalSteps(state).isEmpty {
            state = NEngine.endTurn(state)
            checkWinner()
        }
    }

    private func checkWinner() {
        let w = NEngine.winner(state)
        if w >= 0 {
            let points = NEngine.winScore(state, w) * state.cube
            if multiplayer == nil {
                endGameVsBot(winner: w, points: points)
            } else {
                winnerSeat = w
                winnerPoints = points
            }
        }
    }

    // MARK: - Bot (single-player only)

    private func botTurnIfNeeded() {
        guard multiplayer == nil, state.turn == 1, winnerSeat == nil else { return }
        busy = true
        after(0.65) { c in
            guard c.winnerSeat == nil else { c.busy = false; return }
            if NEngine.canOffer(c.state, 1, false) && NEngine.botShouldDouble(c.state, 1) {
                c.busy = false
                c.cubeOfferPending = true
                return
            }
            c.playBotTurn()
        }
    }

    private func playBotTurn() {
        let a = NEngine.fairDie(); let b = NEngine.fairDie()
        NardyStats.shared.recordRoll(isBot: true, a, b)
        busy = true
        roller.roll { [weak self] in
            guard let self = self else { return }
            self.state = NEngine.setDice(self.state, a, b)
            let seq = NEngine.aiChoose(self.state, self.botLevel).map { $0.state }
            self.noMoves = seq.isEmpty
            self.after(seq.isEmpty ? 1.6 : 0.6) { $0.playBotSteps(seq) }
        }
    }

    /// The bot moves one checker at a time, so that the player can follow it.
    private func playBotSteps(_ steps: [NGState]) {
        guard let next = steps.first, NEngine.winner(state) < 0 else {
            noMoves = false
            busy = false
            state = NEngine.endTurn(state)
            checkWinner()
            return
        }
        animate(state, next, 1, 0.42)
        state = next
        after(steps.count > 1 ? 0.95 : 0.6) { $0.playBotSteps(Array(steps.dropFirst())) }
    }

    #if DEBUG
    /// For the check pictures: a checker stopped half-way.
    func demo() {
        guard let st = NEngine.legalSteps(state).first, var a = NMoveAnim.between(state, st.state, state.turn, 100) else { return }
        a.start = Date().addingTimeInterval(-50)
        a.duration = 100
        state = st.state
        anim = a
    }
    #endif

    func newMatch() {
        game += 1
        roller.cancel()
        anim = nil
        noMoves = false
        busy = false
        state = NEngine.newGame(variant)
        winnerSeat = nil
        winnerPoints = 0
        cubeOfferPending = false
        incomingCubeOffer = false
        isRollPending = false
        myRollSeed = nil
        pendingAnswer = nil
        if multiplayer != nil && localSeat == 0 { broadcast() }
    }

    // MARK: - Networking plumbing

    private func broadcast() {
        var payload = NStatePayload(state)
        if let ws = winnerSeat {
            payload.winnerSeat = ws
            payload.winnerPoints = winnerPoints
        }
        multiplayer?.send(NNetMessage(deal: payload))
    }

    private func setupReceiver() {
        guard let mp = multiplayer else { return }
        mp.onReceive = { [weak self] data in
            guard let self = self, let msg = try? JSONDecoder().decode(NNetMessage.self, from: data) else { return }
            DispatchQueue.main.async {
                if let deal = msg.deal {
                    let old = self.state, new = deal.toState()
                    self.state = new
                    if old.dice.isEmpty && !new.dice.isEmpty { self.roller.roll {} } else { self.animate(old, new, old.turn, 0.42) }
                    self.noMoves = !new.dice.isEmpty && deal.winnerSeat == nil && NEngine.legalSteps(new).isEmpty
                    if let ws = deal.winnerSeat {
                        self.winnerSeat = ws
                        self.winnerPoints = deal.winnerPoints ?? 0
                    } else {
                        self.checkWinner()
                    }
                } else if let intent = msg.intent, self.localSeat == 0 {
                    self.hostApplyIntent(intent)
                } else if msg.cubeOffer == true {
                    self.incomingCubeOffer = true
                } else if let decision = msg.cubeDecision, self.localSeat == 0 {
                    self.applyCubeDecision(accept: decision, offererSeat: 0)
                } else if let commit = msg.diceCommit {
                    // The other device is rolling; answer with our own seed,
                    // chosen before we've seen theirs.
                    let seedB = FairDice.seed()
                    self.pendingAnswer = (commit.n, commit.hash, seedB)
                    self.multiplayer?.send(NNetMessage(diceSeedAnswer: NDiceSeed(n: commit.n, seed: seedB)))
                } else if let answer = msg.diceSeedAnswer, let mine = self.myRollSeed, mine.n == answer.n {
                    // We're the roller: now that both seeds exist, reveal ours
                    // and compute the (now-fixed) result.
                    self.myRollSeed = nil
                    self.isRollPending = false
                    self.multiplayer?.send(NNetMessage(diceReveal: NDiceSeed(n: mine.n, seed: mine.seed)))
                    let (a, b) = FairDice.dice(mine.seed, answer.seed, mine.n)
                    self.applyFairRoll(a, b)
                } else if let reveal = msg.diceReveal, let pending = self.pendingAnswer, pending.n == reveal.n {
                    // We were the answerer: verify the commitment before
                    // trusting the revealed seed, then compute the same result.
                    self.pendingAnswer = nil
                    guard FairDice.sha(reveal.seed) == pending.hash else { return }
                    let (a, b) = FairDice.dice(reveal.seed, pending.seed, reveal.n)
                    self.applyFairRoll(a, b)
                }
            }
        }
    }

    private func hostApplyIntent(_ intent: NIntent) {
        guard state.turn == 1, winnerSeat == nil, !busy else { return }
        let candidates = NEngine.legalSteps(state).filter { $0.from == intent.from && $0.die == intent.die }
        guard let chosen = candidates.first else { return }
        applyAndContinue(chosen.state)
        broadcast()
    }
}

// MARK: - Board UI

struct GameView: View {
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var boardTheme = NardyBoardTheme.shared
    @StateObject private var controller: NardyGameController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vSize
    @ObservedObject private var sfx = Sfx.shared
    @State private var showThemePicker = false
    @State private var leavingGame = false

    private let localSeat: Int

    private let night = Color(red: 0.05, green: 0.16, blue: 0.20)
    private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)
    private let turquoise = Color(red: 0.17, green: 0.56, blue: 0.55)
    private let sand = Color(red: 0.95, green: 0.90, blue: 0.78)
    private let boardDark = Color(red: 0.10, green: 0.26, blue: 0.27)
    private let boardLight = Color(red: 0.15, green: 0.35, blue: 0.35)

    init(store: StoreManager, variant: NVariant, botLevel: Int, multiplayer: MultiplayerManager? = nil, localSeat: Int = 0) {
        self.store = store
        self.localSeat = localSeat
        _controller = StateObject(wrappedValue: NardyGameController(
            variant: variant, botLevel: botLevel, multiplayer: multiplayer, localSeat: localSeat))
    }

    private var mySeat: Int { localSeat }

    /// iPhone on its side: the board on the left, everything else in a column on the right.
    private var isWide: Bool { vSize == .compact }

    var body: some View {
        ZStack {
            night.ignoresSafeArea()
            if isWide {
                HStack(spacing: 12) {
                    boardView
                    sidePanel.frame(width: 148)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            } else {
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    header
                    cubeRow
                    diceAndBarRow
                        .padding(.horizontal, 16)
                    boardView
                        .padding(.horizontal, 10)
                    footer
                    Spacer(minLength: 0)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { sfx.enabled.toggle() } label: { Image(systemName: sfx.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill") }
                    .accessibilityLabel(t("Sound", "Звук"))
            }
        }
        #if DEBUG
        .onAppear {
            guard Shots.active else { return }
            controller.state = Shots.midGame(controller.variant)
            if Shots.theme == "move" { controller.demo() }
            if Shots.name == "themes" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showThemePicker = true } }
        }
        #endif
        .alert(t("Double offered", "Предложено удвоение"), isPresented: $controller.cubeOfferPending) {
            Button(t("Take", "Принять")) { controller.respondToBotCubeOffer(accept: true) }
            Button(t("Drop", "Отказаться"), role: .destructive) { controller.respondToBotCubeOffer(accept: false) }
        } message: {
            Text(t("The bot offers to double the stakes to {0}.", "Бот предлагает удвоить ставку до {0}.", controller.state.cube * 2))
        }
        .alert(t("Double offered", "Предложено удвоение"), isPresented: $controller.incomingCubeOffer) {
            Button(t("Take", "Принять")) { controller.respondToNetworkCubeOffer(accept: true) }
            Button(t("Drop", "Отказаться"), role: .destructive) { controller.respondToNetworkCubeOffer(accept: false) }
        } message: {
            Text(t("Your opponent offers to double the stakes to {0}.", "Соперник предлагает удвоить ставку до {0}.", controller.state.cube * 2))
        }
        .alert(t("Game Over", "Игра окончена"), isPresented: Binding(get: { controller.winnerSeat != nil && !leavingGame && controller.anim == nil }, set: { _ in })) {
            Button(t("New Game", "Новая игра")) {
                if controller.multiplayer == nil {
                    leavingGame = true
                    Ads.afterGame {
                        controller.newMatch()
                        leavingGame = false
                    }
                } else {
                    controller.newMatch()
                }
            }
            Button(t("To Menu", "В меню")) {
                if controller.multiplayer == nil {
                    leavingGame = true
                    Ads.afterGame { dismiss() }
                } else {
                    dismiss()
                }
            }
        } message: {
            Text(alertMessage)
        }
        .sheet(isPresented: $showThemePicker) {
            NardyThemePickerView().environment(\.layoutDirection, lang.direction)
        }
    }

    private var sidePanel: some View {
        VStack(spacing: 8) {
            Text(variantTitle).font(.caption.bold()).foregroundStyle(turquoise)
            Text(headerTurnText).font(.headline).foregroundStyle(gold)
            Spacer(minLength: 0)
            HStack(spacing: 8) { DiceView(state: controller.state, roller: controller.roller) }.environment(\.layoutDirection, .leftToRight)
            rollControl
            if controller.state.bar[0] > 0 || controller.state.bar[1] > 0 { barButton }
            cubeRow
            Spacer(minLength: 0)
            Group {
                Text(t("White off: {0}/15", "Белые вне: {0}/15", controller.state.off[0]))
                Text(t("Black off: {0}/15", "Чёрные вне: {0}/15", controller.state.off[1]))
            }
            .font(.caption)
            .foregroundStyle(sand)
            if let mp = controller.multiplayer {
                Text(multiplayerStatusText(mp)).font(.caption2).foregroundStyle(sand.opacity(0.6)).lineLimit(2)
            } else {
                newGameButton.font(.subheadline).foregroundStyle(sand).frame(minHeight: 36)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var newGameButton: some View {
        Button {
            controller.newMatch()
        } label: {
            Label(t("New Game", "Новая игра"), systemImage: "arrow.counterclockwise")
        }
    }

    private var variantTitle: String {
        switch controller.variant {
        case .long: return t("Long Nardy", "Длинные нарды")
        case .short: return t("Backgammon", "Короткие нарды")
        case .tavla: return t("Tavla", "Тавла")
        case .plakoto: return t("Plakoto", "Плакото")
        case .fevga: return t("Fevga", "Февга")
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(variantTitle)
                .font(.caption.bold())
                .foregroundStyle(turquoise)
            HStack {
                Text(t("White off: {0}/15", "Белые вне: {0}/15", controller.state.off[0]))
                    .foregroundStyle(sand)
                Spacer()
                Text(headerTurnText)
                    .font(.headline)
                    .foregroundStyle(gold)
                Spacer()
                Text(t("Black off: {0}/15", "Чёрные вне: {0}/15", controller.state.off[1]))
                    .foregroundStyle(sand)
            }
            .font(.caption)
        }
        .padding(.horizontal, 16)
    }

    private var headerTurnText: String {
        if controller.multiplayer != nil {
            return controller.state.turn == mySeat ? t("Your turn", "Ваш ход") : t("Opponent's turn", "Ход соперника")
        }
        return controller.state.turn == 0 ? t("Your turn", "Ваш ход") : t("Bot's turn", "Ход бота")
    }

    private var alertMessage: String {
        guard let w = controller.winnerSeat else { return "" }
        if w == 2 { return k("draw") + ". " + k("drawWhy") }
        let who: String
        if controller.multiplayer != nil {
            who = w == mySeat ? t("You won!", "Вы победили!") : t("Opponent won!", "Соперник победил!")
        } else {
            who = w == 0 ? t("You won!", "Вы победили!") : t("Bot won!", "Бот победил!")
        }
        return "\(who) (" + t("{0} pts", "{0} очк.", controller.winnerPoints) + ")"
    }

    @ViewBuilder
    private var cubeRow: some View {
        if controller.canOfferDouble(seat: mySeat) {
            Button {
                controller.offerDouble()
            } label: {
                Label(t("Double (cube: {0})", "Удвоить (куб: {0})", controller.state.cube), systemImage: "cube")
                    .font(.caption.bold())
                    .foregroundStyle(night)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(gold))
            }
        } else if controller.canOfferDoubleNetwork(seat: mySeat) {
            Button {
                controller.offerDoubleNetwork(seat: mySeat)
            } label: {
                Label(t("Double (cube: {0})", "Удвоить (куб: {0})", controller.state.cube), systemImage: "cube")
                    .font(.caption.bold())
                    .foregroundStyle(night)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(gold))
            }
        } else if controller.variant == .short && controller.state.cube > 1 {
            Text(t("Cube: {0}", "Куб: {0}", controller.state.cube))
                .font(.caption.bold())
                .foregroundStyle(gold)
        }
    }

    private var diceAndBarRow: some View {
        HStack(spacing: 14) {
            HStack(spacing: 10) { DiceView(state: controller.state, roller: controller.roller) }.environment(\.layoutDirection, .leftToRight)
            rollControl
            Spacer()
            if controller.state.bar[0] > 0 || controller.state.bar[1] > 0 {
                barButton
            }
        }
        .frame(minHeight: 34)
    }

    @ViewBuilder
    private var rollControl: some View {
        if controller.noMoves {
            Text(t("No moves — the turn passes", "Ходов нет — ход переходит")).font(.caption.bold()).foregroundStyle(gold).lineLimit(2).multilineTextAlignment(.center)
        } else if controller.canRoll(seat: mySeat) {
            Button {
                controller.requestRoll(seat: mySeat)
            } label: {
                Label(t("Roll", "Бросить"), systemImage: "dice.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(night)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(turquoise))
            }
        } else if controller.isRollPending {
            Label(t("Fair roll…", "Честный бросок…"), systemImage: "checkmark.shield")
                .font(.caption.bold())
                .foregroundStyle(turquoise)
        }
    }

    private var barButton: some View {
        let movable = movableInfo
        let canEnter = movable.bar && controller.state.bar[mySeat] > 0
        return Button {
            guard canEnter else { return }
            controller.tapPoint(-1, seat: mySeat)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                if controller.state.bar[0] > 0 { checkerBadge(count: controller.state.bar[0], color: sand) }
                if controller.state.bar[1] > 0 { checkerBadge(count: controller.state.bar[1], color: Color(white: 0.2)) }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.06))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(canEnter ? turquoise : .clear, lineWidth: 2))
            )
        }
        .disabled(!canEnter)
    }

    private var movableInfo: (points: Set<Int>, bar: Bool) { controller.movable(seat: mySeat) }

    private var boardView: some View {
        NardyBoardCanvas(
            snapshot: controller.boardSnapshot,
            theme: boardTheme.id,
            onTapPoint: { physical in controller.tapPoint(physical, seat: mySeat) },
            onTapBar: { controller.tapPoint(-1, seat: mySeat) },
            flat: true
        )
        .aspectRatio(NardyBoardGeo.W / NardyBoardGeo.H, contentMode: .fit)
        .background(boardDark.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(gold.opacity(0.4), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button {
                showThemePicker = true
            } label: {
                Image(systemName: "paintpalette.fill")
                    .font(.caption)
                    .foregroundStyle(gold)
                    .padding(8)
                    .background(Circle().fill(night.opacity(0.7)))
            }
            .padding(6)
        }
    }

    private func checkerBadge(count: Int, color: Color, pinned: Bool = false) -> some View {
        ZStack {
            Circle().fill(color).frame(width: 22, height: 22)
                .overlay(Circle().stroke(pinned ? .red : gold.opacity(0.6), lineWidth: pinned ? 2 : 1))
            Text("\(count)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(color == sand ? night : sand)
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if controller.multiplayer == nil {
                newGameButton
            }
            Spacer()
            if let mp = controller.multiplayer {
                Text(multiplayerStatusText(mp))
                    .font(.caption)
                    .foregroundStyle(sand.opacity(0.6))
            } else if !store.isPremium {
                Text(t("Ads shown in free version", "Реклама в бесплатной версии"))
                    .font(.caption)
                    .foregroundStyle(sand.opacity(0.5))
            }
        }
        .foregroundStyle(sand)
        .padding(.horizontal, 18)
    }

    private func multiplayerStatusText(_ mp: MultiplayerManager) -> String {
        if case .connected(let name) = mp.state {
            return t("Connected: {0}", "Подключено: {0}", name)
        }
        return t("Connection lost", "Соединение прервано")
    }
}

struct PremiumView: View {
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @Environment(\.dismiss) private var dismiss

    private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)

    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 24) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(gold)
                    .padding(.top, 24)

                Text("Silk Road Premium")
                    .font(.title2.bold())

                VStack(alignment: .leading, spacing: 12) {
                    featureRow(t("No ads", "Без рекламы"))
                    featureRow(t("Hints without ads", "Подсказки без рекламы"))
                    featureRow(t("Local multiplayer over Wi-Fi/Bluetooth", "Локальный мультиплеер по Wi-Fi/Bluetooth"))
                    featureRow(t("One-time purchase — yours forever", "Разовая покупка — навсегда"))
                }
                .padding(.horizontal, 24)

                if store.isPremium {
                    Label(t("Premium already active", "Premium уже активен"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    Button {
                        Task { await store.purchasePremium() }
                    } label: {
                        Text(t("Buy for {0}", "Купить за {0}", store.priceText))
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(gold)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24)

                    Button(t("Restore Purchases", "Восстановить покупки")) {
                        Task { await store.restorePurchases() }
                    }
                    .font(.footnote)
                }

                if let err = store.purchaseErrorMessage {
                    Text(err).font(.caption).foregroundStyle(.red)
                }

                LegalLinks(color: .secondary)
            }
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("Close", "Закрыть")) { dismiss() }
                }
            }
        }
    }

    private func featureRow(_ text: String) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(text)
        }
    }
}

#Preview {
    GameView(store: StoreManager(), variant: .long, botLevel: 1)
}
