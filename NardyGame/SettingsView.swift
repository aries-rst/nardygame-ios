import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var sfx = Sfx.shared
    @ObservedObject private var theme = NardyBoardTheme.shared
    @ObservedObject private var ads = AdsState.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showThemes = false
    @State private var showPremium = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(t("Language", "Язык"), selection: $lang.code) {
                        ForEach(AppLang.all, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    Toggle(t("Sound", "Звук"), isOn: $sfx.enabled)
                    Button { showThemes = true } label: {
                        row(t("Board Theme", "Тема доски"), NardyThemes.displayName(theme.id))
                    }
                }
                Section {
                    Button { showPremium = true } label: { row("Premium", store.isPremium ? "✓" : store.priceText) }
                    if !store.isPremium {
                        Button(t("Restore Purchases", "Восстановить покупки")) { Task { await store.restorePurchases() } }
                    }
                }
                Section {
                    Link(t("Privacy Policy", "Конфиденциальность"), destination: SiteLinks.privacy)
                    Link(t("Terms of Use", "Условия использования"), destination: SiteLinks.terms)
                    if ads.privacyOptions && !store.isPremium {
                        Button(t("Ad privacy settings", "Настройки конфиденциальности рекламы")) { Ads.showPrivacyOptions() }
                    }
                    Link(t("More games", "Другие игры"), destination: SiteLinks.site)
                }
            }
            .tint(Color(red: 0.85, green: 0.62, blue: 0.22))
            .navigationTitle(t("Settings", "Настройки"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("Close", "Закрыть")) { dismiss() } }
            }
            .sheet(isPresented: $showThemes) { NardyThemePickerView().environment(\.layoutDirection, lang.direction) }
            .sheet(isPresented: $showPremium) { PremiumView(store: store).environment(\.layoutDirection, lang.direction) }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.primary)
            Spacer()
            Text(value).foregroundStyle(Color.secondary)
            Image(systemName: "chevron.forward").font(.caption).foregroundStyle(Color.secondary)
        }
    }
}
