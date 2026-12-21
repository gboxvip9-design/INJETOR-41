import SwiftUI

struct LockScreenView: View {
    @ObservedObject var manager: LicenseManager

    var body: some View {
        ZStack {
            AnimatedHyperBackdrop()
                .ignoresSafeArea()
            Color.black.opacity(0.55)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.white)
                Text("WePlayersUS INJETOR VIP")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text(manager.lockMessage?.isEmpty == false ? manager.lockMessage! : "This app has been temporarily disabled by the owner.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                Button {
                    BrandProtection.openChannel()
                } label: {
                    Label("ENTRAR NO CANAL DO WHATSAPP", systemImage: "message.fill")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(maxWidth: 280, minHeight: 46)
                        .background(AppTheme.rgbGreen, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                Button {
                    Task { await manager.refreshRemoteState() }
                } label: {
                    Text("CHECK AGAIN")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: 200, minHeight: 46)
                        .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct UpdateRequiredView: View {
    @ObservedObject var manager: LicenseManager

    private var policy: FilzaLicense.VersionControl? { manager.updateInfo }
    private var primaryURL: URL? { policy?.downloadURL ?? policy?.whatsappURL }

    var body: some View {
        ZStack {
            AnimatedHyperBackdrop()
                .ignoresSafeArea()
            Color.black.opacity(0.55)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(AppTheme.gboxGreen)
                Text("NOVA VERSÃO DISPONÍVEL")
                    .font(.system(size: 21, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(policy?.message?.isEmpty == false ? policy!.message! : "Atualize o aplicativo para continuar.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                VStack(spacing: 5) {
                    Text("INSTALADA: \(AppInfo.bundleVersion) (\(AppInfo.bundleBuild))")
                    if let version = policy?.latestVersion, !version.isEmpty {
                        Text("DISPONÍVEL: \(version)\(policy?.latestBuild?.isEmpty == false ? " (\(policy!.latestBuild!))" : "")")
                    }
                }
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .foregroundStyle(AppTheme.gboxGreen)
                if let primaryURL {
                    Button { UIApplication.shared.open(primaryURL) } label: {
                        Label(policy?.downloadURL != nil ? "BAIXAR NOVA VERSÃO" : "ABRIR CANAL DO WHATSAPP", systemImage: "arrow.up.right.square.fill")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: 280, minHeight: 46)
                            .background(AppTheme.gboxGreen, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if let whatsappURL = policy?.whatsappURL, policy?.downloadURL != nil {
                    Button { UIApplication.shared.open(whatsappURL) } label: {
                        Label("IR PARA O WHATSAPP", systemImage: "message.fill")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: 280, minHeight: 44)
                            .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button { Task { await manager.refreshRemoteState() } } label: {
                    Text("TENTAR NOVAMENTE")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }
}
