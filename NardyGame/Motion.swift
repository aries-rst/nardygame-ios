import SwiftUI
import AVFoundation

/// Short sounds, the same files as in the Android game; silent when the ring switch is off.
final class Sfx: ObservableObject {
    static let shared = Sfx()
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "soundOn"); if enabled { play("move") } }
    }
    private var players: [String: AVAudioPlayer] = [:]

    private init() {
        enabled = UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for n in ["dice", "move", "err", "win", "lose"] {
            if let u = Bundle.main.url(forResource: n, withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: u) {
                p.prepareToPlay(); players[n] = p
            }
        }
    }

    func play(_ name: String) {
        guard enabled, let p = players[name] else { return }
        p.currentTime = 0
        p.play()
    }
}

/// One checker on its way from one place to another, in board space.
struct NMoveAnim: Equatable {
    var p: Int
    var from: CGPoint
    var to: CGPoint
    var point: Int      // board point it lands on, or -1 when it is borne off
    var start = Date()
    var duration: Double

    /// The step between two states of the same game; nil if it is not exactly one step of player `p`.
    static func between(_ old: NGState, _ new: NGState, _ p: Int, _ duration: Double) -> NMoveAnim? {
        typealias B = NardyBoardGeo
        var src: Int? = nil, dst: Int? = nil
        for i in 0..<24 {
            let d = new.pos[p][i] - old.pos[p][i]
            if d == -1 { if src != nil { return nil }; src = i }
            else if d == 1 { if dst != nil { return nil }; dst = i }
            else if d != 0 { return nil }
        }
        if new.bar[p] == old.bar[p] - 1 { if src != nil { return nil }; src = -1 }
        else if new.bar[p] != old.bar[p] { return nil }
        if new.off[p] == old.off[p] + 1 { if dst != nil { return nil }; dst = 24 }
        else if new.off[p] != old.off[p] { return nil }
        guard let s = src, let d = dst else { return nil }
        func count(_ st: NGState, _ b: Int) -> Int { st.pos[0][NEngine.pathOf(st.v, 0, b)] + (st.puzzle ? 0 : st.pos[1][NEngine.pathOf(st.v, 1, b)]) }
        func top(_ st: NGState, _ i: Int) -> CGPoint {
            let b = NEngine.boardOf(st.v, p, i), n = max(1, count(st, b))
            return CGPoint(x: B.x(b), y: B.stackY(top: B.isTop(b), k: n - 1, step: B.stepFor(n)))
        }
        let a = s == -1 ? CGPoint(x: 540, y: p == 0 ? B.H / 2 + 70 : B.H / 2 - 70) : top(old, s)
        let z: CGPoint
        if d == 24 {
            let k = CGFloat(new.off[p] - 1), same = NEngine.cfg(new.v).same
            z = p == 0 ? CGPoint(x: 1049, y: B.H - 26 - k * 14) : CGPoint(x: same ? 31 : 1049, y: 26 + k * 14)
        } else { z = top(new, d) }
        return NMoveAnim(p: p, from: a, to: z, point: d == 24 ? -1 : NEngine.boardOf(new.v, p, d),
                         duration: UIAccessibility.isReduceMotionEnabled ? 0.01 : duration)
    }

    func position(_ now: Date) -> CGPoint {
        let t = max(0, min(1, now.timeIntervalSince(start) / duration))
        let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        return CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e)
    }
}

/// Tumbling dice: random faces for a moment, then the real roll.
final class DiceRoller: ObservableObject {
    @Published private(set) var faces: [Int]? = nil
    @Published private(set) var tick = 0
    private var run = 0

    func roll(_ then: @escaping () -> Void) {
        run += 1
        let id = run
        Sfx.shared.play("dice")
        let steps = UIAccessibility.isReduceMotionEnabled ? 1 : 9
        func next(_ k: Int) {
            guard id == run else { return }
            if k == steps { faces = nil; then(); return }
            faces = [Int.random(in: 1...6), Int.random(in: 1...6)]
            tick += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) { next(k + 1) }
        }
        next(0)
    }
    func cancel() { run += 1; faces = nil }
}

struct DieFace: View {
    let value: Int
    var used = false
    private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)
    private let night = Color(red: 0.05, green: 0.16, blue: 0.20)
    var body: some View {
        Canvas { c, size in
            let k = size.width / 100
            for (x, y) in NardyBoardBg.diePips(value) {
                c.fill(Path(ellipseIn: CGRect(x: (x - 9.5) * k, y: (y - 9.5) * k, width: 19 * k, height: 19 * k)), with: .color(night))
            }
        }
        .frame(width: 36, height: 36)
        .background(RoundedRectangle(cornerRadius: 8).fill(gold))
        .opacity(used ? 0.35 : 1)
        .accessibilityElement()
        .accessibilityLabel("\(value)")
    }
}

/// The dice of the turn; a die that has been played is dimmed.
struct DiceView: View {
    let state: NGState
    @ObservedObject var roller: DiceRoller

    var body: some View {
        if let f = roller.faces {
            ForEach(0..<2, id: \.self) { i in
                DieFace(value: f[i])
                    .rotationEffect(.degrees(Double((roller.tick * (i == 0 ? 47 : -61)) % 360)))
                    .offset(y: roller.tick % 2 == i ? -5 : 3)
            }
        } else {
            ForEach(Array(state.dice.enumerated()), id: \.offset) { i, v in DieFace(value: v, used: isUsed(i, v)) }
        }
    }

    private func isUsed(_ i: Int, _ v: Int) -> Bool {
        guard state.dice.count == 2 else { return false }
        if state.dice[0] == state.dice[1] { return (4 - state.left.count) / 2 > i }
        return !state.left.contains(v)
    }
}
