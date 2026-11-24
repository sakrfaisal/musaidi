import SwiftUI

/// A level-driven spectrum. It owns no timer and remains still when the recorder is silent.
struct AudioWaveformVisualizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    private let explicitIsRecording: Bool
    private let tint: Color
    private static let weights: [CGFloat] = [0.13, 0.23, 0.38, 0.56, 0.36, 0.76, 0.49, 0.89, 0.62, 0.82, 1,
                                           0.82, 0.62, 0.89, 0.49, 0.76, 0.36, 0.56, 0.38, 0.23, 0.13]

    init(recorder: AudioRecorder, tint: Color = Theme.action) {
        self.recorder = recorder
        explicitLevel = nil
        explicitIsRecording = false
        self.tint = tint
    }
    init(level: Float, isRecording: Bool = true, tint: Color = Theme.action) {
        recorder = nil
        explicitLevel = level
        explicitIsRecording = isRecording
        self.tint = tint
    }
    private var level: Float { explicitLevel ?? recorder?.audioLevel ?? 0 }
    private var isRecording: Bool { explicitLevel != nil ? explicitIsRecording : recorder?.isRecording ?? false }

    var body: some View {
        GeometryReader { proxy in
            let availableHeight = min(proxy.size.height, 112)
            let currentLevel = CGFloat(min(1, max(0, level)))
            let amplitude = isRecording ? max(0.08, currentLevel) : 0
            HStack(spacing: 5) {
                ForEach(Self.weights.indices, id: \.self) { index in
                    Capsule().fill(tint.opacity(0.4 + Double(Self.weights[index]) * 0.6))
                        .frame(width: 4, height: max(5, availableHeight * Self.weights[index] * amplitude))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: currentLevel)
        }.accessibilityHidden(true)
    }
}

/// Retained for compatibility with existing previews; activity follows actual audio, without a loop.
struct HeroBreathingHalo: View {
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    init(recorder: AudioRecorder) { self.recorder = recorder; explicitLevel = nil }
    init(level: Float) { recorder = nil; explicitLevel = level }
    var body: some View {
        let raw = explicitLevel ?? recorder?.audioLevel ?? 0
        let level = CGFloat(raw.isFinite ? min(1, max(0, raw)) : 0)
        Ellipse().fill(Theme.action.opacity(Double(level) * 0.12))
            .blur(radius: 12).allowsHitTesting(false).accessibilityHidden(true)
    }
}
