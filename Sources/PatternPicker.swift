import SwiftUI

@MainActor
final class PreviewStatus: ObservableObject {
    @Published var playing: HapticPattern?
    @Published var pulseIndex: Int?
    @Published var failed = false
}

struct PatternPicker: View {
    @ObservedObject var previewStatus: PreviewStatus
    let preview: (HapticPattern, TapColor, Double?) -> Void
    let enqueue: (HapticPattern, TapColor, Double?) -> Void
    @State private var assignments = Dictionary(uniqueKeysWithValues: NotificationSource.allCases.map {
        ($0, $0.pattern(in: .standard))
    })
    @AppStorage(HapticVolume.key) private var volumePercent = HapticVolume.defaultPercent
    @AppStorage(ExplorerRhythm.savedKey) private var savedRhythm = ""
    @State private var editing = NotificationSource.chatGPT
    @State private var volumeOverrides = Dictionary(uniqueKeysWithValues: NotificationSource.allCases.compactMap { source in
        source.volumeOverride(in: .standard).map { (source, $0) }
    })
    @State private var colors = Dictionary(uniqueKeysWithValues: NotificationSource.allCases.map {
        ($0, $0.color(in: .standard))
    })
    @State private var hovered: HapticPattern?
    private let queueWidth: CGFloat = 42
    private let columnWidth: CGFloat = 57

    private var volumeOverride: Double? { volumeOverrides[editing] }
    private var effectiveVolume: Double { volumeOverride ?? volumePercent }

    private func setVolumeOverride(_ value: Double?) {
        editing.setVolumeOverride(value, in: .standard)
        volumeOverrides[editing] = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HapticVolumeSlider(label: "Global volume", volumePercent: $volumePercent)
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            HStack {
                Picker("Editing", selection: $editing) {
                    ForEach(NotificationSource.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Color", selection: Binding(get: { colors[editing] ?? .red }, set: { color in
                    colors[editing] = color
                    UserDefaults.standard.set(color.rawValue, forKey: "color." + editing.rawValue)
                })) {
                    ForEach(TapColor.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
            }
            Toggle("Override volume", isOn: Binding(
                get: { volumeOverride != nil }, set: { setVolumeOverride($0 ? volumePercent : nil) }
            ))
            .padding(.bottom, 5)
            HapticVolumeSlider(label: "Notification volume", volumePercent: Binding(
                get: { effectiveVolume }, set: { setVolumeOverride($0) }
            ))
            .disabled(volumeOverride == nil)
            .padding(.bottom, 12)
            HStack(spacing: 0) {
                Text("Queue").frame(width: queueWidth)
                Text("Preview").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
                Text("Use").frame(width: columnWidth)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.bottom, 5)
            Divider()
            ForEach(HapticPattern.presets + (ExplorerRhythm(encoded: savedRhythm).map { [.rhythm($0)] } ?? []), id: \.self) { pattern in
                let playing = previewStatus.playing == pattern
                HStack(spacing: 0) {
                    Button { enqueue(pattern, colors[editing] ?? .red, volumeOverride) } label: {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: queueWidth, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Queue " + pattern.title)
                    .help("Queue " + pattern.title + " as a notification")

                    Button { preview(pattern, colors[editing] ?? .red, volumeOverride) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: playing ? "waveform" : "play.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 22, height: 22)
                                .background(Color.accentColor.opacity(0.10), in: Circle())
                            Text(pattern.title).font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 6)
                            PatternGlyph(pattern: pattern, gain: effectiveVolume / 100)
                                .frame(width: 49, height: 18)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 34)
                        .background(playing || hovered == pattern ? Color.accentColor.opacity(0.10) : .clear,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Preview " + pattern.title)
                    .onHover { inside in
                        if inside { hovered = pattern } else if hovered == pattern { hovered = nil }
                    }

                    Group {
                        let selected = assignments[editing] == pattern
                        Button {
                            editing.assign(pattern, in: .standard)
                            assignments[editing] = pattern
                        } label: {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.55))
                                .frame(width: columnWidth, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Assign " + pattern.title + " to " + editing.title)
                        .accessibilityValue(selected ? "Selected" : "Unselected")
                    }
                }
                .padding(.vertical, 2)
            }
            if previewStatus.failed {
                Divider()
                Text("Trackpad preview unavailable").font(.caption).padding(.top, 7)
            }
        }
        .onChange(of: savedRhythm) {
            for source in NotificationSource.allCases { assignments[source] = source.pattern(in: .standard) }
        }
        .padding(14)
        .frame(width: 355 + queueWidth)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct HapticVolumeSlider: View {
    let label: String
    @Binding var volumePercent: Double

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
            Slider(value: Binding(get: { volumePercent }, set: { volumePercent = $0.rounded() }), in: 0...100)
                .accessibilityLabel(label)
                .accessibilityValue("\(Int(volumePercent.rounded())) percent")
            Text(volumePercent / 100, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 44, alignment: .trailing)
        }
    }
}

private struct PatternGlyph: View {
    let pattern: HapticPattern
    let gain: Double

    var body: some View {
        Canvas { context, size in
            let base = size.height - 3
            var path = Path()
            path.move(to: CGPoint(x: 1, y: base))
            // Widen the spikes for readability, keeping the authored positions and relative strengths.
            let pulses = pattern.pulses
            if pulses.isEmpty {
                path.addLine(to: CGPoint(x: 5, y: base))
                path.addQuadCurve(to: CGPoint(x: 9, y: base - (base - 2) * gain), control: CGPoint(x: 8, y: base))
                path.addQuadCurve(to: CGPoint(x: 14, y: base), control: CGPoint(x: 11, y: base))
            } else {
                for pulse in pulses {
                    let x = 2 + pulse.position * (size.width - 11)
                    let width = pulse.widthMilliseconds * 1.25
                    let peak = CGPoint(x: x + width/2, y: base - pulse.amplitude / 36 * gain * (base - 2))
                    path.addLine(to: CGPoint(x: x, y: base))
                    path.addQuadCurve(to: peak, control: CGPoint(x: x + width/3, y: base))
                    path.addQuadCurve(to: CGPoint(x: x + width, y: base), control: CGPoint(x: x + width * 0.7, y: base))
                }
            }
            path.addLine(to: CGPoint(x: size.width - 1, y: base))
            context.stroke(path, with: .color(.secondary.opacity(0.7)), style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
        }
    }
}
