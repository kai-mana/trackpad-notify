import SwiftUI

struct HapticsExplorer: View {
    @ObservedObject var previewStatus: PreviewStatus
    let preview: (HapticPattern) -> Void
    let enqueue: (HapticPattern) -> Void

    @AppStorage(ExplorerRhythm.savedKey) private var saved = ""
    @State private var rhythm = UserDefaults.standard.string(forKey: ExplorerRhythm.savedKey)
        .flatMap(ExplorerRhythm.init(encoded:)) ?? ExplorerRhythm()
    @State private var selected = 0

    private var pattern: HapticPattern { .rhythm(rhythm) }
    private var playing: Bool { previewStatus.playing == pattern }
    private var tapIndex: Int { min(selected, rhythm.strengths.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Picker("Taps", selection: Binding(get: { rhythm.strengths.count }, set: { count in
                    selected = min(selected, count - 1)
                    rhythm.setCount(count)
                })) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                Text("\(rhythm.durationMS) ms total")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            RhythmTimeline(rhythm: rhythm, selected: $selected, active: playing ? previewStatus.pulseIndex : nil)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Tap spacing")
                    Slider(value: Binding(get: { Double(rhythm.spacingMS) }, set: { rhythm.spacingMS = 5 * Int(($0 / 5).rounded()) }),
                           in: Double(ExplorerRhythm.spacingRange.lowerBound)...Double(ExplorerRhythm.spacingRange.upperBound))
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? 5 : -5
                            rhythm.spacingMS = min(220, max(35, rhythm.spacingMS + delta))
                        }
                        .accessibilityLabel("Tap spacing")
                        .accessibilityValue("\(rhythm.spacingMS) milliseconds")
                    Text("\(rhythm.spacingMS) ms").monospacedDigit()
                }
                .disabled(rhythm.strengths.count == 1)
                GridRow {
                    Text("Tap \(tapIndex + 1) strength")
                    Slider(value: Binding(get: { Double(rhythm.strengths[tapIndex]) },
                                          set: { rhythm.strengths[tapIndex] = Int($0.rounded()) }), in: Double(ExplorerRhythm.strengthRange.lowerBound)...Double(ExplorerRhythm.strengthRange.upperBound))
                        .accessibilityLabel("Tap \(tapIndex + 1) strength")
                        .accessibilityValue("\(rhythm.strengths[tapIndex]) percent")
                    Text("\(rhythm.strengths[tapIndex])%").monospacedDigit()
                }
            }
            .font(.callout)
            Divider()
            HStack(spacing: 8) {
                Button { preview(pattern) } label: {
                    Label(playing ? "Playing" : "Play", systemImage: playing ? "waveform" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                Button { enqueue(pattern) } label: { Label("Queue", systemImage: "text.badge.plus") }
                .help("Play with notification queue and touch replay")
                Spacer()
                Button(saved == rhythm.encoded ? "Saved to Patterns" : "Save to Patterns") {
                    saved = rhythm.encoded
                }
                .help("Update My Rhythm for events that use it")
                .disabled(saved == rhythm.encoded)
            }
            if previewStatus.failed { Text("Trackpad preview unavailable").font(.caption) }
        }
        .padding(18)
        .frame(width: 424)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct RhythmTimeline: View {
    let rhythm: ExplorerRhythm
    @Binding var selected: Int
    let active: Int?

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 23
            let span = max(250, ((rhythm.durationMS + 49) / 50) * 50)
            let width = geometry.size.width - 2 * inset
            let base: CGFloat = 79
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    var grid = Path()
                    for ms in stride(from: 0, through: span, by: 50) {
                        let x = inset + CGFloat(ms) / CGFloat(span) * width
                        grid.move(to: CGPoint(x: x, y: 10))
                        grid.addLine(to: CGPoint(x: x, y: base))
                    }
                    context.stroke(grid, with: .color(.secondary.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    var baseline = Path()
                    baseline.move(to: CGPoint(x: inset, y: base))
                    baseline.addLine(to: CGPoint(x: inset + width, y: base))
                    context.stroke(baseline, with: .color(.secondary.opacity(0.4)))
                }
                ForEach(rhythm.strengths.indices, id: \.self) { i in
                    let height = CGFloat(rhythm.strengths[i]) * 0.59
                    let x = inset + CGFloat(i * rhythm.spacingMS) / CGFloat(span) * width
                    Button { selected = i } label: {
                        VStack(spacing: 6) {
                            Capsule()
                                .fill(active == i ? Color.primary : Color.accentColor.opacity(selected == i ? 1 : 0.55))
                                .frame(width: selected == i ? 10 : 8, height: height)
                            Text("\(i + 1)").font(.caption.monospacedDigit().weight(selected == i ? .bold : .regular))
                                .foregroundStyle(selected == i ? Color.accentColor : Color.secondary)
                                .frame(height: 14)
                        }
                        .frame(width: 27)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: x, y: base - height / 2 + 10)
                    .accessibilityLabel("Select tap \(i + 1)")
                    .accessibilityValue("\(rhythm.strengths[i]) percent, \(i * rhythm.spacingMS) milliseconds")
                    .accessibilityAddTraits(selected == i ? .isSelected : [])
                }
            }
        }
        .frame(height: 110)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
    }
}
