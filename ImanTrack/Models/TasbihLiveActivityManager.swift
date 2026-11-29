import Foundation
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
#endif
import AppIntents

public struct TasbihLiveActivityIntervals: Equatable, Sendable {
    public let progressInterval: ClosedRange<Date>
    public let countdownInterval: ClosedRange<Date>
    public let sessionElapsedInterval: ClosedRange<Date>

    public nonisolated init(
        progressInterval: ClosedRange<Date>,
        countdownInterval: ClosedRange<Date>,
        sessionElapsedInterval: ClosedRange<Date>
    ) {
        self.progressInterval = progressInterval
        self.countdownInterval = countdownInterval
        self.sessionElapsedInterval = sessionElapsedInterval
    }
}

public struct TasbihActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var stateSequence: Int
        public var stateCreatedAt: Date
        public var dhikrTitle: String
        public var currentCount: Int
        public var goalCount: Int
        public var tempoPerMinute: Int
        public var formattedCount: String
        public var formattedTempoRate: String
        public var formattedStartSummary: String
        public var goalInPrefix: String
        public var goalReachedTitle: String
        public var isGoalReached: Bool
        public var isLiveCountingActive: Bool
        public var sessionStartDate: Date
        public var sessionTimerEndDate: Date
        public var progressStartDate: Date
        public var countdownStartDate: Date
        public var estimatedGoalDate: Date
        public var autoStopDate: Date
        public var intervalSeconds: Double
        
        public init(
            stateSequence: Int,
            stateCreatedAt: Date,
            dhikrTitle: String,
            currentCount: Int,
            goalCount: Int,
            tempoPerMinute: Int,
            formattedCount: String,
            formattedTempoRate: String,
            formattedStartSummary: String,
            goalInPrefix: String,
            goalReachedTitle: String,
            isGoalReached: Bool,
            isLiveCountingActive: Bool = false,
            sessionStartDate: Date,
            sessionTimerEndDate: Date,
            progressStartDate: Date,
            countdownStartDate: Date,
            estimatedGoalDate: Date,
            autoStopDate: Date,
            intervalSeconds: Double
        ) {
            self.stateSequence = stateSequence
            self.stateCreatedAt = stateCreatedAt
            self.dhikrTitle = dhikrTitle
            self.currentCount = currentCount
            self.goalCount = goalCount
            self.tempoPerMinute = tempoPerMinute
            self.formattedCount = formattedCount
            self.formattedTempoRate = formattedTempoRate
            self.formattedStartSummary = formattedStartSummary
            self.goalInPrefix = goalInPrefix
            self.goalReachedTitle = goalReachedTitle
            self.isGoalReached = isGoalReached
            self.isLiveCountingActive = isLiveCountingActive
            self.sessionStartDate = sessionStartDate
            self.sessionTimerEndDate = sessionTimerEndDate
            self.progressStartDate = progressStartDate
            self.countdownStartDate = countdownStartDate
            self.estimatedGoalDate = estimatedGoalDate
            self.autoStopDate = autoStopDate
            self.intervalSeconds = intervalSeconds
        }

        /// Berechnet alle Zeitbereiche ausschließlich aus den festen Zeitpunkten im ContentState/Attributes (ohne Date()/.now).
        public nonisolated func resolvedIntervals(attributesSessionStart: Date? = nil) -> TasbihLiveActivityIntervals {
            let fixedSessionStart = attributesSessionStart ?? sessionStartDate
            let fixedSessionEnd = max(fixedSessionStart.addingTimeInterval(1.0), sessionTimerEndDate)
            let fixedProgressEnd = max(progressStartDate.addingTimeInterval(1.0), estimatedGoalDate)
            let fixedCountdownEnd = max(countdownStartDate.addingTimeInterval(1.0), estimatedGoalDate)
            return TasbihLiveActivityIntervals(
                progressInterval: progressStartDate...fixedProgressEnd,
                countdownInterval: countdownStartDate...fixedCountdownEnd,
                sessionElapsedInterval: fixedSessionStart...fixedSessionEnd
            )
        }
    }
    
    public var dhikrTitle: String
    public var stopButtonTitle: String
    public var sessionStartDate: Date
    public var sessionTimerEndDate: Date
    
    public init(
        dhikrTitle: String,
        stopButtonTitle: String,
        sessionStartDate: Date,
        sessionTimerEndDate: Date
    ) {
        self.dhikrTitle = dhikrTitle
        self.stopButtonTitle = stopButtonTitle
        self.sessionStartDate = sessionStartDate
        self.sessionTimerEndDate = sessionTimerEndDate
    }
}

public struct StopTasbihLiveActivityIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Stopp"
    public static var description = IntentDescription("Stoppt den laufenden Tasbih-Auto-Zähler.")
    public static var openAppWhenRun: Bool = false
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult {
        let now = Date()
        TasbihBeadClickPlayer.shared.stopSession()
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "tasbih_bg_active") {
            defaults.set(now.timeIntervalSince1970, forKey: "tasbih_bg_stopped_at")
        }
        NotificationCenter.default.post(
            name: Notification.Name("TasbihLiveActivityStopRequested"),
            object: nil,
            userInfo: ["stoppedAt": now]
        )
        #if canImport(ActivityKit) && os(iOS)
        for activity in Activity<TasbihActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
        return .result()
    }
}

@MainActor
final class TasbihLiveActivityManager {
    static let shared = TasbihLiveActivityManager()
    
    private(set) var sessionStartDate: Date? = nil
    /// Wird gesetzt, sobald der Nutzer die Live Activity auf dem Sperrbildschirm wegwischt (.dismissed).
    /// Unterdrückt nur das erneute Erzeugen/Aktualisieren der Anzeige in der laufenden Session – die Zählung läuft unverändert weiter.
    private(set) var isDismissedForCurrentSession: Bool = false
    private var nextStateSequence: Int = 0
    private var stateObservationTask: Task<Void, Never>? = nil
    private var pendingStartTask: Task<Void, Never>? = nil
    private var pendingUpdateTask: Task<Void, Never>? = nil
    
    init() {}
    
    nonisolated static func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }

    /// Verhindert, dass ein verspätet verarbeiteter älterer (oder identischer doppelter) ContentState angewendet wird.
    nonisolated static func shouldApplyUpdate(
        current: TasbihActivityAttributes.ContentState,
        candidate: TasbihActivityAttributes.ContentState
    ) -> Bool {
        if candidate.stateSequence != current.stateSequence {
            return candidate.stateSequence > current.stateSequence
        }
        return candidate.stateCreatedAt > current.stateCreatedAt
    }
    
    func startSession(
        anchorDate: Date,
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
        isLiveCountingActive: Bool = false,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        pendingStartTask?.cancel()
        pendingUpdateTask?.cancel()
        pendingUpdateTask = nil
        stateObservationTask?.cancel()
        stateObservationTask = nil
        isDismissedForCurrentSession = false
        
        nextStateSequence += 1
        let sequence = nextStateSequence
        self.sessionStartDate = anchorDate
        
        let state = Self.makeContentState(
            sequence: sequence,
            now: anchorDate,
            sessionStart: anchorDate,
            countdownStart: anchorDate,
            dhikrTitle: dhikrTitle,
            currentCount: currentCount,
            exactProgressCount: exactProgressCount,
            goalCount: goalCount,
            tempoPerMinute: tempoPerMinute,
            isLiveCountingActive: isLiveCountingActive,
            maxBackgroundDuration: maxBackgroundDuration,
            maghribDate: maghribDate,
            language: language
        )
        
        let attributes = TasbihActivityAttributes(
            dhikrTitle: dhikrTitle,
            stopButtonTitle: L10n.tr("tasbih_live_stop", language),
            sessionStartDate: state.sessionStartDate,
            sessionTimerEndDate: state.sessionTimerEndDate
        )
        
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        pendingStartTask = Task { @MainActor [weak self] in
            for existing in Activity<TasbihActivityAttributes>.activities {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
            guard !Task.isCancelled else { return }
            let content = ActivityContent(state: state, staleDate: state.autoStopDate)
            do {
                let activity = try Activity<TasbihActivityAttributes>.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
                self?.observeActivityDismissal(activity)
            } catch {
                #if DEBUG
                print("[TasbihLiveActivity] Failed to start Live Activity: \(error)")
                #endif
            }
        }
        #endif
    }
    
    func updateSession(
        anchorDate: Date,
        countdownAnchor: Date? = nil,
        intervalAnchorDate: Date? = nil,
        intervalAnchorExactCount: Double? = nil,
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
        isLiveCountingActive: Bool = false,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        guard !isDismissedForCurrentSession else { return }
        
        nextStateSequence += 1
        let sequence = nextStateSequence
        let sessStart = self.sessionStartDate ?? anchorDate
        
        // ContentState synchron mit den festen Anker-Zeitpunkten erzeugen (KEIN Date() im async Task!)
        let state = Self.makeContentState(
            sequence: sequence,
            now: anchorDate,
            sessionStart: sessStart,
            countdownStart: countdownAnchor ?? anchorDate,
            intervalAnchorDate: intervalAnchorDate,
            intervalAnchorExactCount: intervalAnchorExactCount,
            dhikrTitle: dhikrTitle,
            currentCount: currentCount,
            exactProgressCount: exactProgressCount,
            goalCount: goalCount,
            tempoPerMinute: tempoPerMinute,
            isLiveCountingActive: isLiveCountingActive,
            maxBackgroundDuration: maxBackgroundDuration,
            maghribDate: maghribDate,
            language: language
        )
        
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let startTask = pendingStartTask
        pendingUpdateTask?.cancel()
        
        pendingUpdateTask = Task { @MainActor [weak self] in
            await startTask?.value
            guard !Task.isCancelled, let self = self, !self.isDismissedForCurrentSession else { return }
            
            guard let active = Activity<TasbihActivityAttributes>.activities.first(where: {
                $0.activityState == .active || $0.activityState == .stale
            }) else {
                return
            }
            
            guard Self.shouldApplyUpdate(current: active.content.state, candidate: state) else {
                return
            }
            
            let content = ActivityContent(state: state, staleDate: state.autoStopDate)
            await active.update(content)
        }
        #endif
    }
    
    func markDismissedByUser() {
        isDismissedForCurrentSession = true
    }
    
    func endSession() {
        Task { @MainActor in
            await endSessionAsync()
        }
    }
    
    func endSessionAsync() async {
        pendingStartTask?.cancel()
        pendingStartTask = nil
        pendingUpdateTask?.cancel()
        pendingUpdateTask = nil
        stateObservationTask?.cancel()
        stateObservationTask = nil
        self.sessionStartDate = nil
        self.isDismissedForCurrentSession = false
        #if canImport(ActivityKit) && os(iOS)
        for activity in Activity<TasbihActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }
    
    #if canImport(ActivityKit) && os(iOS)
    private func observeActivityDismissal(_ activity: Activity<TasbihActivityAttributes>) {
        stateObservationTask?.cancel()
        stateObservationTask = Task { @MainActor [weak self] in
            for await activityState in activity.activityStateUpdates {
                guard !Task.isCancelled else { break }
                if activityState == .dismissed {
                    self?.markDismissedByUser()
                    break
                } else if activityState == .ended {
                    break
                }
            }
        }
    }
    #endif
    
    static func makeContentState(
        sequence: Int = 1,
        now: Date,
        sessionStart: Date,
        countdownStart: Date? = nil,
        intervalAnchorDate: Date? = nil,
        intervalAnchorExactCount: Double? = nil,
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
        isLiveCountingActive: Bool = false,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) -> TasbihActivityAttributes.ContentState {
        let safeCount = max(0, currentCount)
        let safeGoal = max(1, goalCount)
        let safeTempo = max(0.1, tempoPerMinute)
        let safeInterval = 60.0 / safeTempo
        let displayRate = max(1, Int(safeTempo.rounded()))
        
        let formattedCount = formatNumber(safeCount)
        let formattedRateNum = formatNumber(displayRate)
        let formattedTempoRate = String(
            format: L10n.tr("tasbih_live_rate_per_min_fmt", language),
            formattedRateNum
        )
        let formattedStartSummary = TasbihLockCounter.formattedStartSummaryText(
            startCount: safeCount,
            dailyGoal: safeGoal,
            tempoPerMinute: safeTempo,
            language: language
        )
        let goalInPrefix = L10n.tr("tasbih_live_goal_in", language)
        let goalReachedTitle = L10n.tr("tasbih_live_goal_reached", language)
        let isGoalReached = safeCount >= safeGoal
        
        var earliestStop = now.addingTimeInterval(maxBackgroundDuration)
        if let maghrib = maghribDate, maghrib > now, maghrib < earliestStop {
            earliestStop = maghrib
        }
        let safeSessionStart = min(sessionStart, now)
        let sessionTimerEnd = safeSessionStart.addingTimeInterval(12 * 3600)
        let safeAutoStop = max(now.addingTimeInterval(1.0), earliestStop)
        
        let progressStart: Date
        let estimatedGoalEnd: Date
        let originDate = intervalAnchorDate ?? now
        
        if !isGoalReached {
            let rawExact: Double
            if let anchorExact = intervalAnchorExactCount {
                rawExact = anchorExact
            } else {
                rawExact = max(Double(safeCount), exactProgressCount ?? Double(safeCount))
            }
            let effectiveExact = min(max(0.0, rawExact), Double(safeGoal) - 0.01)
            let remainingCounts = max(0.01, Double(safeGoal) - effectiveExact)
            let secondsToGoal = (remainingCounts * 60.0) / safeTempo
            let elapsedVirtualSeconds = (effectiveExact * 60.0) / safeTempo
            
            progressStart = originDate.addingTimeInterval(-elapsedVirtualSeconds)
            estimatedGoalEnd = originDate.addingTimeInterval(max(1.0, secondsToGoal))
        } else {
            progressStart = safeSessionStart
            estimatedGoalEnd = safeAutoStop
        }
        
        let safeProgressStart = min(progressStart, originDate)
        let safeCountdownStart = min(countdownStart ?? originDate, originDate)
        let safeGoalEnd = max(safeCountdownStart.addingTimeInterval(1.0), estimatedGoalEnd)
        
        return TasbihActivityAttributes.ContentState(
            stateSequence: sequence,
            stateCreatedAt: now,
            dhikrTitle: dhikrTitle,
            currentCount: safeCount,
            goalCount: safeGoal,
            tempoPerMinute: displayRate,
            formattedCount: formattedCount,
            formattedTempoRate: formattedTempoRate,
            formattedStartSummary: formattedStartSummary,
            goalInPrefix: goalInPrefix,
            goalReachedTitle: goalReachedTitle,
            isGoalReached: isGoalReached,
            isLiveCountingActive: isLiveCountingActive,
            sessionStartDate: safeSessionStart,
            sessionTimerEndDate: sessionTimerEnd,
            progressStartDate: safeProgressStart,
            countdownStartDate: safeCountdownStart,
            estimatedGoalDate: safeGoalEnd,
            autoStopDate: safeAutoStop,
            intervalSeconds: safeInterval
        )
    }
}
