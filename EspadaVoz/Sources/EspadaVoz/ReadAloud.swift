import Foundation
import Observation

public struct SpokenVerse: Sendable, Equatable {
    public let verse: Int
    public let text: String
    public init(verse: Int, text: String) {
        self.verse = verse
        self.text = text
    }
}

/// Reads verses aloud in order, making the next ones while the present one sounds.
@MainActor @Observable public final class ReadAloud {
    public enum State: Equatable { case idle, preparing, playing, paused }

    public private(set) var state = State.idle { didSet { if state != oldValue { changed?() } } }
    /// The verse being read.
    public private(set) var verse: Int? { didSet { if verse != oldValue { changed?() } } }
    /// Told of every new state and verse, also with the screen locked, where no view is drawn.
    @ObservationIgnored public var changed: (@MainActor () -> Void)?
    public private(set) var problem: String?
    /// Asked after the last verse was heard: what to read next, or nothing to end there. The sound
    /// stays open meanwhile, so the next chapter can come with the phone locked.
    @ObservationIgnored public var more: (@MainActor () async -> [SpokenVerse])?

    /// How fast it reads, from now on: 1 is the voice's own pace.
    @ObservationIgnored public var speed = 1.0 { didSet { output.speed = speed } }

    @ObservationIgnored private let output: SpeechOutput
    @ObservationIgnored private var maker: SpeechMaker?
    @ObservationIgnored private var verses: [SpokenVerse] = []
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var waiting = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var round = 0
    /// Paused by a call, not by the reader: it goes on by itself when the call ends.
    @ObservationIgnored private var heldByCall = false
    /// The headphones went during that call: taken off, or taken by the call and back after it.
    @ObservationIgnored private var unpluggedInCall = false
    /// The next chapter is on its way: the verses at hand have all been heard.
    @ObservationIgnored private var goingOn = false
    /// What waited to be heard was lost while paused.
    @ObservationIgnored private var mustRestart = false
    /// Verses already made, near the one being read: going back or forward one is immediate.
    @ObservationIgnored private var made: [Int: SpeechClip] = [:]
    /// The last part that came of the verse being made: it waits for the next, since the verse ends
    /// with whichever turns out to be the last.
    @ObservationIgnored private var held: SpeechClip?
    /// The verse being made is already being heard.
    @ObservationIgnored private var begun = false
    /// Verses made before they are needed. Few, since an online voice charges for each.
    static let ahead = 2

    public init(output: SpeechOutput) {
        self.output = output
        output.interrupted = { [weak self] in
            guard let self, self.state == .playing || self.state == .preparing else { return }
            self.pause()
            self.heldByCall = true
            self.unpluggedInCall = false
        }
        output.interruptionEnded = { [weak self] in
            guard let self, self.heldByCall else { return }
            if self.unpluggedInCall, self.output.isAloud { self.heldByCall = false } else { self.resume() }
        }
        output.unplugged = { [weak self] in
            guard let self else { return }
            if self.heldByCall { self.unpluggedInCall = true } else { self.pause() }
        }
        output.lost = { [weak self] in
            guard let self, self.state != .idle, !self.goingOn else { return }
            if self.state == .paused { self.mustRestart = true } else { self.start(at: self.index) }
        }
    }

    public func read(_ verses: [SpokenVerse], from verse: Int?, with maker: SpeechMaker) {
        stop()
        self.verses = verses.filter { SpokenText.language(of: $0.text) != nil }
        guard !self.verses.isEmpty else { return }
        self.maker = maker
        start(at: verse.flatMap { v in self.verses.firstIndex { $0.verse >= v } } ?? 0)
    }

    public func pause() {
        guard state == .playing || state == .preparing else { return }
        heldByCall = false
        state = .paused
        output.pause()
    }

    public func resume() {
        guard state == .paused else { return }
        heldByCall = false
        if mustRestart { return start(at: index) }
        do {
            try output.resume()
            state = waiting > 0 ? .playing : .preparing
        } catch { fail(error) }
    }

    public func next() { if state != .idle, !goingOn, index + 1 < verses.count { start(at: index + 1) } }
    public func previous() { if state != .idle, !goingOn { start(at: max(0, index - 1)) } }

    public func stop() { end(nil) }

    private func end(_ reason: String?) {
        round += 1
        task?.cancel()
        task = nil
        goingOn = false
        output.stop()
        made = [:]
        verses = []
        maker = nil
        index = 0
        waiting = 0
        heldByCall = false
        mustRestart = false
        verse = nil
        // Before the state: whoever is told that it ended finds out why.
        problem = reason
        state = .idle
    }

    private func start(at first: Int) {
        guard let maker else { return }
        round += 1
        let round = round
        task?.cancel()
        output.clear()
        index = first
        waiting = 0
        held = nil
        begun = false
        heldByCall = false
        mustRestart = false
        problem = nil
        // Before the verse: whoever is told of a verse finds a reading under way.
        state = .preparing
        verse = verses[first].verse
        // Before there is anything to hear, so that locking the phone now does not stop the work.
        do { try output.resume() } catch { return fail(error) }
        let verses = verses
        task = Task { [weak self] in
            for i in first..<verses.count {
                while let me = self, me.round == round, i > me.index + Self.ahead {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                }
                guard let me = self, me.round == round, let language = SpokenText.language(of: verses[i].text) else { return }
                do {
                    let clip: SpeechClip
                    if let ready = me.made[i] {
                        clip = ready
                        me.held = ready
                    } else {
                        clip = try await maker.speech(for: verses[i].text, language: language) { try await me.take($0, round) }
                    }
                    guard me.round == round else { return }
                    me.made[i] = clip
                    me.made = me.made.filter { abs($0.key - me.index) <= Self.ahead + 1 }
                    try me.finish(round) { [weak me] in me?.heard(i) }
                } catch is CancellationError {
                    return
                } catch {
                    guard me.round == round else { return }
                    if me.begun { try? me.finish(round) {} }
                    // What was already made is still heard; the reading stops where it ends.
                    while me.round == round, me.waiting > 0 {
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                    if me.round == round { me.fail(error) }
                    return
                }
            }
        }
    }

    /// A part of the verse being made.
    private func take(_ part: SpeechClip, _ round: Int) throws {
        guard self.round == round else { throw CancellationError() }
        if let before = held {
            begin()
            try output.add(before) {}
        }
        held = part
    }

    private func begin() {
        guard !begun else { return }
        begun = true
        waiting += 1
        if state == .preparing { state = .playing }
    }

    /// No more parts will come: `then` once the last was heard.
    private func finish(_ round: Int, then: @escaping @MainActor () -> Void) throws {
        guard let last = held else { return }
        begin()
        begun = false
        held = nil
        try output.add(last) { [weak self] in
            guard let self, self.round == round else { return }
            self.waiting -= 1
            then()
        }
    }

    private func heard(_ i: Int) {
        if i + 1 < verses.count {
            index = i + 1
            verse = verses[i + 1].verse
            if waiting == 0, state == .playing { state = .preparing }
        } else {
            goOn()
        }
    }

    private func goOn() {
        guard let more else { return stop() }
        if state == .playing { state = .preparing }
        goingOn = true
        let round = round
        task = Task { [weak self] in
            let next = await more().filter { SpokenText.language(of: $0.text) != nil }
            guard let self, self.round == round else { return }
            self.goingOn = false
            guard !next.isEmpty else { return self.stop() }
            self.verses = next
            self.made = [:]
            // Paused between two chapters: the next one waits for the reader.
            if self.state == .paused {
                self.index = 0
                self.verse = next[0].verse
                self.mustRestart = true
            } else {
                self.start(at: 0)
            }
        }
    }

    private func fail(_ error: Error) {
        end((error as? VoiceError)?.message ?? "No se pudo leer en voz alta.")
    }
}
