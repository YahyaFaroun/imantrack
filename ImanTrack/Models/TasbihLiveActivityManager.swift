import Foundation
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
#endif
import AppIntents

public struct TasbihActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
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
        public var sessionStartDate: Date
        public var progressStartDate: Date
        public var countdownStartDate: Date
        public var estimatedGoalDate: Date
        public var autoStopDate: Date
        public var intervalSeconds: Double
        
        public init(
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
            sessionStartDate: Date,
            progressStartDate: Date,
            countdownStartDate: Date,
            estimatedGoalDate: Date,
            autoStopDate: Date,
            intervalSeconds: Double
        ) {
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
            self.sessionStartDate = sessionStartDate
            self.progressStartDate = progressStartDate
            self.countdownStartDate = countdownStartDate
            self.estimatedGoalDate = estimatedGoalDate
            self.autoStopDate = autoStopDate
            self.intervalSeconds = intervalSeconds
        }
    }
    
    public var dhikrTitle: String
    public var stopButtonTitle: String
    
    public init(
        dhikrTitle: String,
        stopButtonTitle: String
    ) {
        self.dhikrTitle = dhikrTitle
        self.stopButtonTitle = stopButtonTitle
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
    private var stateObservationTask: Task<Void, Never>? = nil
    private var pendingStartTask: Task<Void, Never>? = nil
    
    init() {}
    
    nonisolated static func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
    
    func startSession(
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        pendingStartTask?.cancel()
        stateObservationTask?.cancel()
        stateObservationTask = nil
        isDismissedForCurrentSession = false
        
        let now = Date()
        self.sessionStartDate = now
        
        let state = Self.makeContentState(
            now: now,
            sessionStart: now,
            dhikrTitle: dhikrTitle,
            currentCount: currentCount,
            exactProgressCount: exactProgressCount,
            goalCount: goalCount,
            tempoPerMinute: tempoPerMinute,
            maxBackgroundDuration: maxBackgroundDuration,
            maghribDate: maghribDate,
            language: language
        )
        
        let attributes = TasbihActivityAttributes(
            dhikrTitle: dhikrTitle,
            stopButtonTitle: L10n.tr("tasbih_live_stop", language)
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
                print("[TasbihLiveActivity] Failed to start Live Activity: \(error)")
            }
        }
        #endif
    }
    
    func updateSession(
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        guard !isDismissedForCurrentSession else { return }
        
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let startTask = pendingStartTask
        
        Task { @MainActor [weak self] in
            await startTask?.value
            guard let self = self, !self.isDismissedForCurrentSession else { return }
            
            guard let active = Activity<TasbihActivityAttributes>.activities.first(where: {
                $0.activityState == .active || $0.activityState == .stale
            }) else {
                return
            }
            
            let now = Date()
            let sessStart = self.sessionStartDate ?? now
            let state = Self.makeContentState(
                now: now,
                sessionStart: sessStart,
                dhikrTitle: dhikrTitle,
                currentCount: currentCount,
                exactProgressCount: exactProgressCount,
                goalCount: goalCount,
                tempoPerMinute: tempoPerMinute,
                maxBackgroundDuration: maxBackgroundDuration,
                maghribDate: maghribDate,
                language: language
            )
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
        now: Date,
        sessionStart: Date,
        dhikrTitle: String,
        currentCount: Int,
        exactProgressCount: Double? = nil,
        goalCount: Int,
        tempoPerMinute: Double,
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
        let safeAutoStop = max(now.addingTimeInterval(1.0), earliestStop)
        
        let progressStart: Date
        let estimatedGoalEnd: Date
        
        if !isGoalReached {
            let effectiveExact = min(
                max(Double(safeCount), exactProgressCount ?? Double(safeCount)),
                Double(safeGoal) - 0.01
            )
            let remainingCounts = max(0.01, Double(safeGoal) - effectiveExact)
            let secondsToGoal = (remainingCounts * 60.0) / safeTempo
            let elapsedVirtualSeconds = (effectiveExact * 60.0) / safeTempo
            
            progressStart = now.addingTimeInterval(-elapsedVirtualSeconds)
            estimatedGoalEnd = now.addingTimeInterval(max(1.0, secondsToGoal))
        } else {
            progressStart = safeSessionStart
            estimatedGoalEnd = safeAutoStop
        }
        
        let safeProgressStart = min(progressStart, now)
        let safeGoalEnd = max(now.addingTimeInterval(1.0), estimatedGoalEnd)
        
        return TasbihActivityAttributes.ContentState(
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
            sessionStartDate: safeSessionStart,
            progressStartDate: safeProgressStart,
            countdownStartDate: now,
            estimatedGoalDate: safeGoalEnd,
            autoStopDate: safeAutoStop,
            intervalSeconds: safeInterval
        )
    }
}
