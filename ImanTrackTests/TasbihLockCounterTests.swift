import Testing
import Foundation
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
        let unlock = start.addingTimeInterval(2 * 60) // 2 Minuten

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
        let unlock = start.addingTimeInterval(2 * 60) // +120 Ticks bei 60 BPM

        // Standardverhalten (stopsAtDailyGoal == false): zählt über 100 hinaus bis 200 weiter, meldet aber reachedDailyGoal = true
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

        // Optionales Verhalten (stopsAtDailyGoal == true): kappt und stoppt exakt beim Ziel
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
        let unlock = start.addingTimeInterval(45 * 60) // 45 Minuten gesperrt (> 30 Min)

        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 0,
                tempoPerMinute: 60.0,
                dailyGoal: 5_000
            )
        )

        // Höchstens 30 Minuten (1.800s -> 1.800 Dhikr bei 60 BPM) gutgeschrieben und Counter gestoppt
        #expect(result.effectiveCountedSeconds == 1_800)
        #expect(result.creditedToCurrentDay == 1_800)
        #expect(result.finalCurrentDayCount == 1_800)
        #expect(result.reachedMaxLockDuration == true)
        #expect(result.shouldStopCounter == true)
        #expect(result.shouldShowConfirmationDialog == true)
    }

    @Test func boundaryC_maghribTransitionCreditsOnlyPreMaghribToPreviousDayAndStops() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let maghrib = start.addingTimeInterval(4 * 60) // Maghrib nach 4 Minuten (240s)
        let unlock = start.addingTimeInterval(10 * 60) // Entsperrt nach 10 Minuten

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

        // Exakt 5 Minuten (300s) -> noch kein Dialog ("länger als 5 Minuten")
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

        // 6 Minuten (360s) -> Bestätigungsdialog mit gutgeschriebenem Wert anzeigen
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
        let stoppedOnLockScreen = start.addingTimeInterval(90) // Nach 90s auf dem Sperrbildschirm gestoppt
        let unlockLater = start.addingTimeInterval(600) // Erst nach 10 Min entsperrt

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

    @Test @MainActor func liveActivityContentStateComputesGoalDatesTempoAndLocalizedTexts() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Vor Erreichen des Tagesziels: 40 / 240 bei 60 Dhikr/Min -> noch 200s (3:20) bis Ziel
        let stateDe = TasbihLiveActivityManager.makeContentState(
            now: now,
            sessionStart: now,
            dhikrTitle: L10n.tr("tasbih_type_alhamdulillah", "de-DE"),
            currentCount: 40,
            exactProgressCount: 40.0,
            goalCount: 240,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: nil,
            language: "de-DE"
        )

        #expect(stateDe.dhikrTitle == "Vier edle Worte")
        #expect(stateDe.formattedCount == "40")
        #expect(stateDe.formattedTempoRate == "+60/Min")
        #expect(stateDe.goalInPrefix == "Ziel in")
        #expect(stateDe.goalReachedTitle == "Ziel erreicht")
        #expect(stateDe.isGoalReached == false)
        #expect(abs(stateDe.progressStartDate.timeIntervalSince(now.addingTimeInterval(-40))) < 0.001)
        #expect(abs(stateDe.estimatedGoalDate.timeIntervalSince(now.addingTimeInterval(200))) < 0.001)
        // Auto-Stopp bleibt bei 30 Min (1.800s), nicht beim Tagesziel (200s)
        #expect(abs(stateDe.autoStopDate.timeIntervalSince(now.addingTimeInterval(1_800))) < 0.001)

        // Nach Erreichen des Tagesziels (z. B. 108 / 100) + Maghrib-Grenze in 10 Min
        let maghribIn10Min = now.addingTimeInterval(600)
        let reachedState = TasbihLiveActivityManager.makeContentState(
            now: now,
            sessionStart: now.addingTimeInterval(-108),
            dhikrTitle: L10n.tr("tasbih_type_istighfar", "de"),
            currentCount: 108,
            goalCount: 100,
            tempoPerMinute: 60.0,
            maxBackgroundDuration: 30 * 60,
            maghribDate: maghribIn10Min,
            language: "de"
        )

        #expect(reachedState.formattedCount == "108")
        #expect(reachedState.formattedTempoRate == "+60/Min")
        #expect(reachedState.isGoalReached == true)
        #expect(abs(reachedState.autoStopDate.timeIntervalSince(maghribIn10Min)) < 0.001)
    }

    @Test @MainActor func liveActivityDismissSuppressionResetsOnlyOnNewOrEndedSession() async {
        let manager = TasbihLiveActivityManager()
        #expect(manager.isDismissedForCurrentSession == false)

        manager.markDismissedByUser()
        #expect(manager.isDismissedForCurrentSession == true)

        await manager.endSessionAsync()
        #expect(manager.isDismissedForCurrentSession == false)
    }
}
