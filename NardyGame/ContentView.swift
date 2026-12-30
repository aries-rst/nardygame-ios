import SwiftUI

struct NardyOptions: Codable {
    var variant: NVariant = .long
    var botLevel: Int = 1
    var mode: LMode = .bot
    var match: Int = 1
    var cube: Bool = true

    private static let key = "nardy.options.v3"
    static func load() -> NardyOptions {
        guard let data = UserDefaults.standard.data(forKey: key),
              let o = try? JSONDecoder().decode(NardyOptions.self, from: data) else {
            return NardyOptions()
        }
        return o
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

func nardyVariantName(_ v: NVariant) -> String {
    switch v {
    case .long: return t("Long Nardy", "Длинные нарды")
    case .short: return t("Backgammon", "Короткие нарды")
    case .tavla: return t("Tavla", "Тавла")
    case .plakoto: return t("Plakoto", "Плакото")
    case .fevga: return t("Fevga", "Февга")
    }
}

struct ContentView: View {
    @StateObject private var store = StoreManager()
    @ObservedObject private var lang = AppLang.shared
    @State private var options = NardyOptions.load()
    @State private var showGame = false
    @State private var saved: LSave? = nil       // the game to open: a saved one or (nil) a new one
    @State private var auto: LSave? = LStore.auto
    @State private var showSaves = false
    @ObservedObject private var update = UpdateCheck.shared
    @Environment(\.openURL) private var openURL
    @State private var showPremium = false
    @State private var showLobby = false
    @State private var showStats = false
    @State private var showSettings = false
    @State private var showDailyPuzzle = false

    private let night = Color(red: 0.05, green: 0.16, blue: 0.20)
    private let gold = Color(red: 0.85, green: 0.62, blue: 0.22)
    private let turquoise = Color(red: 0.17, green: 0.56, blue: 0.55)
    private let sand = Color(red: 0.95, green: 0.90, blue: 0.78)
    private let olive = Color(red: 0.14, green: 0.30, blue: 0.29)

    var body: some View {
        NavigationStack {
            ZStack {
                night.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 22) {
                        languageToggle

                        header

                        if update.available {
                            Button { openURL(UpdateCheck.page) } label: {
                                Label(k("newVersion"), systemImage: "arrow.down.circle.fill").font(.subheadline.bold()).foregroundStyle(night)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 14).fill(gold))
                            }
                        }

                        if let a = auto {
                            Button { open(a) } label: {
                                VStack(spacing: 2) {
                                    Label(k("continue"), systemImage: "play.fill").font(.headline)
                                    Text(nardyVariantName(a.variant) + " · " + (a.mode == .bot ? levelName(a.level) : k("hotseat")) + (a.match.len > 1 ? " · \(a.match.score[0]):\(a.match.score[1])" : "")).font(.caption)
                                }
                                .foregroundStyle(night)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 14).fill(gold))
                            }
                        }

                        variantGrid

                        Text(variantHelp)
                            .font(.caption)
                            .foregroundStyle(sand.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        optionRow(k("opponent"), [(k("vsBot"), options.mode == .bot, { options.mode = .bot }), (k("hotseat"), options.mode == .human, { options.mode = .human })])
                        if options.mode == .bot {
                            optionRow(t("DIFFICULTY", "СЛОЖНОСТЬ"), (0..<4).map { l in (levelName(l), options.botLevel == l, { options.botLevel = l }) })
                        }
                        optionRow(k("matchLen"), [1, 3, 5, 7].map { m in (k("m\(m)"), options.match == m, { options.match = m }) })
                        if NEngine.cfg(options.variant).cube {
                            optionRow(k("cubeOpt"), [(k("on"), options.cube, { options.cube = true }), (k("off"), !options.cube, { options.cube = false })])
                        }

                        VStack(spacing: 14) {
                            Button {
                                options.save()
                                saved = nil
                                showGame = true
                            } label: {
                                menuLabel(options.mode == .bot ? t("Play vs Bot", "Играть с ботом") : k("hotseat"), system: "dice.fill")
                            }

                            Button {
                                if store.isPremium {
                                    showLobby = true
                                } else {
                                    showPremium = true
                                }
                            } label: {
                                menuLabel(t("Play Online (Wi-Fi/Bluetooth)", "Игра по сети (Wi-Fi/Bluetooth)"), system: "wifi")
                            }

                            Button {
                                showPremium = true
                            } label: {
                                menuLabel(store.isPremium ? t("Premium Active", "Premium активен") : t("Premium — {0}", "Premium — {0}", store.priceText), system: store.isPremium ? "crown.fill" : "crown")
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                showDailyPuzzle = true
                            } label: {
                                secondaryLabel(t("Puzzle of the Day", "Задача дня"), system: "calendar")
                            }
                            Button {
                                showSaves = true
                            } label: {
                                secondaryLabel(k("savesShort"), system: "folder.fill")
                            }
                            Button {
                                showStats = true
                            } label: {
                                secondaryLabel(t("Stats", "Статистика"), system: "chart.bar.fill")
                            }
                            Button {
                                showSettings = true
                            } label: {
                                secondaryLabel(t("Settings", "Настройки"), system: "gearshape.fill")
                            }
                        }

                        SiteLinksSection(accent: gold, textColor: sand, cardFill: turquoise.opacity(0.18))

                        Text(store.isPremium ? t("Ads disabled · Local multiplayer unlocked", "Реклама отключена · Локальный мультиплеер открыт") : t("Free version · with ads", "Бесплатная версия · с рекламой"))
                            .font(.footnote)
                            .foregroundStyle(sand.opacity(0.6))
                    }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !store.isPremium { BannerAdView().frame(maxWidth: .infinity) }
            }
            .navigationDestination(isPresented: $showGame) {
                LocalGameView(game: saved.map { LocalGame(save: $0) } ?? LocalGame(mode: options.mode, variant: options.variant, level: options.botLevel, matchLen: options.match, cube: options.cube))
            }
            .navigationDestination(isPresented: $showLobby) {
                MultiplayerLobbyView(store: store, variant: options.variant)
            }
            .onChange(of: showGame) { if !$0 { auto = LStore.auto } }
            .sheet(isPresented: $showSaves) {
                SavesView { open($0) }.environment(\.layoutDirection, lang.direction)
            }
            .sheet(isPresented: $showPremium) {
                PremiumView(store: store).environment(\.layoutDirection, lang.direction)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store).environment(\.layoutDirection, lang.direction)
            }
            .sheet(isPresented: $showStats) {
                NardyStatsView().environment(\.layoutDirection, lang.direction)
            }
            .sheet(isPresented: $showDailyPuzzle) {
                DailyPuzzleView().environment(\.layoutDirection, lang.direction)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            Ads.start()
            update.check()
            #if DEBUG
            openShot()
            #endif
        }
    }

    #if DEBUG
    /// Opens a screen for the pictures made by the GitHub build ("-shot short_en"); not in the App Store build.
    private func openShot() {
        guard let name = Shots.name else { return }
        if name == "switch" {  // the language changes while the screen is open
            AppLang.shared.code = "ru"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { AppLang.shared.code = Shots.lang }
            return
        }
        AppLang.shared.code = Shots.lang
        NardyBoardTheme.shared.id = Shots.theme
        Shots.turn()
        options.botLevel = 3
        if name == "human" { options.mode = .human; options.match = 5; options.variant = .tavla; showGame = true; return }
        if let v = NVariant(rawValue: name) { options.variant = v; showGame = true; return }
        // a sheet stays upright if it opens while the phone is still turning
        DispatchQueue.main.asyncAfter(deadline: .now() + (Shots.land ? 4 : 0)) { openSheet(name) }
    }

    private func openSheet(_ name: String) {
        switch name {
        case "daily": showDailyPuzzle = true
        case "themes": showGame = true
        case "stats": showStats = true
        case "settings": showSettings = true
        case "premium": showPremium = true
        case "saves": showSaves = true
        case "master": options.botLevel = 3; options.match = 5; options.variant = .short; auto = LStore.auto
        case "lobby": showLobby = true
        default: break
        }
    }
    #endif

    private var languageToggle: some View {
        HStack {
            Spacer()
            Menu {
                ForEach(AppLang.all, id: \.code) { l in
                    Button {
                        AppLang.shared.code = l.code
                    } label: {
                        if l.code == lang.code { Label(l.name, systemImage: "checkmark") } else { Text(l.name) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                    Text(lang.name).fontWeight(.semibold)
                }
                .font(.caption)
                .foregroundStyle(sand)
                .padding(.vertical, 6)
                .padding(.horizontal, 12)
                .background(
                    Capsule().fill(turquoise.opacity(0.18))
                        .overlay(Capsule().stroke(gold.opacity(0.5), lineWidth: 1))
                )
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "circle.hexagongrid.fill")
                .font(.system(size: 46))
                .foregroundStyle(gold)
            Text("SILK ROAD")
                .font(.system(size: 28, weight: .heavy, design: .serif))
                .foregroundStyle(sand)
                .tracking(3)
            Text(t("5 rulesets · dice, cube & bear-off", "5 вариантов · кости, куб и вывод шашек"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(turquoise)
                .multilineTextAlignment(.center)
        }
    }

    private var variantGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(NEngine.VARIANTS, id: \.self) { v in
                variantButton(v)
            }
        }
    }

    private func variantButton(_ v: NVariant) -> some View {
        let selected = options.variant == v
        return Button {
            options.variant = v
        } label: {
            Text(nardyVariantName(v))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(sand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(selected ? turquoise.opacity(0.4) : olive.opacity(0.6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(selected ? gold : sand.opacity(0.15), lineWidth: selected ? 2 : 1)
                        )
                )
        }
    }

    private var variantHelp: String {
        switch options.variant {
        case .long:
            return t("All 15 checkers start on the \"head\" and both sides move counter-clockwise. No hitting, and you may not land on a point held by the opponent. Only one checker may leave the head per turn (two on the first turn with 6-6, 4-4 or 3-3). A block of 6 consecutive points is not allowed unless an opponent checker is already ahead of it.", "Все 15 шашек стартуют с «головы», обе стороны идут против часовой стрелки. Бить нельзя, на пункт с шашкой соперника ставить нельзя. С головы — одна шашка за ход (в первом ходе при дублях 6-6, 4-4, 3-3 — две). Нельзя строить блок из 6 пунктов подряд, если впереди него нет ни одной шашки соперника.")
        case .short:
            return t("A single opponent checker can be hit — it goes to the bar and must re-enter before anything else moves. Doubling cube: before rolling you may offer to double the stake; the opponent takes or drops.", "Одиночную шашку соперника можно бить — она уходит на бар и должна снова войти в игру; пока она на баре, другими ходить нельзя. Куб удвоения: перед броском можно предложить удвоить ставку, соперник принимает или сдаётся.")
        case .tavla:
            return t("Hitting is allowed, but a checker that hits in your own home board stops for the rest of the turn. While bearing off, a die that can bear a checker off may not be spent inside the home board.", "Бить можно, но шашка, побившая в своём доме, в этот ход дальше не идёт. При выбросе нельзя тратить кубик внутри дома, если им можно выбросить шашку.")
        case .plakoto:
            return t("Checkers start in opposite corners and move toward each other. No hitting: land on a single opponent checker to pin it — it cannot move until you leave. Pinning the opponent's last checker on its starting point (the \"mother\") wins 2 points at once (if you have no checkers left on your own start). If you still had checkers there, you win as soon as the last of them leaves while the mother stays pinned.", "Шашки стартуют в противоположных углах и идут навстречу. Бить нельзя: одиночную шашку соперника можно запереть, встав на неё, — она не ходит, пока вы не уйдёте. Если запереть последнюю шашку соперника на его старте («мать»), это сразу победа на 2 очка (если у вас самих на старте шашек уже нет). Если ваши шашки ещё были на старте, победа засчитается, как только уйдёт последняя из них, а «мать» останется запертой.")
        case .fevga:
            return t("All 15 checkers start on one point, both sides move counter-clockwise, no hitting. Until your first checker passes the opponent's start, no other checker may move. A block of 6 points is not allowed unless an opponent checker is ahead of it.", "Все 15 шашек стартуют с одного пункта, обе стороны идут против часовой стрелки, бить нельзя. Пока первая шашка не прошла старт соперника, другими ходить нельзя. Нельзя строить блок из 6 пунктов, если впереди нет шашки соперника.")
        }
    }

    private func open(_ sv: LSave) { saved = sv; showGame = true }

    private func optionRow(_ title: String, _ items: [(String, Bool, () -> Void)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(title.uppercased())
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, i in chip(i.0, selected: i.1, action: i.2) }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .foregroundStyle(sand)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(selected ? turquoise.opacity(0.4) : olive.opacity(0.5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(selected ? gold : sand.opacity(0.12), lineWidth: selected ? 2 : 1)
                        )
                )
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(sand.opacity(0.55))
            .tracking(lang.direction == .rightToLeft ? 0 : 1.2)  // Arabic letters must stay joined
    }

    private func menuLabel(_ text: String, system: String) -> some View {
        HStack {
            Image(systemName: system)
            Text(text).fontWeight(.semibold)
            Spacer()
            Image(systemName: "chevron.forward").font(.caption)
        }
        .foregroundStyle(sand)
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(turquoise.opacity(0.18))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(gold.opacity(0.5), lineWidth: 1))
        )
    }

    private func secondaryLabel(_ text: String, system: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: system).font(.title3)
            Text(text).font(.caption.bold()).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
        }
        .foregroundStyle(sand)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(sand.opacity(0.15), lineWidth: 1))
        )
    }
}

#Preview {
    ContentView()
}

/// Asks the App Store once a day whether a newer version is out; the main screen then shows a line that opens the store page.
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()
    static let page = URL(string: "https://apps.apple.com/app/id6828567134")!
    @Published private(set) var available = false
    private let d = UserDefaults.standard

    private init() { compare(d.string(forKey: "storeVersion")) }

    private func compare(_ v: String?) {
        guard let v = v, let own = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        available = !Shots.active && own.compare(v, options: .numeric) == .orderedAscending
    }

    func check() {
        guard !Shots.active, Date().timeIntervalSince1970 - d.double(forKey: "storeAsked") > 86400 else { return }
        let country = Locale.current.region?.identifier ?? "US"
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=6828567134&country=\(country)") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let r = (j["results"] as? [[String: Any]])?.first, let v = r["version"] as? String else { return }
            DispatchQueue.main.async {
                self?.d.set(Date().timeIntervalSince1970, forKey: "storeAsked")
                self?.d.set(v, forKey: "storeVersion")
                self?.compare(v)
            }
        }.resume()
    }
}
