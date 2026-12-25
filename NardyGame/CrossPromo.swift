import SwiftUI

/// Links of the studio: the site with the other games, the privacy policy and the terms.
enum SiteLinks {
    static let site = URL(string: "https://arestilabs.com")!
    static var privacy: URL { URL(string: "https://arestilabs.com/privacy#" + part)! }
    static var terms: URL { URL(string: "https://arestilabs.com/terms#" + part)! }
    /// The policy and the terms are written in Russian, English and Uzbek; the other languages get the English part.
    private static var part: String {
        switch AppLang.shared.code {
        case "ru", "kk": return "ru"
        case "uz": return "uz"
        default: return "en"
        }
    }
}

/// "More games" (opens the site) and the legal links, at the bottom of the main screen.
struct SiteLinksSection: View {
    let accent: Color
    let textColor: Color
    let cardFill: Color
    @ObservedObject private var ads = AdsState.shared
    @ObservedObject private var lang = AppLang.shared  // redraw when the language changes

    var body: some View {
        VStack(spacing: 14) {
            Link(destination: SiteLinks.site) {
                HStack(spacing: 12) {
                    Image(systemName: "globe").foregroundStyle(accent).frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t("More games", "Другие игры")).font(.subheadline.weight(.semibold)).foregroundStyle(textColor)
                        Text(verbatim: "arestilabs.com").font(.caption).foregroundStyle(textColor.opacity(0.6))
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(accent.opacity(0.8))
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(cardFill))
            }
            .buttonStyle(.plain)

            LegalLinks(color: textColor.opacity(0.75))

            if ads.privacyOptions && !Ads.isPremium {
                Button(t("Ad privacy settings", "Настройки конфиденциальности рекламы")) { Ads.showPrivacyOptions() }
                    .font(.footnote)
                    .foregroundStyle(textColor.opacity(0.75))
            }
        }
    }
}

struct LegalLinks: View {
    let color: Color
    @ObservedObject private var lang = AppLang.shared
    var body: some View {
        HStack(spacing: 18) {
            Link(t("Privacy Policy", "Конфиденциальность"), destination: SiteLinks.privacy)
            Link(t("Terms of Use", "Условия использования"), destination: SiteLinks.terms)
        }
        .font(.footnote)
        .foregroundStyle(color)
        .tint(color)
        .frame(minHeight: 30)
    }
}
