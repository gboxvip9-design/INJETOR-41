import SwiftUI

/// Página de ajuda com acesso ao tutorial oficial no YouTube.
struct TutorialsView: View {
    private let tutorial = TutorialItem(
        id: "youtube-ldIFZy8wYYM",
        title: "Tutorial oficial GBOX",
        subtitle: "Texturas e HS — assistir no YouTube",
        videoID: "ldIFZy8wYYM",
        icon: "play.rectangle.fill"
    )

    var body: some View {
        ZStack {
            AnimatedHyperBackdrop()
            ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        TutorialCard(item: tutorial)
                        offerSection
                        Text("Toque no botão para abrir o tutorial oficial no YouTube.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.48))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .black))
                Text("CENTRAL DE AJUDA")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.2)
            }
            .foregroundStyle(AppTheme.gboxGreen)

            Text("Tutorial")
                .font(.system(size: 27, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Text("Aprenda a usar o injetor com o guia oficial.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
        }
    }

    private var offerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "tag.fill")
                    .font(.system(size: 11, weight: .black))
                Text("OFERTAS GBOX IOS VIP")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .tracking(1.0)
            }
            .foregroundStyle(AppTheme.gboxGreen)

            TutorialOfferCard(
                title: "Gerador de chaves ilimitado",
                price: "R$ 120 / mês",
                detail: "De R$250 por R$120 mensais",
                icon: "key.fill",
                color: AppTheme.gboxGreen,
                message: "Quero ter acesso ao gerador de chaves por R$120 mensal. Gerador ilimitado, com desconto de R$250 por R$120 mensais."
            )

            TutorialOfferCard(
                title: "Injetor personalizado",
                price: "R$ 250 na criação",
                detail: "Gerador ilimitado por R$120 nos próximos meses",
                icon: "wand.and.stars",
                color: AppTheme.gboxGreen,
                message: "Quero meu injetor personalizado por R$250, com gerador mensal ilimitado por R$120 nos próximos meses. Sei que os R$250 são pagos somente na primeira vez para criação com minha marca, nome e logo, com atualizações remotas pelo servidor."
            )
        }
    }

}

private struct TutorialItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let videoID: String
    let icon: String

    var youtubeURL: URL? {
        URL(string: "https://www.youtube.com/watch?v=\(videoID)")
    }
}

private struct TutorialCard: View {
    let item: TutorialItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [
                        AppTheme.gboxGreen.opacity(0.30),
                        AppTheme.secondaryAccent.opacity(0.18),
                        AppTheme.consoleBackground
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(AppTheme.gboxGreen.opacity(0.16))
                    .frame(width: 150, height: 150)
                    .blur(radius: 2)
                    .offset(x: 210, y: -34)

                Image(systemName: item.icon)
                    .font(.system(size: 58, weight: .bold))
                    .foregroundStyle(AppTheme.gboxGreen.opacity(0.35))
                    .offset(x: 20, y: -18)

                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .black))
                    Text("VÍDEO OFICIAL")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .tracking(1.0)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(AppTheme.gboxGreen, in: Capsule())
                .shadow(color: AppTheme.gboxGreen.opacity(0.35), radius: 12, y: 5)
                .padding(16)
            }
            .frame(maxWidth: .infinity, minHeight: 170)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(AppTheme.gboxGreen)
                    .frame(width: 32, height: 32)
                    .background(AppTheme.pageBackground.opacity(0.72), in: Circle())
                    .overlay(Circle().stroke(AppTheme.gboxGreen.opacity(0.42), lineWidth: 1).allowsHitTesting(false))
                    .padding(14)
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(item.subtitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.58))
            }

            if let url = item.youtubeURL {
                Link(destination: url) {
                    HStack(spacing: 9) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text("IR PARA O TUTORIAL NO YOUTUBE")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .tracking(0.45)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .black))
                    }
                    .foregroundStyle(AppTheme.pageBackground)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        LinearGradient(
                            colors: [AppTheme.gboxGreen, AppTheme.accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .shadow(color: AppTheme.gboxGreen.opacity(0.28), radius: 12, y: 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir tutorial oficial no YouTube")
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .background(AppTheme.panelGradient.opacity(0.78), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(AppTheme.gboxGreen.opacity(0.04)).allowsHitTesting(false))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .stroke(AppTheme.gboxGreen.opacity(0.82), lineWidth: 1.25)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 4) {
                Capsule().fill(AppTheme.gboxGreen).frame(width: 38, height: 3)
                Capsule().fill(AppTheme.accent.opacity(0.7)).frame(width: 12, height: 3)
            }
            .padding(.leading, 18)
            .padding(.top, 1)
            .allowsHitTesting(false)
        }
        .shadow(color: AppTheme.gboxGreen.opacity(0.24), radius: 20, y: 9)
    }
}

private struct TutorialOfferCard: View {
    let title: String
    let price: String
    let detail: String
    let icon: String
    let color: Color
    let message: String

    private var destination: URL? {
        var components = URLComponents(string: "https://wa.me/5569992126777")
        components?.queryItems = [URLQueryItem(name: "text", value: message)]
        return components?.url
    }

    var body: some View {
        Group {
            if let destination {
                Link(destination: destination) {
                    cardContent
                }
            } else {
                cardContent
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Falar no WhatsApp sobre \(title)")
    }

    private var cardContent: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .black))
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(color.opacity(0.44), lineWidth: 1).allowsHitTesting(false))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(2)
                Text(price)
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(color)
            }

            Spacer(minLength: 4)

            Image(systemName: "message.fill")
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(.black)
                .frame(width: 34, height: 34)
                .background(color, in: Circle())
                .shadow(color: color.opacity(0.35), radius: 8, y: 3)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(color.opacity(0.62), lineWidth: 1.1).allowsHitTesting(false))
        .shadow(color: color.opacity(0.17), radius: 12, y: 6)
    }
}
