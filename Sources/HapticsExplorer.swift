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
            RhythmTimeline(rhythm: $rhythm, selected: $selected, active: playing ? previewStatus.pulseIndex : nil)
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
    @Binding var rhythm: ExplorerRhythm
    @Binding var selected: Int
    let active: Int?
    @State private var dragStartStrength: Int?

    private let baseline: CGFloat = 79
    private let plotHeight: CGFloat = 60

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 34
            let lastOnset = (rhythm.strengths.count - 1) * rhythm.spacingMS
            let scale = (geometry.size.width - 2 * inset) / CGFloat(max(140, lastOnset))
            let distance = CGFloat(rhythm.spacingMS) * scale
            let halfWidth = min(26, distance * 0.42)
            let peaks = rhythm.strengths.enumerated().map { index, strength in
                CGPoint(x: inset + CGFloat(index) * distance,
                        y: baseline - CGFloat(strength) / 100 * plotHeight)
            }
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    var guides = Path()
                    for y in [baseline - plotHeight, baseline - plotHeight / 2] {
                        guides.move(to: CGPoint(x: 8, y: y))
                        guides.addLine(to: CGPoint(x: size.width - 8, y: y))
                    }
                    context.stroke(guides, with: .color(.secondary.opacity(0.18)),
                                   style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

                    var curve = Path()
                    curve.move(to: CGPoint(x: 8, y: baseline))
                    // The driver supplies the Gaussian. Widen its schematic here so the shoulders are visible.
                    let edge = exp(-4.5)
                    for peak in peaks {
                        for sample in -24...24 {
                            let t = CGFloat(sample) / 24
                            let amplitude = (exp(-4.5 * t * t) - edge) / (1 - edge)
                            curve.addLine(to: CGPoint(x: peak.x + t * halfWidth,
                                                      y: baseline - (baseline - peak.y) * amplitude))
                        }
                    }
                    curve.addLine(to: CGPoint(x: size.width - 8, y: baseline))
                    var fill = curve
                    fill.closeSubpath()
                    context.fill(fill, with: .color(.accentColor.opacity(0.08)))
                    context.stroke(curve, with: .color(.accentColor.opacity(0.8)),
                                   style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
                .accessibilityHidden(true)

                ForEach(peaks.indices, id: \.self) { i in
                    let peak = peaks[i]
                    Button { selected = i } label: {
                        ZStack {
                            if selected == i {
                                Circle().strokeBorder(Color.accentColor, lineWidth: 1.25)
                                    .frame(width: 14, height: 14)
                            }
                            Circle().fill(active == i ? Color.primary : Color.accentColor)
                                .frame(width: active == i ? 9 : 6, height: active == i ? 9 : 6)
                        }
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .highPriorityGesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("rhythmTimeline"))
                        .onChanged { drag in
                            selected = i
                            let start = dragStartStrength ?? rhythm.strengths[i]
                            dragStartStrength = start
                            let value = start - Int((drag.translation.height / plotHeight * 100).rounded())
                            let limits = ExplorerRhythm.strengthRange
                            rhythm.strengths[i] = min(limits.upperBound, max(limits.lowerBound, value))
                        }
                        .onEnded { _ in dragStartStrength = nil })
                    .position(peak)
                    .accessibilityLabel("Select tap \(i + 1)")
                    .accessibilityValue("\(rhythm.strengths[i]) percent, \(i * rhythm.spacingMS) milliseconds")
                    .accessibilityAddTraits(selected == i ? .isSelected : [])

                    Text("\(i * rhythm.spacingMS) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(selected == i ? Color.accentColor : Color.secondary)
                        .fixedSize()
                        .position(x: peak.x, y: baseline + 15)
                        .accessibilityHidden(true)
                }
            }
            .coordinateSpace(name: "rhythmTimeline")
        }
        .frame(height: 110)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
        .help("Drag a point up or down to change tap strength. Pulse widths are enlarged.")
    }
}
