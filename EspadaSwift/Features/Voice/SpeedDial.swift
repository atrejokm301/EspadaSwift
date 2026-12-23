import SwiftUI

/// How fast the voice reads, chosen by sliding a ruler back and forth under its needle, as one
/// looks for a place in a song: a step every twentieth, each one felt.
struct SpeedDial: View {
    @Environment(ThemeManager.self) private var themes
    @Binding var speed: Double

    /// The step under the needle.
    @State private var step: Int?
    @State private var width: CGFloat = 0
    @GestureState private var touched = false
    /// Moved by the reader's finger, until it comes to rest. The ruler also moves when it is laid
    /// out, and that chooses nothing.
    @State private var byHand = false

    private static let tick: CGFloat = 12
    private var theme: AppTheme { themes.theme }
    private var steps: [Double] { VoiceReader.speeds }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Velocidad")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.inkOnGlass)
                    .wholeWord("Velocidad")
                Spacer()
                Button { go(to: 1) } label: {
                    Text(Self.name(speed))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 16)
                        .frame(minWidth: 76, minHeight: 36)
                        .espadaGlassChoice(Capsule(style: .continuous))
                        .comfortableTaps()
                }
                .buttonStyle(.plain)
            }
            ruler
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Velocidad")
        .accessibilityValue(Self.name(speed))
        .accessibilityAdjustableAction { way in
            let now = Self.index(of: speed)
            go(to: steps[min(max(now + (way == .increment ? 1 : -1), 0), steps.count - 1)])
        }
        .accessibilityAction(named: "Velocidad normal") { go(to: 1) }
    }

    private var ruler: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(steps.indices, id: \.self) { mark($0) }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $step, anchor: .center)
        .contentMargins(.horizontal, max(0, (width - Self.tick) / 2), for: .scrollContent)
        .frame(height: 50)
        .mask {
            LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                .init(color: .black, location: 0.82), .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
        .overlay(alignment: .top) {
            Capsule()
                .fill(theme.accentFill)
                .frame(width: 4, height: 32)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        // On the closed Duo a panel opened from the side bar also closes with a swipe towards it:
        // sliding the ruler on, once at its end, took the panel away.
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touched) { _, now, _ in now = true })
        .interactiveDismissDisabled(touched)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: width) {
            // Under the needle once there is a width to centre it in.
            guard width > 0 else { return }
            step = nil
            await Task.yield()
            step = Self.index(of: speed)
        }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { byHand = true }
            if phase == .idle {
                choose()
                byHand = false
            }
        }
        .onChange(of: step) { _, _ in choose() }
        .sensoryFeedback(.selection, trigger: speed)
    }

    private func mark(_ index: Int) -> some View {
        let twentieths = index + 5
        let whole = twentieths % 5 == 0
        return VStack(spacing: 4) {
            Capsule()
                .fill(whole ? theme.primaryText : theme.inkOnGlass.opacity(0.7))
                .frame(width: 2, height: whole ? 24 : 14)
                .frame(height: 28)
            if whole {
                Text(Self.number(steps[index]))
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkOnGlass)
                    .fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: Self.tick)
            }
        }
        .frame(width: Self.tick, height: 50, alignment: .top)
        .offset(y: 2)
    }

    private func choose() {
        if byHand, let step, steps[step] != speed { speed = steps[step] }
    }

    private func go(to value: Double) {
        byHand = false
        withAnimation(.snappy) { step = Self.index(of: value) }
        speed = value
    }

    private static func index(of speed: Double) -> Int {
        VoiceReader.speeds.firstIndex { abs($0 - speed) < 0.001 } ?? 15
    }
    static func number(_ speed: Double) -> String { speed.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_SV"))) }
    static func name(_ speed: Double) -> String { number(speed) + "×" }
}
