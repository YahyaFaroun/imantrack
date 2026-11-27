import ActivityKit
import WidgetKit
import SwiftUI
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
    let state: TasbihActivityAttributes.ContentState
    let diameter: CGFloat
    let lineWidth: CGFloat
    
    var body: some View {
        ZStack {
            if state.isGoalReached {
                Circle()
                    .stroke(WidgetTheme.islamicGreen, lineWidth: lineWidth)
            } else {
                ProgressView(
                    timerInterval: state.progressStartDate...state.estimatedGoalDate,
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
        HStack(alignment: .center, spacing: 12) {
            // 1. Links: Live-Fortschrittsring bis zum Tagesziel (54pt)
            TasbihLiveProgressRingView(
                state: state,
                diameter: 54,
                lineWidth: 5
            )
            
            // 2. Mitte: Kategorie-Titel, großer Ziel-Countdown / "Ziel erreicht ✓", darunter Startwert · Tempo (+ Sitzungsuhr)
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
                
                if state.isGoalReached {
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
                            timerInterval: state.sessionStartDate...state.autoStopDate,
                            countsDown: false
                        )
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                        .frame(width: 40, alignment: .leading)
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
                            timerInterval: state.countdownStartDate...state.estimatedGoalDate,
                            countsDown: true
                        )
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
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
                TasbihLiveProgressRingView(
                    state: context.state,
                    diameter: 20,
                    lineWidth: 2.5
                )
            } compactTrailing: {
                if context.state.isGoalReached {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(WidgetTheme.islamicGreen)
                } else {
                    Text(
                        timerInterval: context.state.countdownStartDate...context.state.estimatedGoalDate,
                        countsDown: true
                    )
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 52)
                }
            } minimal: {
                TasbihLiveProgressRingView(
                    state: context.state,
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
