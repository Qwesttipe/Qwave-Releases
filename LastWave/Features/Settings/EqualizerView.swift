import Charts
import SwiftUI

struct EqualizerView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var bandWidth: CGFloat = 52

    var body: some View {
        @Bindable var settings = services.settings
        WaveScrollPage {
            ConnectedGroup {
                Toggle(L("Equalizer", "Эквалайзер"), isOn: $settings.equalizer.isEnabled).waveToggle()
            }
            VStack(alignment: .leading, spacing: 12) {
                WaveSectionTitle(L("Presets", "Пресеты"))
                presets(settings)
                    // Chips run off both edges of the screen.
                    .padding(.horizontal, -Metrics.margin)
            }
            .modifier(OffState(isOn: settings.equalizer.isEnabled))
            VStack(alignment: .leading, spacing: 12) {
                WaveSectionTitle(L("Response", "Частотная характеристика"))
                VStack(spacing: Metrics.gridGap) {
                    ResponseChart(points: responseCurve(settings.equalizer.gains))
                        .frame(height: Metrics.cardArtwork)
                        .padding(.horizontal, 16)
                    ViewThatFits(in: .horizontal) {
                        faders($settings.equalizer)
                        ScrollView(.horizontal) { faders($settings.equalizer) }.scrollIndicators(.hidden)
                    }
                }
                .padding(.vertical, 16)
                .background(Color.waveCard)
                .clipShape(.rect(cornerRadius: Metrics.cardRadius, style: .continuous))
                Text(L("Lower the preamp if raised bands sound distorted.", "Если при усилении отдельных частот звук искажается, уменьшите предусиление."))
                    .font(.footnote)
                    .foregroundStyle(Color.waveSecondary)
            }
            .modifier(OffState(isOn: settings.equalizer.isEnabled))
        }
        .navigationTitle(L("Equalizer", "Эквалайзер"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func presets(_ settings: AppSettings) -> some View {
        let current = EqualizerPreset.matching(settings.equalizer.gains)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if current == nil { Text(L("Custom", "Свои настройки")).waveChip(isOn: true).accessibilityAddTraits(.isSelected) }
                ForEach(EqualizerPreset.all) { preset in
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { settings.equalizer.gains = preset.gains }
                    } label: {
                        Text(preset.name).waveChip(isOn: preset == current)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(preset == current ? .isSelected : [])
                }
            }
            .padding(.horizontal, Metrics.margin)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: current)
    }

    private func faders(_ equalizer: Binding<EqualizerSettings>) -> some View {
        HStack(spacing: 0) {
            fader(L("Pre", "Пред."), spoken: L("Preamp", "Предусиление"), gain: equalizer.preamp)
            Rectangle().fill(Color.waveControl).frame(width: 1)
            ForEach(Array(EqualizerSettings.frequencies.enumerated()), id: \.offset) { index, frequency in
                fader(frequencyLabel(frequency), spoken: spokenFrequency(frequency), gain: equalizer.gains[index])
            }
        }
        .padding(.horizontal, 8)
    }

    private func fader(_ label: String, spoken: String, gain: Binding<Double>) -> some View {
        Fader(label: label, spokenLabel: spoken, gain: gain)
            .frame(minWidth: max(Metrics.minTapTarget, bandWidth), maxWidth: .infinity)
    }

    private func spokenFrequency(_ frequency: Double) -> String {
        Measurement(value: frequency, unit: UnitFrequency.hertz).formatted(.measurement(width: .wide, usage: .asProvided).locale(QwaveLanguage.current.locale))
    }
}

private struct OffState: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View { content.disabled(!isOn).compositingGroup().opacity(isOn ? 1 : 0.4) }
}

private struct ResponseChart: View {
    let points: [ResponsePoint]

    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value(L("Frequency", "Частота"), point.frequency), yStart: .value(L("Zero", "Ноль"), 0), yEnd: .value(L("Gain", "Усиление"), point.gain))
                .foregroundStyle(Color.waveAccent.opacity(0.16))
            LineMark(x: .value(L("Frequency", "Частота"), point.frequency), y: .value(L("Gain", "Усиление"), point.gain))
                .foregroundStyle(Color.waveAccent)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: 20.0...20_000, type: .log)
        // One dB of room, so the line is not cut in half at the limits.
        .chartYScale(domain: -13.0...13)
        .chartXAxis {
            AxisMarks(values: [100.0, 1_000, 10_000]) { value in
                AxisGridLine()
                AxisValueLabel(anchor: .top) { Text(frequencyLabel(value.as(Double.self) ?? 0)) }
            }
        }
        .chartYAxis {
            AxisMarks(values: [-12.0, 0, 12]) { value in
                AxisGridLine()
                AxisValueLabel { Text(gainLabel(value.as(Double.self) ?? 0) + L(" dB", " дБ")) }
            }
        }
        // The sliders below say the same thing, band by band.
        .accessibilityHidden(true)
    }
}

/// Upright slider that fills from zero.
private struct Fader: View {
    private static let trackHeight: CGFloat = 200
    private static let knobHeight: CGFloat = 12

    let label: String
    let spokenLabel: String
    @Binding var gain: Double
    @Environment(\.isEnabled) private var isEnabled

    private var spokenGain: String {
        let level = abs(gain)
        let russianUnit = level == level.rounded() ? LCount(Int(level), "децибел", "децибела", "децибел") : "децибела"
        let unit = L(level == 1 ? "decibel" : "decibels", russianUnit)
        return "\(gainLabel(gain)) \(unit)"
    }

    var body: some View {
        let range = EqualizerSettings.gainRange
        let pointsPerDecibel = (Self.trackHeight - Self.knobHeight) / (range.upperBound - range.lowerBound)
        let offset = -gain * pointsPerDecibel
        VStack(spacing: 8) {
            Text(gainLabel(gain)).monospacedDigit().foregroundStyle(Color.waveSecondary)
            ZStack {
                Capsule().fill(Color.waveControl).frame(width: 14)
                Rectangle().fill(Color.waveAccent).frame(width: 14, height: abs(offset)).offset(y: offset / 2)
                // The ring in the card's colour parts the knob from the fill.
                Capsule().fill(Color.waveAccent).padding(3).background(Color.waveCard, in: .capsule)
                    .frame(width: 36, height: Self.knobHeight)
                    .offset(y: offset)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.trackHeight)
            .contentShape(.rect)
            .overlay { VerticalDrag(isEnabled: isEnabled, pointsPerDecibel: pointsPerDecibel, gain: $gain) }
            Text(label)
        }
        .font(.caption)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(spokenGain)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: gain = steppedGain(gain, up: true)
            case .decrement: gain = steppedGain(gain, up: false)
            @unknown default: break
            }
        }
    }
}

/// UIKit's recognizer can leave sideways drags to the row of bands and win upright ones from the page; `DragGesture` can't.
private struct VerticalDrag: UIViewRepresentable {
    let isEnabled: Bool
    let pointsPerDecibel: Double
    @Binding var gain: Double

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var drag: VerticalDrag
        private var startGain = 0.0

        init(_ drag: VerticalDrag) { self.drag = drag }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.y) > abs(velocity.x)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }

        @objc func move(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                startGain = drag.gain
            case .changed, .ended:
                drag.gain = draggedGain(startGain - recognizer.translation(in: recognizer.view).y / drag.pointsPerDecibel)
            default:
                break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.move))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.drag = self
        view.isUserInteractionEnabled = isEnabled
    }
}
