import ActivityKit
import WidgetKit
import SwiftUI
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
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "tasbih_bg_active") {
            defaults.set(now.timeIntervalSince1970, forKey: "tasbih_bg_stopped_at")
        }
        NotificationCenter.default.post(
            name: Notification.Name("TasbihLiveActivityStopRequested"),
            object: nil,
            userInfo: ["stoppedAt": now]
        )
        for activity in Activity<TasbihActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}

private enum WidgetTheme {
    static let islamicGreen = Color(red: 45 / 255, green: 140 / 255, blue: 70 / 255)
    static let cardBackground = Color(red: 14 / 255, green: 14 / 255, blue: 16 / 255)
    static let stopButtonBg = Color(red: 35 / 255, green: 9 / 255, blue: 9 / 255)
    static let stopButtonBorder = Color.red.opacity(0.28)
    static let stopButtonFg = Color.red.opacity(0.88)
}

private struct TasbihLiveProgressRingView: View {
    let progressInterval: ClosedRange<Date>
    let isGoalReached: Bool
    let diameter: CGFloat
    let lineWidth: CGFloat
    
    var body: some View {
        ZStack {
            if isGoalReached {
                Circle()
                    .stroke(WidgetTheme.islamicGreen, lineWidth: lineWidth)
            } else {
                ProgressView(
                    timerInterval: progressInterval,
                    countsDown: false,
                    label: { EmptyView() },
                    currentValueLabel: { EmptyView() }
                )
                .progressViewStyle(.circular)
                .tint(WidgetTheme.islamicGreen)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

private struct TasbihLiveActivityRowContent: View {
    let attributes: TasbihActivityAttributes
    let state: TasbihActivityAttributes.ContentState
    
    var body: some View {
        let intervals = state.resolvedIntervals(attributesSessionStart: attributes.sessionStartDate)
        
        HStack(alignment: .center, spacing: 12) {
            // 1. Links: Live-Fortschrittsring bis zum Tagesziel (54pt)
            TasbihLiveProgressRingView(
                progressInterval: intervals.progressInterval,
                isGoalReached: state.isGoalReached,
                diameter: 54,
                lineWidth: 5
            )
            
            // 2. Mitte: Kategorie-Titel, großer Ziel-Countdown / "Ziel erreicht ✓", darunter Startwert (+ Sitzungsuhr)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(WidgetTheme.islamicGreen)
                        .frame(width: 6, height: 6)
                    
                    Text(state.dhikrTitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                
                if state.isLiveCountingActive {
                    // Perlen-Klick aktiv (App bleibt gesperrt wach): große weiße Zahl = aktueller Zählerstand (max. 1x/s aktualisiert),
                    // darunter klein grau "Ziel in h:mm:ss" bzw. "Ziel erreicht ✓".
                    Text(state.formattedCount)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                    
                    if state.isGoalReached {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(state.goalReachedTitle)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(.white.opacity(0.55))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            
                            Text("✓")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(WidgetTheme.islamicGreen)
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(state.goalInPrefix)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(.white.opacity(0.55))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            
                            Text(
                                timerInterval: intervals.countdownInterval,
                                pauseTime: nil,
                                countsDown: true,
                                showsHours: true
                            )
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                        }
                    }
                } else if state.isGoalReached {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(state.goalReachedTitle)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        
                        Text("✓")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(WidgetTheme.islamicGreen)
                    }
                    
                    HStack(spacing: 4) {
                        Text(state.formattedStartSummary)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .layoutPriority(1)
                        
                        Text("·")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.45))
                        
                        Text(
                            timerInterval: intervals.sessionElapsedInterval,
                            pauseTime: nil,
                            countsDown: false,
                            showsHours: true
                        )
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(state.goalInPrefix)
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .fixedSize(horizontal: true, vertical: false)
                        
                        Text(
                            timerInterval: intervals.countdownInterval,
                            pauseTime: nil,
                            countsDown: true,
                            showsHours: true
                        )
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    
                    Text(state.formattedStartSummary)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // 3. Rechts: Runder Stopp-Knopf (44pt Durchmesser)
            Button(intent: StopTasbihLiveActivityIntent()) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(WidgetTheme.stopButtonFg)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(WidgetTheme.stopButtonBg)
                    )
                    .overlay(
                        Circle()
                            .stroke(WidgetTheme.stopButtonBorder, lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(attributes.stopButtonTitle))
        }
    }
}

struct TasbihLockScreenLiveActivityView: View {
    let context: ActivityViewContext<TasbihActivityAttributes>
    
    var body: some View {
        TasbihLiveActivityRowContent(
            attributes: context.attributes,
            state: context.state
        )
        .padding(14)
        .activityBackgroundTint(WidgetTheme.cardBackground)
        .activitySystemActionForegroundColor(WidgetTheme.islamicGreen)
    }
}

struct TasbihLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TasbihActivityAttributes.self) { context in
            TasbihLockScreenLiveActivityView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TasbihLiveActivityRowContent(
                        attributes: context.attributes,
                        state: context.state
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            } compactLeading: {
                let intervals = context.state.resolvedIntervals(attributesSessionStart: context.attributes.sessionStartDate)
                TasbihLiveProgressRingView(
                    progressInterval: intervals.progressInterval,
                    isGoalReached: context.state.isGoalReached,
                    diameter: 20,
                    lineWidth: 2.5
                )
            } compactTrailing: {
                if context.state.isLiveCountingActive {
                    Text(context.state.formattedCount)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .multilineTextAlignment(.trailing)
                        .contentTransition(.numericText())
                        .frame(maxWidth: 52)
                } else if context.state.isGoalReached {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(WidgetTheme.islamicGreen)
                } else {
                    let intervals = context.state.resolvedIntervals(attributesSessionStart: context.attributes.sessionStartDate)
                    Text(
                        timerInterval: intervals.countdownInterval,
                        pauseTime: nil,
                        countsDown: true,
                        showsHours: true
                    )
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 56)
                }
            } minimal: {
                let intervals = context.state.resolvedIntervals(attributesSessionStart: context.attributes.sessionStartDate)
                TasbihLiveProgressRingView(
                    progressInterval: intervals.progressInterval,
                    isGoalReached: context.state.isGoalReached,
                    diameter: 20,
                    lineWidth: 2.5
                )
            }
        }
    }
}

@main
struct ImanTrackWidgetBundle: WidgetBundle {
    var body: some Widget {
        TasbihLiveActivityWidget()
    }
}
