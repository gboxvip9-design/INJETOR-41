import SwiftUI

/// Fundo visual estático de assinatura: gradientes e linhas leves, sem animação
/// permanente, blur ou GeometryReader durante a rolagem.
struct AnimatedHyperBackdrop: View {
    var body: some View {
        ZStack {
            AppTheme.pageBackground

            RadialGradient(
                colors: [AppTheme.accent.opacity(0.20), .clear],
                center: .topLeading,
                startRadius: 8,
                endRadius: 390
            )

            RadialGradient(
                colors: [AppTheme.cyberBlue.opacity(0.12), .clear],
                center: .bottomTrailing,
                startRadius: 12,
                endRadius: 360
            )

            VStack {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(AppTheme.accent.opacity(0.92))
                        .frame(width: 24, height: 3)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(AppTheme.secondaryAccent.opacity(0.65))
                        .frame(width: 12, height: 3)
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Rectangle()
                        .fill(AppTheme.signalEdge.opacity(0.14))
                        .frame(width: 220, height: 1)
                        .rotationEffect(.degrees(-24))
                        .offset(x: 34, y: -150)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
