import SwiftUI

private let night = Color(red: 0.05, green: 0.16, blue: 0.20)
private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)
private let turquoise = Color(red: 0.17, green: 0.56, blue: 0.55)
private let sand = Color(red: 0.95, green: 0.90, blue: 0.78)

struct LocalGameView: View {
    @StateObject var game: LocalGame
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var board = NardyBoardTheme.shared
    @ObservedObject private var sfx = Sfx.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vSize
    @State private var showThemes = false
    @State private var showRolls = false

    var body: some View {
        ZStack {
            night.ignoresSafeArea()
            if vSize == .compact {
                HStack(spacing: 10) {
                    boardView
                    VStack(spacing: 8) {
                        Text(game.status).font(.caption).foregroundStyle(gold).multilineTextAlignment(.center).lineLimit(3)
                        chip(0)
                        chip(1)
                        dice
                        Spacer(minLength: 0)
                        mainButton
                        HStack(spacing: 6) { undoButton; redoButton }
                        HStack(spacing: 6) { helpButton; saveButton }
                    }
                    .frame(width: 176)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            } else {
                VStack(spacing: 8) {
                    Text(game.status).font(.subheadline).foregroundStyle(gold).multilineTextAlignment(.center).lineLimit(2).frame(minHeight: 22)
                    HStack(spacing: 8) { chip(0); chip(1) }
                    HStack(spacing: 10) {
                        dice
                        Spacer()
                        if game.match.len > 1 {
                            Text(k("matchTo", ["n": game.match.len])).font(.caption).foregroundStyle(sand.opacity(0.8))
                        }
                        Button { showRolls = true } label: { Label(k("rollsBtn"), systemImage: "chart.bar.fill").font(.caption.bold()) }
                            .foregroundStyle(sand)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Capsule().fill(turquoise.opacity(0.35)))
                    }
                    .frame(minHeight: 40)
                    boardView
                    HStack(spacing: 6) { undoButton; redoButton; mainButton; helpButton; saveButton }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .frame(maxWidth: 900)
            }
            if let t = game.toast {
                VStack { Spacer(); Text(t).font(.subheadline.bold()).foregroundStyle(night).padding(.horizontal, 16).padding(.vertical, 10).background(Capsule().fill(gold)).padding(.bottom, 90) }
                    .allowsHitTesting(false)
            }
            if let d = game.dialog { dialog(d) }
        }
        .navigationTitle(nardyVariantName(game.variant) + (game.mode == .bot ? " · " + levelName(game.level) : ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button(k("rotL").replacingOccurrences(of: "\n", with: " ")) { board.turn(-90) }
                    Button(k("rotR").replacingOccurrences(of: "\n", with: " ")) { board.turn(90) }
                    Button(k("mirror")) { board.mirror.toggle() }
                    Button(k("resetBoard")) { board.rot = -1; board.mirror = false }
                    Divider()
                    Button(t("Board Theme", "Тема доски")) { showThemes = true }
                    Button(k("rollsBtn")) { showRolls = true }
                } label: { Image(systemName: "rotate.right") }
                .accessibilityLabel(k("board"))
                Button { sfx.enabled.toggle() } label: { Image(systemName: sfx.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill") }
                    .accessibilityLabel(t("Sound", "Звук"))
            }
        }
        .sheet(isPresented: $showThemes) { NardyThemePickerView().environment(\.layoutDirection, lang.direction) }
        .sheet(isPresented: $showRolls) { RollStatsView(game: game).environment(\.layoutDirection, lang.direction) }
        .onAppear {
            #if DEBUG
            if Shots.active { game.demo(); return }
            #endif
            game.begin()
        }
        .onDisappear { game.stop() }
        .onChange(of: game.leave) { if $0 { dismiss() } }
    }

    private var boardView: some View {
        NardyBoardCanvas(snapshot: game.boardSnapshot, theme: board.id,
                         onTapPoint: { game.tap(.point($0)) }, onTapBar: { game.tap(.bar) }, onTapOff: { game.tap(.off) })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dice: some View {
        HStack(spacing: 8) { DiceView(state: game.s, roller: game.roller) }
            .environment(\.layoutDirection, .leftToRight)
            .frame(minHeight: 38)
    }

    private func chip(_ p: Int) -> some View {
        let on = game.s.turn == p && game.phase != .over
        return HStack(spacing: 6) {
            Circle().fill(p == 0 ? sand : Color.black).frame(width: 14, height: 14).overlay(Circle().stroke(gold.opacity(0.7), lineWidth: 1))
            Text(game.name(p)).font(.caption.bold())
            Spacer(minLength: 2)
            Text("\(NEngine.pip(game.s, p))").font(.caption.monospacedDigit()).opacity(0.8)
            if game.match.len > 1 { Text("\(game.match.score[p])").font(.subheadline.bold()).foregroundStyle(gold) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(sand)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)).overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? gold : .clear, lineWidth: 2)))
        .accessibilityLabel("\(game.name(p)), \(k("pips")) \(NEngine.pip(game.s, p))")
    }

    // MARK: Buttons

    private func tool(_ icon: String, _ label: String, _ enabled: Bool, main: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(label).font(.system(size: 11, weight: main ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(main && enabled ? night : sand)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 12).fill(main && enabled ? gold : Color.white.opacity(0.08)))
            .opacity(enabled ? 1 : 0.4)
        }
        .disabled(!enabled)
    }
    private var undoButton: some View { tool("arrow.uturn.backward", k("undo"), game.canUndo) { game.undo() } }
    private var redoButton: some View { tool("arrow.uturn.forward", k("redo"), game.canRedo) { game.redo() } }
    private var saveButton: some View { tool("square.and.arrow.down", k("save"), game.canSave) { game.save() } }
    @ViewBuilder private var helpButton: some View {
        if game.canDouble { tool("cube", k("double") + " ×\(game.s.cube * 2)", true) { game.offerDouble() } }
        else { tool(game.thinking ? "hourglass" : "lightbulb", k("hint"), game.canHint) { game.askHint() } }
    }
    @ViewBuilder private var mainButton: some View {
        switch game.phase {
        case .roll: tool("dice.fill", k("roll"), game.roller.faces == nil, main: true) { game.roll() }
        case .move where game.legal.isEmpty: tool("checkmark", k("done"), true, main: true) { game.confirm() }
        case .move: tool("hand.tap", k("play"), false) {}
        default: tool("hourglass", k("wait"), false) {}
        }
    }

    private func dialog(_ d: LDialog) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    if let c = d.caption { Text(c).font(.subheadline).foregroundStyle(sand.opacity(0.7)) }
                    if let x = d.dice {
                        HStack(spacing: 34) {
                            ForEach(0..<2, id: \.self) { i in
                                VStack(spacing: 6) { DieFace(value: x[i]).scaleEffect(1.35).padding(8); Text(game.name(i)).font(.caption).foregroundStyle(sand) }
                            }
                        }
                    }
                    if let x = d.title { Text(x).font(.title2.bold()).foregroundStyle(gold) }
                    if let x = d.body { Text(x).foregroundStyle(sand) }
                    if let x = d.sub { Text(x).font(.subheadline).foregroundStyle(sand.opacity(0.75)) }
                    ForEach(d.buttons) { b in
                        Button { game.dialog = nil; b.run() } label: {
                            Text(b.label).font(.headline).foregroundStyle(b.primary ? night : sand).frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14).fill(b.primary ? gold : Color.white.opacity(0.1)))
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.08, green: 0.22, blue: 0.26)).overlay(RoundedRectangle(cornerRadius: 22).stroke(gold.opacity(0.5), lineWidth: 1)))
                .frame(maxWidth: 380)
                .padding(24)
                .frame(maxWidth: .infinity)
                .padding(.top, vSize == .compact ? 0 : 110)
            }
        }
    }
}

func levelName(_ l: Int) -> String {
    [t("Easy", "Лёгкий"), t("Medium", "Средний"), t("Hard", "Сложный"), k("master")][max(0, min(3, l))]
}

/// Every roll of this game, so that nobody doubts the dice.
struct RollStatsView: View {
    @ObservedObject var game: LocalGame
    @Environment(\.dismiss) private var dismiss

    private func pips(_ r: [Int]) -> Int { r[1] == r[2] ? r[1] * 4 : r[1] + r[2] }
    private func sum(_ p: Int) -> Int { game.rolls.filter { $0[0] == p }.map(pips).reduce(0, +) }
    private func count(_ p: Int) -> Int { game.rolls.filter { $0[0] == p }.count }
    private func faces(_ p: Int, _ f: Int) -> Int { game.rolls.filter { $0[0] == p }.reduce(0) { $0 + ($1[1] == f ? 1 : 0) + ($1[2] == f ? 1 : 0) } }

    var body: some View {
        NavigationStack {
            List {
                Section(k("thisGame")) {
                    line("", game.name(0), game.name(1)).font(.subheadline.bold())
                    line(k("rolls"), "\(count(0))", "\(count(1))")
                    line(k("pipSum"), "\(sum(0))", "\(sum(1))")
                    line(k("avgRoll"), avg(0), avg(1))
                    line(k("doubles"), "\(game.rolls.filter { $0[0] == 0 && $0[1] == $0[2] }.count)", "\(game.rolls.filter { $0[0] == 1 && $0[1] == $0[2] }.count)")
                    ForEach(1...6, id: \.self) { f in
                        HStack { DieFace(value: f).scaleEffect(0.7); Spacer(); cell("\(faces(0, f))"); cell("\(faces(1, f))") }
                    }
                    Text(k("expectedNote")).font(.caption).foregroundStyle(.secondary)
                }
                if !game.rolls.isEmpty {
                    Section(k("lastRolls")) {
                        ForEach(Array(game.rolls.suffix(12).reversed().enumerated()), id: \.offset) { _, r in
                            HStack {
                                Text((r[0] == 0 ? "⚪ " : "⚫ ") + game.name(r[0]))
                                Spacer()
                                DieFace(value: r[1]).scaleEffect(0.7)
                                DieFace(value: r[2]).scaleEffect(0.7)
                                Text("= \(pips(r))").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                            }
                        }
                    }
                }
                Section { Text(k("fair")).font(.caption).foregroundStyle(.secondary) }
            }
            .navigationTitle(k("rollsBtn"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close", "Закрыть")) { dismiss() } } }
        }
    }
    private func avg(_ p: Int) -> String { count(p) > 0 ? String(format: "%.2f", Double(sum(p)) / Double(count(p))) : "—" }
    private func cell(_ x: String) -> some View { Text(x).monospacedDigit().frame(width: 74).lineLimit(1).minimumScaleFactor(0.6) }
    private func line(_ a: String, _ b: String, _ c: String) -> some View { HStack { Text(a).font(.subheadline); Spacer(); cell(b); cell(c) } }
}

struct SavesView: View {
    let open: (LSave) -> Void
    @ObservedObject private var lang = AppLang.shared
    @Environment(\.dismiss) private var dismiss
    @State private var list = LStore.saves

    var body: some View {
        NavigationStack {
            List {
                if list.isEmpty { Text(k("noSaves")).foregroundStyle(.secondary) }
                ForEach(list) { sv in
                    Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open(sv) } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(nardyVariantName(sv.variant)).font(.headline)
                            Text((sv.mode == .bot ? k("vsBot") + " · " + levelName(sv.level) : k("hotseat")) + (sv.match.len > 1 ? " · \(sv.match.score[0]):\(sv.match.score[1]) / \(sv.match.len)" : "")).font(.subheadline).foregroundStyle(.secondary)
                            Text(sv.savedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { i in list.remove(atOffsets: i); LStore.saves = list }
            }
            .navigationTitle(k("saves"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("Close", "Закрыть")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) { if !list.isEmpty { EditButton() } }
            }
        }
    }
}
