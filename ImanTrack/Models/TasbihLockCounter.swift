import Foundation
import SwiftData
#if os(iOS) && !SKIP
import UIKit
#endif

// MARK: - Reine Rechenlogik (Zeitbasierter Zähler & Sperr-Grenzen a–d)

struct TasbihLockCatchUpInput: Sendable, Equatable {
    let startDate: Date
    let unlockDate: Date
    let explicitStopDate: Date?
    let startCount: Int
    let tempoPerMinute: Double
    let dailyGoal: Int
    let stopsAtDailyGoal: Bool
    let didIslamicDayChange: Bool
    let maghribBoundaryDate: Date?
    let maxLockDuration: TimeInterval
    let confirmationThreshold: TimeInterval
    let maxCountLimit: Int

    nonisolated init(
        startDate: Date,
        unlockDate: Date,
        explicitStopDate: Date? = nil,
        startCount: Int,
        tempoPerMinute: Double,
        dailyGoal: Int,
        stopsAtDailyGoal: Bool = false,
        didIslamicDayChange: Bool = false,
        maghribBoundaryDate: Date? = nil,
        maxLockDuration: TimeInterval = 30 * 60,
        confirmationThreshold: TimeInterval = 5 * 60,
        maxCountLimit: Int = 500_000
    ) {
        self.startDate = startDate
        self.unlockDate = unlockDate
        self.explicitStopDate = explicitStopDate
        self.startCount = startCount
        self.tempoPerMinute = tempoPerMinute
        self.dailyGoal = dailyGoal
        self.stopsAtDailyGoal = stopsAtDailyGoal
        self.didIslamicDayChange = didIslamicDayChange
        self.maghribBoundaryDate = maghribBoundaryDate
        self.maxLockDuration = maxLockDuration
        self.confirmationThreshold = confirmationThreshold
        self.maxCountLimit = maxCountLimit
    }
}

struct TasbihLockCatchUpResult: Sendable, Equatable {
    let creditedToCurrentDay: Int
    let creditedToPreviousDay: Int
    let finalCurrentDayCount: Int
    let lockedDurationSeconds: TimeInterval
    let effectiveCountedSeconds: TimeInterval
    let shouldStopCounter: Bool
    let reachedDailyGoal: Bool
    let reachedMaxLockDuration: Bool
    let crossedMaghrib: Bool
    let wasExplicitlyStopped: Bool
    let shouldShowConfirmationDialog: Bool

    nonisolated var totalCredited: Int {
        creditedToCurrentDay + creditedToPreviousDay
    }
}

enum TasbihLockCounter {
    /// Umrechnung von Sekunden-Intervall pro Dhikr in Tempo (Dhikr pro Minute).
    nonisolated static func tempoPerMinute(forInterval intervalSeconds: TimeInterval) -> Double {
        60.0 / max(0.2, intervalSeconds)
    }

    /// Anzahl neu gezählter Dhikr aus vergangener Zeit: floor(vergangene Sekunden × Tempo / 60).
    nonisolated static func addedCount(elapsedSeconds: TimeInterval, tempoPerMinute: Double) -> Int {
        guard elapsedSeconds > 0, tempoPerMinute > 0 else { return 0 }
        let raw = (elapsedSeconds * tempoPerMinute) / 60.0
        // Kleines Epsilon gegen IEEE-754-Rundungsfehler bei exakten Vielfachen (z. B. 0.67 * (60 / 0.67) / 60)
        return max(0, Int(floor(raw + 1e-9)))
    }

    /// Zeitbasierter Zählerstand: Startzählerstand + floor(vergangene Sekunden × Tempo / 60), gekappt bei maxCountLimit.
    nonisolated static func countAt(
        startCount: Int,
        elapsedSeconds: TimeInterval,
        tempoPerMinute: Double,
        maxCountLimit: Int = 500_000
    ) -> Int {
        let safeStart = max(0, startCount)
        let added = addedCount(elapsedSeconds: elapsedSeconds, tempoPerMinute: tempoPerMinute)
        return min(safeStart + added, maxCountLimit)
    }

    /// Verbleibende Sekunden bis zum Tagesziel aus aktuellem (ggf. gebrochenem) Zählerstand, Tagesziel und Tempo.
    /// Gibt `nil` zurück, sobald das Ziel erreicht/überschritten ist oder Tempo <= 0.
    nonisolated static func remainingSecondsToGoal(
        currentCount: Double,
        dailyGoal: Int,
        tempoPerMinute: Double
    ) -> Int? {
        let safeGoal = max(1, dailyGoal)
        let safeCount = max(0.0, currentCount)
        guard tempoPerMinute > 0, safeCount < Double(safeGoal) else { return nil }
        let remainingCounts = Double(safeGoal) - safeCount
        let rawSeconds = (remainingCounts * 60.0) / tempoPerMinute
        return max(1, Int(ceil(rawSeconds - 1e-9)))
    }

    /// Konstante für gesperrte Vibration (bei aktivem Perlen-Klick):
    /// `1` = jeder Zählschritt vibriert (Standard zum Testen), `N` = nur jeder N-te Zählschritt vibriert bei gesperrtem Display.
    nonisolated static let defaultLockedVibrationStepInterval: Int = 1

    /// Prüft, ob bei einem gesperrten Zählschritt vibriert werden soll (`count % stepInterval == 0`).
    nonisolated static func shouldTriggerLockedVibration(
        forCount count: Int,
        stepInterval: Int = defaultLockedVibrationStepInterval
    ) -> Bool {
        guard stepInterval > 0, count > 0 else { return false }
        return count % stepInterval == 0
    }

    /// Formatiert Sekunden als "h:mm:ss" ab 1 Stunde (z. B. 3909s -> "1:05:09") bzw. "mm:ss" darunter (z. B. 836s -> "13:56").
    nonisolated static func formatCountdownMMSS(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// Lokalisierter "Ziel in h:mm:ss" / "Ziel in mm:ss"-Text (gleicher Schlüssel `tasbih_live_goal_in` wie in der Live Activity).
    static func formattedGoalCountdownText(
        currentCount: Double,
        dailyGoal: Int,
        tempoPerMinute: Double,
        language: String
    ) -> String? {
        guard let remaining = remainingSecondsToGoal(
            currentCount: currentCount,
            dailyGoal: dailyGoal,
            tempoPerMinute: tempoPerMinute
        ) else {
            return nil
        }
        return "\(L10n.tr("tasbih_live_goal_in", language)) \(formatCountdownMMSS(remaining))"
    }

    /// Lokalisierter Startwert-Text für die Live Activity ohne Tempo-Angabe, z. B. "Start: 28 / 500".
    static func formattedStartSummaryText(
        startCount: Int,
        dailyGoal: Int,
        tempoPerMinute: Double = 0,
        language: String
    ) -> String {
        let safeCount = max(0, startCount)
        let safeGoal = max(1, dailyGoal)
        return String(
            format: L10n.tr("tasbih_live_start_fmt", language),
            TasbihLiveActivityManager.formatNumber(safeCount),
            TasbihLiveActivityManager.formatNumber(safeGoal)
        )
    }

    /// Prüft, ob der Näherungssensor (Display in der Tasche / verdeckt ausschalten) aktiv sein soll:
    /// ausschließlich während der Auto-Counter aktiv im Vordergrund läuft und die Einstellung aktiviert ist.
    nonisolated static func shouldEnableProximityMonitoring(
        isRunning: Bool,
        isAutoCount: Bool,
        isPocketModeEnabled: Bool,
        isSceneActive: Bool
    ) -> Bool {
        isRunning && isAutoCount && isPocketModeEnabled && isSceneActive
    }

    /// Wertet die gutzuschreibende Zählung nach einer Display-Sperre inklusive aller Grenzen (a–d) aus.
    nonisolated static func evaluateLockCatchUp(_ input: TasbihLockCatchUpInput) -> TasbihLockCatchUpResult {
        let safeStartCount = max(0, input.startCount)
        let safeGoal = max(1, input.dailyGoal)
        let wasExplicitlyStopped = (input.explicitStopDate != nil)
        let effectiveEndDate: Date = {
            if let stop = input.explicitStopDate {
                return min(input.unlockDate, stop)
            }
            return input.unlockDate
        }()

        let rawLockedSeconds = max(0, effectiveEndDate.timeIntervalSince(input.startDate))

        // Grenze c: Islamischer Tageswechsel (Maghrib) während der Sperre
        if input.didIslamicDayChange {
            let preMaghribEnd: Date = {
                if let maghrib = input.maghribBoundaryDate {
                    return min(effectiveEndDate, maghrib)
                }
                return effectiveEndDate
            }()
            let rawPreMaghribSeconds = max(0, preMaghribEnd.timeIntervalSince(input.startDate))
            let cappedPreMaghribSeconds = min(rawPreMaghribSeconds, input.maxLockDuration)
            let reachedMaxDuration = rawPreMaghribSeconds >= input.maxLockDuration

            let uncappedOldDayCount = countAt(
                startCount: safeStartCount,
                elapsedSeconds: cappedPreMaghribSeconds,
                tempoPerMinute: input.tempoPerMinute,
                maxCountLimit: input.maxCountLimit
            )

            let finalOldDayCount: Int
            let reachedGoal = safeStartCount < safeGoal && uncappedOldDayCount >= safeGoal
            if input.stopsAtDailyGoal && reachedGoal {
                finalOldDayCount = min(safeGoal, input.maxCountLimit)
            } else {
                finalOldDayCount = uncappedOldDayCount
            }

            let creditedOldDay = max(0, finalOldDayCount - safeStartCount)
            let showConfirmation = rawLockedSeconds > input.confirmationThreshold && creditedOldDay > 0

            return TasbihLockCatchUpResult(
                creditedToCurrentDay: 0,
                creditedToPreviousDay: creditedOldDay,
                finalCurrentDayCount: 0,
                lockedDurationSeconds: rawLockedSeconds,
                effectiveCountedSeconds: cappedPreMaghribSeconds,
                shouldStopCounter: true,
                reachedDailyGoal: reachedGoal,
                reachedMaxLockDuration: reachedMaxDuration,
                crossedMaghrib: true,
                wasExplicitlyStopped: wasExplicitlyStopped,
                shouldShowConfirmationDialog: showConfirmation
            )
        }

        // Grenze b: Höchstens 30 Minuten gesperrte Zeit anrechnen
        let cappedSeconds = min(rawLockedSeconds, input.maxLockDuration)
        let reachedMaxDuration = rawLockedSeconds >= input.maxLockDuration

        let uncappedCount = countAt(
            startCount: safeStartCount,
            elapsedSeconds: cappedSeconds,
            tempoPerMinute: input.tempoPerMinute,
            maxCountLimit: input.maxCountLimit
        )

        // Grenze a: Optionaler Ziel-Stopp; standardmäßig (stopsAtDailyGoal == false) wie im Vordergrund über das Tagesziel hinaus weiterzählen
        let finalCount: Int
        let reachedGoal = safeStartCount < safeGoal && uncappedCount >= safeGoal
        let stoppedByGoal = input.stopsAtDailyGoal && reachedGoal
        if stoppedByGoal {
            finalCount = min(safeGoal, input.maxCountLimit)
        } else {
            finalCount = uncappedCount
        }

        let credited = max(0, finalCount - safeStartCount)

        // Grenze d: Sperre länger als 5 Minuten -> Bestätigungs-/Korrekturdialog zeigen
        let showConfirmation = rawLockedSeconds > input.confirmationThreshold && credited > 0

        let shouldStop = wasExplicitlyStopped || reachedMaxDuration || stoppedByGoal

        return TasbihLockCatchUpResult(
            creditedToCurrentDay: credited,
            creditedToPreviousDay: 0,
            finalCurrentDayCount: finalCount,
            lockedDurationSeconds: rawLockedSeconds,
            effectiveCountedSeconds: cappedSeconds,
            shouldStopCounter: shouldStop,
            reachedDailyGoal: reachedGoal,
            reachedMaxLockDuration: reachedMaxDuration,
            crossedMaghrib: false,
            wasExplicitlyStopped: wasExplicitlyStopped,
            shouldShowConfirmationDialog: showConfirmation
        )
    }
}

// MARK: - Persistenz für bestätigte Display-Sperren (Schutz bei App-Beendigung durch iOS)

struct TasbihPersistedLockSession: Codable, Equatable {
    let targetIdentifier: String
    let lockStartTimestamp: TimeInterval
    let startCount: Int
    let sessionBaseCount: Int
    let tempoPerMinute: Double
    let dailyGoal: Int
    let stopsAtDailyGoal: Bool
    let trackingDateTimestamp: TimeInterval
    var sessionId: String? = nil
    var sessionStartTimestamp: TimeInterval? = nil
}

struct TasbihPendingLockConfirmation: Codable, Equatable {
    let targetIdentifier: String
    let creditedCount: Int
    let targetTrackingDateTimestamp: TimeInterval?
    var sessionId: String? = nil
}

@MainActor
enum TasbihLockSessionStore {
    private static let sessionKey = "tasbih_confirmed_lock_session_v1"
    private static let pendingConfirmationKey = "tasbih_pending_lock_confirmation_v1"
    static let legacyActiveKey = "tasbih_bg_active"
    static let explicitStoppedAtKey = "tasbih_bg_stopped_at"

    static func markBackgroundUnclearActive() {
        UserDefaults.standard.set(true, forKey: legacyActiveKey)
    }

    static func saveConfirmedLockSession(_ session: TasbihPersistedLockSession) {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: legacyActiveKey)
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: sessionKey)
        }
    }

    static func loadConfirmedLockSession() -> TasbihPersistedLockSession? {
        guard let data = UserDefaults.standard.data(forKey: sessionKey) else { return nil }
        return try? JSONDecoder().decode(TasbihPersistedLockSession.self, from: data)
    }

    static func consumeExplicitStopDate() -> Date? {
        let defaults = UserDefaults.standard
        let ts = defaults.double(forKey: explicitStoppedAtKey)
        defaults.removeObject(forKey: explicitStoppedAtKey)
        guard ts > 0 else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

    static func clearActiveSession() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: legacyActiveKey)
        defaults.removeObject(forKey: sessionKey)
        defaults.removeObject(forKey: explicitStoppedAtKey)
        // Alte Schlüssel aus früherem Versuch bereinigen
        defaults.removeObject(forKey: "tasbih_bg_timestamp")
        defaults.removeObject(forKey: "tasbih_bg_tracking_date")
        defaults.removeObject(forKey: "tasbih_bg_interval")
        defaults.removeObject(forKey: "tasbih_bg_target_id")
        defaults.removeObject(forKey: "tasbih_bg_session_count")
    }

    static func savePendingConfirmation(_ confirmation: TasbihPendingLockConfirmation) {
        if let data = try? JSONEncoder().encode(confirmation) {
            UserDefaults.standard.set(data, forKey: pendingConfirmationKey)
        }
    }

    static func consumePendingConfirmation(for targetIdentifier: String) -> TasbihPendingLockConfirmation? {
        guard let data = UserDefaults.standard.data(forKey: pendingConfirmationKey),
              let pending = try? JSONDecoder().decode(TasbihPendingLockConfirmation.self, from: data),
              pending.targetIdentifier == targetIdentifier else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: pendingConfirmationKey)
        return pending
    }

    /// Stellt beim App-Neustart eine bestätigte Sperr-Sitzung wieder her, falls iOS die App während der Sperre beendet hat.
    static func reconcileTerminatedLockSessionIfNeeded(
        in modelContext: ModelContext,
        solarManager: LocationAndSolarManager
    ) {
        guard let session = loadConfirmedLockSession() else {
            // Sicherstellen, dass keine verwaisten alten Flags übrig bleiben
            if UserDefaults.standard.bool(forKey: legacyActiveKey) {
                clearActiveSession()
            }
            return
        }

        let explicitStopDate = consumeExplicitStopDate()
        clearActiveSession()
        TasbihLiveActivityManager.shared.endSession()

        let now = Date()
        solarManager.checkMaghribCountdownAndTransitions()

        let lockStart = Date(timeIntervalSince1970: session.lockStartTimestamp)
        let prevTrackingDate = Date(timeIntervalSince1970: session.trackingDateTimestamp)
        let didDayChange = !Calendar.current.isDate(prevTrackingDate, inSameDayAs: solarManager.currentTrackingDate)

        let maghribBoundary: Date? = {
            guard didDayChange else { return nil }
            if let m = solarManager.getMaghribDate(for: prevTrackingDate), m > lockStart {
                return m
            }
            if let mBg = solarManager.getMaghribDate(for: lockStart), mBg > lockStart {
                return mBg
            }
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: prevTrackingDate))
        }()

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: lockStart,
                unlockDate: now,
                explicitStopDate: explicitStopDate,
                startCount: session.startCount,
                tempoPerMinute: session.tempoPerMinute,
                dailyGoal: session.dailyGoal,
                stopsAtDailyGoal: session.stopsAtDailyGoal,
                didIslamicDayChange: didDayChange,
                maghribBoundaryDate: maghribBoundary
            )
        )

        let allRecords = (try? modelContext.fetch(FetchDescriptor<DailyRecord>())) ?? []
        let resolvedSessionId = session.sessionId ?? UUID().uuidString
        let resolvedSessionStart = session.sessionStartTimestamp.map { Date(timeIntervalSince1970: $0) } ?? lockStart

        if result.crossedMaghrib {
            if result.creditedToPreviousDay > 0 {
                let oldRecord = DailyRecord.current(in: modelContext, allRecords: allRecords, date: prevTrackingDate)
                let expectedOldFinal = min(max(0, session.startCount) + result.creditedToPreviousDay, 500_000)
                let alreadyOnOld = readCount(targetIdentifier: session.targetIdentifier, from: oldRecord)
                let remainingDelta = max(0, expectedOldFinal - alreadyOnOld)
                if remainingDelta > 0 {
                    oldRecord.recordTasbihSessionProgress(
                        sessionId: resolvedSessionId,
                        targetIdentifier: session.targetIdentifier,
                        addedDelta: remainingDelta,
                        fieldCountBeforeDelta: alreadyOnOld,
                        startDate: resolvedSessionStart,
                        endDate: maghribBoundary ?? now
                    )
                    applyCountDelta(remainingDelta, targetIdentifier: session.targetIdentifier, to: oldRecord)
                    try? modelContext.save()
                }
            }
            // Vergangene Tage nie ändern: nach Maghrib-Übergang keinen Minus-Korrekturdialog für den Vortag öffnen.
        } else {
            if result.creditedToCurrentDay > 0 {
                let record = DailyRecord.current(in: modelContext, allRecords: allRecords, date: solarManager.currentTrackingDate)
                let alreadyOnCurrent = readCount(targetIdentifier: session.targetIdentifier, from: record)
                let remainingDelta = max(0, result.finalCurrentDayCount - alreadyOnCurrent)
                if remainingDelta > 0 {
                    record.recordTasbihSessionProgress(
                        sessionId: resolvedSessionId,
                        targetIdentifier: session.targetIdentifier,
                        addedDelta: remainingDelta,
                        fieldCountBeforeDelta: alreadyOnCurrent,
                        startDate: resolvedSessionStart,
                        endDate: lockStart.addingTimeInterval(result.effectiveCountedSeconds)
                    )
                    applyCountDelta(remainingDelta, targetIdentifier: session.targetIdentifier, to: record)
                    try? modelContext.save()
                }
            }
            if result.reachedDailyGoal {
                AdhkarReminderManager.shared.scheduleReminders(container: modelContext.container)
            }
            if result.shouldShowConfirmationDialog {
                savePendingConfirmation(
                    TasbihPendingLockConfirmation(
                        targetIdentifier: session.targetIdentifier,
                        creditedCount: result.creditedToCurrentDay,
                        targetTrackingDateTimestamp: nil,
                        sessionId: resolvedSessionId
                    )
                )
            }
        }
    }

    static func readCount(targetIdentifier: String, from record: DailyRecord) -> Int {
        if targetIdentifier.hasPrefix("custom_") {
            let customId = String(targetIdentifier.dropFirst("custom_".count))
            return max(0, record.getCustomTasbihCount(for: customId))
        } else if targetIdentifier.hasPrefix("type_") {
            let rawType = String(targetIdentifier.dropFirst("type_".count))
            guard let category = TasbihCategory(rawValue: rawType) else { return 0 }
            switch category {
            case .istighfar: return max(0, record.istighfarCount)
            case .salawat: return max(0, record.salawatCount)
            case .subhanAllah: return max(0, record.subhanAllahCount)
            case .alhamdulillah: return max(0, record.alhamdulillahCount)
            case .allahuAkbar: return max(0, record.allahuAkbarCount)
            case .laIlahaIllallah: return max(0, record.laIlahaIllallahCount)
            }
        }
        return 0
    }

    static func applyCountDelta(_ delta: Int, targetIdentifier: String, to record: DailyRecord) {
        guard delta != 0 else { return }
        if targetIdentifier.hasPrefix("custom_") {
            let customId = String(targetIdentifier.dropFirst("custom_".count))
            let current = max(0, record.getCustomTasbihCount(for: customId))
            let updated = min(max(0, current + delta), 500_000)
            record.setCustomTasbihCount(for: customId, count: updated)
        } else if targetIdentifier.hasPrefix("type_") {
            let rawType = String(targetIdentifier.dropFirst("type_".count))
            guard let category = TasbihCategory(rawValue: rawType) else { return }
            switch category {
            case .istighfar:
                record.istighfarCount = min(max(0, max(0, record.istighfarCount) + delta), 500_000)
            case .salawat:
                record.salawatCount = min(max(0, max(0, record.salawatCount) + delta), 500_000)
            case .subhanAllah:
                record.subhanAllahCount = min(max(0, max(0, record.subhanAllahCount) + delta), 500_000)
            case .alhamdulillah:
                record.alhamdulillahCount = min(max(0, max(0, record.alhamdulillahCount) + delta), 500_000)
            case .allahuAkbar:
                record.allahuAkbarCount = min(max(0, max(0, record.allahuAkbarCount) + delta), 500_000)
            case .laIlahaIllallah:
                record.laIlahaIllallahCount = min(max(0, max(0, record.laIlahaIllallahCount) + delta), 500_000)
            }
        }
    }
}

// MARK: - Hintergrund- & Display-Sperr-Erkennung (nur offizielle UIApplication-API)

@MainActor
final class TasbihLockController {
    enum State: Equatable {
        case none
        case pausedUnclear
        case locked
        case leftApp
    }

    private(set) var state: State = .none
    private(set) var activeSession: TasbihPersistedLockSession? = nil

    #if os(iOS) && !SKIP
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #endif
    private var unclearWorkItem: DispatchWorkItem? = nil

    /// Zeitfenster im Hintergrund, in dem auf UIApplication.protectedDataWillBecomeUnavailableNotification gewartet wird.
    let lockSignalGraceInterval: TimeInterval = 15.0

    /// Wird aufgerufen, wenn der Übergang in den Hintergrund beginnt: Zustand "pausiert, unklar" + beginBackgroundTask.
    func beginBackgroundUnclear(
        session: TasbihPersistedLockSession,
        onConfirmedLocked: (@MainActor (TasbihPersistedLockSession) -> Void)? = nil,
        onConfirmedLeftApp: @escaping @MainActor () -> Void
    ) {
        // Falls protectedDataWillBecomeUnavailableNotification bereits kurz zuvor (während .inactive) eintraf:
        if state == .locked {
            if activeSession == nil {
                activeSession = session
                TasbihLockSessionStore.saveConfirmedLockSession(session)
            }
            BeadClickDebugLogger.log("LockController.beginBackgroundUnclear: war bereits .locked (startCount=\(session.startCount))")
            if let confirmed = activeSession {
                onConfirmedLocked?(confirmed)
            }
            endBackgroundTaskIfNeeded()
            return
        }

        cancelUnclearTimer()
        endBackgroundTaskIfNeeded()

        activeSession = session

        #if os(iOS) && !SKIP
        let protectedAvail = UIApplication.shared.isProtectedDataAvailable
        BeadClickDebugLogger.log(
            "LockController.beginBackgroundUnclear: isProtectedDataAvailable=\(protectedAvail) | grace=\(Int(lockSignalGraceInterval))s | startCount=\(session.startCount)"
        )
        // Falls Protected Data bereits nicht mehr verfügbar ist, ist das Gerät schon gesperrt.
        if !protectedAvail {
            state = .locked
            TasbihLockSessionStore.saveConfirmedLockSession(session)
            BeadClickDebugLogger.log("LockController: sofort .locked erkannt (isProtectedDataAvailable == false)")
            onConfirmedLocked?(session)
            return
        }

        state = .pausedUnclear
        TasbihLockSessionStore.markBackgroundUnclearActive()

        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TasbihLockDetection") { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                BeadClickDebugLogger.log("LockController: UIBackgroundTask abgelaufen (state=\(self.state))")
                if self.state == .pausedUnclear {
                    await self.transitionToLeftApp(onConfirmedLeftApp: onConfirmedLeftApp)
                } else {
                    self.endBackgroundTaskIfNeeded()
                }
            }
        }

        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self = self, self.state == .pausedUnclear else { return }
                let stillProtectedAvail = UIApplication.shared.isProtectedDataAvailable
                BeadClickDebugLogger.log(
                    "LockController: Grace-Fenster (\(Int(self.lockSignalGraceInterval))s) geprueft -> isProtectedDataAvailable=\(stillProtectedAvail)"
                )
                if !stillProtectedAvail {
                    self.confirmLocked(fallbackSession: session)
                    if let confirmed = self.activeSession {
                        onConfirmedLocked?(confirmed)
                    }
                } else {
                    await self.transitionToLeftApp(onConfirmedLeftApp: onConfirmedLeftApp)
                }
            }
        }
        unclearWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + lockSignalGraceInterval, execute: workItem)
        #else
        state = .leftApp
        onConfirmedLeftApp()
        #endif
    }

    /// Wird durch UIApplication.protectedDataWillBecomeUnavailableNotification ausgelöst.
    func confirmLocked(fallbackSession: TasbihPersistedLockSession?) {
        cancelUnclearTimer()
        let sessionToSave = activeSession ?? fallbackSession
        activeSession = sessionToSave
        state = .locked
        if let sessionToSave {
            TasbihLockSessionStore.saveConfirmedLockSession(sessionToSave)
        }
        BeadClickDebugLogger.log(
            "LockController.confirmLocked -> state=.locked | startCount=\(sessionToSave?.startCount ?? -1)"
        )
        endBackgroundTaskIfNeeded()
    }

    /// Beendet bei Rückkehr in den Vordergrund laufende Hintergrund-Tasks und gibt die gespeicherte Sitzung + Status zurück.
    func consumeOnForegroundReturn() -> (state: State, session: TasbihPersistedLockSession?) {
        cancelUnclearTimer()
        endBackgroundTaskIfNeeded()
        let current = (state: state, session: activeSession)
        BeadClickDebugLogger.log("LockController.consumeOnForegroundReturn -> vorheriger Status=\(current.state)")
        state = .none
        activeSession = nil
        return current
    }

    func reset() {
        cancelUnclearTimer()
        endBackgroundTaskIfNeeded()
        state = .none
        activeSession = nil
    }

    private func transitionToLeftApp(onConfirmedLeftApp: @escaping @MainActor () -> Void) async {
        cancelUnclearTimer()
        state = .leftApp
        activeSession = nil
        TasbihLockSessionStore.clearActiveSession()
        BeadClickDebugLogger.log("LockController.transitionToLeftApp -> Kein Sperr-Signal (App verlassen) -> stoppe Counter")
        onConfirmedLeftApp()
        await TasbihLiveActivityManager.shared.endSessionAsync()
        endBackgroundTaskIfNeeded()
    }

    private func cancelUnclearTimer() {
        unclearWorkItem?.cancel()
        unclearWorkItem = nil
    }

    private func endBackgroundTaskIfNeeded() {
        #if os(iOS) && !SKIP
        guard backgroundTaskID != .invalid else { return }
        let taskToEnd = backgroundTaskID
        backgroundTaskID = .invalid
        UIApplication.shared.endBackgroundTask(taskToEnd)
        #endif
    }
}
