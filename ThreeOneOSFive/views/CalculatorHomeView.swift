import AVFoundation
import SwiftUI

/// Observa mudanças de volume no iOS enquanto a tela da calculadora está ativa.
/// O iOS informa alterações no volume, não eventos brutos de pressionar/soltar o botão.
@MainActor
final class VolumeDecreaseAccessMonitor: ObservableObject {
    var onVolumeDecrease: (() -> Void)?

    private var observation: NSKeyValueObservation?
    private var previousVolume: Float?

    func start() {
        guard observation == nil else { return }
        let session = AVAudioSession.sharedInstance()
        previousVolume = session.outputVolume
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] observedSession, change in
            let volume = change.newValue ?? observedSession.outputVolume
            Task { @MainActor [weak self] in
                self?.consume(volume: volume)
            }
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        previousVolume = nil
    }

    private func consume(volume: Float) {
        defer { previousVolume = volume }
        guard let oldVolume = previousVolume, volume < oldVolume else { return }
        onVolumeDecrease?()
    }
}

struct CalculatorHomeView: View {
    let onAccessRequested: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var volumeMonitor = VolumeDecreaseAccessMonitor()
    @State private var display = "0"
    @State private var storedValue: Double?
    @State private var pendingOperation: String?
    @State private var startsNewNumber = true
    @State private var lastExpression = ""

    private let keys = [
        "⌫", "AC", "%", "÷",
        "7", "8", "9", "×",
        "4", "5", "6", "−",
        "1", "2", "3", "+",
        "±", "0", ".", "="
    ]
    private let gridSpacing: CGFloat = 10
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        GeometryReader { geometry in
            let buttonSize = min(
                (geometry.size.width - 40 - gridSpacing * 3) / 4,
                max(52, (geometry.size.height - 220) / 5)
            )
            let displaySize = min(72, max(52, geometry.size.height * 0.095))

            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar

                    Spacer(minLength: 14)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(secondaryDisplay)
                            .font(.system(size: 24, weight: .regular, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.48))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityHidden(secondaryDisplay.isEmpty)

                        Text(display)
                            .font(.system(size: displaySize, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.42)
                            .contentTransition(.numericText())
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityLabel("Resultado: \(display)")
                    }
                    .frame(minHeight: 94, alignment: .bottomTrailing)
                    .padding(.horizontal, 3)

                    Spacer(minLength: 18)

                    LazyVGrid(columns: columns, spacing: gridSpacing) {
                        ForEach(keys, id: \.self) { key in
                            calculatorKey(key, diameter: buttonSize)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 8)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            volumeMonitor.onVolumeDecrease = onAccessRequested
            if scenePhase == .active { volumeMonitor.start() }
        }
        .onDisappear { volumeMonitor.stop() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                volumeMonitor.start()
            } else {
                volumeMonitor.stop()
            }
        }
    }

    private var topBar: some View {
        HStack {
            headerBadge(systemName: "clock")
            Spacer()
            headerBadge(systemName: "calculator")
        }
        .frame(height: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calculadora")
    }

    private func headerBadge(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.white.opacity(0.94))
            .frame(width: 48, height: 48)
            .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: Circle())
    }

    private func calculatorKey(_ key: String, diameter: CGFloat) -> some View {
        Button {
            pressKey(key)
        } label: {
            Group {
                if key == "⌫" {
                    Image(systemName: "delete.left")
                        .font(.system(size: 25, weight: .regular))
                } else if key == "±" {
                    Image(systemName: "plus.forwardslash.minus")
                        .font(.system(size: 30, weight: .regular))
                } else {
                    Text(key)
                        .font(.system(size: key.count > 1 ? 27 : 32, weight: .regular, design: .rounded))
                }
            }
            .foregroundStyle(textColor(for: key))
            .frame(maxWidth: .infinity)
            .frame(height: diameter)
            .background(Circle().fill(buttonColor(for: key)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityName(for: key))
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                // O duplo toque abre o acesso somente quando o visor ainda está zerado.
                guard key == "0", display == "0", pendingOperation == nil else { return }
                onAccessRequested()
            }
        )
    }

    private var secondaryDisplay: String {
        if let storedValue, let pendingOperation {
            let right = startsNewNumber ? "" : (Double(display).map(formatted) ?? display)
            return "\(formatted(storedValue)) \(pendingOperation)\(right.isEmpty ? "" : " \(right)")"
        }
        return lastExpression
    }

    private func pressKey(_ key: String) {
        if key == "AC" {
            display = "0"
            storedValue = nil
            pendingOperation = nil
            startsNewNumber = true
            lastExpression = ""
            return
        }
        if key == "⌫" {
            if !startsNewNumber {
                display = display.count > 1 ? String(display.dropLast()) : "0"
                if display == "-" || display.isEmpty { display = "0" }
            }
            return
        }
        if key == "±" {
            if let value = Double(display) { display = formatted(-value) }
            return
        }
        if key == "%" {
            if let value = Double(display) { display = formatted(value / 100) }
            return
        }
        if key == "." {
            if startsNewNumber || display == "Erro" {
                display = "0."
                startsNewNumber = false
            } else if !display.contains(".") {
                display += "."
            }
            lastExpression = ""
            return
        }
        if ["+", "−", "×", "÷"].contains(key) {
            lastExpression = ""
            if pendingOperation != nil && !startsNewNumber {
                calculatePending()
                storedValue = Double(display)
            } else if pendingOperation == nil {
                storedValue = Double(display)
            }
            pendingOperation = key
            startsNewNumber = true
            return
        }
        if key == "=" {
            calculatePending()
            return
        }
        guard key.range(of: "^[0-9]$", options: .regularExpression) != nil else { return }
        if startsNewNumber || display == "0" || display == "Erro" {
            display = key
        } else if display.count < 14 {
            display += key
        }
        startsNewNumber = false
        lastExpression = ""
    }

    private func calculatePending() {
        guard let left = storedValue, let operation = pendingOperation, let right = Double(display) else { return }
        let result: Double
        switch operation {
        case "+": result = left + right
        case "−": result = left - right
        case "×": result = left * right
        case "÷":
            guard right != 0 else {
                display = "Erro"
                storedValue = nil
                pendingOperation = nil
                startsNewNumber = true
                lastExpression = ""
                return
            }
            result = left / right
        default: return
        }
        lastExpression = "\(formatted(left)) \(operation) \(formatted(right))"
        display = result.isFinite ? formatted(result) : "Erro"
        storedValue = nil
        pendingOperation = nil
        startsNewNumber = true
    }

    private func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "Erro" }
        if value == 0 { return "0" }
        let rounded = (value * 100_000_000).rounded() / 100_000_000
        let result = String(rounded)
        return result.hasSuffix(".0") ? String(result.dropLast(2)) : result
    }

    private func buttonColor(for key: String) -> Color {
        if ["÷", "×", "−", "+", "="].contains(key) {
            return Color(red: 1, green: 149.0 / 255, blue: 0)
        }
        if ["⌫", "AC", "%"].contains(key) {
            return Color(red: 0.64, green: 0.64, blue: 0.65)
        }
        return Color(red: 0.18, green: 0.18, blue: 0.19)
    }

    private func textColor(for key: String) -> Color {
        if ["⌫", "AC", "%"].contains(key) { return .black }
        return .white
    }

    private func accessibilityName(for key: String) -> String {
        switch key {
        case "AC": return "Limpar"
        case "⌫": return "Apagar último dígito"
        case "±": return "Trocar sinal"
        case "%": return "Porcentagem"
        case "÷": return "Dividir"
        case "×": return "Multiplicar"
        case "−": return "Subtrair"
        case "+": return "Somar"
        case "=": return "Igual"
        default: return key
        }
    }
}
