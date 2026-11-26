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

    @Test func boundaryA_stopsAtDailyGoalWhenStartedBelowGoal() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let unlock = start.addingTimeInterval(2 * 60) // 120 mögliche Ticks bei 60 BPM

        // Start bei 80 / 100 -> darf nicht über 100 hinauszählen und stoppt beim Ziel
        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 80,
                tempoPerMinute: 60.0,
                dailyGoal: 100,
                stopsAtDailyGoal: true
            )
        )

        #expect(result.creditedToCurrentDay == 20)
        #expect(result.finalCurrentDayCount == 100)
        #expect(result.reachedDailyGoal == true)
        #expect(result.shouldStopCounter == true)

        // Wenn bereits oberhalb des Tagesziels gestartet wurde (z. B. 110 / 100), zählt die Session normal weiter
        let aboveGoalResult = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: start,
                unlockDate: unlock,
                startCount: 110,
                tempoPerMinute: 60.0,
                dailyGoal: 100,
                stopsAtDailyGoal: true
            )
        )

        #expect(aboveGoalResult.creditedToCurrentDay == 120)
        #expect(aboveGoalResult.finalCurrentDayCount == 230)
        #expect(aboveGoalResult.reachedDailyGoal == false)
        #expect(aboveGoalResult.shouldStopCounter == false)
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
}
