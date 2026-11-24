import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

public struct TasbihActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var currentCount: Int
        public var goalCount: Int
        public var formattedCountAndGoal: String
        public var sessionStartDate: Date
        public var progressStartDate: Date
        public var estimatedGoalDate: Date
        public var autoStopDate: Date
        public var intervalSeconds: Double
        
        public init(
            currentCount: Int,
            goalCount: Int,
            formattedCountAndGoal: String,
            sessionStartDate: Date,
            progressStartDate: Date,
            estimatedGoalDate: Date,
            autoStopDate: Date,
            intervalSeconds: Double
        ) {
            self.currentCount = currentCount
            self.goalCount = goalCount
            self.formattedCountAndGoal = formattedCountAndGoal
            self.sessionStartDate = sessionStartDate
            self.progressStartDate = progressStartDate
            self.estimatedGoalDate = estimatedGoalDate
            self.autoStopDate = autoStopDate
            self.intervalSeconds = intervalSeconds
        }
    }
    
    public var dhikrTitle: String
    public var arabicText: String
    public var stopButtonTitle: String
    public var activeStatusTitle: String
    
    public init(
        dhikrTitle: String,
        arabicText: String,
        stopButtonTitle: String,
        activeStatusTitle: String
    ) {
        self.dhikrTitle = dhikrTitle
        self.arabicText = arabicText
        self.stopButtonTitle = stopButtonTitle
        self.activeStatusTitle = activeStatusTitle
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

struct TasbihLockScreenLiveActivityView: View {
    let context: ActivityViewContext<TasbihActivityAttributes>
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Obere Zeile: Dhikr-Name + Laufende Sitzungsdauer
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(WidgetTheme.islamicGreen)
                    
                    Text(context.attributes.dhikrTitle)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                
                Spacer(minLength: 8)
                
                HStack(spacing: 4) {
                    Circle()
                        .fill(WidgetTheme.islamicGreen)
                        .frame(width: 6, height: 6)
                    
                    Text(
                        timerInterval: context.state.sessionStartDate...context.state.autoStopDate,
                        countsDown: false
                    )
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 56, alignment: .trailing)
                }
            }
            
            // Arabischer Text des Dhikr
            if !context.attributes.arabicText.isEmpty {
                Text(context.attributes.arabicText)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            
            // Fortschrittsbalken, der über ProgressView(timerInterval:) bis zum Zielzeitpunkt sichtbar weiterläuft
            ProgressView(
                timerInterval: context.state.progressStartDate...context.state.estimatedGoalDate,
                countsDown: false
            ) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(WidgetTheme.islamicGreen)
            .labelsHidden()
            
            // Untere Zeile: Aktueller Zählerstand / Tagesziel ("1.335 / 12.000") + Stopp-Button
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.formattedCountAndGoal)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    Text(context.attributes.activeStatusTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.55))
                }
                
                Spacer(minLength: 8)
                
                Button(intent: StopTasbihLiveActivityIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(context.attributes.stopButtonTitle)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(WidgetTheme.stopButtonFg)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(WidgetTheme.stopButtonBg)
                    )
                    .overlay(
                        Capsule()
                            .stroke(WidgetTheme.stopButtonBorder, lineWidth: 1.2)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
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
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "circle.hexagongrid.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(WidgetTheme.islamicGreen)
                        Text(context.attributes.dhikrTitle)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(
                        timerInterval: context.state.sessionStartDate...context.state.autoStopDate,
                        countsDown: false
                    )
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(WidgetTheme.islamicGreen)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 54, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    if !context.attributes.arabicText.isEmpty {
                        Text(context.attributes.arabicText)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(.white.opacity(0.95))
                            .lineLimit(1)
                            .environment(\.layoutDirection, .rightToLeft)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        ProgressView(
                            timerInterval: context.state.progressStartDate...context.state.estimatedGoalDate,
                            countsDown: false
                        ) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(WidgetTheme.islamicGreen)
                        .labelsHidden()
                        
                        HStack {
                            Text(context.state.formattedCountAndGoal)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            
                            Spacer()
                            
                            Button(intent: StopTasbihLiveActivityIntent()) {
                                HStack(spacing: 5) {
                                    Image(systemName: "stop.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(context.attributes.stopButtonTitle)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                }
                                .foregroundColor(WidgetTheme.stopButtonFg)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(WidgetTheme.stopButtonBg))
                                .overlay(Capsule().stroke(WidgetTheme.stopButtonBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(WidgetTheme.islamicGreen)
                    Text(context.attributes.dhikrTitle)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            } compactTrailing: {
                Text(
                    timerInterval: context.state.sessionStartDate...context.state.autoStopDate,
                    countsDown: false
                )
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(WidgetTheme.islamicGreen)
                .frame(width: 44, alignment: .trailing)
            } minimal: {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(WidgetTheme.islamicGreen)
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
