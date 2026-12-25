import SwiftUI

enum DailyPuzzlePhase {
    case loading, alreadySolved, intro, playing, failed, solved, unavailable
}

/// Daily bear-off puzzle (always Long Nardy, solo) — same Mulberry32-seeded
/// generator as Android, so both platforms get the identical puzzle each day.
/// Mirrors GameController.kt's startPuzzle/puzzleNextTurn/puzzleSolved flow.
/// Uses @Published (like NardyGameController) rather than @State directly on
/// the reference-type NGState, so every mutation reliably triggers a redraw.
final class DailyPuzzleController: ObservableObject {
    @Published var phase: DailyPuzzlePhase = .loading
    @Published var state: NGState = NEngine.newGame(.long)
    @Published var turnIndex = 0
    @Published var hintFrom: Int?
    @Published var dailyRecord = NardyDaily.info()

    @Published var anim: NMoveAnim? = nil
    let roller = DiceRoller()

    var puzzle: NPuzzle?
    private var undoStack: [NGState] = []
    private var isReplay = false

    let dateNum = NardyDaily.todayNum()

    func checkToday() {
        dailyRecord = NardyDaily.info()
        if dailyRecord.last == dateNum {
            phase = .alreadySolved
        } else {
            start(replay: false)
        }
    }

    func start(replay: Bool) {
        isReplay = replay
        phase = .loading
        let d = dateNum
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let pz = NEngine.makePuzzle(d)
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let pz = pz else { self.phase = .unavailable; return }
                self.puzzle = pz
                self.phase = .intro
            }
        }
    }

    func beginPlaying() {
        guard let pz = puzzle else { return }
        let s = pz.start.copy()
        state = NEngine.setDice(s, pz.dice[0][0], pz.dice[0][1])
        turnIndex = 0
        undoStack = []
        hintFrom = nil
        anim = nil
        phase = .playing
        roller.roll {}
    }

    var movablePoints: Set<Int> {
        var pts = Set<Int>()
        for step in NEngine.legalSteps(state) where step.from >= 0 {
            pts.insert(NEngine.boardOf(.long, 0, step.from))
        }
        return pts
    }

    var canUndo: Bool { !undoStack.isEmpty }

    func tapPoint(_ physical: Int) {
        guard anim == nil, roller.faces == nil else { return }
        let ownFrom = NEngine.pathOf(.long, 0, physical)
        let candidates = NEngine.legalSteps(state).filter { $0.from == ownFrom }
        guard let chosen = candidates.sorted(by: { a, b in
            let aOff = a.to == 24; let bOff = b.to == 24
            if aOff != bOff { return aOff }
            return a.die < b.die
        }).first else { Sfx.shared.play("err"); return }
        undoStack.append(state)
        hintFrom = nil
        anim = NMoveAnim.between(state, chosen.state, 0, 0.34)
        Sfx.shared.play("move")
        state = chosen.state
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in self?.landed() }
    }

    private func landed() {
        anim = nil
        if state.off[0] == 15 || state.left.isEmpty || NEngine.legalSteps(state).isEmpty {
            finishTurnAndCheck()
        }
    }

    func undo() {
        guard anim == nil, let prev = undoStack.popLast() else { return }
        state = prev
        hintFrom = nil
    }

    func hint() {
        guard let pz = puzzle else { return }
        if let step = NEngine.puzzleHint(state, pz.dice, turnIndex, pz.turns) {
            hintFrom = step.from >= 0 ? NEngine.boardOf(.long, 0, step.from) : nil
        }
    }

    private func finishTurnAndCheck() {
        guard let pz = puzzle else { return }
        if state.off[0] == 15 {
            if !isReplay { NardyDaily.recordSolved(dateNum: dateNum) }
            dailyRecord = NardyDaily.info()
            phase = .solved
            Sfx.shared.play("win")
            return
        }
        turnIndex += 1
        if turnIndex >= pz.turns {
            phase = .failed
            Sfx.shared.play("lose")
            return
        }
        let ended = NEngine.endTurn(state)
        state = NEngine.setDice(ended, pz.dice[turnIndex][0], pz.dice[turnIndex][1])
        undoStack = []
        roller.roll {}
    }
}

struct DailyPuzzleView: View {
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var boardTheme = NardyBoardTheme.shared
    @StateObject private var c = DailyPuzzleController()
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.dismiss) private var dismiss

    private let night = Color(red: 0.05, green: 0.16, blue: 0.20)
    private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)
    private let turquoise = Color(red: 0.17, green: 0.56, blue: 0.55)
    private let sand = Color(red: 0.95, green: 0.90, blue: 0.78)
    private let boardDark = Color(red: 0.10, green: 0.26, blue: 0.27)

    var body: some View {
        NavigationStack {
            ZStack {
                night.ignoresSafeArea()
                content
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("Close", "Закрыть")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            c.checkToday()
            #if DEBUG
            if Shots.active { for k in 1...30 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k)) { if c.phase == .intro { c.beginPlaying() } } } }
            #endif
        }
    }

    @ViewBuilder
    private var content: some View {
        switch c.phase {
        case .loading:
            ProgressView().tint(gold)
        case .alreadySolved:
            statusCard(
                emoji: "✅",
                title: t("Solved today", "Решено сегодня"),
                subtitle: t("Streak: {0}", "Серия: {0}", c.dailyRecord.streak),
                primary: (t("Replay", "Сыграть снова"), { c.start(replay: true) }),
                secondary: (t("Close", "Закрыть"), { dismiss() })
            )
        case .unavailable:
            statusCard(
                emoji: "🧩",
                title: t("No puzzle today", "Сегодня нет задачи"),
                subtitle: t("Please try again later.", "Попробуйте позже."),
                primary: (t("Close", "Закрыть"), { dismiss() }),
                secondary: nil
            )
        case .intro:
            if let pz = c.puzzle {
                statusCard(
                    emoji: "🧩",
                    title: t("Puzzle of the Day", "Задача дня") + " · " + NardyDaily.fmtDate(c.dateNum),
                    subtitle: t("Bear off all checkers in {0} turns.", "Выведите все шашки за {0} ход(ов).", pz.turns),
                    primary: (t("Start", "Начать"), { c.beginPlaying() }),
                    secondary: nil
                )
            }
        case .playing:
            playingView
        case .failed:
            statusCard(
                emoji: "❌",
                title: t("Not solved", "Не решено"),
                subtitle: c.puzzle != nil ? t("Goal: finish in {0} turns.", "Цель: уложиться в {0} ход(ов).", c.puzzle!.turns) : "",
                primary: (t("Retry", "Заново"), { c.start(replay: false) }),
                secondary: (t("Close", "Закрыть"), { dismiss() })
            )
        case .solved:
            statusCard(
                emoji: "🎉",
                title: t("Solved!", "Решено!"),
                subtitle: t("{0} / {1} turns · Streak: {2}", "{0} / {1} ход(ов) · Серия: {2}", c.turnIndex + 1, c.puzzle?.turns ?? 0, c.dailyRecord.streak),
                primary: (t("Close", "Закрыть"), { dismiss() }),
                secondary: nil
            )
        }
    }

    private func statusCard(emoji: String, title: String, subtitle: String, primary: (String, () -> Void), secondary: (String, () -> Void)?) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Text(emoji).font(.system(size: 54))
            Text(title).font(.title3.bold()).foregroundStyle(sand).multilineTextAlignment(.center)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(sand.opacity(0.75)).multilineTextAlignment(.center)
            }
            Button(primary.0, action: primary.1)
                .font(.headline)
                .foregroundStyle(night)
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .background(Capsule().fill(gold))
            if let secondary = secondary {
                Button(secondary.0, action: secondary.1)
                    .font(.subheadline)
                    .foregroundStyle(sand.opacity(0.7))
            }
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Board

    @ViewBuilder
    private var playingView: some View {
        if vSize == .compact {
            HStack(spacing: 12) {
                board
                VStack(spacing: 10) {
                    progress
                    HStack(spacing: 8) { DiceView(state: c.state, roller: c.roller) }.environment(\.layoutDirection, .leftToRight)
                    HStack(spacing: 18) { tools }
                }
                .foregroundStyle(sand)
                .frame(width: 148)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        } else {
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                progress
                HStack(spacing: 10) {
                    HStack(spacing: 10) { DiceView(state: c.state, roller: c.roller) }.environment(\.layoutDirection, .leftToRight)
                    Spacer()
                    tools
                }
                .foregroundStyle(sand)
                .padding(.horizontal, 16)
                board.padding(.horizontal, 10)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var progress: some View {
        if let pz = c.puzzle {
            Text(t("Turn {0} / {1}", "Ход {0} / {1}", c.turnIndex + 1, pz.turns))
                .font(.caption.bold())
                .foregroundStyle(turquoise)
        }
        Text(t("Off: {0}/15", "Выведено: {0}/15", c.state.off[0]))
            .font(.headline)
            .foregroundStyle(gold)
    }

    @ViewBuilder
    private var tools: some View {
        Button { c.undo() } label: {
            Image(systemName: "arrow.uturn.backward.circle.fill").font(.title2)
        }
        .disabled(!c.canUndo)
        Button { Ads.rewardedHint { c.hint() } } label: {
            Image(systemName: Ads.isPremium ? "lightbulb.circle.fill" : "play.circle.fill").font(.title2)
        }
    }

    private var board: some View {
        NardyBoardCanvas(
            snapshot: c.boardSnapshot,
            theme: boardTheme.id,
            onTapPoint: { physical in c.tapPoint(physical) },
            flat: true
        )
        .aspectRatio(NardyBoardGeo.W / NardyBoardGeo.H, contentMode: .fit)
        .background(boardDark.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(gold.opacity(0.4), lineWidth: 1))
    }
}

#Preview {
    DailyPuzzleView()
}
