import Foundation
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
#endif
import AppIntents

public struct TasbihActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var currentCount: Int
        public var goalCount: Int
        public var formattedCount: String
        public var formattedGoalLabel: String
        public var formattedCountAndGoal: String
        public var isGoalReached: Bool
        public var sessionStartDate: Date
        public var progressStartDate: Date
        public var estimatedGoalDate: Date
        public var autoStopDate: Date
        public var intervalSeconds: Double
        
        public init(
            currentCount: Int,
            goalCount: Int,
            formattedCount: String,
            formattedGoalLabel: String,
            formattedCountAndGoal: String,
            isGoalReached: Bool,
            sessionStartDate: Date,
            progressStartDate: Date,
            estimatedGoalDate: Date,
            autoStopDate: Date,
            intervalSeconds: Double
        ) {
            self.currentCount = currentCount
            self.goalCount = goalCount
            self.formattedCount = formattedCount
            self.formattedGoalLabel = formattedGoalLabel
            self.formattedCountAndGoal = formattedCountAndGoal
            self.isGoalReached = isGoalReached
            self.sessionStartDate = sessionStartDate
            self.progressStartDate = progressStartDate
            self.estimatedGoalDate = estimatedGoalDate
            self.autoStopDate = autoStopDate
            self.intervalSeconds = intervalSeconds
        }
    }
    
    public var dhikrTitle: String
    public var stopButtonTitle: String
    public var activeStatusTitle: String
    public var goalReachedTitle: String
    
    public init(
        dhikrTitle: String,
        stopButtonTitle: String,
        activeStatusTitle: String,
        goalReachedTitle: String
    ) {
        self.dhikrTitle = dhikrTitle
        self.stopButtonTitle = stopButtonTitle
        self.activeStatusTitle = activeStatusTitle
        self.goalReachedTitle = goalReachedTitle
    }
}

public struct StopTasbihLiveActivityIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Stop Tasbih Auto-Counter"
    public static var description = IntentDescription("Stops the running Tasbih auto-counter and saves the exact count.")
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
    
    private var sessionStartDate: Date? = nil
    private var currentDhikrTitle: String? = nil
    
    private init() {}
    
    private func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
    
    func startSession(
        dhikrTitle: String,
        currentCount: Int,
        goalCount: Int,
        intervalSeconds: Double,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        let now = Date()
        self.sessionStartDate = now
        self.currentDhikrTitle = dhikrTitle
        
        let state = makeContentState(
            now: now,
            sessionStart: now,
            currentCount: currentCount,
            goalCount: goalCount,
            intervalSeconds: intervalSeconds,
            maxBackgroundDuration: maxBackgroundDuration,
            maghribDate: maghribDate,
            language: language
        )
        
        let attributes = TasbihActivityAttributes(
            dhikrTitle: dhikrTitle,
            stopButtonTitle: L10n.tr("tasbih_live_stop", language),
            activeStatusTitle: L10n.tr("tasbih_live_active", language),
            goalReachedTitle: L10n.tr("tasbih_live_goal_reached", language)
        )
        
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        
        // Falls bereits eine aktive Live Activity für denselben Dhikr läuft (z. B. nach Entsperren und Weiterzählen),
        // aktualisieren wir diese nahtlos per .update(), statt sie im Vordergrund zu beenden und neu anzufordern!
        let existingActivities = Activity<TasbihActivityAttributes>.activities
        if let active = existingActivities.first(where: { $0.activityState == .active || $0.activityState == .stale }),
           active.attributes.dhikrTitle == dhikrTitle {
            let content = ActivityContent(state: state, staleDate: state.autoStopDate)
            Task { @MainActor in
                await active.update(content)
            }
            return
        }
        
        Task { @MainActor in
            for existing in Activity<TasbihActivityAttributes>.activities {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
            let content = ActivityContent(state: state, staleDate: state.autoStopDate)
            do {
                _ = try Activity<TasbihActivityAttributes>.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
            } catch {
                print("[TasbihLiveActivity] Failed to start Live Activity: \(error)")
            }
        }
        #endif
    }
    
    func updateSession(
        dhikrTitle: String,
        currentCount: Int,
        goalCount: Int,
        intervalSeconds: Double,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) {
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let activities = Activity<TasbihActivityAttributes>.activities
        guard let active = activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) else {
            startSession(
                dhikrTitle: dhikrTitle,
                currentCount: currentCount,
                goalCount: goalCount,
                intervalSeconds: intervalSeconds,
                maxBackgroundDuration: maxBackgroundDuration,
                maghribDate: maghribDate,
                language: language
            )
            return
        }
        
        if currentDhikrTitle != nil && currentDhikrTitle != dhikrTitle {
            startSession(
                dhikrTitle: dhikrTitle,
                currentCount: currentCount,
                goalCount: goalCount,
                intervalSeconds: intervalSeconds,
                maxBackgroundDuration: maxBackgroundDuration,
                maghribDate: maghribDate,
                language: language
            )
            return
        }
        
        let now = Date()
        let sessStart = self.sessionStartDate ?? now
        let state = makeContentState(
            now: now,
            sessionStart: sessStart,
            currentCount: currentCount,
            goalCount: goalCount,
            intervalSeconds: intervalSeconds,
            maxBackgroundDuration: maxBackgroundDuration,
            maghribDate: maghribDate,
            language: language
        )
        let content = ActivityContent(state: state, staleDate: state.autoStopDate)
        Task { @MainActor in
            await active.update(content)
        }
        #endif
    }
    
    func endSession() {
        self.sessionStartDate = nil
        self.currentDhikrTitle = nil
        #if canImport(ActivityKit) && os(iOS)
        Task { @MainActor in
            for activity in Activity<TasbihActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
    
    private func makeContentState(
        now: Date,
        sessionStart: Date,
        currentCount: Int,
        goalCount: Int,
        intervalSeconds: Double,
        maxBackgroundDuration: TimeInterval,
        maghribDate: Date?,
        language: String
    ) -> TasbihActivityAttributes.ContentState {
        let safeGoal = max(1, goalCount)
        let safeInterval = max(0.2, intervalSeconds)
        let formattedCount = formatNumber(currentCount)
        let formattedGoalNum = formatNumber(safeGoal)
        let formattedGoalLabel = String(format: L10n.tr("tasbih_live_goal_fmt", language), formattedGoalNum)
        let formatted = "\(formattedCount) / \(formattedGoalNum)"
        let isGoalReached = currentCount >= safeGoal
        
        // Berechne das früheste automatische Ende: 30-Minuten-Limit oder Maghrib
        var earliestStop = now.addingTimeInterval(maxBackgroundDuration)
        if let maghrib = maghribDate, maghrib > now, maghrib < earliestStop {
            earliestStop = maghrib
        }
        
        let progressStart: Date
        let estimatedGoalEnd: Date
        
        if currentCount < safeGoal {
            let remainingTicks = safeGoal - currentCount
            let secondsToGoal = Double(remainingTicks) * safeInterval
            let goalDate = now.addingTimeInterval(secondsToGoal)
            // Virtueller 0%-Startzeitpunkt, damit ProgressView(timerInterval:) exakt beim aktuellen Prozentsatz (currentCount / safeGoal) startet und live bis 100% wächst
            let elapsedVirtualSeconds = Double(currentCount) * safeInterval
            progressStart = now.addingTimeInterval(-elapsedVirtualSeconds)
            estimatedGoalEnd = goalDate
        } else {
            // Tagesziel bereits erreicht -> Fortschrittsbalken läuft über das verbleibende Sitzungsfenster
            progressStart = sessionStart
            estimatedGoalEnd = max(now.addingTimeInterval(60), earliestStop)
        }
        
        let safeSessionStart = min(sessionStart, now)
        let safeAutoStop = max(now.addingTimeInterval(1), earliestStop)
        let safeGoalEnd = max(progressStart.addingTimeInterval(1), estimatedGoalEnd)
        
        return TasbihActivityAttributes.ContentState(
            currentCount: currentCount,
            goalCount: safeGoal,
            formattedCount: formattedCount,
            formattedGoalLabel: formattedGoalLabel,
            formattedCountAndGoal: formatted,
            isGoalReached: isGoalReached,
            sessionStartDate: safeSessionStart,
            progressStartDate: progressStart,
            estimatedGoalDate: safeGoalEnd,
            autoStopDate: safeAutoStop,
            intervalSeconds: safeInterval
        )
    }
}
