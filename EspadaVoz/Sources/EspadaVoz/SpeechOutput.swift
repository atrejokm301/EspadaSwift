import AVFoundation

/// Plays clips one after another.
@MainActor public protocol SpeechOutput: AnyObject {
    /// How fast it is heard, at the voice's own pitch: 1 as it was made. It may change midway.
    var speed: Double { get set }
    /// `finished` is called once the clip has been heard to its end, never when it was cut off.
    func add(_ clip: SpeechClip, finished: @escaping @MainActor () -> Void) throws
    func pause()
    func resume() throws
    /// Forgets the clips that wait, with the sound left open for the next ones: while it is open,
    /// iOS lets the app go on making them behind the lock screen.
    func clear()
    func stop()
    /// Something outside stopped the sound and says when it is over: a call, an alarm.
    var interrupted: (@MainActor () -> Void)? { get set }
    /// The call is over and the sound may go on.
    var interruptionEnded: (@MainActor () -> Void)? { get set }
    /// The headphones were taken off. A call that ends later must not start it through the speaker.
    var unplugged: (@MainActor () -> Void)? { get set }
    /// The sound would come out of the phone itself, for everybody to hear.
    var isAloud: Bool { get }
    /// The sound goes somewhere else now, and the clips that waited are gone.
    var lost: (@MainActor () -> Void)? { get set }
}

@MainActor public final class SpeakerOutput: SpeechOutput {
    public var interrupted: (@MainActor () -> Void)?
    public var interruptionEnded: (@MainActor () -> Void)?
    public var unplugged: (@MainActor () -> Void)?
    public var lost: (@MainActor () -> Void)?
    public var isAloud: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.allSatisfy { [.builtInSpeaker, .builtInReceiver].contains($0.portType) }
    }
    /// The reader wants sound: not paused, not stopped.
    private var wanted = false
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pace = AVAudioUnitTimePitch()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    public var speed = 1.0 {
        didSet {
            pace.rate = Float(speed)
            pace.bypass = speed == 1
        }
    }
    private var resampler: Resampler?
    private var round = 0
    private var opened = false
    private var observers: [NSObjectProtocol] = []

    public init() {
        engine.attach(player)
        engine.attach(pace)
        engine.connect(player, to: pace, format: format)
        engine.connect(pace, to: engine.mainMixerNode, format: format)
        pace.bypass = true
        let center = NotificationCenter.default
        func watch(_ name: Notification.Name, _ object: Any?, _ act: @escaping @MainActor (SpeakerOutput, UInt?) -> Void, key: String = "") {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                let value = note.userInfo?[key] as? UInt
                MainActor.assumeIsolated { if let self { act(self, value) } }
            })
        }
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let reason = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                if type == AVAudioSession.InterruptionType.began.rawValue {
                    // Headphones taken off can come as an interruption as well.
                    if reason == AVAudioSession.InterruptionReason.routeDisconnected.rawValue {
                        self?.unplugged?()
                    } else {
                        self?.interrupted?()
                    }
                } else if options.contains(.shouldResume) {
                    self?.interruptionEnded?()
                }
            }
        })
        watch(AVAudioSession.routeChangeNotification, nil, { me, value in
            if value == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { me.unplugged?() }
        }, key: AVAudioSessionRouteChangeReasonKey)
        // A new output (AirPods put on) stops the engine and drops what waited.
        watch(.AVAudioEngineConfigurationChange, engine, { me, _ in
            me.round += 1
            me.lost?()
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    public func add(_ clip: SpeechClip, finished: @escaping @MainActor () -> Void) throws {
        if resampler?.from.sampleRate != clip.sampleRate { resampler = try Resampler(from: clip.sampleRate, to: format) }
        let buffer = try resampler!.convert(clip.samples)
        let round = round
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                // An engine stopped from outside also says that its clips were played.
                guard let self, self.round == round, self.engine.isRunning || !self.wanted else { return }
                finished()
            }
        }
    }

    public func pause() {
        wanted = false
        player.pause()
        engine.pause()
    }

    public func clear() {
        round += 1
        resampler = nil
        player.stop()
        // Slowed down, a piece of what was cut off would still come out of it.
        pace.reset()
    }

    public func resume() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        try session.setActive(true)
        opened = true
        if !engine.isRunning { try engine.start() }
        wanted = true
        player.play()
    }

    public func stop() {
        wanted = false
        round += 1
        player.stop()
        guard engine.isRunning || opened else { return }
        opened = false
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Brings sound to the speaker's rate. One for all the parts that follow each other: a new one for
/// each part would click where they meet.
final class Resampler {
    let from: AVAudioFormat
    private let to: AVAudioFormat
    private let converter: AVAudioConverter

    init(from rate: Double, to: AVAudioFormat) throws {
        guard let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let converter = AVAudioConverter(from: from, to: to) else { throw VoiceError.badModel("audio") }
        self.from = from
        self.to = to
        self.converter = converter
    }

    func convert(_ samples: [Float]) throws -> AVAudioPCMBuffer {
        func buffer(_ format: AVAudioFormat, _ frames: Int) throws -> AVAudioPCMBuffer {
            guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(frames, 64))) else { throw VoiceError.badModel("audio") }
            return b
        }
        let source = try buffer(from, samples.count)
        source.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { if let base = $0.baseAddress { source.floatChannelData![0].update(from: base, count: $0.count) } }
        guard from.sampleRate != to.sampleRate else { return source }
        let target = try buffer(to, Int(Double(samples.count) / from.sampleRate * to.sampleRate) + 1024)
        var given = false
        var error: NSError?
        converter.convert(to: target, error: &error) { _, status in
            // More may follow: what it still holds comes out with the next part.
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : source
        }
        if let error { throw error }
        // The player never says that it played an empty clip.
        if target.frameLength == 0 {
            target.frameLength = 64
            target.floatChannelData![0].update(repeating: 0, count: 64)
        }
        return target
    }
}
