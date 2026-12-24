import UIKit

/// Screens for the store pictures: launch with "-shot short_en_suzani". Debug builds only; the App Store build ignores it.
enum Shots {
    #if DEBUG
    private static let parts = (UserDefaults.standard.string(forKey: "shot") ?? "").split(separator: "_").map(String.init)
    static let active = parts.count >= 2
    static var name: String? { active ? parts[0] : nil }
    static var lang: String { active ? parts[1] : "en" }
    static var theme: String { parts.count > 2 ? parts[2] : "wood" }
    static var land: Bool { parts.count > 3 }
    /// the fourth part "land": the phone lies on its side
    static func turn() {
        guard land else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            for case let w as UIWindowScene in UIApplication.shared.connectedScenes { w.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print($0) } }
        }
    }
    /// A game in progress: both sides are played by the bot with a fixed row of dice.
    static func midGame(_ v: NVariant) -> NGState {
        var s = NEngine.newGame(v), seed: UInt64 = 20261
        func die() -> Int { seed = (seed &* 1103515245 &+ 12345) % 2147483648; return Int((seed >> 12) % 6) + 1 }
        for _ in 0..<(v == .short ? 10 : 18) {
            s = NEngine.setDice(s, die(), die())
            if let l = NEngine.aiChoose(s, 1).last { s = l.state }
            if NEngine.winner(s) >= 0 { return NEngine.newGame(v) }
            s = NEngine.endTurn(s)
        }
        return NEngine.setDice(s, 5, 3)
    }
    #else
    static let active = false
    #endif
}
