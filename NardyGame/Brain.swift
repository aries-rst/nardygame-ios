import Foundation

/// The «Master» bot: a small neural network per ruleset that learned the game by playing against itself
/// (brain.bin, the same file as in the Android game). It judges positions; the dice stay random.
final class NBrain {
    static let shared = NBrain()
    private static let inputs = 249, outputs = 5
    private var nets: [(hidden: Int, w1: [Float], w2: [Float])] = []

    /// File: for each of the 5 rulesets — hidden size, two scales (Float32), then Int16 weights: 249 × hidden, 5 × (hidden + 1).
    private init() {
        guard let url = Bundle.main.url(forResource: "brain", withExtension: "bin"), let d = try? Data(contentsOf: url) else { return }
        let b = [UInt8](d)
        var at = 0
        func i16() -> Float { defer { at += 2 }; return Float(Int16(bitPattern: UInt16(b[at]) | UInt16(b[at + 1]) << 8)) }
        func f32() -> Float { defer { at += 4 }; return Float(bitPattern: UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24) }
        for _ in 0..<5 {
            guard at + 10 <= b.count else { return }
            let h = Int(i16()), s1 = f32(), s2 = f32()
            guard h > 0, at + 2 * (NBrain.inputs * h + NBrain.outputs * (h + 1)) <= b.count else { return }
            let w1 = (0..<(NBrain.inputs * h)).map { _ in i16() * s1 }
            let w2 = (0..<(NBrain.outputs * (h + 1))).map { _ in i16() * s2 }
            nets.append((h, w1, w2))
        }
    }
    var ready: Bool { nets.count == 5 }

    /// Chances of the player who has just moved: win, win double, win triple, lose double, lose triple.
    func chances(_ s: NGState, _ p: Int) -> [Float] {
        let w = NEngine.winner(s)
        if w >= 0 {
            if w == 2 { return [0.5, 0, 0, 0, 0] }
            let c = NEngine.winScore(s, w)
            return w == p ? [1, c >= 2 ? 1 : 0, c >= 3 ? 1 : 0, 0, 0] : [0, 0, 0, c >= 2 ? 1 : 0, c >= 3 ? 1 : 0]
        }
        let net = nets[NEngine.VARIANTS.firstIndex(of: s.v) ?? 0], h = net.hidden
        var z = [Float](repeating: 0, count: h)
        net.w1.withUnsafeBufferPointer { w1 in
            func add(_ i: Int, _ v: Float) { if v != 0 { let o = i * h; for j in 0..<h { z[j] += v * w1[o + j] } } }
            for q in 0..<2 {
                let a = q == 0 ? p : 1 - p, b = q * 124
                for i in 0..<24 {
                    let c = s.pos[a][i]
                    if c > 0 { add(b + i * 4, 1) }
                    if c > 1 { add(b + i * 4 + 1, 1) }
                    if c > 2 { add(b + i * 4 + 2, 1) }
                    if c > 3 { add(b + i * 4 + 3, Float(c - 3) * 0.5) }
                    if s.pin[a][i] != 0 { add(b + 96 + i, 1) }
                }
                add(b + 120, Float(s.bar[a]) * 0.5)
                add(b + 121, Float(s.off[a]) / 15)
                add(b + 122, s.off[a] > 0 ? 1 : 0)
                add(b + 123, Float(NEngine.pip(s, a)) / 167)
            }
            add(NBrain.inputs - 1, 1)
        }
        for j in 0..<h { z[j] = 1 / (1 + expf(-z[j])) }
        return (0..<NBrain.outputs).map { o in
            let r = o * (h + 1)
            var t = net.w2[r + h]
            for j in 0..<h { t += net.w2[r + j] * z[j] }
            return 1 / (1 + expf(-t))
        }
    }

    /// The value of the position for the player who has just moved; `single`: only winning counts, not double wins.
    func value(_ s: NGState, _ p: Int, single: Bool) -> Float {
        let y = chances(s, p)
        return single ? 2 * y[0] - 1 : 2 * y[0] - 1 + y[1] + y[2] - y[3] - y[4]
    }

    /// The best position right after the move, without looking ahead.
    func greedy(_ s: NGState) -> [NStep] {
        let all = NEngine.allFinals(s)
        return (all.max { value($0.state, s.turn, single: false) < value($1.state, s.turn, single: false) } ?? all[0]).seq
    }

    /// Looks one turn ahead: over all 21 rolls of the opponent for the best few moves.
    func choose(_ s: NGState, single: Bool) -> [NStep] {
        let p = s.turn
        let scored = NEngine.allFinals(s).map { ($0, value($0.state, p, single: single)) }.sorted { $0.1 > $1.1 }
        if scored.count == 1 || NEngine.winner(scored[0].0.state) == p { return scored[0].0.seq }
        var best = 0, bestV = -Float.infinity
        for (k, c) in scored.prefix(5).enumerated() where c.1 >= scored[0].1 - 0.16 {
            let base = NEngine.endTurn(c.0.state)
            var sum: Float = 0
            for a in 1...6 {
                for b in a...6 {
                    var worst = Float.infinity
                    for r in NEngine.allFinals(NEngine.setDice(base.copy(), a, b)) { worst = min(worst, -value(r.state, 1 - p, single: single)) }
                    sum += (a == b ? 1 : 2) * worst
                }
            }
            if sum > bestV { bestV = sum; best = k }
        }
        return scored[best].0.seq
    }

    /// Chance to win for the player who is about to roll (for the doubling cube).
    func winBeforeRoll(_ s: NGState, _ p: Int) -> Double {
        // the network sees the board from the side that has just moved, so ask for the other one
        Double(1 - chances(s, 1 - p)[0])
    }
}
