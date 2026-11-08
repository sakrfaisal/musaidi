import SwiftUI

struct AudioWaveformVisualizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    private let explicitIsRecording: Bool

    // 7-bar symmetrical bell curve multipliers
    private static let multipliers: [CGFloat] = [0.38, 0.60, 0.82, 1.00, 0.82, 0.60, 0.38]
    // Non-linear power exponents simulating frequency variance
    private static let exponents: [Double] = [1.20, 1.05, 0.95, 0.85, 0.95, 1.05, 1.20]

    @State private var ambientPhase: CGFloat = 0.0

    private let barWidth: CGFloat = 4.5
    private let barSpacing: CGFloat = 5.5
    private let minHeight: CGFloat = 6.0
    private let maxHeight: CGFloat = 38.0

    init(recorder: AudioRecorder) {
        self.recorder = recorder
        self.explicitLevel = nil
        self.explicitIsRecording = false
    }

    init(level: Float, isRecording: Bool = true) {
        self.recorder = nil
        self.explicitLevel = level
        self.explicitIsRecording = isRecording
    }

    private var level: Float {
        if let explicitLevel { return explicitLevel }
        return recorder?.audioLevel ?? 0.0
    }

    private var isRecording: Bool {
        if explicitLevel != nil { return explicitIsRecording }
        return recorder?.isRecording ?? false
    }

    var body: some View {
        let currentLevel = level
        HStack(spacing: barSpacing) {
            ForEach(0..<7, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(index == 3 ? 1.0 : 0.88))
                    .frame(width: barWidth, height: barHeight(for: index, level: currentLevel))
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.65)
                            .delay(Double(abs(index - 3)) * 0.015),
                        value: currentLevel
                    )
            }
        }
        .frame(height: maxHeight)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                ambientPhase = 1.0
            }
        }
    }

    private func barHeight(for index: Int, level: Float) -> CGFloat {
        guard isRecording else { return minHeight }

        let multiplier = Self.multipliers[index]
        let exponent = Self.exponents[index]

        // Ambient undulating pulse when quiet
        let ambientOffset = (sin(ambientPhase * .pi + CGFloat(index) * 0.8) * 0.12 + 0.12) * multiplier

        // Dynamic level with non-linear power curve
        let dynamicLevel = pow(Double(max(0.0, level)), exponent)
        let combined = max(CGFloat(dynamicLevel) * multiplier, ambientOffset)

        let clamped = min(max(combined, 0.0), 1.0)
        return minHeight + (maxHeight - minHeight) * clamped
    }
}

struct HeroBreathingHalo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    @State private var isBreathing = false

    private let baseRed = Color(red: 0.85, green: 0.22, blue: 0.28)

    init(recorder: AudioRecorder) {
        self.recorder = recorder
        self.explicitLevel = nil
    }

    init(level: Float) {
        self.recorder = nil
        self.explicitLevel = level
    }

    private var level: Float {
        if let explicitLevel { return explicitLevel }
        return recorder?.audioLevel ?? 0.0
    }

    var body: some View {
        let currentLevel = CGFloat(level)
        ZStack {
            // Outer wide soft aura
            RoundedRectangle(cornerRadius: 36)
                .fill(baseRed)
                .opacity(0.22 + 0.20 * Double(currentLevel) + (isBreathing ? 0.08 : 0.0))
                .blur(radius: 18 + 8 * currentLevel)
                .scaleEffect(1.03 + 0.04 * currentLevel + (isBreathing ? 0.02 : 0.0))

            // Inner tight bloom
            RoundedRectangle(cornerRadius: 32)
                .fill(baseRed)
                .opacity(0.38 + 0.25 * Double(currentLevel) + (isBreathing ? 0.06 : 0.0))
                .blur(radius: 8 + 4 * currentLevel)
                .scaleEffect(1.01 + 0.02 * currentLevel + (isBreathing ? 0.01 : 0.0))
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
    }
}
