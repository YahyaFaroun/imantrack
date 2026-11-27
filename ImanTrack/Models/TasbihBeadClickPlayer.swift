import Foundation
import AVFoundation

/// Spielt beim Tasbih-Auto-Counter auf Wunsch einen kurzen, leisen Perlen-Klick (`bead_click.wav`, ~55 ms) ab
/// und hält die `AVAudioSession` (`.playback`, `.mixWithOthers`) ausschließlich während des aktiven Zählens offen.
/// Sobald `stopSession()` aufgerufen wird, werden `AVAudioEngine` und `AVAudioSession` sofort deaktiviert (0 % Akkuverbrauch im Ruhezustand).
@MainActor
final class TasbihBeadClickPlayer {
    static let shared = TasbihBeadClickPlayer()

    static let bundledAudioFileName = "bead_click"
    static let bundledAudioFileExtension = "wav"

    private(set) var isSessionActive: Bool = false
    private(set) var clickPlayCount: Int = 0
    private(set) var configuredCategory: AVAudioSession.Category? = nil
    private(set) var configuredOptions: AVAudioSession.CategoryOptions = []

    private var engine: AVAudioEngine? = nil
    private var clickNode: AVAudioPlayerNode? = nil
    private var keepAliveNode: AVAudioPlayerNode? = nil
    private var clickBuffer: AVAudioPCMBuffer? = nil
    private var silentLoopBuffer: AVAudioPCMBuffer? = nil
    private var interruptionObserver: NSObjectProtocol? = nil

    var isEngineRunning: Bool {
        engine?.isRunning ?? false
    }

    init() {}

    /// Prüft die gebündelte Audiodatei und gibt deren Dauer in Sekunden zurück (Soll: <= 0.100 s).
    nonisolated static func bundledClickDurationSeconds(bundle: Bundle = .main) -> TimeInterval? {
        guard let url = bundle.url(
            forResource: bundledAudioFileName,
            withExtension: bundledAudioFileExtension
        ),
        let file = try? AVAudioFile(forReading: url) else {
            return nil
        }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return nil }
        return Double(file.length) / sampleRate
    }

    /// Aktiviert die Audio-Session (`.playback` + `.mixWithOthers`) und startet die Engine für den laufenden Auto-Counter.
    func startSession() {
        loadBuffersIfNeeded()
        guard let clickBuffer, let silentLoopBuffer else { return }

        #if os(iOS) && !SKIP
        do {
            let session = AVAudioSession.sharedInstance()
            let options: AVAudioSession.CategoryOptions = [.mixWithOthers]
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
            configuredCategory = .playback
            configuredOptions = options
        } catch {
            print("[BeadClick] Failed to activate AVAudioSession: \(error)")
            return
        }
        #endif

        if engine == nil {
            let newEngine = AVAudioEngine()
            let newClickNode = AVAudioPlayerNode()
            let newKeepAliveNode = AVAudioPlayerNode()
            newKeepAliveNode.volume = 0.0

            newEngine.attach(newClickNode)
            newEngine.attach(newKeepAliveNode)

            let format = clickBuffer.format
            newEngine.connect(newClickNode, to: newEngine.mainMixerNode, format: format)
            newEngine.connect(newKeepAliveNode, to: newEngine.mainMixerNode, format: format)

            self.engine = newEngine
            self.clickNode = newClickNode
            self.keepAliveNode = newKeepAliveNode
        }

        registerInterruptionObserverIfNeeded()

        do {
            if let engine, !engine.isRunning {
                try engine.start()
            }
            if let keepAliveNode, !keepAliveNode.isPlaying {
                keepAliveNode.play()
                keepAliveNode.scheduleBuffer(silentLoopBuffer, at: nil, options: .loops, completionHandler: nil)
            }
            if let clickNode, !clickNode.isPlaying {
                clickNode.play()
            }
            isSessionActive = true
        } catch {
            print("[BeadClick] Failed to start AVAudioEngine: \(error)")
            stopSession()
        }
    }

    /// Spielt den kurzen Perlen-Klick sofort latenzfrei ab (nur wenn die Session aktiv ist).
    func playClick() {
        guard isSessionActive else { return }
        loadBuffersIfNeeded()
        guard let clickBuffer else { return }

        if let engine, !engine.isRunning {
            do {
                #if os(iOS) && !SKIP
                try AVAudioSession.sharedInstance().setActive(true)
                #endif
                try engine.start()
                if let keepAliveNode, let silentLoopBuffer, !keepAliveNode.isPlaying {
                    keepAliveNode.play()
                    keepAliveNode.scheduleBuffer(silentLoopBuffer, at: nil, options: .loops, completionHandler: nil)
                }
            } catch {
                print("[BeadClick] Could not restart engine for click: \(error)")
                return
            }
        }

        guard let clickNode else { return }
        if !clickNode.isPlaying {
            clickNode.play()
        }
        clickNode.scheduleBuffer(clickBuffer, at: nil, options: .interrupts, completionHandler: nil)
        clickPlayCount += 1
    }

    /// Beendet sofort alle Audio-Nodes, stoppt die `AVAudioEngine` und deaktiviert die `AVAudioSession`,
    /// damit keinerlei Hintergrund-Audio mehr aktiv bleibt.
    func stopSession() {
        isSessionActive = false
        removeInterruptionObserver()

        clickNode?.stop()
        keepAliveNode?.stop()
        if let engine {
            if engine.isRunning {
                engine.stop()
            }
            engine.reset()
        }
        clickNode = nil
        keepAliveNode = nil
        engine = nil
        configuredCategory = nil
        configuredOptions = []

        #if os(iOS) && !SKIP
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            // Ignorieren, falls noch ein anderer Audio-Stream aktiv ist oder Session bereits inaktiv war
        }
        #endif
    }

    private func loadBuffersIfNeeded() {
        guard clickBuffer == nil || silentLoopBuffer == nil else { return }
        guard let url = Bundle.main.url(
            forResource: Self.bundledAudioFileName,
            withExtension: Self.bundledAudioFileExtension
        ),
        let file = try? AVAudioFile(forReading: url) else {
            return
        }

        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let loadedClick = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return
        }

        do {
            try file.read(into: loadedClick)
            self.clickBuffer = loadedClick
        } catch {
            print("[BeadClick] Failed reading bead_click.wav: \(error)")
            return
        }

        // Stiller Loop-Puffer (0.5 s digitale Stille), hält den Audio-Render-Thread zwischen weit auseinanderliegenden Dhikr-Schritten wach
        let silentFrames = max(AVAudioFrameCount(1), AVAudioFrameCount(format.sampleRate * 0.5))
        if let silent = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: silentFrames) {
            silent.frameLength = silentFrames
            if let channelData = silent.floatChannelData {
                let channels = Int(format.channelCount)
                for ch in 0..<channels {
                    memset(channelData[ch], 0, Int(silentFrames) * MemoryLayout<Float>.size)
                }
            }
            self.silentLoopBuffer = silent
        }
    }

    private func registerInterruptionObserverIfNeeded() {
        #if os(iOS) && !SKIP
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.isSessionActive,
                      let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
                    return
                }
                if type == .ended {
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optionsRaw ?? 0)
                    if opts.contains(.shouldResume) || optionsRaw != nil {
                        try? AVAudioSession.sharedInstance().setActive(true)
                        if let engine = self.engine, !engine.isRunning {
                            try? engine.start()
                        }
                        if let keepAliveNode = self.keepAliveNode,
                           let silentLoopBuffer = self.silentLoopBuffer,
                           !keepAliveNode.isPlaying {
                            keepAliveNode.play()
                            keepAliveNode.scheduleBuffer(silentLoopBuffer, at: nil, options: .loops, completionHandler: nil)
                        }
                        if let clickNode = self.clickNode, !clickNode.isPlaying {
                            clickNode.play()
                        }
                    }
                }
            }
        }
        #endif
    }

    private func removeInterruptionObserver() {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }
    }
}

/// Bündelt Live-Activity-Zählerupdates auf maximal 1 Update pro Sekunde (`minimumInterval = 1.0`),
/// damit schnelle Klick-Intervalle (z. B. 0,55 s) zusammengefasst werden und ActivityKit nicht gedrosselt wird.
@MainActor
final class TasbihLiveActivityUpdateThrottler {
    let minimumInterval: TimeInterval
    private(set) var lastPushDate: Date? = nil
    private(set) var lastPushedCount: Int? = nil
    private(set) var totalSentCount: Int = 0

    private var pendingCount: Int? = nil
    private var pendingHandler: ((Int, Date) -> Void)? = nil
    private var scheduledWorkItem: DispatchWorkItem? = nil

    init(minimumInterval: TimeInterval = 1.0) {
        self.minimumInterval = max(0.1, minimumInterval)
    }

    func reset() {
        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        pendingCount = nil
        pendingHandler = nil
        lastPushDate = nil
        lastPushedCount = nil
    }

    func recordImmediateAnchorPush(count: Int, at date: Date) {
        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        pendingCount = nil
        pendingHandler = nil
        lastPushDate = date
        lastPushedCount = count
    }

    /// Nimmt einen neuen Zählerstand entgegen: sendet sofort, falls mindestens `minimumInterval` seit dem letzten Push vergangen ist,
    /// oder bündelt mehrere schnelle Schritte in ein einziges nachlaufendes Update am Ende des 1-Sekunden-Fensters.
    func submit(
        count: Int,
        now: Date = Date(),
        scheduleAsync: Bool = true,
        sendHandler: @escaping @MainActor (Int, Date) -> Void
    ) {
        if lastPushedCount == count && pendingCount == nil {
            return
        }

        if let last = lastPushDate {
            let elapsed = now.timeIntervalSince(last)
            if elapsed < minimumInterval {
                pendingCount = count
                pendingHandler = sendHandler
                guard scheduleAsync, scheduledWorkItem == nil else { return }
                let delay = max(0.01, minimumInterval - elapsed)
                let workItem = DispatchWorkItem { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.flushPendingIfDue(at: Date())
                    }
                }
                scheduledWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
                return
            }
        }

        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        pendingCount = nil
        pendingHandler = nil
        lastPushDate = now
        lastPushedCount = count
        totalSentCount += 1
        sendHandler(count, now)
    }

    /// Löst ein gebündeltes ausstehendes Update aus, sobald das Mindestintervall erreicht ist (auch direkt in Unit-Tests nutzbar).
    func flushPendingIfDue(at now: Date) {
        guard let count = pendingCount, let handler = pendingHandler else {
            scheduledWorkItem = nil
            return
        }
        if let last = lastPushDate, now.timeIntervalSince(last) + 1e-6 < minimumInterval {
            return
        }
        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        pendingCount = nil
        pendingHandler = nil
        lastPushDate = now
        lastPushedCount = count
        totalSentCount += 1
        handler(count, now)
    }
}
