import AVFoundation
import Combine
import Foundation
import MediaPlayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One file at a time. All positions are seconds in the original recording,
/// including when the tempo changes during a song.
@MainActor
final class AudioEngine: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0

    @Published var volume: Double {
        didSet {
            let value = Self.limit(volume, to: 0...1)
            path?.source.volume = Float(value)
            UserDefaults.standard.set(value, forKey: "nami.volume")
        }
    }
    @Published var rate: Double {
        didSet {
            let value = Self.limit(rate, to: 0.5...2)
            path?.setRate(value)
            UserDefaults.standard.set(value, forKey: "nami.rate")
            refreshPosition()
            updateNowPlaying()
        }
    }
    @Published var gains: [Double] {
        didSet {
            let values = Self.normalized(gains)
            path?.setGains(values)
            UserDefaults.standard.set(values, forKey: "nami.gains")
        }
    }

    var onEnd: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private var file: AVAudioFile?
    private var path: SignalPath?
    private var generation = 0
    private var segmentStart: Double = 0
    private var clock: AnyCancellable?
    private var observers = Set<AnyCancellable>()
    private var metadata: [String: Any] = [:]
    private var ownsNowPlaying = false
    #if os(iOS)
    private var sessionActive = false
    private var resumeAfterInterruption = false
    #endif

    init() {
        let defaults = UserDefaults.standard
        volume = Self.limit(defaults.object(forKey: "nami.volume") as? Double ?? 0.85, to: 0...1)
        rate = Self.limit(defaults.object(forKey: "nami.rate") as? Double ?? 1, to: 0.5...2)
        gains = Self.normalized(defaults.array(forKey: "nami.gains") as? [Double] ?? [])
        installRemoteCommands()
        observeAudioSystem()
    }

    private static func limit(_ value: Double, to range: ClosedRange<Double>) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : range.lowerBound
    }

    private static func normalized(_ gains: [Double]) -> [Double] {
        guard gains.count == 5 else { return Array(repeating: 0, count: 5) }
        return gains.map { $0.isFinite ? limit($0, to: -12...12) : 0 }
    }

    func load(url: URL, title: String, artist: String, album: String,
              artwork: Data?, start: Double, autoplay: Bool) throws {
        halt()
        path = nil
        do {
            let song = try AVAudioFile(forReading: url)
            let format = song.processingFormat
            guard song.length > 0, format.sampleRate > 0, format.channelCount > 0 else {
                throw PlaybackError.invalidAudio
            }
            file = song
            duration = Double(song.length) / format.sampleRate
            elapsed = Self.limit(start, to: 0...duration)
            metadata = [
                MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: artist,
                MPMediaItemPropertyAlbumTitle: album, MPMediaItemPropertyPlaybackDuration: duration
            ]
            if let artwork, let cover = Self.coverArt(artwork) {
                metadata[MPMediaItemPropertyArtwork] = cover
            }
            // Restoring a paused queue must not interrupt another app's audio.
            if autoplay {
                try startSegment()
            } else {
                releaseSession()
            }
        } catch {
            stop()
            throw error
        }
    }

    func play() {
        guard !isPlaying, file != nil else { return }
        do {
            try startSegment()
        } catch {
            halt()
            path = nil
            releaseSession()
            onFailure?("无法开始播放。\(error.localizedDescription)")
        }
    }

    func pause() {
        refreshPosition()
        halt()
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        guard file != nil, seconds.isFinite else { return }
        let resume = isPlaying
        halt()
        elapsed = Self.limit(seconds, to: 0...duration)
        if resume && elapsed < duration {
            play()
        } else {
            updateNowPlaying()
            if resume { onEnd?() }
        }
    }

    func stop() {
        halt()
        path = nil
        file = nil
        elapsed = 0
        duration = 0
        metadata.removeAll()
        releaseSession()
    }

    private func startSegment() throws {
        guard let file else { return }
        #if os(iOS)
        if !sessionActive {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            sessionActive = true
        }
        resumeAfterInterruption = false
        #endif
        if path == nil { path = try SignalPath(format: file.processingFormat) }
        guard let path else { throw PlaybackError.invalidAudio }
        path.source.volume = Float(Self.limit(volume, to: 0...1))
        path.setRate(Self.limit(rate, to: 0.5...2))
        path.setGains(Self.normalized(gains))
        path.engine.prepare()
        try path.engine.start()

        if elapsed >= duration { elapsed = 0 }
        let sampleRate = file.processingFormat.sampleRate
        var position = min(file.length - 1, AVAudioFramePosition(elapsed * sampleRate))
        segmentStart = Double(position) / sampleRate
        generation &+= 1
        let ticket = generation
        // AVAudioFrameCount is only 32 bits. Split long, high-rate recordings
        // without losing the 64-bit seek position or firing extra end events.
        while position < file.length {
            let frames = AVAudioFrameCount(clamping: file.length - position)
            let last = position + AVAudioFramePosition(frames) == file.length
            path.source.scheduleSegment(file, startingFrame: position, frameCount: frames,
                                        at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                guard last else { return }
                Task { @MainActor [weak self] in self?.finished(ticket) }
            }
            position += AVAudioFramePosition(frames)
        }
        path.source.play()
        isPlaying = true
        ownsNowPlaying = true
        updateNowPlaying()
        clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refreshPosition() }
    }

    private func refreshPosition() {
        guard isPlaying, let source = path?.source, let render = source.lastRenderTime,
              let time = source.playerTime(forNodeTime: render), time.sampleRate > 0 else { return }
        // This node is upstream of the time-pitch unit, so its sample clock
        // already accounts for rate changes and never advances during stalls.
        let current = segmentStart + Double(time.sampleTime) / time.sampleRate
        elapsed = min(duration, max(elapsed, current))
    }

    private func finished(_ ticket: Int) {
        guard generation == ticket, isPlaying, path?.engine.isRunning == true else { return }
        halt()
        elapsed = duration
        updateNowPlaying()
        onEnd?()
    }

    private func halt() {
        // stop() can itself invoke a scheduled completion. Invalidate it first.
        generation &+= 1
        clock = nil
        #if os(iOS)
        resumeAfterInterruption = false
        #endif
        isPlaying = false
        path?.source.stop()
        path?.engine.stop()
        path?.engine.reset()
    }

    private func releaseSession() {
        if ownsNowPlaying {
            ownsNowPlaying = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            #endif
        }
        #if os(iOS)
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
        #endif
    }

    private func observeAudioSystem() {
        let center = NotificationCenter.default
        center.publisher(for: .AVAudioEngineConfigurationChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self, let engine = note.object as? AVAudioEngine,
                      engine === self.path?.engine, self.isPlaying, !engine.isRunning else { return }
                // Allow interruption and headphone-removal events to cancel
                // automatic recovery before connecting to a new output.
                let ticket = self.generation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self, self.generation == ticket else { return }
                    self.halt()
                    self.path = nil
                    self.play()
                }
            }.store(in: &observers)
        #if os(iOS)
        center.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self, let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                else { return }
                if type == AVAudioSession.InterruptionType.began.rawValue {
                    self.sessionActive = false
                    if self.isPlaying {
                        self.pause()
                        self.resumeAfterInterruption = true
                    }
                } else if self.resumeAfterInterruption {
                    self.resumeAfterInterruption = false
                    let raw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    if AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume) {
                        self.play()
                    }
                }
            }.store(in: &observers)
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.pause()
                }
            }.store(in: &observers)
        center.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.sessionActive = false
                self.halt()
                self.path = nil
                self.updateNowPlaying()
                if let url = self.file?.url {
                    do {
                        self.file = try AVAudioFile(forReading: url)
                    } catch {
                        self.stop()
                        self.onFailure?("无法重新打开音频。\(error.localizedDescription)")
                    }
                }
            }.store(in: &observers)
        #endif
    }

    private static func coverArt(_ data: Data) -> MPMediaItemArtwork? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        #else
        guard let image = NSImage(data: data) else { return nil }
        #endif
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func updateNowPlaying() {
        guard ownsNowPlaying else { return }
        var info = metadata
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Self.limit(rate, to: 0.5...2) : 0
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = isPlaying ? .playing : .paused
        #endif
    }

    private func installRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        bind(commands.playCommand) { engine, _ in engine.play() }
        bind(commands.pauseCommand) { engine, _ in engine.pause() }
        bind(commands.togglePlayPauseCommand) { engine, _ in
            if engine.isPlaying { engine.pause() } else { engine.play() }
        }
        bind(commands.nextTrackCommand) { engine, _ in engine.onNext?() }
        bind(commands.previousTrackCommand) { engine, _ in engine.onPrevious?() }
        bind(commands.changePlaybackPositionCommand) { engine, position in
            if let position { engine.seek(to: position) }
        }
    }

    private func bind(_ command: MPRemoteCommand,
                      action: @escaping @MainActor (AudioEngine, Double?) -> Void) {
        command.isEnabled = true
        let handle = command.addTarget { @Sendable [weak self] event in
            guard let self else { return .commandFailed }
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            Task { @MainActor in action(self, position) }
            return .success
        }
        AnyCancellable { command.removeTarget(handle) }.store(in: &observers)
    }
}

/// Mix the input to stereo before applying effects. Low-sample-rate files
/// need an intermediate rate above 24 kHz for the 12 kHz shelf filter.
@MainActor
private final class SignalPath {
    let engine = AVAudioEngine()
    let source = AVAudioPlayerNode()
    private let mixer = AVAudioMixerNode()
    private let equalizer = AVAudioUnitEQ(numberOfBands: 5)
    private let pitch = AVAudioUnitTimePitch()

    init(format: AVAudioFormat) throws {
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: max(32_000, format.sampleRate),
                                         channels: 2) else { throw PlaybackError.invalidAudio }
        let output = engine.outputNode.outputFormat(forBus: 0)
        guard output.channelCount > 0, output.sampleRate > 0 else { throw PlaybackError.noOutput }
        engine.attach(source)
        engine.attach(mixer)
        engine.attach(equalizer)
        engine.attach(pitch)
        engine.connect(source, to: mixer, format: format)
        engine.connect(mixer, to: equalizer, format: stereo)
        engine.connect(equalizer, to: pitch, format: stereo)
        engine.connect(pitch, to: engine.mainMixerNode, format: stereo)

        let frequencies: [Float] = [60, 250, 1_000, 4_000, 12_000]
        for (index, band) in equalizer.bands.enumerated() {
            band.filterType = index == 0 ? .lowShelf : (index == 4 ? .highShelf : .parametric)
            band.frequency = frequencies[index]
            band.bandwidth = 1.5
            band.bypass = false
        }
    }

    func setGains(_ gains: [Double]) {
        for (band, gain) in zip(equalizer.bands, gains) { band.gain = Float(gain) }
        // Reserve headroom for positive boosts.
        equalizer.globalGain = -Float(max(0, gains.max() ?? 0))
        equalizer.bypass = gains.allSatisfy { $0 == 0 }
    }

    func setRate(_ rate: Double) {
        pitch.rate = Float(rate)
        pitch.bypass = rate == 1
    }
}

private enum PlaybackError: LocalizedError {
    case invalidAudio, noOutput

    var errorDescription: String? {
        switch self {
        case .invalidAudio: return "音频为空或格式不受支持。"
        case .noOutput: return "未找到可用的音频输出设备。"
        }
    }
}
