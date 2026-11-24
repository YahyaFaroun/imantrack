import ActivityKit
import WidgetKit
import SwiftUI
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

private struct TasbihCircularRingProgressStyle: ProgressViewStyle {
    let lineWidth: CGFloat
    
    func makeBody(configuration: Configuration) -> some View {
        let fraction = min(max(CGFloat(configuration.fractionCompleted ?? 0), 0), 1)
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    WidgetTheme.islamicGreen,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
    }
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
                    countsDown: false
                ) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(TasbihCircularRingProgressStyle(lineWidth: lineWidth))
                .labelsHidden()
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
            // 1. Links: Fortschrittsring (54pt, Strichstärke 5)
            TasbihLiveProgressRingView(
                state: state,
                diameter: 54,
                lineWidth: 5
            )
            
            // 2. Mitte: Kategorie-Name (mit kleinem grünem Punkt), Zählerstand, Tagesziel/Erreicht · Sitzungsdauer
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(WidgetTheme.islamicGreen)
                        .frame(width: 6, height: 6)
                    
                    Text(attributes.dhikrTitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                
                Text(state.formattedCount)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
                
                HStack(spacing: 4) {
                    if state.isGoalReached {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(WidgetTheme.islamicGreen)
                        
                        Text(attributes.goalReachedTitle)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                    } else {
                        Text(state.formattedGoalLabel)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    
                    Text("·")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.45))
                    
                    Text(
                        timerInterval: state.sessionStartDate...state.autoStopDate,
                        countsDown: false
                    )
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // 3. Rechts: Runder Stopp-Knopf (44pt Durchmesser, rotes Quadrat-Symbol ohne Text)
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
            // Vollständige Sperrbildschirm-Darstellung (iPhone 11 Pro sowie alle iPhones mit/ohne Dynamic Island)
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
                Text(context.state.formattedCount)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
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
