import SwiftUI

/// Fundo estático compartilhado WePlayersUS, sem animações ou blur.
struct AnimatedHyperBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image("WePlayersUSBackdrop")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.22), Color.black.opacity(0.10), Color.black.opacity(0.30)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [AppTheme.accent.opacity(0.13), .clear],
                    center: .bottomLeading,
                    startRadius: 8,
                    endRadius: 390
                )

                RadialGradient(
                    colors: [AppTheme.secondaryAccent.opacity(0.12), .clear],
                    center: .topTrailing,
                    startRadius: 12,
                    endRadius: 360
                )

                VStack {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(AppTheme.accent.opacity(0.70))
                            .frame(width: 24, height: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(AppTheme.secondaryAccent.opacity(0.52))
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
                            .fill(AppTheme.signalEdge.opacity(0.08))
                            .frame(width: 220, height: 1)
                            .rotationEffect(.degrees(-24))
                            .offset(x: 34, y: -150)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
