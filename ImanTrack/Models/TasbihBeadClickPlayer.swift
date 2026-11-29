import Foundation
import AVFoundation

/// Zentrales Debug-Logging mit Präfix `[BeadClick]` und Millisekunden-Zeitstempel (ausschließlich im Debug-Build aktiv).
enum BeadClickDebugLogger {
    nonisolated static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: date)
    }

    nonisolated static func log(_ message: @autoclosure () -> String, at date: Date = Date()) {
        #if DEBUG
        Swift.print("[BeadClick] [\(timestamp(date))] \(message())")
        #endif
    }
}

/// Spielt beim Tasbih-Auto-Counter auf Wunsch einen kurzen, leisen Perlen-Klick (`bead_click.wav`, ~55 ms) ab,
/// plant die nächsten 3–5 echten Klicks sample-genau mit `AVAudioTime` im Voraus auf `clickNode` ein und plant laufend nach.
/// Kein stilles Audio. Beim Stoppen, Tempo-Wechsel und Verlassen werden alle vorgeplanten Klicks sofort verworfen.
@MainActor
final class TasbihBeadClickPlayer {
    static let shared = TasbihBeadClickPlayer()

    static let bundledAudioFileName = "bead_click"
    static let bundledAudioFileExtension = "wav"
    /// Anzahl der im Voraus sample-genau eingeplanten echten Klick-Buffer (Soll: 3–5).
    static let defaultLookaheadClickCount = 5

    struct ScheduledClickInfo: Equatable, Sendable {
        let stepIndex: Int
        let sampleTime: AVAudioFramePosition
        let sampleRate: Double
        let scheduledFireDate: Date
    }

    private(set) var isSessionActive: Bool = false
    private(set) var clickPlayCount: Int = 0
    private(set) var cancelCount: Int = 0
    private(set) var pendingScheduledClicks: [ScheduledClickInfo] = []
    private(set) var configuredCategory: AVAudioSession.Category? = nil
    private(set) var configuredOptions: AVAudioSession.CategoryOptions = []

    /// Optionaler Callback auf dem MainActor, sobald ein vorgeplanter Klick abgespielt wurde (z. B. für gesperrtes Weiterzählen & Vibration).
    var onScheduledClickPlayed: (@MainActor () -> Void)? = nil

    private var engine: AVAudioEngine? = nil
    private var clickNode: AVAudioPlayerNode? = nil
    private var clickBuffer: AVAudioPCMBuffer? = nil
    private var interruptionObserver: NSObjectProtocol? = nil

    private var scheduleGeneration: UInt64 = 0
    private var cadenceIntervalSeconds: TimeInterval? = nil
    private var cadenceAnchorDate: Date? = nil
    private var cadenceStopAtDate: Date? = nil
    private var lookaheadClickCount: Int = defaultLookaheadClickCount
    private var nodeTimelineOriginDate: Date? = nil
    private var highestScheduledStepIndex: Int = 0

    var isEngineRunning: Bool {
        engine?.isRunning ?? false
    }

    var isNodePlaying: Bool {
        clickNode?.isPlaying ?? false
    }

    var attachedPlayerNodeCount: Int {
        engine?.attachedNodes.filter { $0 is AVAudioPlayerNode }.count ?? 0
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
    /// Bewusst ohne lautlosen Loop-Puffer (kein stilles Audio zum Wachhalten / App-Review-Richtlinie 2.5.4).
    func startSession() {
        loadBuffersIfNeeded()
        guard let clickBuffer else {
            BeadClickDebugLogger.log("startSession ABORTED: clickBuffer ist nil (bead_click.wav nicht geladen)")
            return
        }

        #if os(iOS) && !SKIP
        do {
            let session = AVAudioSession.sharedInstance()
            let options: AVAudioSession.CategoryOptions = [.mixWithOthers]
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
            configuredCategory = .playback
            configuredOptions = options
            let outputs = session.currentRoute.outputs.map { "\($0.portType.rawValue)(\($0.portName))" }.joined(separator: ", ")
            BeadClickDebugLogger.log(
                "AVAudioSession setCategory(.playback, options: [.mixWithOthers]) & setActive(true) OK | outputVolume=\(String(format: "%.2f", session.outputVolume)) | route=[\(outputs)]"
            )
        } catch {
            BeadClickDebugLogger.log("AVAudioSession FEHLER bei setCategory/setActive(true): \(error)")
            return
        }
        #endif

        if engine == nil {
            let newEngine = AVAudioEngine()
            let newClickNode = AVAudioPlayerNode()

            newEngine.attach(newClickNode)
            newEngine.connect(newClickNode, to: newEngine.mainMixerNode, format: clickBuffer.format)
            newEngine.prepare()

            self.engine = newEngine
            self.clickNode = newClickNode
            BeadClickDebugLogger.log(
                "AVAudioEngine erstellt & clickNode verbunden | bufferFormat=\(Int(clickBuffer.format.sampleRate))Hz, ch=\(clickBuffer.format.channelCount) | mixerOutput=\(Int(newEngine.mainMixerNode.outputFormat(forBus: 0).sampleRate))Hz, ch=\(newEngine.mainMixerNode.outputFormat(forBus: 0).channelCount)"
            )
        }

        registerInterruptionObserverIfNeeded()

        do {
            if let engine, !engine.isRunning {
                try engine.start()
                BeadClickDebugLogger.log("AVAudioEngine.start() OK | isRunning=\(engine.isRunning)")
            } else if let engine {
                BeadClickDebugLogger.log("AVAudioEngine lief bereits | isRunning=\(engine.isRunning)")
            }
            isSessionActive = true
        } catch {
            BeadClickDebugLogger.log("AVAudioEngine.start() FEHLER: \(error)")
            stopSession(reason: "engine.start failed")
        }
    }

    /// Startet die Audio-Session und plant die nächsten 3–5 echten Klicks sample-genau mit `AVAudioTime` auf `clickNode` im Voraus ein.
    /// Wichtig für iOS-Hardware: Erst `clickNode.stop()`, dann die initialen Buffer einplanen, und erst danach `clickNode.play()`,
    /// damit `sampleTime = 0` deterministisch dem Startzeitpunkt `now` entspricht.
    func startCadence(
        intervalSeconds: TimeInterval,
        anchorDate: Date,
        stopAtDate: Date? = nil,
        lookaheadCount: Int = defaultLookaheadClickCount,
        now: Date = Date()
    ) {
        BeadClickDebugLogger.log(
            "startCadence aufgerufen | interval=\(String(format: "%.3f", intervalSeconds))s | anchor=\(BeadClickDebugLogger.timestamp(anchorDate)) | stopAt=\(stopAtDate.map { BeadClickDebugLogger.timestamp($0) } ?? "nil") | lookahead=\(lookaheadCount)",
            at: now
        )
        if !isSessionActive || !isEngineRunning {
            startSession()
        }
        guard isSessionActive, let clickBuffer, let clickNode else {
            BeadClickDebugLogger.log(
                "startCadence ABORTED | isSessionActive=\(isSessionActive), hasBuffer=\(self.clickBuffer != nil), hasNode=\(self.clickNode != nil)",
                at: now
            )
            return
        }

        if let engine, !engine.isRunning {
            do {
                #if os(iOS) && !SKIP
                try AVAudioSession.sharedInstance().setActive(true)
                #endif
                try engine.start()
                BeadClickDebugLogger.log("AVAudioEngine in startCadence neu gestartet | isRunning=\(engine.isRunning)", at: now)
            } catch {
                BeadClickDebugLogger.log("AVAudioEngine Neustart in startCadence FEHLER: \(error)", at: now)
                return
            }
        }

        let discardedCount = pendingScheduledClicks.count
        let hadScheduled = discardedCount > 0
        scheduleGeneration &+= 1
        pendingScheduledClicks.removeAll()

        // Verwirft sofort alle vorherigen Buffer auf clickNode; Sample-Timeline steht gestoppt bei Sample 0.
        clickNode.stop()
        if hadScheduled {
            cancelCount += 1
            BeadClickDebugLogger.log("Vorherige vorgeplante Klicks verworfen (cadence reset, discarded=\(discardedCount))", at: now)
        }

        let safeInterval = max(0.05, intervalSeconds)
        self.cadenceIntervalSeconds = safeInterval
        self.cadenceAnchorDate = anchorDate
        self.cadenceStopAtDate = stopAtDate
        self.lookaheadClickCount = min(max(lookaheadCount, 3), 5)
        self.nodeTimelineOriginDate = now

        let elapsed = max(0.0, now.timeIntervalSince(anchorDate))
        let alreadyPassedSteps = Int(floor((elapsed + 1e-6) / safeInterval))
        self.highestScheduledStepIndex = max(0, alreadyPassedSteps)

        _ = clickBuffer
        // 1. Erst die nächsten 3–5 Klicks auf die gestoppte Node ab Sample 0 einplanen
        refillScheduledClicks(startPlayingIfStopped: false, logContextNow: now)
        // 2. Danach clickNode.play() starten -> Sample 0 beginnt exakt jetzt!
        clickNode.play()
        BeadClickDebugLogger.log(
            "clickNode.play() nach Vorplanung aufgerufen | clickNode.isPlaying=\(clickNode.isPlaying) | engine.isRunning=\(isEngineRunning) | queued=\(pendingScheduledClicks.count)",
            at: now
        )
    }

    /// Verwirft bei einem Tempo- oder Varianten-Wechsel sofort alle vorgeplanten Klicks und plant ab `anchorDate` neu ein.
    func rescheduleCadence(
        intervalSeconds: TimeInterval,
        anchorDate: Date,
        stopAtDate: Date? = nil,
        lookaheadCount: Int = defaultLookaheadClickCount,
        now: Date = Date()
    ) {
        BeadClickDebugLogger.log("rescheduleCadence (Tempo-/Varianten-Wechsel) -> neues Intervall=\(String(format: "%.3f", intervalSeconds))s", at: now)
        startCadence(
            intervalSeconds: intervalSeconds,
            anchorDate: anchorDate,
            stopAtDate: stopAtDate,
            lookaheadCount: lookaheadCount,
            now: now
        )
    }

    /// Prüft im laufenden Betrieb, ob Engine und Vorplanung aktiv sind, und füllt bei Bedarf fehlende Klick-Buffer nach
    /// (ohne laufende vorgeplante Klicks zu unterbrechen).
    func ensureCadenceHealthy(now: Date = Date()) {
        guard isSessionActive,
              let interval = cadenceIntervalSeconds,
              let anchor = cadenceAnchorDate else {
            return
        }
        if !isEngineRunning {
            BeadClickDebugLogger.log("ensureCadenceHealthy: Engine stand still -> starte Cadence neu", at: now)
            startCadence(
                intervalSeconds: interval,
                anchorDate: anchor,
                stopAtDate: cadenceStopAtDate,
                lookaheadCount: lookaheadClickCount,
                now: now
            )
            return
        }
        refillScheduledClicks(startPlayingIfStopped: true, logContextNow: now)
    }

    /// Verwirft sofort alle auf `clickNode` vorgeplanten Klicks (z. B. beim Stoppen, Tempo-Wechsel oder Verlassen).
    func cancelScheduledClicks(reason: String = "manual/leave") {
        let discardedCount = pendingScheduledClicks.count
        let hadScheduled = discardedCount > 0 || cadenceIntervalSeconds != nil
        scheduleGeneration &+= 1
        pendingScheduledClicks.removeAll()
        cadenceIntervalSeconds = nil
        cadenceAnchorDate = nil
        cadenceStopAtDate = nil
        nodeTimelineOriginDate = nil
        highestScheduledStepIndex = 0
        clickNode?.stop()
        if hadScheduled {
            cancelCount += 1
            BeadClickDebugLogger.log("cancelScheduledClicks(reason: \(reason)) | verworfene Klicks=\(discardedCount)")
        }
    }

    /// Spielt einen einzelnen kurzen Perlen-Klick sofort ab (nur wenn die Session aktiv ist).
    func playClick() {
        guard isSessionActive else {
            BeadClickDebugLogger.log("playClick ignoriert: isSessionActive == false")
            return
        }
        loadBuffersIfNeeded()
        guard let clickBuffer else { return }

        if let engine, !engine.isRunning {
            do {
                #if os(iOS) && !SKIP
                try AVAudioSession.sharedInstance().setActive(true)
                #endif
                try engine.start()
            } catch {
                BeadClickDebugLogger.log("playClick Engine-Start FEHLER: \(error)")
                return
            }
        }

        guard let clickNode else { return }
        if !clickNode.isPlaying {
            clickNode.play()
        }
        clickNode.scheduleBuffer(clickBuffer, at: nil, options: .interrupts, completionHandler: nil)
        clickPlayCount += 1
        BeadClickDebugLogger.log("Sofort-Klick abgespielt (playClick) | clickPlayCount=\(clickPlayCount) | isPlaying=\(clickNode.isPlaying)")
    }

    /// Verwirft sofort alle vorgeplanten Klicks, stoppt die `AVAudioEngine` und deaktiviert die `AVAudioSession`,
    /// damit keinerlei Hintergrund-Audio mehr aktiv bleibt.
    func stopSession(reason: String = "stop") {
        let wasActive = isSessionActive || engine != nil || !pendingScheduledClicks.isEmpty
        cancelScheduledClicks(reason: "stopSession(\(reason))")
        onScheduledClickPlayed = nil
        isSessionActive = false
        removeInterruptionObserver()

        if let engine {
            if engine.isRunning {
                engine.stop()
            }
            engine.reset()
        }
        clickNode = nil
        engine = nil
        configuredCategory = nil
        configuredOptions = []

        #if os(iOS) && !SKIP
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            if wasActive {
                BeadClickDebugLogger.log("stopSession(\(reason)): AVAudioEngine gestoppt & AVAudioSession.setActive(false) OK")
            }
        } catch {
            if wasActive {
                BeadClickDebugLogger.log("stopSession(\(reason)): AVAudioEngine gestoppt | setActive(false) Hinweis: \(error.localizedDescription)")
            }
        }
        #endif
    }

    private func refillScheduledClicks(startPlayingIfStopped: Bool = true, logContextNow: Date = Date()) {
        guard isSessionActive,
              let clickBuffer,
              let clickNode,
              let interval = cadenceIntervalSeconds,
              let anchorDate = cadenceAnchorDate,
              let originDate = nodeTimelineOriginDate else {
            return
        }
        let sampleRate = clickBuffer.format.sampleRate
        guard sampleRate > 0 else { return }

        let gen = scheduleGeneration
        while pendingScheduledClicks.count < lookaheadClickCount {
            let nextStep = highestScheduledStepIndex + 1
            let fireDate = anchorDate.addingTimeInterval(Double(nextStep) * interval)
            if let stopAt = cadenceStopAtDate, fireDate > stopAt.addingTimeInterval(0.001) {
                BeadClickDebugLogger.log(
                    "Vorplanung erreicht stopAtDate (\(BeadClickDebugLogger.timestamp(stopAt))) vor Schritt #\(nextStep)",
                    at: logContextNow
                )
                break
            }

            let offsetFromOrigin = max(0.0, fireDate.timeIntervalSince(originDate))
            let samplePos = AVAudioFramePosition(llround(offsetFromOrigin * sampleRate))
            let audioTime = AVAudioTime(sampleTime: samplePos, atRate: sampleRate)

            let info = ScheduledClickInfo(
                stepIndex: nextStep,
                sampleTime: samplePos,
                sampleRate: sampleRate,
                scheduledFireDate: fireDate
            )
            highestScheduledStepIndex = nextStep
            pendingScheduledClicks.append(info)

            let inSeconds = fireDate.timeIntervalSince(logContextNow)
            BeadClickDebugLogger.log(
                "Eingeplant: Klick #\(nextStep) fuer \(BeadClickDebugLogger.timestamp(fireDate)) (in +\(String(format: "%.3f", inSeconds))s | sampleTime=\(samplePos) @ \(Int(sampleRate))Hz)",
                at: logContextNow
            )

            clickNode.scheduleBuffer(clickBuffer, at: audioTime, options: []) { [weak self] in
                let playedAt = Date()
                Task { @MainActor [weak self] in
                    self?.handleScheduledBufferCompleted(stepIndex: nextStep, generation: gen, playedAt: playedAt)
                }
            }
        }

        if startPlayingIfStopped && !clickNode.isPlaying && !pendingScheduledClicks.isEmpty {
            clickNode.play()
            BeadClickDebugLogger.log("refillScheduledClicks: clickNode.play() aktiviert | isPlaying=\(clickNode.isPlaying)", at: logContextNow)
        }
    }

    private func handleScheduledBufferCompleted(stepIndex: Int, generation: UInt64, playedAt: Date) {
        guard isSessionActive, scheduleGeneration == generation else { return }
        pendingScheduledClicks.removeAll { $0.stepIndex == stepIndex }
        clickPlayCount += 1
        BeadClickDebugLogger.log(
            "Abgespielt: Klick #\(stepIndex) | totalPlayed=\(clickPlayCount) | nochInQueue=\(pendingScheduledClicks.count)",
            at: playedAt
        )
        refillScheduledClicks(startPlayingIfStopped: true, logContextNow: playedAt)
        onScheduledClickPlayed?()
    }

    private func loadBuffersIfNeeded() {
        guard clickBuffer == nil else { return }
        guard let url = Bundle.main.url(
            forResource: Self.bundledAudioFileName,
            withExtension: Self.bundledAudioFileExtension
        ) else {
            BeadClickDebugLogger.log("bead_click.wav NICHT im App-Bundle gefunden!")
            return
        }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            BeadClickDebugLogger.log("bead_click.wav gefunden (\(url.lastPathComponent)), aber AVAudioFile-Fehler: \(error)")
            return
        }

        let srcFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let monoOrSrcBuffer = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: frameCount) else {
            BeadClickDebugLogger.log("bead_click.wav hat ungueltige Laenge (\(file.length) Frames)")
            return
        }

        do {
            try file.read(into: monoOrSrcBuffer)
        } catch {
            BeadClickDebugLogger.log("Fehler beim Lesen von bead_click.wav: \(error)")
            return
        }

        // In 2-Kanal-Stereo Float32 konvertieren, damit die Verbindung zu mainMixerNode auf jeder iOS-Hardware-Route (Lautsprecher, Bluetooth, AirPods) nativ passt.
        let targetBuffer: AVAudioPCMBuffer
        if srcFormat.channelCount == 1,
           let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: srcFormat.sampleRate, channels: 2),
           let stereoBuffer = AVAudioPCMBuffer(pcmFormat: stereoFormat, frameCapacity: monoOrSrcBuffer.frameLength),
           let srcChannel = monoOrSrcBuffer.floatChannelData?[0],
           let dstChannels = stereoBuffer.floatChannelData {
            let count = Int(monoOrSrcBuffer.frameLength)
            stereoBuffer.frameLength = monoOrSrcBuffer.frameLength
            dstChannels[0].update(from: srcChannel, count: count)
            dstChannels[1].update(from: srcChannel, count: count)
            targetBuffer = stereoBuffer
        } else {
            targetBuffer = monoOrSrcBuffer
        }

        var peak: Float = 0
        if let ch0 = targetBuffer.floatChannelData?[0] {
            for i in 0..<Int(targetBuffer.frameLength) {
                let v = abs(ch0[i])
                if v > peak { peak = v }
            }
        }
        let durationMs = (Double(targetBuffer.frameLength) / targetBuffer.format.sampleRate) * 1000.0
        self.clickBuffer = targetBuffer
        BeadClickDebugLogger.log(
            "bead_click.wav geladen OK | url=\(url.lastPathComponent) | src=\(Int(srcFormat.sampleRate))Hz/\(srcFormat.channelCount)ch -> buffer=\(Int(targetBuffer.format.sampleRate))Hz/\(targetBuffer.format.channelCount)ch | frames=\(targetBuffer.frameLength) (\(String(format: "%.1f", durationMs)) ms) | peak=\(String(format: "%.2f", peak))"
        )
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
                if type == .began {
                    BeadClickDebugLogger.log("AVAudioSession Interruption BEGAN")
                } else if type == .ended {
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optionsRaw ?? 0)
                    BeadClickDebugLogger.log("AVAudioSession Interruption ENDED | shouldResume=\(opts.contains(.shouldResume))")
                    if opts.contains(.shouldResume) || optionsRaw != nil {
                        try? AVAudioSession.sharedInstance().setActive(true)
                        if let engine = self.engine, !engine.isRunning {
                            try? engine.start()
                        }
                        if let interval = self.cadenceIntervalSeconds,
                           let anchor = self.cadenceAnchorDate {
                            self.startCadence(
                                intervalSeconds: interval,
                                anchorDate: anchor,
                                stopAtDate: self.cadenceStopAtDate,
                                lookaheadCount: self.lookaheadClickCount,
                                now: Date()
                            )
                        } else if let clickNode = self.clickNode, !clickNode.isPlaying {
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
