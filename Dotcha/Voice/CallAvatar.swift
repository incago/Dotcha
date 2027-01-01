import SwiftUI

enum CallExpression: Equatable {
    case listening(Double), speaking(Double), muted, recovering

    var title: String {
        switch self {
        case .listening: tr("듣는 중")
        case .speaking: tr("말하는 중")
        case .muted: tr("마이크 꺼짐")
        case .recovering: tr("다시 연결 중")
        }
    }

    var symbol: String {
        switch self {
        case .listening: "ear"
        case .speaking: "waveform"
        case .muted: "mic.slash"
        case .recovering: "arrow.triangle.2.circlepath"
        }
    }
}

// Keep the animation independent of the stricter first-output latency detector.
struct ConversationActivity {
    private var lastVoice: ContinuousClock.Instant?
    private var strength = 0.0
    private var listening = 0.0
    private var lastIncoming: VoiceLevels.Energy?
    private var lastMic: VoiceLevels.Energy?

    mutating func observe(_ levels: VoiceLevels, at time: ContinuousClock.Instant) {
        let output = levels.incoming ?? levels.incomingEnergy?.rms(since: lastIncoming)
        let input = levels.microphone ?? levels.micEnergy?.rms(since: lastMic)
        lastIncoming = levels.incomingEnergy
        lastMic = levels.micEnergy
        if let level = output, (0.014...1).contains(level) {
            lastVoice = time
            strength = min(1, sqrt(level * 5))
        }
        if let level = input, (0.025...1).contains(level) {
            listening = min(1, sqrt(level * 6))
        } else {
            listening = 0
        }
    }

    mutating func started(at time: ContinuousClock.Instant) {
        if let lastVoice, time < lastVoice { return }
        lastVoice = time
        strength = 0.55
    }

    mutating func silenceMic() {
        listening = 0
        lastMic = nil
    }

    func expression(at time: ContinuousClock.Instant, muted: Bool) -> CallExpression {
        // Bridge a quiet syllable, but expire even if the next report is missing.
        if let lastVoice, time - lastVoice < .milliseconds(560) {
            return .speaking(strength)
        }
        return muted ? .muted : .listening(listening)
    }
}

// Move the whole cloud as one object. Its glasses and eyes keep their proportions.
struct DotVoiceArtwork: View, Animatable {
    let size: CGFloat
    let seconds: Double
    let moving: Bool
    nonisolated private var voice: Double
    nonisolated private var attention: Double
    nonisolated private var speaking: Double

    init(size: CGFloat, expression: CallExpression, seconds: Double, moving: Bool) {
        self.size = size
        self.seconds = seconds
        self.moving = moving
        voice = 0
        attention = 0
        speaking = 0
        switch expression {
        case .speaking(let level):
            voice = moving ? level : 0.5
            speaking = 1
        case .listening(let level): attention = moving ? level : 0
        case .muted, .recovering: break
        }
    }

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(speaking, .init(voice, attention)) }
        set {
            speaking = newValue.first
            voice = newValue.second.first
            attention = newValue.second.second
        }
    }

    var body: some View {
        let breath = sin(seconds * 1.85)
        let beat = sin(seconds * 8) * 0.65 + sin(seconds * 12.5) * 0.35
        let tilt = (1 - speaking) * (breath * 2 - attention * 6) + voice * beat * 2.5
        let lift = 0.018 * breath + voice * (0.025 + beat * 0.037) - attention * 0.018
        ZStack {
            DotAvatar(size: size)
                .rotationEffect(.degrees(moving ? tilt : 0), anchor: .bottom)
                .offset(y: moving ? -size * lift : 0)
            HStack(spacing: 0) {
                bars(side: -1)
                Spacer(minLength: 0)
                bars(side: 1)
            }.opacity(speaking)
        }.frame(width: size * 1.34, height: size)
            .accessibilityHidden(true)
    }

    private func bars(side: Double) -> some View {
        HStack(spacing: size * 0.025) {
            ForEach(0..<3, id: \.self) { i in
                let wave = moving ? sin(seconds * 11 + side * Double(i) * 1.2) : 0
                let height = (i == 1 ? 0.18 : 0.09) + voice * (0.06 + wave * 0.07)
                Capsule().fill(Color.ink.opacity(0.68))
                    .frame(width: size * 0.03, height: size * height)
            }
        }
    }
}

struct CallAvatar: View {
    let call: DotCall
    let name: String
    let visible: Bool
    let compact: Bool
    @State private var nod = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CallPortrait(name: name, state: call.expression, animate: visible && !reduceMotion,
                     compactLayout: compact, sending: [.uploading, .posting].contains(call.visual.phase), nod: nod)
            .onChange(of: call.visual.attachmentConfirmed) { _, confirmed in
                if confirmed && visible && !reduceMotion { nod += 1 }
            }
            .onChange(of: [visible, reduceMotion], initial: true) {
                call.showAvatar(visible, animateMic: !reduceMotion)
            }
            .onDisappear { call.showAvatar(false) }
    }
}

struct CallPortrait: View {
    let name: String
    let state: CallExpression
    let animate: Bool
    var compactLayout = false
    var sending = false
    var nod = 0
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if compactLayout || height == .compact || textSize >= .xxLarge {
            portrait(compact: true)
        } else {
            ViewThatFits(in: .horizontal) {
                portrait(compact: false).frame(minWidth: 310)
                portrait(compact: true)
            }
        }
    }

    private func portrait(compact: Bool) -> some View {
        let moving = animate && state != .muted && state != .recovering
        let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !moving)) { frame in
                DotVoiceArtwork(size: compact ? 62 : 128, expression: state,
                                seconds: frame.date.timeIntervalSinceReferenceDate, moving: moving)
                    .animation(moving ? .easeInOut(duration: 0.29) : nil, value: state)
            }
            .rotation3DEffect(.degrees(animate && sending ? -14 : 0), axis: (x: 1, y: 0, z: 0))
            .animation(animate ? .easeInOut(duration: 0.32) : nil, value: sending)
            .keyframeAnimator(initialValue: 0.0, trigger: nod) { view, dip in
                view.offset(y: animate ? dip : 0)
            } keyframes: { _ in
                CubicKeyframe(7.0, duration: 0.15)
                CubicKeyframe(0.0, duration: 0.24)
            }
            VStack(alignment: compact ? .leading : .center, spacing: 5) {
                Text(name).font(compact ? .headline : .title2.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                ViewThatFits(in: .horizontal) {
                    status(state.title).fixedSize()
                    if state == .muted { status(tr("음소거")).fixedSize() }
                    Text(state.title)
                }.font(.subheadline).foregroundStyle(Color.detail).accessibilityLabel(state.title)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func status(_ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: state.symbol).accessibilityHidden(true)
            Text(title)
        }
    }
}
