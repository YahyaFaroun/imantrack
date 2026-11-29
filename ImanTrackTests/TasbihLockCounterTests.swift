import Testing
import Foundation
import AVFoundation
import SwiftData
@testable import ImanTrack

struct TasbihLockCounterTests {

    @Test func timeBasedCountFormulaFloorsFractionalTicks() {
        // 60 Dhikr/Minute = 1 Dhikr pro Sekunde
        #expect(TasbihLockCounter.countAt(startCount: 10, elapsedSeconds: 0.0, tempoPerMinute: 60.0) == 10)
        #expect(TasbihLockCounter.countAt(startCount: 10, elapsedSeconds: 0.99, tempoPerMinute: 60.0) == 10)
        #expect(TasbihLockCounter.countAt(startCount: 10, elapsedSeconds: 1.0, tempoPerMinute: 60.0) == 11)
        #expect(TasbihLockCounter.countAt(startCount: 10, elapsedSeconds: 120.4, tempoPerMinute: 60.0) == 130)

        // Istighfar (kurz, normal = 0.67s -> Tempo = 60 / 0.67 Dhikr/Min)
        let istighfarTempo = TasbihLockCounter.tempoPerMinute(forInterval: 0.67)
        #expect(TasbihLockCounter.countAt(startCount: 0, elapsedSeconds: 0.66, tempoPerMinute: istighfarTempo) == 0)
        #expect(TasbihLockCounter.countAt(startCount: 0, elapsedSeconds: 0.67, tempoPerMinute: istighfarTempo) == 1)
        #expect(TasbihLockCounter.countAt(startCount: 50, elapsedSeconds: 67.0, tempoPerMinute: istighfarTempo) == 150)

        // Tempo-Wechsel: Erst 30s mit 60 BPM (+30), danach Re-Anchor und 30s mit 120 BPM (+60) = 90
        let countAfterPhase1 = TasbihLockCounter.countAt(startCount: 0, elapsedSeconds: 30.0, tempoPerMinute: 60.0)
        #expect(countAfterPhase1 == 30)
        let countAfterPhase2 = TasbihLockCounter.countAt(startCount: countAfterPhase1, elapsedSeconds: 30.0, tempoPerMinute: 120.0)
        #expect(countAfterPhase2 == 90)
    }

    @Test func timeBasedCountRespectsMaxCountLimit() {
        let count = TasbihLockCounter.countAt(
            startCount: 499_990,
            elapsedSeconds: 60.0,
            tempoPerMinute: 60.0,
            maxCountLimit: 500_000
        )
        #expect(count == 500_000)
    }

    @Test func twoMinuteLockCreditsExactTimeAndContinuesRunning() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let unlock = start.addingTimeInterval(2 * 60)

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 25,
                tempoPerMinute: 60.0,
                dailyGoal: 500
            )
        )

        #expect(result.creditedToCurrentDay == 120)
        #expect(result.creditedToPreviousDay == 0)
        #expect(result.finalCurrentDayCount == 145)
        #expect(result.shouldStopCounter == false)
        #expect(result.reachedDailyGoal == false)
        #expect(result.reachedMaxLockDuration == false)
        #expect(result.crossedMaghrib == false)
        #expect(result.shouldShowConfirmationDialog == false)
    }

    @Test func defaultBehaviorContinuesCountingPastDailyGoalLikeForeground() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let unlock = start.addingTimeInterval(2 * 60)

        let defaultResult = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 80,
                tempoPerMinute: 60.0,
                dailyGoal: 100
            )
        )

        #expect(defaultResult.creditedToCurrentDay == 120)
        #expect(defaultResult.finalCurrentDayCount == 200)
        #expect(defaultResult.reachedDailyGoal == true)
        #expect(defaultResult.shouldStopCounter == false)

        let cappedResult = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 80,
                tempoPerMinute: 60.0,
                dailyGoal: 100,
                stopsAtDailyGoal: true
            )
        )

        #expect(cappedResult.creditedToCurrentDay == 20)
        #expect(cappedResult.finalCurrentDayCount == 100)
        #expect(cappedResult.reachedDailyGoal == true)
        #expect(cappedResult.shouldStopCounter == true)
    }

    @Test func boundaryB_capsLockedCountingAtThirtyMinutesAndStops() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let unlock = start.addingTimeInterval(45 * 60)

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 0,
                tempoPerMinute: 60.0,
                dailyGoal: 5_000
            )
        )

        #expect(result.effectiveCountedSeconds == 1_800)
        #expect(result.creditedToCurrentDay == 1_800)
        #expect(result.finalCurrentDayCount == 1_800)
        #expect(result.reachedMaxLockDuration == true)
        #expect(result.shouldStopCounter == true)
        #expect(result.shouldShowConfirmationDialog == true)
    }

    @Test func boundaryC_maghribTransitionCreditsOnlyPreMaghribToPreviousDayAndStops() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let maghrib = start.addingTimeInterval(4 * 60)
        let unlock = start.addingTimeInterval(10 * 60)

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 50,
                tempoPerMinute: 60.0,
                dailyGoal: 1_000,
                didIslamicDayChange: true,
                maghribBoundaryDate: maghrib
            )
        )

        #expect(result.crossedMaghrib == true)
        #expect(result.creditedToPreviousDay == 240)
        #expect(result.creditedToCurrentDay == 0)
        #expect(result.finalCurrentDayCount == 0)
        #expect(result.shouldStopCounter == true)
        #expect(result.shouldShowConfirmationDialog == true)
    }

    @Test func boundaryD_showsConfirmationDialogOnlyWhenLockedOverFiveMinutes() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        let fiveMinResult = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: start.addingTimeInterval(5 * 60),
                startCount: 0,
                tempoPerMinute: 60.0,
                dailyGoal: 1_000
            )
        )
        #expect(fiveMinResult.creditedToCurrentDay == 300)
        #expect(fiveMinResult.shouldShowConfirmationDialog == false)

        let sixMinResult = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: start.addingTimeInterval(6 * 60),
                startCount: 0,
                tempoPerMinute: 60.0,
                dailyGoal: 1_000
            )
        )
        #expect(sixMinResult.creditedToCurrentDay == 360)
        #expect(sixMinResult.shouldShowConfirmationDialog == true)
    }

    @Test func explicitLockScreenStopStopsAtButtonTimestamp() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let stoppedOnLockScreen = start.addingTimeInterval(90)
        let unlockLater = start.addingTimeInterval(600)

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlockLater,
                explicitStopDate: stoppedOnLockScreen,
                startCount: 10,
                tempoPerMinute: 60.0,
                dailyGoal: 1_000
            )
        )

        #expect(result.creditedToCurrentDay == 90)
        #expect(result.finalCurrentDayCount == 100)
        #expect(result.wasExplicitlyStopped == true)
        #expect(result.shouldStopCounter == true)
        #expect(result.shouldShowConfirmationDialog == false)
    }

    @Test @MainActor func goalCountdownAndStartSummaryCalculationAndGermanLocalization() {
        // 1. "Ziel in h:mm:ss / mm:ss" Berechnung: (500 - 28) = 472 bei 60/Min -> 472s = 07:52; 836s -> 13:56; >= 1h -> h:mm:ss
        #expect(TasbihLockCounter.formatCountdownMMSS(836) == "13:56")
        #expect(TasbihLockCounter.formatCountdownMMSS(200) == "03:20")
        #expect(TasbihLockCounter.formatCountdownMMSS(5) == "00:05")
        #expect(TasbihLockCounter.formatCountdownMMSS(3600) == "1:00:00")
        #expect(TasbihLockCounter.formatCountdownMMSS(3909) == "1:05:09")
        #expect(TasbihLockCounter.formatCountdownMMSS(11_880) == "3:18:00")

        let textBeforeGoal = TasbihLockCounter.formattedGoalCountdownText(
            currentCount: 28,
            dailyGoal: 500,
            tempoPerMinute: (472.0 * 60.0) / 836.0, // exakt 836s = 13:56 Restzeit (~33,88/Min)
            language: "de"
        )
        #expect(textBeforeGoal == "Ziel in 13:56")

        let textOverOneHour = TasbihLockCounter.formattedGoalCountdownText(
            currentCount: 0,
            dailyGoal: 1_000,
            tempoPerMinute: 60.0 / 11.88, // Sayyidul Istighfar normal -> 11.880s = 3:18:00
            language: "de"
        )
        #expect(textOverOneHour == "Ziel in 3:18:00")

        // Nach Erreichen oder Überschreiten des Ziels -> nil (wird ausgeblendet)
        #expect(TasbihLockCounter.formattedGoalCountdownText(currentCount: 500, dailyGoal: 500, tempoPerMinute: 60.0, language: "de") == nil)
        #expect(TasbihLockCounter.formattedGoalCountdownText(currentCount: 520, dailyGoal: 500, tempoPerMinute: 60.0, language: "de") == nil)

        // 2. Startwert-Text unterhalb des Countdowns ohne Tempo-Angabe ("Start: 28 / 500" & "Start: 520 / 500")
        let startBelowGoal = TasbihLockCounter.formattedStartSummaryText(
            startCount: 28,
            dailyGoal: 500,
            tempoPerMinute: 33.71,
            language: "de"
        )
        #expect(startBelowGoal == "Start: 28 / 500")

        let startAboveGoal = TasbihLockCounter.formattedStartSummaryText(
            startCount: 520,
            dailyGoal: 500,
            tempoPerMinute: 34.0,
            language: "de"
        )
        #expect(startAboveGoal == "Start: 520 / 500")

        // 3. Live Activity ContentState bei App-Sprache Deutsch komplett auf Deutsch prüfen
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stateDe = TasbihLiveActivityManager.makeContentState(
            now: now,
            sessionStart: now,
            dhikrTitle: L10n.tr("tasbih_type_alhamdulillah", "de"),
            currentCount: 28,
            exactProgressCount: 28.0,
            goalCount: 500,
            tempoPerMinute: 34.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )

        #expect(stateDe.dhikrTitle == "Vier edle Worte")
        #expect(stateDe.goalInPrefix == "Ziel in")
        #expect(stateDe.goalReachedTitle == "Ziel erreicht")
        #expect(stateDe.formattedStartSummary == "Start: 28 / 500")
        #expect(stateDe.isGoalReached == false)
        #expect(L10n.tr("tasbih_live_stop", "de") == "Stopp")

        // Über dem Ziel gestartet (520 / 500)
        let reachedStateDe = TasbihLiveActivityManager.makeContentState(
            now: now,
            sessionStart: now.addingTimeInterval(-60),
            dhikrTitle: L10n.tr("tasbih_type_salawat", "de"),
            currentCount: 520,
            goalCount: 500,
            tempoPerMinute: 34.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )
        #expect(reachedStateDe.isGoalReached == true)
        #expect(reachedStateDe.goalReachedTitle == "Ziel erreicht")
        #expect(reachedStateDe.formattedStartSummary == "Start: 520 / 500")
    }

    @Test @MainActor func liveActivityDismissSuppressionResetsOnlyOnNewOrEndedSession() async {
        let manager = TasbihLiveActivityManager()
        #expect(manager.isDismissedForCurrentSession == false)

        manager.markDismissedByUser()
        #expect(manager.isDismissedForCurrentSession == true)

        await manager.endSessionAsync()
        #expect(manager.isDismissedForCurrentSession == false)
    }

    @Test @MainActor func userSettingsEnsureSingleInstanceDeduplicatesKeepsOldestAndAdoptsLatestModified() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: UserSettings.self, configurations: config)
        let context = container.mainContext

        // 1. Leere DB -> legt exakt einen Datensatz an, zweiter Aufruf erzeugt kein Duplikat
        let firstCreated = UserSettings.ensureSingleInstance(in: context)
        #expect(firstCreated.tasbihPocketModeEnabled == true)
        let fetchedAfterFirst = try context.fetch(FetchDescriptor<UserSettings>())
        #expect(fetchedAfterFirst.count == 1)

        let secondCall = UserSettings.ensureSingleInstance(in: context)
        #expect(secondCall.persistentModelID == firstCreated.persistentModelID)
        #expect(try context.fetch(FetchDescriptor<UserSettings>()).count == 1)

        // 2. Drei Duplikate simulieren:
        //    - firstCreated: ältester Datensatz (t0)
        //    - middleModified: später angelegt (t0 + 10s), aber ZULETZT geändert (t0 + 120s)
        //    - newestUntouched: zuletzt angelegt (t0 + 30s), aber früher geändert (t0 + 30s)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        firstCreated.createdAt = t0
        firstCreated.updatedAt = t0
        firstCreated.language = "en"
        firstCreated.istighfarGoal = 1000
        firstCreated.isDarkMode = true
        firstCreated.tasbihPocketModeEnabled = true

        let middleModified = UserSettings()
        middleModified.createdAt = t0.addingTimeInterval(10)
        middleModified.updatedAt = t0.addingTimeInterval(120) // zuletzt geändert!
        middleModified.language = "de"
        middleModified.istighfarGoal = 2500
        middleModified.isDarkMode = false
        middleModified.tasbihPocketModeEnabled = false
        context.insert(middleModified)

        let newestUntouched = UserSettings()
        newestUntouched.createdAt = t0.addingTimeInterval(30)
        newestUntouched.updatedAt = t0.addingTimeInterval(30)
        newestUntouched.language = "fr"
        newestUntouched.istighfarGoal = 500
        newestUntouched.isDarkMode = true
        newestUntouched.tasbihPocketModeEnabled = true
        context.insert(newestUntouched)

        try context.save()
        #expect(try context.fetch(FetchDescriptor<UserSettings>()).count == 3)

        let oldestID = firstCreated.persistentModelID
        let merged = UserSettings.ensureSingleInstance(in: context, logStartupSummary: true)

        let remaining = try context.fetch(FetchDescriptor<UserSettings>())
        #expect(remaining.count == 1)
        #expect(merged.persistentModelID == oldestID)
        #expect(merged.createdAt == t0)
        #expect(merged.language == "de")
        #expect(merged.istighfarGoal == 2500)
        #expect(merged.isDarkMode == false)
        #expect(merged.tasbihPocketModeEnabled == false)
    }

    @Test @MainActor func lockSignalGraceIntervalIsConfirmedAt15Seconds() {
        let controller = TasbihLockController()
        #expect(controller.lockSignalGraceInterval == 15.0)
    }

    @Test @MainActor func proximityMonitoringStateFollowsAutoCounterPocketModeAndSceneLifecycle() {
        #expect(L10n.tr("tasbih_pocket_mode", "de") == "Display in der Tasche ausschalten")

        // Aktiv nur, wenn Auto-Counter läuft, Auto-Modus aktiv, Taschenmodus aktiv und App im Vordergrund
        #expect(
            TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: true,
                isAutoCount: true,
                isPocketModeEnabled: true,
                isSceneActive: true
            ) == true
        )

        // Gestoppt / pausiert -> false
        #expect(
            TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: false,
                isAutoCount: true,
                isPocketModeEnabled: true,
                isSceneActive: true
            ) == false
        )

        // Manueller Modus -> false
        #expect(
            TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: true,
                isAutoCount: false,
                isPocketModeEnabled: true,
                isSceneActive: true
            ) == false
        )

        // Einstellung "Display in der Tasche ausschalten" deaktiviert -> false
        #expect(
            TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: true,
                isAutoCount: true,
                isPocketModeEnabled: false,
                isSceneActive: true
            ) == false
        )

        // App im Hintergrund / gesperrt -> false
        #expect(
            TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: true,
                isAutoCount: true,
                isPocketModeEnabled: true,
                isSceneActive: false
            ) == false
        )
    }

    @Test @MainActor func sameContentStateProducesIdenticalTimerIntervalsAcrossDifferentPointsInTime() async throws {
        let fixedAnchor = Date(timeIntervalSince1970: 1_700_000_000)
        let stateBelowGoal = TasbihLiveActivityManager.makeContentState(
            sequence: 1,
            now: fixedAnchor,
            sessionStart: fixedAnchor,
            countdownStart: fixedAnchor,
            dhikrTitle: "Istighfar",
            currentCount: 28,
            exactProgressCount: 28.0,
            goalCount: 500,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )
        let attributes = TasbihActivityAttributes(
            dhikrTitle: "Istighfar",
            stopButtonTitle: "Stopp",
            sessionStartDate: stateBelowGoal.sessionStartDate,
            sessionTimerEndDate: stateBelowGoal.sessionTimerEndDate
        )

        // Zeitpunkt 1: unmittelbar beim Erzeugen
        let intervalsAtT0 = stateBelowGoal.resolvedIntervals(attributesSessionStart: attributes.sessionStartDate)

        // Echte verstrichene Echtzeit + JSON-Serialisierung (wie beim Neuzeichnen auf dem aufgeweckten Sperrbildschirm)
        try await Task.sleep(nanoseconds: 50_000_000)
        let encoded = try JSONEncoder().encode(stateBelowGoal)
        let decodedOnWake = try JSONDecoder().decode(TasbihActivityAttributes.ContentState.self, from: encoded)
        let intervalsAtWake1 = decodedOnWake.resolvedIntervals(attributesSessionStart: attributes.sessionStartDate)

        try await Task.sleep(nanoseconds: 50_000_000)
        let intervalsAtWake2 = decodedOnWake.resolvedIntervals(attributesSessionStart: attributes.sessionStartDate)

        // Alle drei Zeitbereiche müssen zu jedem späteren Zeitpunkt exakt identisch sein (kein Date()/.now beim Zeichnen)
        #expect(intervalsAtT0 == intervalsAtWake1)
        #expect(intervalsAtWake1 == intervalsAtWake2)
        #expect(intervalsAtWake2.progressInterval == fixedAnchor.addingTimeInterval(-28)...fixedAnchor.addingTimeInterval(472))
        #expect(intervalsAtWake2.countdownInterval == fixedAnchor...fixedAnchor.addingTimeInterval(472))
        #expect(intervalsAtWake2.sessionElapsedInterval == fixedAnchor...fixedAnchor.addingTimeInterval(12 * 3600))

        // Gleicher Test für "Ziel erreicht ✓" (Sitzungsuhr darf beim Aufwecken niemals auf 0 zurückspringen)
        let sessionStart = fixedAnchor.addingTimeInterval(-125)
        let stateGoalReached = TasbihLiveActivityManager.makeContentState(
            sequence: 2,
            now: fixedAnchor,
            sessionStart: sessionStart,
            countdownStart: fixedAnchor,
            dhikrTitle: "Salawat",
            currentCount: 520,
            exactProgressCount: 520.0,
            goalCount: 500,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )
        let reachedIntervals1 = stateGoalReached.resolvedIntervals(attributesSessionStart: sessionStart)
        let encodedReached = try JSONEncoder().encode(stateGoalReached)
        let decodedReached = try JSONDecoder().decode(TasbihActivityAttributes.ContentState.self, from: encodedReached)
        let reachedIntervals2 = decodedReached.resolvedIntervals(attributesSessionStart: sessionStart)

        #expect(reachedIntervals1 == reachedIntervals2)
        #expect(reachedIntervals2.sessionElapsedInterval.lowerBound == sessionStart)
    }

    @Test @MainActor func startAndLockIntervalsStayInvariantWithoutTempoChangeAndStaleContentStateIsRejected() {
        let tStart = Date(timeIntervalSince1970: 1_700_000_000)
        let startState = TasbihLiveActivityManager.makeContentState(
            sequence: 1,
            now: tStart,
            sessionStart: tStart,
            countdownStart: tStart,
            dhikrTitle: "Istighfar",
            currentCount: 28,
            exactProgressCount: 28.0,
            goalCount: 500,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )

        // 35 Sekunden später wird das Display gesperrt (ohne Tempo-Wechsel -> Zählerstand exakt 28 + 35 = 63)
        let tLock = tStart.addingTimeInterval(35)
        let lockState = TasbihLiveActivityManager.makeContentState(
            sequence: 2,
            now: tLock,
            sessionStart: tStart,
            countdownStart: tStart,
            dhikrTitle: "Istighfar",
            currentCount: 63,
            exactProgressCount: 63.0,
            goalCount: 500,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )

        // Selbst wenn iOS beim Aufwecken den älteren Start-State zeichnen sollte, sind alle drei Zeitbereiche identisch:
        #expect(startState.resolvedIntervals(attributesSessionStart: tStart) == lockState.resolvedIntervals(attributesSessionStart: tStart))

        // Und falls ein älterer State verspätet ankommt, blockiert shouldApplyUpdate ihn zuverlässig:
        #expect(TasbihLiveActivityManager.shouldApplyUpdate(current: lockState, candidate: startState) == false)
        #expect(TasbihLiveActivityManager.shouldApplyUpdate(current: lockState, candidate: lockState) == false)
        #expect(TasbihLiveActivityManager.shouldApplyUpdate(current: startState, candidate: lockState) == true)
    }

    @Test @MainActor func beadClickDefaultSettingAudioAssetAndSessionDeactivationLifecycle() {
        // 1. Standardmäßig ausgeschaltet ("Perlen-Klick" Standard: aus) + Übersetzung vorhanden
        let freshSettings = UserSettings()
        #expect(freshSettings.tasbihBeadClickEnabled == false)
        #expect(L10n.tr("tasbih_bead_click", "de") == "Perlen-Klick")
        #expect(L10n.tr("tasbih_bead_click", "en") == "Bead Click")

        // 2. Audiodatei im Bundle vorhanden und maximal 100 ms lang
        let duration = TasbihBeadClickPlayer.bundledClickDurationSeconds()
        #expect(duration != nil)
        if let duration {
            #expect(duration > 0.01)
            #expect(duration <= 0.100)
        }

        // 3. Audio-Session-Lebenszyklus: .playback + .mixWithOthers nur während Lauf aktiv, nach stopSession() sofort aus
        let player = TasbihBeadClickPlayer()
        #expect(player.isSessionActive == false)
        #expect(player.isEngineRunning == false)

        player.startSession()
        #expect(player.isSessionActive == true)
        #expect(player.isEngineRunning == true)
        #expect(player.attachedPlayerNodeCount == 1) // Ausschließlich clickNode, kein stiller Loop-Node!
        #expect(player.configuredCategory == .playback)
        #expect(player.configuredOptions.contains(.mixWithOthers) == true)

        let beforeClicks = player.clickPlayCount
        player.playClick()
        #expect(player.clickPlayCount == beforeClicks + 1)

        // Sofortige Deaktivierung beim Stoppen (Akku-Schutz)
        player.stopSession()
        #expect(player.isSessionActive == false)
        #expect(player.isEngineRunning == false)
        #expect(player.configuredCategory == nil)

        // Nach Stopp darf kein Klick mehr abgespielt werden
        player.playClick()
        #expect(player.clickPlayCount == beforeClicks + 1)
    }

    @Test @MainActor func liveActivityUpdateThrottlerBundlesRapidClicksToAtMostOnePerSecond() {
        let throttler = TasbihLiveActivityUpdateThrottler(minimumInterval: 1.0)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var sentUpdates: [(count: Int, time: Date)] = []

        // 1. Erster Klick bei t = 0.00s -> sofort gesendet
        throttler.submit(count: 101, now: t0, scheduleAsync: false) { c, t in
            sentUpdates.append((c, t))
        }
        #expect(sentUpdates.count == 1)
        #expect(sentUpdates.last?.count == 101)

        // 2. Schnelle Klicks bei t = 0.55s (102) und t = 0.90s (103) innerhalb von 1 Sekunde -> werden gebündelt, noch nicht gesendet
        throttler.submit(count: 102, now: t0.addingTimeInterval(0.55), scheduleAsync: false) { c, t in
            sentUpdates.append((c, t))
        }
        throttler.submit(count: 103, now: t0.addingTimeInterval(0.90), scheduleAsync: false) { c, t in
            sentUpdates.append((c, t))
        }
        #expect(sentUpdates.count == 1)

        // Vor Ablauf der Sekunde (t = 0.95s) noch keine Aussendung
        throttler.flushPendingIfDue(at: t0.addingTimeInterval(0.95))
        #expect(sentUpdates.count == 1)

        // Nach exakt 1.00s wird genau EIN gebündeltes Update mit dem neuesten Stand (103) gesendet (102 übersprungen)
        throttler.flushPendingIfDue(at: t0.addingTimeInterval(1.00))
        #expect(sentUpdates.count == 2)
        #expect(sentUpdates.last?.count == 103)

        // Unveränderter Stand (103) erzeugt kein unnötiges Update
        throttler.submit(count: 103, now: t0.addingTimeInterval(2.50), scheduleAsync: false) { c, t in
            sentUpdates.append((c, t))
        }
        #expect(sentUpdates.count == 2)
    }

    @Test @MainActor func beadClickLiveActivityModeShowsLiveCountWithoutIntervalDriftAndLockedVibrationUsesSystemSound() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let startLiveState = TasbihLiveActivityManager.makeContentState(
            sequence: 1,
            now: t0,
            sessionStart: t0,
            countdownStart: t0,
            intervalAnchorDate: t0,
            intervalAnchorExactCount: 1_028.0,
            dhikrTitle: "Istighfar",
            currentCount: 1_028,
            goalCount: 2_000,
            tempoPerMinute: 60.0,
            isLiveCountingActive: true,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )

        let fiveSecondsLaterState = TasbihLiveActivityManager.makeContentState(
            sequence: 2,
            now: t0.addingTimeInterval(5),
            sessionStart: t0,
            countdownStart: t0,
            intervalAnchorDate: t0,
            intervalAnchorExactCount: 1_028.0,
            dhikrTitle: "Istighfar",
            currentCount: 1_033,
            goalCount: 2_000,
            tempoPerMinute: 60.0,
            isLiveCountingActive: true,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )

        #expect(startLiveState.isLiveCountingActive == true)
        #expect(startLiveState.formattedCount == "1.028")
        #expect(fiveSecondsLaterState.formattedCount == "1.033")
        // Countdown- und Ring-Zeitbereich bleiben trotz sekündlicher Zähler-Updates exakt identisch (kein Springen)
        #expect(startLiveState.resolvedIntervals(attributesSessionStart: t0) == fiveSecondsLaterState.resolvedIntervals(attributesSessionStart: t0))

        // Ohne Perlen-Klick bleibt isLiveCountingActive == false (bisheriges Verhalten unverändert)
        let classicState = TasbihLiveActivityManager.makeContentState(
            sequence: 3,
            now: t0,
            sessionStart: t0,
            countdownStart: t0,
            dhikrTitle: "Istighfar",
            currentCount: 28,
            goalCount: 500,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de"
        )
        #expect(classicState.isLiveCountingActive == false)

        // Gesperrter Vibrationspfad verwendet AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) -> gibt true zurück
        let usedSystemVibrate = VibrationHelper.triggerCountHaptic(
            strength: 0,
            isAuto: true,
            forceBackgroundSystemVibrate: true
        )
        #expect(usedSystemVibrate == true)
    }

    @Test @MainActor func translationsJsonHasAll11LanguagesAndMatchingPlaceholders() throws {
        let supportedLanguages = ["de", "en", "ar", "tr", "id", "ms", "fr", "es", "ur", "ru", "bn"]
        let placeholderRegex = try NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:lld|ld|\\.\\d+f|[@dfs])")

        func extractPlaceholders(_ text: String) -> [String] {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return placeholderRegex.matches(in: text, range: range).compactMap { match in
                Range(match.range, in: text).map { String(text[$0]) }
            }
        }

        #expect(!L10n.translations.isEmpty)

        var missingEntries: [String] = []
        var mismatchedPlaceholders: [String] = []

        for (key, values) in L10n.translations {
            for lang in supportedLanguages {
                let val = values[lang]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if val.isEmpty {
                    missingEntries.append("\(key)/\(lang)")
                }
            }
            let enPlaceholders = extractPlaceholders(values["en"] ?? "")
            for (lang, text) in values {
                if extractPlaceholders(text) != enPlaceholders {
                    mismatchedPlaceholders.append("\(key)/\(lang)")
                }
            }
        }

        #expect(missingEntries.isEmpty, "Missing translations: \(missingEntries)")
        #expect(mismatchedPlaceholders.isEmpty, "Mismatched placeholders: \(mismatchedPlaceholders)")
    }

    @Test @MainActor func lockedVibrationStepIntervalDefaultsToEveryStepAndSupportsNthStep() {
        #expect(TasbihLockCounter.defaultLockedVibrationStepInterval == 1)

        // Standard (1): jeder positive Zählschritt vibriert
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 1) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 2) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 33) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 0) == false)

        // Jeder N-te Schritt (z. B. N = 5 oder N = 33)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 4, stepInterval: 5) == false)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 5, stepInterval: 5) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 10, stepInterval: 5) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 33, stepInterval: 33) == true)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 34, stepInterval: 33) == false)
        #expect(TasbihLockCounter.shouldTriggerLockedVibration(forCount: 5, stepInterval: 0) == false)
    }

    @Test @MainActor func adhkarAudioStopsOnBackgroundPreservingBuild23Behavior() {
        let player = AdhkarAudioPlayer()
        player.playReciterPreview(reciter: "iapetus")
        #expect(player.isPlayingPreview == true)

        // Beim Verlassen der App muss Adhkar-Audio wie in Build 23 sofort stoppen (trotz UIBackgroundModes = ["audio"])
        player.handleEnteredBackground()
        #expect(player.isPlayingPreview == false)
        #expect(player.isPlaying == false)
        #expect(player.activeItemId == nil)
    }

    @Test @MainActor func beadClickPreSchedulesRealClicksSampleAccuratelyRefillsAndDiscardsImmediately() async throws {
        let player = TasbihBeadClickPlayer()
        defer { player.stopSession() }

        #expect((3...5).contains(TasbihBeadClickPlayer.defaultLookaheadClickCount))

        // 1. Sample-genaue Vorplanung von 5 echten Klicks bei langsamem Dhikr (Sayyidul Istighfar: 11.88 s) – ohne stilles Audio
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let slowInterval = 11.88
        player.startCadence(intervalSeconds: slowInterval, anchorDate: t0, now: t0)

        #expect(player.isSessionActive == true)
        #expect(player.isEngineRunning == true)
        #expect(player.isNodePlaying == true)
        #expect(player.attachedPlayerNodeCount == 1) // Ausschließlich clickNode, kein stiller Puffer
        #expect(player.pendingScheduledClicks.count == 5)

        if player.pendingScheduledClicks.count == 5 {
            let sr = player.pendingScheduledClicks[0].sampleRate
            #expect(sr > 0)
            for idx in 0..<5 {
                let step = idx + 1
                let expectedSample = AVAudioFramePosition(llround(Double(step) * slowInterval * sr))
                #expect(player.pendingScheduledClicks[idx].stepIndex == step)
                #expect(player.pendingScheduledClicks[idx].sampleTime == expectedSample)
            }
        }

        // 2. Tempo-Wechsel (z. B. auf 1.78 s): verwirft sofort alle alten 11.88-s-Klicks und plant 5 neue Klicks sample-genau ein
        let cancelsBeforeTempoChange = player.cancelCount
        let tTempoChange = t0.addingTimeInterval(3.0)
        let mediumInterval = 1.78
        player.rescheduleCadence(intervalSeconds: mediumInterval, anchorDate: tTempoChange, now: tTempoChange)

        #expect(player.cancelCount == cancelsBeforeTempoChange + 1)
        #expect(player.pendingScheduledClicks.count == 5)
        if player.pendingScheduledClicks.count == 5 {
            let sr = player.pendingScheduledClicks[0].sampleRate
            let expectedFirstSample = AVAudioFramePosition(llround(mediumInterval * sr))
            #expect(player.pendingScheduledClicks[0].stepIndex == 1)
            #expect(player.pendingScheduledClicks[0].sampleTime == expectedFirstSample)
        }

        // 3. Grenze stopAtDate (z. B. Maghrib / 30-Min-Ende in 4.0 s bei 1.78 s Intervall -> nur Schritte 1 und 2 bei 1.78 s & 3.56 s)
        player.rescheduleCadence(
            intervalSeconds: mediumInterval,
            anchorDate: tTempoChange,
            stopAtDate: tTempoChange.addingTimeInterval(4.0),
            now: tTempoChange
        )
        #expect(player.pendingScheduledClicks.map(\.stepIndex) == [1, 2])

        // 4. Laufendes Nachplanen im Echtzeit-Lauf der AVAudioEngine + sofortiges Verwerfen beim Verlassen & Stoppen
        let fastStart = Date()
        player.startCadence(intervalSeconds: 0.08, anchorDate: fastStart, lookaheadCount: 4, now: fastStart)
        #expect(player.pendingScheduledClicks.count == 4)

        try await Task.sleep(nanoseconds: 230_000_000)
        // Mindestens 1–2 Klicks wurden echt abgespielt und die Warteschlange automatisch wieder auf 4 aufgefüllt
        #expect(player.clickPlayCount >= 1)
        #expect(player.pendingScheduledClicks.count == 4)
        if let firstPending = player.pendingScheduledClicks.first {
            #expect(firstPending.stepIndex >= 2)
        }

        // Verlassen -> sofortiges Verwerfen aller vorgeplanten Klicks (kein Nachklingen!)
        player.cancelScheduledClicks()
        #expect(player.pendingScheduledClicks.isEmpty == true)
        let countAfterCancel = player.clickPlayCount
        try await Task.sleep(nanoseconds: 180_000_000)
        #expect(player.clickPlayCount == countAfterCancel)

        // Stoppen -> Engine & Session komplett aus
        player.stopSession()
        #expect(player.isSessionActive == false)
        #expect(player.isEngineRunning == false)
        #expect(player.pendingScheduledClicks.isEmpty == true)

        // 5. Option 2 bleibt als Rückfall für langsame Dhikrs intakt
        let fallbackCatchUp = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: t0,
                unlockDate: t0.addingTimeInterval(120),
                startCount: 5,
                tempoPerMinute: 60.0 / slowInterval,
                dailyGoal: 1_000
            )
        )
        #expect(fallbackCatchUp.creditedToCurrentDay == 10)
        #expect(fallbackCatchUp.finalCurrentDayCount == 15)
    }

    // MARK: - Tasbih-Sitzungs-Protokoll & Minus-Korrektur Tests

    @Test @MainActor func minus100PercentDeductsOnlyLastSession() {
        let record = DailyRecord()
        let todayStr = record.dateString
        let target = "type_istighfar"
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Sitzung 1: +120, Sitzung 2: +50 -> Tageswert = 170
        record.appendCompletedTasbihSession(
            id: "s1",
            targetIdentifier: target,
            countedAmount: 120,
            fieldCountBeforeAddition: 0,
            startDate: t0,
            endDate: t0.addingTimeInterval(60)
        )
        record.istighfarCount = 120

        record.appendCompletedTasbihSession(
            id: "s2",
            targetIdentifier: target,
            countedAmount: 50,
            fieldCountBeforeAddition: 120,
            startDate: t0.addingTimeInterval(120),
            endDate: t0.addingTimeInterval(180)
        )
        record.istighfarCount = 170

        let res = record.applyTasbihMinusDiscount(
            percent: 100,
            targetIdentifier: target,
            currentIslamicDateString: todayStr
        )
        #expect(res?.sessionId == "s2")
        #expect(res?.deductedAmount == 50)
        #expect(res?.remainingInSession == 0)
        #expect(record.istighfarCount == 120)
        #expect(record.tasbihSession(withId: "s1")?.remainingAmount == 120)
        #expect(record.tasbihSession(withId: "s2")?.remainingAmount == 0)
    }

    @Test @MainActor func minusSkipsZeroOrOneRemainingSessionAndTargetsPreviousSession() {
        let record = DailyRecord()
        let todayStr = record.dateString
        let target = "type_istighfar"
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // S1: 80 verbleibend, S2: 1 verbleibend (gezählt 5, abgezogen 4), S3: 0 verbleibend (gezählt 20, abgezogen 20), S4: 1 gezählt
        record.setTasbihSessions([
            TasbihSessionEntry(id: "s1", targetIdentifier: target, startDate: t0, endDate: t0, countedAmount: 80, deductedAmount: 0),
            TasbihSessionEntry(id: "s2", targetIdentifier: target, startDate: t0, endDate: t0, countedAmount: 5, deductedAmount: 4),
            TasbihSessionEntry(id: "s3", targetIdentifier: target, startDate: t0, endDate: t0, countedAmount: 20, deductedAmount: 20),
            TasbihSessionEntry(id: "s4", targetIdentifier: target, startDate: t0, endDate: t0, countedAmount: 1, deductedAmount: 0)
        ])
        record.istighfarCount = 82

        // S4 (1), S3 (0) und S2 (1) müssen übersprungen werden -> S1 (80) wird getroffen
        let res = record.applyTasbihMinusDiscount(
            percent: 50,
            targetIdentifier: target,
            currentIslamicDateString: todayStr
        )
        #expect(res?.sessionId == "s1")
        #expect(res?.deductedAmount == 40)
        #expect(record.istighfarCount == 42)
        #expect(record.tasbihSession(withId: "s2")?.remainingAmount == 1)
        #expect(record.tasbihSession(withId: "s4")?.remainingAmount == 1)

        // Sind alle Sitzungen bei <= 1, darf nichts abgezogen werden
        _ = record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: target, currentIslamicDateString: todayStr)
        #expect(record.istighfarCount == 2)
        let noneLeft = record.applyTasbihMinusDiscount(
            percent: 10,
            targetIdentifier: target,
            currentIslamicDateString: todayStr
        )
        #expect(noneLeft == nil)
        #expect(record.istighfarCount == 2)
    }

    @Test @MainActor func multipleMinusStepsWorkBackwardsSessionBySession() {
        let record = DailyRecord()
        let todayStr = record.dateString
        let target = "type_salawat"
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        record.appendCompletedTasbihSession(id: "s1", targetIdentifier: target, countedAmount: 100, fieldCountBeforeAddition: 0, startDate: t0, endDate: t0)
        record.salawatCount = 100
        record.appendCompletedTasbihSession(id: "s2", targetIdentifier: target, countedAmount: 20, fieldCountBeforeAddition: 100, startDate: t0, endDate: t0)
        record.salawatCount = 120

        // 1. -50 % auf S2 (20 -> -10, Rest 10, Gesamt 110)
        let r1 = record.applyTasbihMinusDiscount(percent: 50, targetIdentifier: target, currentIslamicDateString: todayStr)
        #expect(r1?.sessionId == "s2")
        #expect(r1?.deductedAmount == 10)
        #expect(record.salawatCount == 110)

        // 2. -100 % auf S2 (Rest 10 -> -10, Rest 0, Gesamt 100)
        let r2 = record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: target, currentIslamicDateString: todayStr)
        #expect(r2?.sessionId == "s2")
        #expect(r2?.deductedAmount == 10)
        #expect(record.salawatCount == 100)

        // 3. -30 % geht rückwärts weiter auf S1 (100 -> -30, Rest 70, Gesamt 70)
        let r3 = record.applyTasbihMinusDiscount(percent: 30, targetIdentifier: target, currentIslamicDateString: todayStr)
        #expect(r3?.sessionId == "s1")
        #expect(r3?.deductedAmount == 30)
        #expect(record.salawatCount == 70)

        // 4. -100 % auf S1 (Rest 70 -> -70, Rest 0, Gesamt 0)
        let r4 = record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: target, currentIslamicDateString: todayStr)
        #expect(r4?.sessionId == "s1")
        #expect(r4?.deductedAmount == 70)
        #expect(record.salawatCount == 0)

        // 5. Kein weiteres Minus mehr möglich
        #expect(record.eligibleTasbihSessionForMinus(targetIdentifier: target, currentIslamicDateString: todayStr) == nil)
        #expect(record.applyTasbihMinusDiscount(percent: 10, targetIdentifier: target, currentIslamicDateString: todayStr) == nil)
    }

    @Test @MainActor func minusPercentageRoundingAndMinimumOne() {
        // Auf ganze Zahl gerundet, mindestens 1 (und für remaining <= 1 gesperrt -> 0)
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 25, percent: 10) == 3)  // 2.5 -> 3
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 24, percent: 10) == 2)  // 2.4 -> 2
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 15, percent: 30) == 5)  // 4.5 -> 5
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 3, percent: 10) == 1)   // 0.3 -> min 1
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 2, percent: 10) == 1)   // 0.2 -> min 1 (Rest wird 1)
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 2, percent: 100) == 2)  // 100 % von 2 -> 2 (Rest wird 0)
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 1, percent: 100) == 0)  // 1 wird übersprungen
        #expect(TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: 0, percent: 50) == 0)
    }

    @Test @MainActor func minusLeavesOtherDhikrsAdhkarCreditsAndOtherLockSessionsUntouched() {
        let record = DailyRecord()
        let todayStr = record.dateString
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Adhkar-Gutschriften (Morgen-Adhkar) -> sind KEINE Sitzungen und dürfen durch Minus nicht abgezogen werden
        record.markAllAdhkarCompleted(type: .morning)
        let adhkarIstighfar = record.istighfarCount
        #expect(adhkarIstighfar > 0)
        #expect(record.eligibleTasbihSessionForMinus(targetIdentifier: "type_istighfar", currentIslamicDateString: todayStr) == nil)
        #expect(record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: "type_istighfar", currentIslamicDateString: todayStr) == nil)
        #expect(record.istighfarCount == adhkarIstighfar)

        // Verschiedene Dhikrs anlegen: Salawat (60), Custom (40), SubhanAllah (90 + 30)
        record.appendCompletedTasbihSession(id: "sal1", targetIdentifier: "type_salawat", countedAmount: 60, fieldCountBeforeAddition: record.salawatCount, startDate: t0, endDate: t0)
        record.salawatCount += 60
        let expectedSalawat = record.salawatCount

        record.appendCompletedTasbihSession(id: "cust1", targetIdentifier: "custom_abc", countedAmount: 40, fieldCountBeforeAddition: 0, startDate: t0, endDate: t0)
        record.setCustomTasbihCount(for: "custom_abc", count: 40)

        record.appendCompletedTasbihSession(id: "sub1", targetIdentifier: "type_subhanAllah", countedAmount: 90, fieldCountBeforeAddition: record.subhanAllahCount, startDate: t0, endDate: t0)
        record.subhanAllahCount += 90
        record.appendCompletedTasbihSession(id: "sub_lock", targetIdentifier: "type_subhanAllah", countedAmount: 30, fieldCountBeforeAddition: record.subhanAllahCount, startDate: t0, endDate: t0)
        record.subhanAllahCount += 30

        // Sperr-Korrekturdialog (specificSessionId = "sub_lock") wirkt ausschließlich auf diese eine Sitzung
        let lockRes = record.applyTasbihMinusDiscount(
            percent: 100,
            targetIdentifier: "type_subhanAllah",
            specificSessionId: "sub_lock",
            currentIslamicDateString: todayStr
        )
        #expect(lockRes?.deductedAmount == 30)
        // Zweiter Aufruf mit derselben specificSessionId darf NICHT auf "sub1" übergreifen!
        #expect(
            record.applyTasbihMinusDiscount(
                percent: 50,
                targetIdentifier: "type_subhanAllah",
                specificSessionId: "sub_lock",
                currentIslamicDateString: todayStr
            ) == nil
        )
        #expect(record.tasbihSession(withId: "sub1")?.remainingAmount == 90)

        // Andere Dhikrs (Salawat, Custom, Adhkar-Istighfar, Alhamdulillah) bleiben 100 % unberührt
        #expect(record.salawatCount == expectedSalawat)
        #expect(record.getCustomTasbihCount(for: "custom_abc") == 40)
        #expect(record.istighfarCount == adhkarIstighfar)
    }

    @Test @MainActor func minusNeverModifiesPreviousIslamicDays() {
        let yesterdayDate = Date(timeIntervalSince1970: 1_700_000_000)
        let todayDate = yesterdayDate.addingTimeInterval(86_400)

        let yesterdayRecord = DailyRecord(date: yesterdayDate)
        yesterdayRecord.dateString = "2026-11-27"
        yesterdayRecord.appendCompletedTasbihSession(
            id: "y1",
            targetIdentifier: "type_istighfar",
            countedAmount: 200,
            fieldCountBeforeAddition: 0,
            startDate: yesterdayDate,
            endDate: yesterdayDate
        )
        yesterdayRecord.istighfarCount = 200

        let todayRecord = DailyRecord(date: todayDate)
        todayRecord.dateString = "2026-11-28"
        todayRecord.appendCompletedTasbihSession(
            id: "t1",
            targetIdentifier: "type_istighfar",
            countedAmount: 30,
            fieldCountBeforeAddition: 0,
            startDate: todayDate,
            endDate: todayDate
        )
        todayRecord.istighfarCount = 30

        // Versuch, auf dem Vortag abzuziehen -> strikt blockiert
        #expect(yesterdayRecord.eligibleTasbihSessionForMinus(targetIdentifier: "type_istighfar", currentIslamicDateString: "2026-11-28") == nil)
        let blocked = yesterdayRecord.applyTasbihMinusDiscount(
            percent: 100,
            targetIdentifier: "type_istighfar",
            currentIslamicDateString: "2026-11-28"
        )
        #expect(blocked == nil)
        #expect(yesterdayRecord.istighfarCount == 200)
        #expect(yesterdayRecord.tasbihSession(withId: "y1")?.remainingAmount == 200)

        // Heute komplett abziehen -> Vortag bleibt ebenfalls unberührt
        _ = todayRecord.applyTasbihMinusDiscount(percent: 100, targetIdentifier: "type_istighfar", currentIslamicDateString: "2026-11-28")
        #expect(todayRecord.istighfarCount == 0)
        #expect(yesterdayRecord.istighfarCount == 200)
    }

    @Test @MainActor func migrationOfLegacyDataAndUpdateDayUnloggedCountComesAfterNewSessions() throws {
        // 1. Echte On-Disk-SQLite-Migration prüfen: bestehende SQLite-Tabelle OHNE ZTASBIHSESSIONSJSON-Spalte öffnen
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ImanTrackMigrationTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("LegacyStore.sqlite")
        do {
            let v1Schema = Schema(versionedSchema: LegacyPreSessionsSchemaV1.self)
            let v1Config = ModelConfiguration(schema: v1Schema, url: storeURL)
            let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Config])
            let v1Ctx = v1Container.mainContext
            let legacyRecord = LegacyPreSessionsSchemaV1.DailyRecord(
                dateString: "2026-11-28",
                date: Date(timeIntervalSince1970: 1_700_000_000),
                istighfarCount: 300,
                salawatCount: 150,
                quranPagesRead: 7
            )
            v1Ctx.insert(legacyRecord)
            try v1Ctx.save()
        }

        // Erneut öffnen und prüfen: kein Datenverlust + Update-Tag-Reihenfolge (erst neue Sitzungen, danach die alte 300er-Zählung)
        let v2Schema = Schema([DailyRecord.self])
        let reopenConfig = ModelConfiguration(schema: v2Schema, url: storeURL)
        let reopenedContainer = try ModelContainer(for: v2Schema, configurations: [reopenConfig])
        let reopenedCtx = reopenedContainer.mainContext
        let fetched = try reopenedCtx.fetch(FetchDescriptor<DailyRecord>())
        #expect(fetched.count == 1)

        let record = try #require(fetched.first)
        #expect(record.istighfarCount == 300)
        #expect(record.salawatCount == 150)
        #expect(record.quranPagesRead == 7)
        #expect(record.tasbihSessionsJSON == "[]")

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        // Zwei neue Sitzungen am Update-Tag nach dem Update: +40 und +20 -> Tagesgesamtwert = 360
        record.appendCompletedTasbihSession(
            id: "new1",
            targetIdentifier: "type_istighfar",
            countedAmount: 40,
            fieldCountBeforeAddition: 300,
            startDate: t0,
            endDate: t0.addingTimeInterval(30)
        )
        record.istighfarCount = 340

        record.appendCompletedTasbihSession(
            id: "new2",
            targetIdentifier: "type_istighfar",
            countedAmount: 20,
            fieldCountBeforeAddition: 340,
            startDate: t0.addingTimeInterval(60),
            endDate: t0.addingTimeInterval(90)
        )
        record.istighfarCount = 360

        // 1. Minus -100 % trifft zuerst die neueste Sitzung (new2: 20) -> 340
        let m1 = record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: "type_istighfar", currentIslamicDateString: "2026-11-28")
        #expect(m1?.sessionId == "new2")
        #expect(m1?.deductedAmount == 20)
        #expect(record.istighfarCount == 340)

        // 2. Minus -100 % trifft als Nächstes new1 (40) -> 300
        let m2 = record.applyTasbihMinusDiscount(percent: 100, targetIdentifier: "type_istighfar", currentIslamicDateString: "2026-11-28")
        #expect(m2?.sessionId == "new1")
        #expect(m2?.deductedAmount == 40)
        #expect(record.istighfarCount == 300)

        // 3. Erst NACH allen neuen Sitzungen kommt die bisherige nicht protokollierte Tageszählung (300) dran: -50 % -> -150 -> 150
        let m3 = record.applyTasbihMinusDiscount(percent: 50, targetIdentifier: "type_istighfar", currentIslamicDateString: "2026-11-28")
        #expect(m3?.sessionId == "legacy_type_istighfar")
        #expect(m3?.deductedAmount == 150)
        #expect(record.istighfarCount == 150)
    }

    @Test @MainActor func manualTapCountingGroups30TapsAndStartsNewSessionOn60sLeaveVariantSwitchOrMinus() {
        let record = DailyRecord()
        let todayStr = record.dateString
        let target = "type_istighfar"
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Vorherige Sitzung am selben Tag: +100
        record.appendCompletedTasbihSession(
            id: "earlier_100",
            targetIdentifier: target,
            countedAmount: 100,
            fieldCountBeforeAddition: 0,
            startDate: t0,
            endDate: t0
        )
        record.istighfarCount = 100

        // 1. Kernfall: 30 Antipp-Zählungen am Stück -> bilden EINE Sitzung; dann -100 % -> genau diese 30 weg
        var tracker = TasbihManualTapSessionTracker()
        var tapSessionId: String? = nil
        for step in 0..<30 {
            let sid = tracker.recordTap(
                on: record,
                targetIdentifier: target,
                variantScopeKey: "type_istighfar#0",
                at: t0.addingTimeInterval(Double(step) * 0.8)
            )
            if step == 0 {
                tapSessionId = sid
            } else {
                #expect(sid == tapSessionId)
            }
        }

        #expect(record.istighfarCount == 130)
        #expect(record.getTasbihSessions().count == 2)
        #expect(record.tasbihSession(withId: tapSessionId ?? "")?.countedAmount == 30)

        let minusRes = record.applyTasbihMinusDiscount(
            percent: 100,
            targetIdentifier: target,
            currentIslamicDateString: todayStr
        )
        tracker.reset() // wie saveSession()
        #expect(minusRes?.sessionId == tapSessionId)
        #expect(minusRes?.deductedAmount == 30)
        #expect(record.istighfarCount == 100) // Vorherige 100 bleiben exakt erhalten!

        // 2. Nach angewendetem Minus beginnt beim nächsten Tippen eine neue Sitzung
        let afterMinusTime = t0.addingTimeInterval(30)
        let postMinusId = tracker.recordTap(on: record, targetIdentifier: target, variantScopeKey: "type_istighfar#0", at: afterMinusTime)
        _ = tracker.recordTap(on: record, targetIdentifier: target, variantScopeKey: "type_istighfar#0", at: afterMinusTime.addingTimeInterval(1))
        #expect(postMinusId != tapSessionId)
        #expect(record.tasbihSession(withId: postMinusId ?? "")?.countedAmount == 2)

        // 3. Nach < 60 s (59.9 s) gleiche Sitzung, ab >= 60.0 s neue Sitzung
        let stillSameId = tracker.recordTap(
            on: record,
            targetIdentifier: target,
            variantScopeKey: "type_istighfar#0",
            at: afterMinusTime.addingTimeInterval(1.0 + 59.9)
        )
        #expect(stillSameId == postMinusId)
        #expect(record.tasbihSession(withId: postMinusId ?? "")?.countedAmount == 3)

        let after60sTime = afterMinusTime.addingTimeInterval(1.0 + 59.9 + 60.0)
        let afterTimeoutId = tracker.recordTap(
            on: record,
            targetIdentifier: target,
            variantScopeKey: "type_istighfar#0",
            at: after60sTime
        )
        #expect(afterTimeoutId != postMinusId)

        // 4. Varianten-Wechsel (#0 -> #4) startet neue Sitzung
        let afterVariantSwitchId = tracker.recordTap(
            on: record,
            targetIdentifier: target,
            variantScopeKey: "type_istighfar#4",
            at: after60sTime.addingTimeInterval(2)
        )
        #expect(afterVariantSwitchId != afterTimeoutId)

        // 5. Ansicht verlassen (reset) startet neue Sitzung
        tracker.reset()
        let afterLeaveViewId = tracker.recordTap(
            on: record,
            targetIdentifier: target,
            variantScopeKey: "type_istighfar#4",
            at: after60sTime.addingTimeInterval(4)
        )
        #expect(afterLeaveViewId != afterVariantSwitchId)
    }

    @Test("Adhkar-Auto-Counter nutzt exakt einen einheitlichen Faktor und legt das +25%-Mittel auf den Hasen")
    func adhkarAutoCountIntervalUsesOriginalBaseValuesAndSingleFactor() {
        var morningKursi = morgenAdhkar[0]     // Ayat al-Kursi (236 gesprochene Zeichen)
        var laIlaha = morgenAdhkar[19]         // La ilaha illallah (74 gesprochene Zeichen)
        var salawat = morgenAdhkar[24]         // Salawat (28 gesprochene Zeichen)
        var sleepProtective = schlafAdhkar[0]  // 3 Schutzsuren (341 gesprochene Zeichen)
        var sleepTasbih = schlafAdhkar[7]      // Schlaf-Tasbih (32 gesprochene Zeichen)

        // 1. Alle Adhkar nutzen denselben einzigen Faktor (0.0806 s/Zeichen) – keine Sonderfaktoren bei La ilaha illallah oder Salawat
        let charFactor = AdhkarItem.secondsPerArabicCharacter
        #expect(abs(morningKursi.uniformNormalInterval - (236.0 * charFactor)) < 0.01) // ~19.02s
        #expect(abs(laIlaha.uniformNormalInterval - (74.0 * charFactor)) < 0.01)       // ~5.96s (vorher 11.08s!)
        #expect(abs(salawat.uniformNormalInterval - (28.0 * charFactor)) < 0.01)       // ~2.26s (vorher 1.75s!)
        #expect(abs(sleepProtective.uniformNormalInterval - (341.0 * charFactor)) < 0.01)
        #expect(abs(sleepTasbih.uniformNormalInterval - (32.0 * charFactor)) < 0.01)

        // 2. Stufen-Zuordnung: Hase (2) bekommt das bisherige +25%-Mittel (0.80x), Mittel (1) = 1.00x, Schildkröte (0) = 1.20x
        morningKursi.customSpeedStep = 2 // 🐇 Hase
        #expect(abs(morningKursi.effectiveAutoCountInterval() - (morningKursi.uniformNormalInterval * 0.80)) < 0.01) // ~15.22s
        morningKursi.customSpeedStep = 1 // Mittel
        #expect(abs(morningKursi.effectiveAutoCountInterval() - morningKursi.uniformNormalInterval) < 0.01)          // ~19.02s
        morningKursi.customSpeedStep = 0 // 🐢 Schildkröte
        #expect(abs(morningKursi.effectiveAutoCountInterval() - (morningKursi.uniformNormalInterval * 1.20)) < 0.01) // ~22.83s

        // Gleiches Verhältnis gilt identisch für La ilaha illallah und Salawat
        laIlaha.customSpeedStep = 1
        salawat.customSpeedStep = 1
        let ratioPerChar = (laIlaha.effectiveAutoCountInterval() / 74.0) / (salawat.effectiveAutoCountInterval() / 28.0)
        #expect(abs(ratioPerChar - 1.0) < 0.0001)
    }
}

/// Vorheriges Datenbankschema OHNE `tasbihSessionsJSON` zur echten On-Disk-SQLite-Migrationsprüfung.
private enum LegacyPreSessionsSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [DailyRecord.self] }

    @Model
    final class DailyRecord {
        @Attribute(.unique) var dateString: String
        var date: Date
        var isFajrPrayed: Bool = false
        var fajrPrayerStatus: String = "none"
        var quranPagesRead: Int = 0
        var quranVersesRead: Int = 0
        var morgenAdhkarDone: Bool = false
        var morgenAdhkarTime: Date? = nil
        var abendAdhkarDone: Bool = false
        var abendAdhkarTime: Date? = nil
        var schlafAdhkarDone: Bool = false
        var schlafAdhkarTime: Date? = nil
        var surahAlKahfDone: Bool = false
        var surahAlKahfTime: Date? = nil
        var surahBaqarahDone: Bool = false
        var surahBaqarahTime: Date? = nil
        var surahBaqarahProgress: Int = 0
        var istighfarCount: Int = 0
        var istighfarMediumCount: Int = 0
        var istighfarSayyidCount: Int = 0
        var salawatCount: Int = 0
        var salawatCombinedCount: Int = 0
        var salawatIbrahimiyahCount: Int = 0
        var subhanAllahCount: Int = 0
        var alhamdulillahCount: Int = 0
        var allahuAkbarCount: Int = 0
        var laIlahaIllallahCount: Int = 0
        var adhkarProgressJSON: String = "{}"
        var customTasbihCountsJSON: String = "{}"
        var adhkarSnapshotsJSON: String = "{}"

        init(
            dateString: String,
            date: Date,
            istighfarCount: Int,
            salawatCount: Int,
            quranPagesRead: Int
        ) {
            self.dateString = dateString
            self.date = date
            self.istighfarCount = istighfarCount
            self.salawatCount = salawatCount
            self.quranPagesRead = quranPagesRead
        }
    }
}
