import AppKit
import SwiftUI

struct HUDView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            switch state.hudPhase {
            case .hidden:
                EmptyView()
            case .listening:
                listeningLayout
            case .transcribing:
                transcribingLayout
            case .settled:
                settledLayout
            case .hint(let holdKey, let handsFreeKey):
                hintLayout(holdKey: holdKey, handsFreeKey: handsFreeKey)
            case .message(let result):
                pill { messageContent(result) }
            }
        }
        .frame(width: 620, height: 170)
        .preferredColorScheme(.dark)
        .environment(\.locale, L10n.locale)
        .animation(.easeInOut(duration: 0.16), value: state.hudPhase)
    }

    // MARK: Pill chrome

    private func pill<Content: View>(width: CGFloat = 568,
                                     height: CGFloat = 114,
                                     cornerRadius: CGFloat = 29,
                                     horizontalPadding: CGFloat = 22,
                                     @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, horizontalPadding)
            .frame(width: width, height: height)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#18261F"), Color(hex: "#0D1612")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.07), Color.clear],
                                startPoint: .top, endPoint: .center
                            )
                        )
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.035)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.42), radius: 24, x: 0, y: 14)
            .shadow(color: Color.black.opacity(0.18), radius: 4, x: 0, y: 2)
    }

    // MARK: Listening

    private var listeningLayout: some View {
        // A. 声纹丝: just a hairline voice waveform at the bottom of the panel.
        // No pill, no container, no labels, no timer. The shadow keeps the
        // light bars readable over a white document without adding a backdrop.
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VoiceWaveform(
                levels: state.levels,
                previousLevels: state.previousLevels,
                levelStart: state.levelEpoch,
                levelInterval: AudioRecorder.levelEmissionInterval,
                live: true,
                quietTint: DS.waveQuiet,
                warmTint: DS.waveWarm,
                vividTint: DS.waveVivid,
                barWidth: 2.5
            )
            .frame(width: 260, height: 30)
            .shadow(color: Color.black.opacity(0.42), radius: 2.2, x: 0, y: 1.2)
            .padding(.bottom, 28)
        }
        .frame(width: 620, height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("正在听写"))
    }

    // MARK: Transcribing

    /// While the final Qwen pass runs, stay in the same hairline strip: the
    /// waveform goes quiet and breathes slowly instead of opening a panel.
    private var transcribingLayout: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            QuietWaveform(tint: DS.sage)
                .frame(width: 260, height: 30)
                .shadow(color: Color.black.opacity(0.42), radius: 2.2, x: 0, y: 1.2)
                .padding(.bottom, 28)
        }
        .frame(width: 620, height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("正在转写"))
    }

    // MARK: Settled

    /// Completion feedback lives in the same 260×30 strip. The quiet wave
    /// gathers into a tiny drawn full stop, breathes once, then fades away.
    private var settledLayout: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            FullStopMark(tint: DS.sage, ringTint: Color(hex: "#CFE2D0"))
                .frame(width: 260, height: 30)
                .shadow(color: Color.black.opacity(0.40), radius: 2.2, x: 0, y: 1.2)
                .padding(.bottom, 28)
        }
        .frame(width: 620, height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("已写入当前输入框"))
    }

    // MARK: Hint

    /// Deliberately small post-onboarding reminder: both ways to talk are
    /// equally visible. No title, icon tile, or wordmark.
    private func hintLayout(holdKey: String, handsFreeKey: String?) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 7) {
                hintRow(prefix: L("按住"), key: holdKey, suffix: L("说话"))
                if let handsFreeKey {
                    hintRow(prefix: L("按"), key: handsFreeKey, suffix: L("免按住，再按结束"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(hex: "#0F1A15").opacity(0.90))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.30), radius: 10, x: 0, y: 5)
            .padding(.bottom, 28)
        }
        .frame(width: 620, height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            handsFreeKey.map { L("按住 {key} 说话，或按 {handsFree} 开始免按住，再按结束", ["key": holdKey, "handsFree": $0]) }
                ?? L("按住 {key} 说话", ["key": holdKey])
        )
    }

    private func hintRow(prefix: String, key: String, suffix: String) -> some View {
        HStack(spacing: 6) {
            Text(prefix)
                .font(DS.text(12.5, .medium))
                .foregroundStyle(DS.paperRaised.opacity(0.80))
            Text(key)
                .font(DS.mono(10.5, .semibold))
                .foregroundStyle(DS.ink)
                .padding(.horizontal, 6)
                .frame(minWidth: 24, minHeight: 20)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(DS.sage)
                )
            Text(suffix)
                .font(DS.text(12.5, .medium))
                .foregroundStyle(DS.paperRaised.opacity(0.92))
        }
    }

    // MARK: Result

    private func messageContent(_ result: HUDResult) -> some View {
        let style = style(for: result.style)
        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(style.background)
                Image(systemName: style.symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(style.foreground)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(result.title)
                    .font(DS.text(15, .semibold))
                    .foregroundStyle(DS.paperRaised)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(result.detail)
                    .font(DS.text(11.5, .medium))
                    .foregroundStyle(DS.paperRaised.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text("Murmur")
                .font(DS.display(12, .semibold))
                .foregroundStyle(DS.paperRaised.opacity(0.24))
                .padding(.trailing, 1)
        }
    }

    private func style(for style: HUDResult.Style) -> (background: Color, foreground: Color, symbol: String) {
        switch style {
        case .success:
            return (DS.sage, DS.ink, "checkmark")
        case .failure:
            return (DS.ember, DS.paperRaised, "exclamationmark")
        case .info:
            return (Color.white.opacity(0.10), DS.sage, "waveform")
        }
    }
}

// MARK: - Quiet strip (final transcription)

private struct QuietWaveform: View {
    let tint: Color
    var barWidth: CGFloat = 2.5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let count = 28
                let gap = max(1.4, (size.width - CGFloat(count) * barWidth) / CGFloat(count - 1))
                let totalWidth = CGFloat(count) * barWidth + CGFloat(count - 1) * gap
                let startX = (size.width - totalWidth) / 2
                let midY = size.height / 2
                let time = timeline.date.timeIntervalSinceReferenceDate
                for index in 0..<count {
                    let phase = Double(index) / Double(count - 1)
                    let bell = sin(phase * .pi)
                    let breath = 0.5 + 0.5 * sin(time * 2.4 - Double(index) * 0.34)
                    let height = CGFloat(2.5 + (3.0 + breath * 6.0) * bell)
                    let x = startX + CGFloat(index) * (barWidth + gap)
                    let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                    let opacity = 0.24 + 0.30 * bell
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                                 with: .color(tint.opacity(opacity)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 句读 / Full stop

/// 05 句读 — chosen from docs/design/hud-animations: the quiet wave gathers into a
/// small hand-drawn full stop (a hollow ring), breathes once, then fades.
private struct FullStopMark: View {
    let tint: Color
    let ringTint: Color
    @StateObject private var started = ViewState(Date())

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(started.value))
            Canvas { context, size in
                drawGatheringWave(context: context, size: size, elapsed: elapsed)
                drawRing(context: context, size: size, elapsed: elapsed)
            }
        }
        .accessibilityHidden(true)
    }

    private func drawGatheringWave(context: GraphicsContext, size: CGSize, elapsed: Double) {
        guard elapsed < 0.60 else { return }
        let gather = easeInOut(segment(elapsed, 0, 0.58))
        let fade = 1 - easeInOut(segment(elapsed, 0.30, 0.60))
        guard fade > 0 else { return }
        let count = 28
        let barWidth: CGFloat = 2.5
        let gap = max(1.4, (size.width - CGFloat(count) * barWidth) / CGFloat(count - 1))
        let totalWidth = CGFloat(count) * barWidth + CGFloat(count - 1) * gap
        let startX = (size.width - totalWidth) / 2
        let midX = size.width / 2
        let midY = size.height / 2

        for index in 0..<count {
            let phase = Double(index) / Double(count - 1)
            let bell = sin(phase * .pi)
            let restHeight = 2.5 + (3.0 + 6.0 * (0.5 + 0.5 * sin(Double(index) * 0.7))) * bell
            let baseX = startX + CGFloat(index) * (barWidth + gap) + barWidth / 2
            let targetX = midX + (baseX - midX) * 0.045
            let x = baseX + (targetX - baseX) * CGFloat(gather)
            let height = restHeight + (3.2 - restHeight) * gather
            let opacity = (0.24 + 0.30 * bell) * fade
            guard opacity > 0.004 else { continue }
            let rect = CGRect(x: x - barWidth / 2, y: midY - CGFloat(height) / 2,
                              width: barWidth, height: CGFloat(height))
            context.fill(
                Path(roundedRect: rect, cornerRadius: barWidth / 2),
                with: .color(tint.opacity(opacity))
            )
        }
    }

    private func drawRing(context: GraphicsContext, size: CGSize, elapsed: Double) {
        let draw = easeInOut(segment(elapsed, 0.24, 0.82))
        let fade = 1 - easeInOut(segment(elapsed, 1.24, 1.82))
        let appear = segment(elapsed, 0.24, 0.34)
        guard draw > 0, fade > 0 else { return }
        let pulse = sin(.pi * segment(elapsed, 0.84, 1.34))
        let grow = easeInOut(segment(elapsed, 1.24, 1.82))
        let radius = CGFloat(5.0 * (1 + 0.11 * pulse + 0.42 * grow))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var path = Path()
        path.addArc(center: center,
                    radius: radius,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * draw),
                    clockwise: false)
        context.stroke(
            path,
            with: .color(ringTint.opacity(0.94 * appear * fade)),
            style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
        )
    }

    private func segment(_ value: Double, _ start: Double, _ end: Double) -> Double {
        max(0, min(1, (value - start) / (end - start)))
    }

    private func easeInOut(_ value: Double) -> Double {
        let t = max(0, min(1, value))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

// MARK: - Live waveform

private struct VoiceWaveform: View {
    let levels: [CGFloat]
    let previousLevels: [CGFloat]
    let levelStart: TimeInterval
    let levelInterval: TimeInterval
    let live: Bool
    let quietTint: Color
    let warmTint: Color
    let vividTint: Color
    var barWidth: CGFloat = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !live)) { timeline in
            Canvas { context, size in
                let count = max(levels.count, 1)
                let gap = max(1.4, (size.width - CGFloat(count) * barWidth) / CGFloat(max(count - 1, 1)))
                let totalWidth = CGFloat(count) * barWidth + CGFloat(count - 1) * gap
                let startX = (size.width - totalWidth) / 2
                let midY = size.height / 2
                let t = timeline.date.timeIntervalSinceReferenceDate
                let blend: Double = {
                    guard levelStart > 0, levelInterval > 0 else { return 1 }
                    return min(1, max(0, (t - levelStart) / levelInterval))
                }()
                let eased = blend * blend * (3 - 2 * blend)
                // Noise-gated auto-gain for display. Normal speaking often
                // sits around 0.05–0.2 on the absolute dB scale, so the old
                // fixed mapping looked almost flat. First subtract a robust
                // recent floor (the third-lowest bar) plus a margin so room
                // hum, keyboard ticks and air noise stay at the baseline;
                // then normalize what remains against the loudest recent bar
                // so louder syllables go higher. The floor and margin also
                // keep a silent strip completely still.
                let recent = levels + previousLevels
                let sorted = recent.sorted()
                let noise = sorted.isEmpty ? 0 : sorted[min(2, sorted.count - 1)]
                let peak = sorted.last ?? 0
                let gate = max(0.05, noise + 0.04)
                let span = max(0.06, peak - gate)
                let quiet = NSColor(quietTint).usingColorSpace(.sRGB)
                let warm = NSColor(warmTint).usingColorSpace(.sRGB)
                let vivid = NSColor(vividTint).usingColorSpace(.sRGB)

                for index in 0..<count {
                    let idx = min(index, levels.count - 1)
                    let target = Double(levels[idx])
                    let from = previousLevels.indices.contains(idx) ? Double(previousLevels[idx]) : target
                    let level = from + (target - from) * eased
                    let gated = min(1.0, max(0.0, (CGFloat(level) - gate) / span))
                    // Breathing texture only while there is an actual voice
                    // signal; a silent strip must not move on its own.
                    let voiced = smoothstep(0.12, 0.50, Double(gated))
                    let ripple = live ? (0.5 + 0.5 * sin(t * 1.15 + Double(index) * 0.36)) * 0.030 * voiced : 0
                    let normalized = min(1.0, max(0.0, pow(Double(gated), 0.85) + ripple))
                    // Quiet still has a readable 4.4 pt base; speech swings up
                    // to nearly the full 30 pt strip, and louder syllables go
                    // higher instead of plateauing at mid-height.
                    let height = CGFloat(4.4 + normalized * Double(size.height - 1.5 - 4.4))
                    let x = startX + CGFloat(index) * (barWidth + gap)
                    let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                    // Heat: rising volume walks the strip from quiet grey-green
                    // through warm orange to vivid orange. Color follows
                    // amplitude, never position.
                    let warming = CGFloat(smoothstep(0.12, 0.48, normalized))
                    let brightening = CGFloat(smoothstep(0.56, 0.90, normalized))
                    let opacity = 0.76 + 0.24 * smoothstep(0.05, 0.80, normalized)
                    let color: Color
                    if let quiet, let warm, let vivid {
                        let red = Self.mix(Self.mix(quiet.redComponent, warm.redComponent, warming), vivid.redComponent, brightening)
                        let green = Self.mix(Self.mix(quiet.greenComponent, warm.greenComponent, warming), vivid.greenComponent, brightening)
                        let blue = Self.mix(Self.mix(quiet.blueComponent, warm.blueComponent, warming), vivid.blueComponent, brightening)
                        color = Color(nsColor: NSColor(
                            srgbRed: red, green: green, blue: blue, alpha: 1
                        ))
                    } else {
                        color = brightening > 0.5 ? vividTint : (warming > 0.5 ? warmTint : quietTint)
                    }
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(color.opacity(opacity))
                    )
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - lower) / max(upper - lower, 0.0001)))
        return t * t * (3 - 2 * t)
    }

    private static func mix(_ a: CGFloat, _ b: CGFloat, _ amount: CGFloat) -> CGFloat {
        a + (b - a) * amount
    }
}
