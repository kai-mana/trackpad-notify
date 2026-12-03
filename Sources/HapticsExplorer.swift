import SwiftUI

struct HapticsExplorer: View {
    @ObservedObject var previewStatus: PreviewStatus
    let preview: (HapticPattern, Double) -> Void
    let enqueue: (HapticPattern, Double) -> Void

    @AppStorage(HapticVolume.key) private var globalVolumePercent = HapticVolume.defaultPercent
    @AppStorage(ExplorerRhythm.savedKey) private var saved = ""
    @State private var rhythm = UserDefaults.standard.string(forKey: ExplorerRhythm.savedKey)
        .flatMap(ExplorerRhythm.init(encoded:)) ?? ExplorerRhythm()
    @State private var selected = 0
    @State private var previewVolume: Double?

    private var volumePercent: Double { previewVolume ?? globalVolumePercent }
    private var pattern: HapticPattern { .rhythm(rhythm) }
    private var playing: Bool { previewStatus.playing == pattern }
    private var tapIndex: Int { min(selected, rhythm.taps.count - 1) }

    private var tap: ExplorerRhythm.Tap { rhythm.taps[tapIndex] }
    private var alreadySaved: Bool { ExplorerRhythm(encoded: saved) == rhythm }

    private var toneLabel: String { rhythm.toneHz.map { "\($0) Hz" } ?? "Off" }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Button {
                    if let time = rhythm.suggestedTapTimeMS,
                       let index = rhythm.addTap(timeMS: time, strength: tap.strength) {
                        selected = index
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add tap")
                .help("Add tap")
                .disabled(rhythm.suggestedTapTimeMS == nil)
                Button {
                    rhythm.removeTap(at: tapIndex)
                    selected = tapIndex
                } label: {
                    Image(systemName: "minus")
                }
                .accessibilityLabel("Remove selected tap")
                .help("Remove selected tap")
                .disabled(rhythm.taps.count == 1)
                Spacer()
                Text("\(rhythm.durationMS, format: .number.precision(.fractionLength(0...1))) ms total")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            RhythmTimeline(rhythm: $rhythm, selected: $selected, active: playing ? previewStatus.pulseIndex : nil)
            HStack(spacing: 10) {
                Text("Tap \(tapIndex + 1)").fontWeight(.medium)
                Stepper(value: Binding(get: { tap.timeMS }, set: {
                    rhythm.move(tapIndex, timeMS: $0, strength: tap.strength)
                }), in: rhythm.timeRange(for: tapIndex)) {
                    Text("\(tap.timeMS) ms").monospacedDigit().frame(width: 48, alignment: .trailing)
                }
                .fixedSize()
                .accessibilityLabel("Tap \(tapIndex + 1) time")
                .accessibilityValue("\(tap.timeMS) milliseconds")
                Spacer(minLength: 12)
                Text("Strength")
                Slider(value: Binding(get: { Double(tap.strength) }, set: {
                    rhythm.move(tapIndex, timeMS: tap.timeMS, strength: Int($0.rounded()))
                }), in: Double(ExplorerRhythm.strengthRange.lowerBound)...Double(ExplorerRhythm.strengthRange.upperBound))
                    .frame(maxWidth: 160)
                    .accessibilityLabel("Tap \(tapIndex + 1) strength")
                    .accessibilityValue("\(tap.strength) percent")
                Text("\(tap.strength)%").monospacedDigit().frame(width: 38, alignment: .trailing)
            }
            .font(.callout)
            HStack(spacing: 10) {
                Text("Width")
                Slider(value: Binding(get: { tap.widthMS }, set: { rhythm.setWidth($0, for: tapIndex) }),
                       in: ExplorerRhythm.widthRangeMS)
                    .accessibilityLabel("Tap \(tapIndex + 1) width")
                    .accessibilityValue("\(tap.widthMS.formatted()) milliseconds")
                    .accessibilityAdjustableAction { direction in
                        let step = direction == .increment ? ExplorerRhythm.widthStepMS : -ExplorerRhythm.widthStepMS
                        rhythm.setWidth(tap.widthMS + step, for: tapIndex)
                    }
                Text("\(tap.widthMS, format: .number) ms").monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
                PulseDetail(tap: tap)
                    .frame(width: 144, height: 48)
            }
            .font(.callout)
            Divider()
            HStack(spacing: 10) {
                Text("Tone")
                let range = ExplorerRhythm.toneRangeHz
                let off = range.lowerBound - 10
                Slider(value: Binding(get: { log2(Double(rhythm.toneHz ?? off)) }, set: { value in
                    let hz = 10 * Int((exp2(value) / 10).rounded())
                    rhythm.toneHz = hz < range.lowerBound ? nil : hz
                }), in: log2(Double(off))...log2(Double(range.upperBound)))
                    .accessibilityLabel("Pattern tone")
                    .accessibilityValue(toneLabel)
                Text(toneLabel).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .trailing)
            }
            .font(.callout)
            HapticVolumeSlider(label: "Preview volume", volumePercent: Binding(
                get: { volumePercent }, set: { previewVolume = $0 }
            ))
                .font(.callout)
            HStack(spacing: 8) {
                Button { preview(pattern, volumePercent) } label: {
                    Label(playing ? "Playing" : "Play", systemImage: playing ? "waveform" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                Button { enqueue(pattern, volumePercent) } label: { Label("Queue", systemImage: "text.badge.plus") }
                .help("Play with notification queue and touch replay")
                Spacer()
                Button(alreadySaved ? "Saved to Patterns" : "Save to Patterns") {
                    saved = rhythm.encoded
                }
                .help("Update My Rhythm for events that use it")
                .disabled(alreadySaved)
            }
            if previewStatus.failed { Text("Trackpad preview unavailable").font(.caption) }
        }
        .padding(18)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension Path {
    mutating func addEnvelope(for tap: ExplorerRhythm.Tap, startX: CGFloat, pointsPerMS: CGFloat,
                              baseline: CGFloat, plotHeight: CGFloat) {
        let width = CGFloat(tap.widthMS) * pointsPerMS
        let height = CGFloat(tap.strength) / 100 * plotHeight
        for sample in 0...48 {
            let fraction = Double(sample) / 48
            let amplitude = CGFloat(ExplorerRhythm.envelope(at: fraction * 2 - 1))
            addLine(to: CGPoint(x: startX + CGFloat(fraction) * width, y: baseline - height * amplitude))
        }
    }
}

private struct PulseDetail: View {
    let tap: ExplorerRhythm.Tap

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 16
            let scale = (size.width - 2 * inset) / CGFloat(ExplorerRhythm.widthRangeMS.upperBound)
            let baseline = size.height - 17
            var curve = Path()
            curve.move(to: CGPoint(x: inset, y: baseline))
            curve.addEnvelope(for: tap, startX: inset, pointsPerMS: scale, baseline: baseline, plotHeight: baseline - 3)
            curve.addLine(to: CGPoint(x: size.width - inset, y: baseline))
            context.stroke(curve, with: .color(.accentColor), lineWidth: 1.5)
            for ms in [0, 5, 10] {
                let label = Text("\(ms) ms").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                context.draw(label, at: CGPoint(x: inset + CGFloat(ms) * scale, y: baseline + 9))
            }
        }
        .accessibilityHidden(true)
        .help("Selected pulse, measured from its start")
    }
}

private struct RhythmTimeline: View {
    @Binding var rhythm: ExplorerRhythm
    @Binding var selected: Int
    let active: Int?
    @State private var dragStart: ExplorerRhythm.Tap?
    @State private var widthDragStart: Double?

    private let baseline: CGFloat = 114
    private let plotHeight: CGFloat = 84

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 34
            let timeSpan = Double(ExplorerRhythm.lastTimeMS) + ExplorerRhythm.widthRangeMS.upperBound
            let scale = (geometry.size.width - 2 * inset) / CGFloat(timeSpan)
            let peaks = rhythm.taps.map { tap in
                CGPoint(x: inset + CGFloat(tap.peakTimeMS) * scale,
                        y: baseline - CGFloat(tap.strength) / 100 * plotHeight)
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

                    for time in stride(from: 0, through: ExplorerRhythm.lastTimeMS, by: 100) {
                        let x = inset + CGFloat(time) * scale
                        let label = Text("\(time) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        context.draw(label, at: CGPoint(x: x, y: baseline + 16))
                    }
                    var curve = Path()
                    curve.move(to: CGPoint(x: 8, y: baseline))
                    let envelopeScale = scale * 3
                    for (tap, peak) in zip(rhythm.taps, peaks) {
                        let startX = peak.x - CGFloat(tap.widthMS) * envelopeScale / 2
                        curve.addEnvelope(for: tap, startX: startX, pointsPerMS: envelopeScale,
                                          baseline: baseline, plotHeight: plotHeight)
                    }
                    curve.addLine(to: CGPoint(x: size.width - 8, y: baseline))
                    var fill = curve
                    fill.closeSubpath()
                    context.fill(fill, with: .color(.accentColor.opacity(0.08)))
                    context.stroke(curve, with: .color(.accentColor.opacity(0.8)),
                                   style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard (baseline - plotHeight...baseline).contains(location.y) else { return }
                    let peakMS = Double((location.x - inset) / scale)
                    guard (0...timeSpan).contains(peakMS) else { return }
                    let time = min(ExplorerRhythm.lastTimeMS, max(0, Int((peakMS - ExplorerRhythm.defaultWidthMS / 2).rounded())))
                    let strength = Int(((baseline - location.y) / plotHeight * 100).rounded())
                    if let index = rhythm.addTap(timeMS: time, strength: strength) {
                        selected = index
                    }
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
                        .frame(width: min(30, CGFloat(ExplorerRhythm.minimumGapMS) * scale), height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .highPriorityGesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("rhythmTimeline"))
                        .onChanged { drag in
                            selected = i
                            let start = dragStart ?? rhythm.taps[i]
                            dragStart = start
                            rhythm.move(i, timeMS: start.timeMS + Int((drag.translation.width / scale).rounded()),
                                        strength: start.strength - Int((drag.translation.height / plotHeight * 100).rounded()))
                        }
                        .onEnded { _ in dragStart = nil })
                    .position(peak)
                    .accessibilityLabel("Select tap \(i + 1)")
                    .accessibilityValue("\(rhythm.taps[i].strength) percent, starts at \(rhythm.taps[i].timeMS) milliseconds, width \(rhythm.taps[i].widthMS.formatted()) milliseconds")
                    .accessibilityAddTraits(selected == i ? .isSelected : [])
                }
                if peaks.indices.contains(selected) {
                    let peak = peaks[selected]
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 23, height: 13)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .frame(width: 28, height: 18)
                        .contentShape(Rectangle())
                        .pointerStyle(.columnResize)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("rhythmTimeline"))
                            .onChanged { drag in
                                let start = widthDragStart ?? rhythm.taps[selected].widthMS
                                widthDragStart = start
                                // Four horizontal points per half-millisecond step.
                                rhythm.setWidth(start + Double(drag.translation.width) / 8, for: selected)
                            }
                            .onEnded { _ in widthDragStart = nil })
                        .position(x: peak.x, y: peak.y - 22)
                        .help("Drag left to narrow or right to widen")
                        .accessibilityHidden(true) // The Width slider provides the same accessible adjustment.
                }
            }
            .coordinateSpace(name: "rhythmTimeline")
        }
        .frame(height: 147)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
        .help("Click the graph to add a tap. Drag a point to set its time and strength. Pulse widths are shown at 3×.")
    }
}
