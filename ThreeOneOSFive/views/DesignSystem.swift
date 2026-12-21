import SwiftUI
import UIKit
import ImageIO

enum AppTheme {
    // WePlayersUS: ciano elétrico, roxo/magenta neon e superfícies escuras.
    static let accent = Color(red: 0.08, green: 0.78, blue: 1.00)
    static let secondaryAccent = Color(red: 0.96, green: 0.18, blue: 0.86)
    static let cyberBlue = Color(red: 0.20, green: 0.92, blue: 1.00)
    // Vermelho permanece reservado para falhas e ações destrutivas.
    static let rgbRed = Color(red: 0.92, green: 0.12, blue: 0.16)
    static let rgbGreen = Color(red: 0.72, green: 0.18, blue: 1.00)
    static let gboxGreen = Color(red: 0.12, green: 0.92, blue: 0.98)
    static let pageBackground = Color(red: 0.006, green: 0.012, blue: 0.030)
    // Translucent navy surfaces reveal the WePlayersUS art without sacrificing legibility.
    static let consoleBackground = Color(red: 0.010, green: 0.024, blue: 0.056).opacity(0.90)
    static let referenceCard = Color(red: 0.018, green: 0.042, blue: 0.082).opacity(0.88)
    static let controlSurface = Color(red: 0.025, green: 0.066, blue: 0.125).opacity(0.86)
    static let rgbGradient = LinearGradient(colors: [accent, Color(red: 0.22, green: 0.08, blue: 0.42), secondaryAccent], startPoint: .leading, endPoint: .trailing)
    static let panelGradient = LinearGradient(colors: [Color(red: 0.035, green: 0.085, blue: 0.16).opacity(0.92), Color(red: 0.018, green: 0.026, blue: 0.050).opacity(0.88)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let signalEdge = LinearGradient(colors: [accent, cyberBlue, secondaryAccent], startPoint: .leading, endPoint: .trailing)
    static let glassTint = Color(red: 0.08, green: 0.24, blue: 0.44).opacity(0.24)
    static let glassHighlight = Color.white.opacity(0.10)
    static let pageInset: CGFloat = 16
    static let rowIconSize: CGFloat = 17
    static let rowIconFrame: CGFloat = 28
    static let fileRowIconSize: CGFloat = 17
    static let fileRowIconFrame: CGFloat = 30
    static let fileRowHeight: CGFloat = 60
    static let appIconSize: CGFloat = 32
    static let emptyIconSize: CGFloat = 30
    static let selectionIconSize: CGFloat = 18
}

struct AppRowIcon: View {
    let systemName: String
    var tint: Color = AppTheme.accent
    var symbolSize: CGFloat = AppTheme.rowIconSize
    var frameSize: CGFloat = AppTheme.rowIconFrame

    var body: some View {
        ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.14))
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .medium))
                .foregroundStyle(tint)
        }
        .frame(width: frameSize, height: frameSize)
        .accessibilityHidden(true)
    }
}

struct AppSearchField: View {
    @Binding var text: String
    let prompt: String
    let clearLabel: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .font(.body)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 38)
        .background(AppTheme.controlSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, AppTheme.pageInset)
        .padding(.vertical, 8)
        .background(AppTheme.pageBackground)
    }
}

struct AppLogo: View {
    var size: CGFloat = 44

    var body: some View {
        Image("WePlayersUSLogo")
            .resizable()
            .scaledToFill()
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct VerificationBadge: View {
    let tier: String
    var compact = false
    @State private var animated = false

    private var normalizedTier: String {
        tier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isPremium: Bool {
        ["premium", "gold", "vip", "premium_gold", "premium-gold"].contains(normalizedTier)
    }

    private var isPro: Bool {
        isPremium || ["pro", "verified", "revendedor", "seller"].contains(normalizedTier)
    }

    private var tint: Color {
        isPremium ? Color(red: 0.98, green: 0.70, blue: 0.20) : AppTheme.cyberBlue
    }

    @ViewBuilder var body: some View {
        if isPro {
            HStack(spacing: compact ? 3 : 4) {
                Image(systemName: isPremium ? "checkmark.seal.fill" : "checkmark.seal.fill")
                    .font(.system(size: compact ? 10 : 12, weight: .bold))
                if !compact {
                    Text(isPremium ? "Premium" : "Pro")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 4 : 7)
            .padding(.vertical, compact ? 2 : 4)
            .background(tint.opacity(isPremium ? 0.18 : 0.13), in: Capsule())
            .overlay(Capsule().stroke(tint.opacity(isPremium ? 0.72 : 0.52), lineWidth: isPremium ? 1.2 : 0.9))
            .shadow(color: tint.opacity(isPremium ? (animated ? 0.72 : 0.34) : 0.25), radius: isPremium ? (animated ? 8 : 3) : 3)
            .scaleEffect(isPremium && animated ? 1.04 : 1)
            .animation(.easeInOut(duration: isPremium ? 1.5 : 2.2).repeatForever(autoreverses: true), value: animated)
            .onAppear { animated = true }
            .accessibilityLabel(isPremium ? "Usuário Premium verificado" : "Usuário Pro verificado")
        }
    }
}

struct FilzaBrandMark: View {
    var size: CGFloat = 44

    var body: some View {
        Image("WePlayersUSLogo")
            .resizable()
            .scaledToFill()
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityLabel("WePlayersUS")
    }
}

struct GlassPanel<Content: View>: View {
    let title: String
    let icon: String
    let accentColor: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                AppRowIcon(systemName: icon, tint: accentColor, symbolSize: 15, frameSize: 32)
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
            }
            content
        }
        .padding(16)
        .background(AppTheme.glassTint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(AppTheme.consoleBackground.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.glassHighlight, lineWidth: 1).allowsHitTesting(false))
    }
}

struct SectionDivider: View {
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(AppTheme.accent.opacity(0.24)).frame(height: 1)
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.48))
            Rectangle().fill(AppTheme.accent.opacity(0.24)).frame(height: 1)
        }
        .padding(.horizontal, 8)
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

struct NeonTechPlate: Shape {
    var cut: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let c = min(cut, min(rect.width, rect.height) / 3)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
            path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
            path.closeSubpath()
        }
    }
}

struct PremiumCard<Content: View>: View {
    let title: String
    let icon: String
    let accentColor: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                AppRowIcon(systemName: icon, tint: accentColor, symbolSize: 15, frameSize: 34)
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 1).fill(accentColor).frame(width: 3, height: 18)
            }
            content
        }
        .padding(16)
        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 1).allowsHitTesting(false))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) {
                    Capsule().fill(accentColor).frame(width: 24, height: 3)
                    Capsule().fill(AppTheme.secondaryAccent.opacity(0.85)).frame(width: 10, height: 3)
                }
                .padding(.leading, 16)
                .allowsHitTesting(false)
        }
        .shadow(color: accentColor.opacity(0.18), radius: 13, y: 6)
    }
}

struct HeroStatusRow: View {
    let icon: String
    let title: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 11) {
            AppRowIcon(systemName: icon, tint: color, symbolSize: 13, frameSize: 30)
            Text(title)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.58))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 4)
    }
}

struct PremiumLaunchButton: View {
    let title: String
    let subtitle: String
    let color: Color
    let assetName: String?
    let action: () -> Void

    init(title: String, subtitle: String, color: Color, assetName: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.color = color
        self.assetName = assetName
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let assetName {
                    ZStack(alignment: .bottomTrailing) {
                        Image(assetName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1).allowsHitTesting(false))
                        Circle()
                            .fill(color)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(AppTheme.pageBackground, lineWidth: 2).allowsHitTesting(false))
                            .offset(x: 3, y: 3)
                    }
                    .accessibilityHidden(true)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(color)
                        .frame(width: 58, height: 58)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(subtitle.uppercased())
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(color)
                    Text(title)
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("ABRIR")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(.white.opacity(0.54))
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 25, height: 25)
                    .background(color.opacity(0.78), in: Circle())
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(color.opacity(0.62), lineWidth: 1).allowsHitTesting(false))
            .overlay(alignment: .topLeading) { Capsule().fill(color).frame(width: 34, height: 3).padding(.leading, 14).allowsHitTesting(false) }
            .shadow(color: color.opacity(0.22), radius: 14, y: 7)
        }
        .buttonStyle(.plain)
    }
}

struct TimerRing: View {
    let progress: Double
    let seconds: Double
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(color.opacity(0.16), lineWidth: 3).frame(width: 36, height: 36)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 36, height: 36)
                    .rotationEffect(.degrees(-90))
                Text(String(format: "%.1f", seconds))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("PATCH ATIVO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                Text("Auto-restore em \(Int(seconds))s")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(AppTheme.controlSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

private struct CutCornerPlate: Shape {
    var cut: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let c = min(cut, min(rect.width, rect.height) / 3)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
            path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
            path.closeSubpath()
        }
    }
}

private struct DraggablePatchSwitch: View {
    let name: String
    let isEnabled: Bool
    let isPending: Bool
    let isBusy: Bool
    let isAvailable: Bool
    let isDownloadable: Bool
    let isSpanish: Bool
    let color: Color
    let action: () -> Void
    @State private var dragOffset: CGFloat = 0

    private var displayedEnabled: Bool { isEnabled || isPending }
    private var isInteractive: Bool { !isBusy && isAvailable }
    private var stateTint: Color {
        if isPending { return AppTheme.secondaryAccent }
        if displayedEnabled { return color }
        return isAvailable ? color.opacity(0.78) : Color.white.opacity(0.40)
    }
    private var accessibilityState: String {
        if isPending { return isSpanish ? "En espera" : "Aguardando" }
        return displayedEnabled
            ? (isSpanish ? "Activado" : "Ativado")
            : (isSpanish ? "Desactivado" : "Desativado")
    }
    private var gestureHint: String {
        displayedEnabled
            ? (isSpanish ? "Desliza a la izquierda para desactivar" : "Arraste para a esquerda para desativar")
            : (isSpanish ? "Desliza a la derecha para activar" : "Arraste para a direita para ativar")
    }

    var body: some View {
        GeometryReader { proxy in
            let travel = max(4, proxy.size.width - 28)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.controlSurface)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(stateTint.opacity(displayedEnabled ? 0.82 : 0.38), lineWidth: 1)
                HStack {
                    if displayedEnabled {
                        Text(isSpanish ? "SÍ" : "SIM")
                        Spacer(minLength: 0)
                    } else {
                        Spacer(minLength: 0)
                        Text("NO")
                    }
                }
                .font(.system(size: 7, weight: .black, design: .monospaced))
                .foregroundStyle(stateTint.opacity(0.82))
                .padding(.horizontal, 8)
                .allowsHitTesting(false)
                Circle()
                    .fill(stateTint)
                    .frame(width: 22, height: 22)
                    .overlay {
                        Image(systemName: displayedEnabled ? "checkmark" : "chevron.right")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(AppTheme.pageBackground)
                    }
                    .offset(x: min(travel, max(3, (displayedEnabled ? travel : 3) + dragOffset)))
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard isInteractive, abs(value.translation.width) > abs(value.translation.height) else { return }
                        dragOffset = min(travel, max(-travel, value.translation.width))
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        withAnimation(.easeOut(duration: 0.10)) { dragOffset = 0 }
                        guard isInteractive, abs(dx) >= 15, abs(dx) > abs(dy) * 1.2 else { return }
                        requestEnabled(dx > 0)
                    }
            )
            .onTapGesture { requestEnabled(!displayedEnabled) }
            .animation(.easeInOut(duration: 0.10), value: displayedEnabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(accessibilityState)
            .accessibilityHint(gestureHint)
            .accessibilityAddTraits(.isButton)
        }
        .frame(width: 74, height: 32)
        .opacity(isInteractive ? 1 : 0.58)
    }

    private func requestEnabled(_ requested: Bool) {
        guard isInteractive, requested != displayedEnabled else { return }
        action()
    }
}

struct PremiumPatchCard: View {
    let name: String
    let target: String
    let color: Color
    let isEnabled: Bool
    let isPending: Bool
    let isBusy: Bool
    let isAvailable: Bool
    let isDownloadable: Bool
    let isSpanish: Bool
    let previewURL: String?
    let action: () -> Void

    // Precomputed once per card instead of on every body evaluation: the
    // dashboard can show dozens of cards while scrolling.
    private let displayName: String
    private let displayTarget: String
    private let monogram: String
    private let stateLabel: String
    private let iconSize: CGFloat
    private let canStartAction: Bool

    init(name: String, target: String, color: Color, isEnabled: Bool, isPending: Bool, isBusy: Bool, isAvailable: Bool = true, isDownloadable: Bool = false, previewURL: String? = nil, isSpanish: Bool = false, action: @escaping () -> Void) {
        self.name = name
        self.target = target
        self.color = color
        self.isEnabled = isEnabled
        self.isPending = isPending
        self.isBusy = isBusy
        self.isAvailable = isAvailable
        self.isDownloadable = isDownloadable
        self.previewURL = previewURL
        self.isSpanish = isSpanish
        self.action = action

        // The catalog name is the administrator-authored product title. Do not
        // title-case it or infer abbreviations: preserve its spelling exactly.
        self.displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayTarget = target.uppercased() == "FF NORMAL" ? "FREE FIRE · NORMAL" : target.uppercased()
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        self.monogram = letters.isEmpty ? "•" : String(letters).uppercased()
        self.iconSize = previewURL == nil ? 38 : 56
        self.canStartAction = isAvailable || isDownloadable || isEnabled || isPending
        if isBusy {
            self.stateLabel = "PROCESSANDO"
        } else if isPending {
            self.stateLabel = isSpanish ? "EN ESPERA" : "AGUARDANDO"
        } else if isEnabled {
            self.stateLabel = isSpanish ? "ACTIVO" : "ATIVO"
        } else if isDownloadable {
            self.stateLabel = "REMOTO"
        } else if !isAvailable {
            self.stateLabel = isSpanish ? "NO DISPONIBLE" : "INDISPONÍVEL"
        } else {
            self.stateLabel = isSpanish ? "LISTO" : "PRONTO"
        }
    }

    private var stateTint: Color {
        if isBusy { return AppTheme.secondaryAccent }
        if isPending { return AppTheme.secondaryAccent }
        if isEnabled { return color }
        if isDownloadable { return color }
        return isAvailable ? color : Color.white.opacity(0.42)
    }

    var body: some View {
        HStack(spacing: 9) {
            Button(action: action) {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(stateTint.opacity(0.14))
                        if isBusy {
                            ProgressView().tint(stateTint)
                        } else if let previewURL, !previewURL.isEmpty {
                            // Placeholder stays visible until the cached thumbnail
                            // arrives; nothing blocks the scroll.
                            fallbackIcon
                            CachedRemoteImage(urlString: previewURL, size: iconSize)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            fallbackIcon
                        }
                        RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(stateTint.opacity(0.42), lineWidth: 1)
                    }
                    .frame(width: iconSize, height: iconSize)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayName)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.75)
                        Text(displayTarget)
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .tracking(0.55)
                            .foregroundStyle(color)
                            .lineLimit(1)
                        Text(isPending
                             ? (isSpanish ? "SELECCIÓN PREPARADA" : "SELEÇÃO PREPARADA")
                             : (isDownloadable && !isEnabled ? (isSpanish ? "PAQUETE REMOTO" : "PACOTE REMOTO") : (isSpanish ? "MÓDULO DE JUEGO" : "MÓDULO DE JOGO")))
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                            .tracking(0.2)
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(isBusy || !canStartAction)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 4) {
                Text(stateLabel)
                    .font(.system(size: 7, weight: .black, design: .monospaced))
                    .tracking(0.25)
                    .foregroundStyle(stateTint)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(stateTint.opacity(0.12), in: Capsule())
                Text(isDownloadable && !isEnabled ? (isSpanish ? "DESCARGAR" : "BAIXAR") : ((isEnabled || isPending) ? "DESATIVAR" : "ATIVAR"))
                    .font(.system(size: 7, weight: .black, design: .monospaced))
                    .tracking(0.2)
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                DraggablePatchSwitch(
                    name: displayName,
                    isEnabled: isEnabled,
                    isPending: isPending,
                    isBusy: isBusy,
                    isAvailable: canStartAction,
                    isDownloadable: isDownloadable && !isEnabled,
                    isSpanish: isSpanish,
                    color: color,
                    action: action
                )
            }
            .frame(width: 74)
        }
        .padding(10)
        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(AppTheme.panelGradient.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(stateTint.opacity(0.045)).allowsHitTesting(false))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(stateTint.opacity(isEnabled || isPending ? 0.86 : 0.52), lineWidth: 1.35).allowsHitTesting(false))
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.white.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 2)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 18)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .leading) {
            Capsule().fill(stateTint).frame(width: 3, height: 34).padding(.leading, 0.5)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 3) {
                Capsule().fill(stateTint.opacity(0.85)).frame(width: 18, height: 2)
                Capsule().fill(stateTint.opacity(0.42)).frame(width: 8, height: 2)
            }
            .padding(.top, 6)
            .padding(.trailing, 14)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            Capsule().fill(stateTint.opacity(0.55)).frame(width: 34, height: 2)
                .padding(.leading, 18)
                .padding(.bottom, 6)
                .allowsHitTesting(false)
        }
        // Rasterize the card (gradient + five overlays) before the shadow is
        // computed: cheaper per frame while the list scrolls.
        .compositingGroup()
        .shadow(color: stateTint.opacity(isEnabled || isPending ? 0.30 : 0.14), radius: 10, y: 5)
        .opacity((isBusy || !canStartAction) ? 0.66 : 1)
    }

    private var fallbackIcon: some View {
        Group {
            if isEnabled {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 19, weight: .bold))
            } else if isPending {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 19, weight: .bold))
            } else if isAvailable || isDownloadable {
                Text(monogram)
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .tracking(0.4)
            } else {
                Image(systemName: "lock.fill")
                    .font(.system(size: 17, weight: .bold))
            }
        }
        .foregroundStyle(stateTint)
        .frame(width: iconSize, height: iconSize)
    }
}

/// Cache-first image loader for remote patch previews.
///
/// `AsyncImage` downloads and decodes the full-size picture again every time a
/// row is reused, which is one of the main sources of scroll stutter in long
/// card lists. This loader downloads once, downsamples with ImageIO off the main
/// thread and keeps a bounded in-memory cache.
final class RemoteImageLoader {
    static let shared = RemoteImageLoader()
    private static let imageBaseURL = URL(string: "https://uploads.gboxiosvip.com.br/")!

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024,
                                          diskCapacity: 128 * 1024 * 1024,
                                          diskPath: "filza-previews")
        session = URLSession(configuration: configuration)
        cache.countLimit = 150
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    static func resolvedURL(for rawValue: String) -> URL? {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#x2f;", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: "&#47;", with: "/")
            .replacingOccurrences(of: "&#x3a;", with: ":", options: .caseInsensitive)
            .replacingOccurrences(of: "&#58;", with: ":")
            .replacingOccurrences(of: "&quot;", with: "\"")
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            value.removeFirst()
            value.removeLast()
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !value.isEmpty else { return nil }

        let absoluteValue: String
        if value.hasPrefix("//") {
            absoluteValue = "https:\(value)"
        } else if value.lowercased().hasPrefix("uploads.gboxiosvip.com.br/") {
            absoluteValue = "https://\(value)"
        } else if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            absoluteValue = value
        } else {
            // URL(string:) rejects paths containing spaces from an admin panel.
            // Preserve slashes, query delimiters and existing percent escapes.
            absoluteValue = value.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? value
        }

        if let url = URL(string: absoluteValue), let scheme = url.scheme?.lowercased() {
            guard let host = url.host?.lowercased() else { return nil }
            if scheme == "https" { return url }
            guard scheme == "http", host == "uploads.gboxiosvip.com.br",
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            components.scheme = "https"
            return components.url
        }

        return URL(string: absoluteValue, relativeTo: imageBaseURL)?.absoluteURL
    }

    static func cacheKey(for rawValue: String) -> String {
        resolvedURL(for: rawValue)?.absoluteString ?? rawValue
    }

    func cachedImage(for key: String) -> UIImage? {
        guard let url = Self.resolvedURL(for: key) else { return nil }
        return cache.object(forKey: url.absoluteString as NSString)
    }

    func image(for key: String, maxPixelSize: CGFloat) async -> UIImage? {
        guard let url = Self.resolvedURL(for: key) else { return nil }
        let normalizedKey = url.absoluteString
        if let hit = cache.object(forKey: normalizedKey as NSString) { return hit }

        if let running = lock.withLock({ inFlight[normalizedKey] }) {
            return await running.value
        }
        let session = self.session
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                // Do not advertise AVIF: older iOS ImageIO versions may receive
                // AVIF from content negotiation but cannot decode it.
                request.setValue("image/jpeg,image/png,image/webp;q=0.8,image/*;q=0.7,*/*;q=0.4", forHTTPHeaderField: "Accept")
                request.setValue("FilzaBypass/1.1", forHTTPHeaderField: "User-Agent")
                if url.host?.lowercased() == "uploads.gboxiosvip.com.br" {
                    for (header, value) in FilzaLicense.catalogImageHeaders() {
                        request.setValue(value, forHTTPHeaderField: header)
                    }
                }
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
                return Self.downsample(data: data, maxPixelSize: maxPixelSize)
            } catch {
                return nil
            }
        }
        lock.withLock {
            inFlight[normalizedKey] = task
        }

        let image = await task.value
        lock.withLock {
            inFlight[normalizedKey] = nil
        }
        if let image {
            let cost = Int(image.size.width * image.scale * image.size.height * image.scale) * 4
            cache.setObject(image, forKey: normalizedKey as NSString, cost: cost)
        }
        return image
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(48, maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// SwiftUI wrapper used by the patch cards. Shows nothing until the cached
/// thumbnail is ready, so the fallback icon behind it stays visible.
struct CachedRemoteImage: View {
    let urlString: String
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .task(id: RemoteImageLoader.cacheKey(for: urlString)) {
            image = nil
            if let cached = RemoteImageLoader.shared.cachedImage(for: urlString) {
                image = cached
                return
            }
            let pixelSize = size * UIScreen.main.scale
            let loaded = await RemoteImageLoader.shared.image(for: urlString, maxPixelSize: pixelSize)
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}

struct StatusMessageBar: View {
    let message: String
    let isSuccess: Bool
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 10) {
            if isBusy {
                ProgressView().tint(AppTheme.accent).controlSize(.small)
            } else {
                Image(systemName: isSuccess ? "checkmark.circle.fill" : "info.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSuccess ? AppTheme.rgbGreen : AppTheme.secondaryAccent)
            }
            Text(isBusy ? "PROCESSANDO…" : message)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.white.opacity(0.74))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 9)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
        }
    }
}


struct GBoxSocialCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let colors: [Color]
    let url: URL
    var iconColor: Color = .white

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.14))
                    Image(systemName: icon)
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.black.opacity(0.16), in: Circle())
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 86)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .background(
                        LinearGradient(colors: colors.map { $0.opacity(0.72) }, startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.035)).allowsHitTesting(false))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.42), lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
            .shadow(color: colors.first?.opacity(0.34) ?? .clear, radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Abrir \(title)")
    }
}
