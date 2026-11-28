import SwiftUI
import SwiftData

struct DhikrDetailView: View {
    @Environment(\.modelContext) var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query var allSettings: [UserSettings]
    @Query var allDailyRecords: [DailyRecord]
    
    let type: DhikrType?
    let customTasbih: CustomTasbih?
    let titleAr: String
    let titleDe: String
    let transliteration: String
    
    init(type: DhikrType, titleAr: String, titleDe: String, transliteration: String) {
        self.type = type
        self.customTasbih = nil
        self.titleAr = titleAr
        self.titleDe = titleDe
        self.transliteration = transliteration
    }
    
    init(customTasbih: CustomTasbih) {
        self.type = nil
        self.customTasbih = customTasbih
        self.titleAr = customTasbih.arabic.isEmpty ? customTasbih.title : customTasbih.arabic
        self.titleDe = customTasbih.title
        self.transliteration = customTasbih.transliteration
    }
    
    @State var selectedIndex: Int = 0
    
    enum CounterState { case idle, running, paused }
    @State var counterState: CounterState = .idle
    @State var sessionCount = 0
    @State var autoTimer: Timer? = nil
    
    @State var showMashaAllah = false
    @State var showResetToast = false
    @State var isPulsing = false
    @State var flashGreen = false
    @State var flashOpacity: Double = 1.0
    @State var flashToken = 0
    @State private var lastIncrementTime: Double = 0
    
    @State var showStopSessionSheet = false
    @State var showManualAddAlert = false
    @State var manualAddAmount = ""
    @State private var showNoSessionToast = false
    @State private var showMaghribCountdownToast = false
    @State var showInfoSheet = false
    @State private var speedUpdateToken = 0
    @State private var lockController = TasbihLockController()
    @State private var liveActivityThrottler = TasbihLiveActivityUpdateThrottler(minimumInterval: 1.0)
    @State private var lockedBeadActiveSession: TasbihPersistedLockSession? = nil
    @State private var activeSessionId: String? = nil
    @State private var activeSessionStartDate: Date? = nil
    @State private var runStartDate: Date? = nil
    @State private var runStartCount: Int = 0
    @State private var runStartSessionCount: Int = 0
    @State private var runTempoPerMinute: Double = 60.0
    @State private var lockConfirmationCreditedCount: Int? = nil
    @State private var lockConfirmationSessionId: String? = nil
    @State private var caughtUpCountBadge: Int? = nil
    @State private var inAppGoalCountdownText: String? = nil
    private let maxBackgroundAutoCountDuration: TimeInterval = 30 * 60 // Max. 30 Minuten Auto-Stopp bei gesperrtem Display
    private let lockedVibrationStepInterval: Int = TasbihLockCounter.defaultLockedVibrationStepInterval // Standard: 1 (jeder Schritt vibriert gesperrt)
    @FocusState var isTextFieldFocused: Bool
    
    private var settings: UserSettings {
        allSettings.first ?? UserSettings()
    }
    
    private var effectiveLanguage: String {
        if let saved = allSettings.first?.language, !saved.isEmpty {
            return saved
        }
        if let ud = UserDefaults.standard.string(forKey: "language"), !ud.isEmpty {
            return ud
        }
        return Locale.current.language.languageCode?.identifier ?? "de"
    }
    
    @StateObject var solarManager = LocationAndSolarManager.shared
    
    private var todayRecord: DailyRecord {
        DailyRecord.current(in: modelContext, allRecords: allDailyRecords, date: solarManager.currentTrackingDate)
    }
    
    private var activeIstighfarCases: [IstighfarForm] {
        IstighfarForm.allCases
    }
    
    private var activeSalawatCases: [SalawatForm] {
        SalawatForm.allCases
    }
    
    private var currentGoal: Int {
        if let custom = customTasbih { return custom.goal }
        guard let type = type else { return 100 }
        switch type {
        case .istighfar: return settings.istighfarGoal
        case .salawat: return settings.effectiveSalawatGoal(for: todayRecord.date)
        case .subhanAllah: return settings.subhanAllahGoal
        case .alhamdulillah: return settings.alhamdulillahGoal
        case .allahuAkbar: return settings.allahuAkbarGoal
        case .laIlahaIllallah: return settings.laIlahaIllallahGoal
        }
    }
    
    private var isFridaySalawatGoalActive: Bool {
        type == .salawat && settings.salawatFridayGoalEnabled && settings.isIslamicFriday(for: todayRecord.date)
    }
    
    private var currentTempo: Int {
        if let _ = customTasbih { return 60 }
        guard let type = type else { return 60 }
        let rawVal: Int
        switch type {
        case .istighfar:
            guard selectedIndex < activeIstighfarCases.count else { return baseTempo }
            let form = activeIstighfarCases[selectedIndex]
            switch form {
            case .kurz: rawVal = settings.istighfarKurzBpm == 0 ? baseTempo : settings.istighfarKurzBpm
            case .extended: rawVal = settings.istighfarExtendedBpm == 0 ? baseTempo : settings.istighfarExtendedBpm
            case .gewaltig: rawVal = settings.istighfarGewaltigBpm == 0 ? baseTempo : settings.istighfarGewaltigBpm
            case .yunus: rawVal = settings.istighfarYunusBpm == 0 ? baseTempo : settings.istighfarYunusBpm
            case .lang: rawVal = settings.istighfarLangBpm == 0 ? baseTempo : settings.istighfarLangBpm
            }
        case .salawat:
            guard selectedIndex < activeSalawatCases.count else { return baseTempo }
            let form = activeSalawatCases[selectedIndex]
            switch form {
            case .waSallim: rawVal = settings.salawatWaSallimBpm == 0 ? baseTempo : settings.salawatWaSallimBpm
            case .kurz: rawVal = settings.salawatKurzBpm == 0 ? baseTempo : settings.salawatKurzBpm
            case .lang: rawVal = settings.salawatLangBpm == 0 ? baseTempo : settings.salawatLangBpm
            }
        case .subhanAllah: rawVal = settings.subhanAllahPerMinute == 0 ? baseTempo : settings.subhanAllahPerMinute
        case .alhamdulillah: rawVal = settings.alhamdulillahPerMinute == 0 ? baseTempo : settings.alhamdulillahPerMinute
        case .allahuAkbar: rawVal = settings.allahuAkbarPerMinute == 0 ? baseTempo : settings.allahuAkbarPerMinute
        case .laIlahaIllallah: rawVal = settings.laIlahaIllallahPerMinute == 0 ? baseTempo : settings.laIlahaIllallahPerMinute
        }
        return max(40, rawVal)
    }
    
    private var pageCount: Int {
        if let _ = customTasbih { return 1 }
        guard let type = type else { return 1 }
        switch type {
        case .istighfar: return activeIstighfarCases.count
        case .salawat: return activeSalawatCases.count
        default: return 1
        }
    }
    
    private var localizedTitle: String {
        if let custom = customTasbih { return custom.title }
        guard let type = type else { return "" }
        switch type {
        case .istighfar: return L10n.tr("tasbih_type_istighfar", effectiveLanguage)
        case .salawat: return L10n.tr("tasbih_type_salawat", effectiveLanguage)
        case .subhanAllah: return L10n.tr("tasbih_type_subhanallah", effectiveLanguage)
        case .alhamdulillah: return L10n.tr("tasbih_type_alhamdulillah", effectiveLanguage)
        case .allahuAkbar: return L10n.tr("tasbih_type_lahawla", effectiveLanguage)
        case .laIlahaIllallah: return L10n.tr("tasbih_type_lailahaillallah", effectiveLanguage)
        }
    }
    
    private func titleArFor(_ index: Int) -> String {
        if let custom = customTasbih { return custom.arabic.isEmpty ? custom.title : custom.arabic }
        guard let type = type else { return titleAr }
        switch type {
        case .istighfar:
            guard index < activeIstighfarCases.count else { return "" }
            return activeIstighfarCases[index].arabic
        case .salawat:
            guard index < activeSalawatCases.count else { return "" }
            return activeSalawatCases[index].arabic
        default: return titleAr
        }
    }
    
    private func titleDeFor(_ index: Int) -> String {
        if let custom = customTasbih { return custom.title }
        guard let type = type else { return titleDe }
        switch type {
        case .istighfar:
            guard index < activeIstighfarCases.count else { return "" }
            return activeIstighfarCases[index].displayName(for: effectiveLanguage)
        case .salawat:
            guard index < activeSalawatCases.count else { return "" }
            return activeSalawatCases[index].displayName(for: effectiveLanguage)
        case .subhanAllah:
            return L10n.tr("tasbih_subhanallah_trans", effectiveLanguage)
        case .alhamdulillah:
            return L10n.tr("tasbih_alhamdulillah_trans", effectiveLanguage)
        case .allahuAkbar:
            return L10n.tr("tasbih_lahawla_trans", effectiveLanguage)
        case .laIlahaIllallah:
            return L10n.tr("tasbih_lailahaillallah_trans", effectiveLanguage)
        }
    }
    
    private var currentTranslation: String {
        titleDeFor(selectedIndex)
    }
    
    private func transliterationFor(_ index: Int) -> String {
        if let custom = customTasbih { return custom.transliteration }
        guard let type = type else { return transliteration }
        switch type {
        case .istighfar:
            guard index < activeIstighfarCases.count else { return "" }
            return activeIstighfarCases[index].subtitle(for: effectiveLanguage)
        case .salawat:
            guard index < activeSalawatCases.count else { return "" }
            return activeSalawatCases[index].subtitle(for: effectiveLanguage)
        default: return transliteration
        }
    }
    
    struct TasbihIntervals {
        let langsam: Double
        let normal: Double
        let schnell: Double
    }
    
    private var presetTasbihIntervals: TasbihIntervals? {
        if customTasbih != nil {
            return TasbihIntervals(langsam: 1.50, normal: 1.00, schnell: 0.75)
        }
        guard let type = type else { return nil }
        switch type {
        case .istighfar:
            guard selectedIndex < activeIstighfarCases.count else { return nil }
            switch activeIstighfarCases[selectedIndex] {
            case .kurz: return TasbihIntervals(langsam: 1.08, normal: 0.67, schnell: 0.55)
            case .extended: return TasbihIntervals(langsam: 1.51, normal: 1.15, schnell: 1.00)
            case .gewaltig: return TasbihIntervals(langsam: 4.95, normal: 4.47, schnell: 4.20)
            case .yunus: return TasbihIntervals(langsam: 4.00, normal: 3.44, schnell: 3.18)
            case .lang: return TasbihIntervals(langsam: 13.45, normal: 11.88, schnell: 11.10)
            }
        case .salawat:
            guard selectedIndex < activeSalawatCases.count else { return nil }
            switch activeSalawatCases[selectedIndex] {
            case .waSallim: return TasbihIntervals(langsam: 2.20, normal: 1.78, schnell: 1.68)
            case .kurz: return TasbihIntervals(langsam: 2.63, normal: 2.14, schnell: 2.04)
            case .lang: return TasbihIntervals(langsam: 10.45, normal: 9.64, schnell: 9.25)
            }
        case .subhanAllah:
            return TasbihIntervals(langsam: 3.28, normal: 2.94, schnell: 2.64)
        case .alhamdulillah:
            return TasbihIntervals(langsam: 4.57, normal: 3.82, schnell: 3.19)
        case .allahuAkbar:
            return TasbihIntervals(langsam: 2.80, normal: 2.43, schnell: 2.11)
        case .laIlahaIllallah:
            return TasbihIntervals(langsam: 5.63, normal: 4.91, schnell: 4.28)
        }
    }
    
    private func speedKeyFor(index: Int) -> String {
        if let custom = customTasbih {
            return "tasbih_speed_\(custom.id)"
        }
        guard let type = type else { return "tasbih_speed_default" }
        switch type {
        case .istighfar:
            guard index < activeIstighfarCases.count else { return "tasbih_speed_istighfar" }
            let form = activeIstighfarCases[index]
            return "tasbih_speed_istighfar_\(form.rawValue)"
        case .salawat:
            guard index < activeSalawatCases.count else { return "tasbih_speed_salawat" }
            let form = activeSalawatCases[index]
            return "tasbih_speed_salawat_\(form.rawValue)"
        case .subhanAllah:
            return "tasbih_speed_subhanAllah"
        case .alhamdulillah:
            return "tasbih_speed_alhamdulillah"
        case .allahuAkbar:
            return "tasbih_speed_allahuAkbar"
        case .laIlahaIllallah:
            return "tasbih_speed_laIlahaIllallah"
        }
    }
    
    private func speedStepFor(index: Int) -> Int {
        _ = speedUpdateToken
        let key = speedKeyFor(index: index)
        if let saved = UserDefaults.standard.object(forKey: key) as? Int {
            return min(max(saved, 0), 2)
        }
        return 1 // Voreinstellung "Mittel" für Tasbih
    }
    
    private func saveSpeedStep(_ newStep: Int, forIndex index: Int) {
        if index == selectedIndex && counterState == .running {
            tickForegroundTimeBasedCounter(at: Date())
        }
        let key = speedKeyFor(index: index)
        UserDefaults.standard.set(newStep, forKey: key)
        speedUpdateToken += 1
        if index == selectedIndex && counterState == .running {
            reanchorRunningTimer()
        }
    }
    
    private var currentTasbihKey: String {
        speedKeyFor(index: selectedIndex)
    }
    
    private var currentSpeedStep: Int {
        speedStepFor(index: selectedIndex)
    }
    
    var interval: Double {
        if let preset = presetTasbihIntervals {
            let step = currentSpeedStep
            switch step {
            case 0: return preset.langsam
            case 1: return preset.normal
            case 2: return preset.schnell
            default: return preset.normal
            }
        }
        return 60.0 / Double(max(1, currentTempo))
    }
    
    private var currentTempoPerMinute: Double {
        TasbihLockCounter.tempoPerMinute(forInterval: interval)
    }

    /// Einheitliche Tempo-Quelle für App-Zähler, In-App-Restzeit, Sperrbildschirm und Live Activity.
    private var activeTempoPerMinute: Double {
        (counterState == .running && runTempoPerMinute > 0) ? runTempoPerMinute : currentTempoPerMinute
    }
    
    private var tempoBinding: Binding<Double> {
        Binding<Double>(
            get: { Double(currentTempo) },
            set: { updateTempo(to: Int($0)) }
        )
    }
    
    private var baseTempo: Int {
        if let _ = customTasbih { return 60 }
        guard let type = type else { return 60 }
        switch type {
        case .istighfar:
            guard selectedIndex < activeIstighfarCases.count else { return 60 }
            let form = activeIstighfarCases[selectedIndex]
            switch form {
            case .kurz: return 60
            case .extended: return 50
            case .gewaltig: return 40
            case .yunus: return 40
            case .lang: return 40
            }
        case .salawat:
            guard selectedIndex < activeSalawatCases.count else { return 60 }
            let form = activeSalawatCases[selectedIndex]
            switch form {
            case .waSallim: return 60
            case .kurz: return 60
            case .lang: return 40
            }
        case .subhanAllah: return 60
        case .alhamdulillah: return 60
        case .allahuAkbar: return 60
        case .laIlahaIllallah: return 60
        }
    }
    
    private var tempoStepSize: Int {
        let base = baseTempo
        if base <= 5 {
            return 1
        } else if base <= 15 {
            return 2
        } else if base <= 30 {
            return 5
        } else {
            return 10
        }
    }
    
    private var ringColor: Color {
        switch counterState {
        case .idle, .paused:
            return settings.isDarkMode ? Color.white.opacity(0.15) : Color.black.opacity(0.18)
        case .running:
            return Theme.islamicGreen
        }
    }
    
    private var isSmallScreen: Bool {
        #if os(iOS) && !SKIP
        return UIScreen.main.bounds.height <= 700
        #else
        return false
        #endif
    }
    
    private var textBlockHeight: CGFloat {
        isSmallScreen ? 120 : 135
    }
    
    private func arabicFontSizeFor(_ text: String) -> CGFloat {
        let count = text.count
        if count <= 25 {
            return isSmallScreen ? 26 : 28
        } else if count <= 55 {
            return isSmallScreen ? 22 : 24
        } else if count <= 90 {
            return isSmallScreen ? 20 : 22
        } else if count <= 130 {
            return isSmallScreen ? 18 : 19
        } else {
            return isSmallScreen ? 17 : 18
        }
    }
    
    private func arabicLineSpacingFor(_ text: String) -> CGFloat {
        let count = text.count
        if count <= 25 {
            return 6
        } else if count <= 55 {
            return 5
        } else {
            return 4
        }
    }
    
    private func transliterationFontSizeFor(_ text: String) -> CGFloat {
        let count = text.count
        if count <= 35 {
            return isSmallScreen ? 14 : 15
        } else if count <= 70 {
            return isSmallScreen ? 13 : 13.5
        } else if count <= 120 {
            return isSmallScreen ? 12 : 12.5
        } else {
            return isSmallScreen ? 11 : 11.5
        }
    }
    
    private func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
    
    var body: some View {
        let lang = effectiveLanguage
        ZStack {
            Theme.background.ignoresSafeArea()
            
            VStack(spacing: 0) {
                // 5-Minuten-Warnung vor Maghrib
                if solarManager.showFiveMinuteWarning {
                    MaghribFiveMinuteWarningBanner(language: lang) {
                        solarManager.dismissFiveMinuteWarning()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                // Page Indicator at the very top (feste Höhe für alle Tasbihs)
                HStack(spacing: 8) {
                    if pageCount > 1 {
                        ForEach(0..<pageCount, id: \.self) { index in
                            Circle()
                                .fill(selectedIndex == index ? Theme.islamicGreen : Color.primary.opacity(0.3))
                                .frame(width: 8, height: 8)
                                .onTapGesture {
                                    withAnimation {
                                        selectedIndex = index
                                    }
                                }
                        }
                    } else {
                        Color.clear.frame(width: 8, height: 8)
                    }
                }
                .frame(height: 14)
                .padding(.top, 6)
                .padding(.bottom, 6)
                
                // TabView für die Versionen (BPM & Arabischer Text ändern sich, Zähler bleibt unifiziert)
                TabView(selection: $selectedIndex) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        let arText = titleArFor(index)
                        let transText = transliterationFor(index)
                        let hasTrans = effectiveLanguage != "ar" && settings.showTransliteration && !transText.isEmpty
                        let arSize = arabicFontSizeFor(arText)
                        let arSpacing = arabicLineSpacingFor(arText)
                        let transSize = transliterationFontSizeFor(transText)
                        
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: hasTrans ? 6 : 0) {
                                Text(arText)
                                    .font(.system(size: arSize, weight: .regular))
                                    .minimumScaleFactor(0.75)
                                    .lineSpacing(arSpacing)
                                    .foregroundColor(.primary)
                                    .multilineTextAlignment(.center)
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .padding(.horizontal, 16)
                                
                                if hasTrans {
                                    Text(transText)
                                        .font(.system(size: transSize, weight: .medium))
                                        .minimumScaleFactor(0.8)
                                        .foregroundColor(.gray)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 16)
                                        .lineLimit(nil)
                                }
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: textBlockHeight, alignment: .center)
                        }
                        .tag(index)
                    }
                }
                #if os(iOS)
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                #endif
                .frame(height: textBlockHeight)
                .onChange(of: selectedIndex) { _, newValue in
                    if counterState == .running {
                        tickForegroundTimeBasedCounter(at: Date())
                    }
                    if type == .istighfar {
                        if newValue < activeIstighfarCases.count {
                            let s = UserSettings.ensureSingleInstance(in: modelContext)
                            s.istighfarVersion = activeIstighfarCases[newValue].rawValue
                            s.touchUpdatedAt()
                            try? modelContext.save()
                        }
                    } else if type == .salawat {
                        if newValue < activeSalawatCases.count {
                            let s = UserSettings.ensureSingleInstance(in: modelContext)
                            s.salawatVersion = activeSalawatCases[newValue].rawValue
                            s.touchUpdatedAt()
                            try? modelContext.save()
                        }
                    }
                    if counterState == .running {
                        reanchorRunningTimer()
                    }
                }

                // Freier Bereich oberhalb des Zählkreises (symmetrisch zum unteren Bereich)
                Spacer(minLength: 8)

                // Main Counter Circle
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.1), lineWidth: 15)
                    
                    Circle()
                        .trim(from: 0, to: CGFloat(getCurrentCount()) / CGFloat(max(1, currentGoal)))
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 15, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.3), value: ringColor)
                    
                    Circle()
                        .fill(Theme.islamicGreen.opacity(Theme.tasbihFlashBaseOpacity))
                        .padding(7.5)
                        .opacity(flashGreen ? flashOpacity : 0.0)
                        .allowsHitTesting(false)
                    
                    // Numerische Fortschrittszahl und Tagesziel im Kreis
                    VStack(spacing: 4) {
                        Text(formatNumber(getCurrentCount()))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                        
                        HStack(spacing: 4) {
                            Text(formatNumber(currentGoal))
                                .font(.system(size: 16, weight: .medium, design: .rounded))
                                .foregroundColor(.gray.opacity(0.8))
                            if isFridaySalawatGoalActive {
                                Text(L10n.tr("salawat_friday_goal", effectiveLanguage))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Theme.islamicGreen)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                        if settings.tasbihAutoCount,
                           counterState == .running,
                           getCurrentCount() < currentGoal,
                           let countdownLabel = inAppGoalCountdownText {
                            Text(countdownLabel)
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.gray.opacity(0.68))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                            
                        if settings.tasbihAutoCount {
                            let iconName = counterState == .running ? "stop.fill" : "play.fill"
                            let iconColor: Color = .gray
                            
                            Image(systemName: iconName)
                                .font(.title3)
                                .foregroundColor(iconColor)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 20)
                    .multilineTextAlignment(.center)
                    .overlay(alignment: .top) {
                        if let caughtUp = caughtUpCountBadge, caughtUp > 0 {
                            Text(String(format: L10n.tr("tasbih_bg_caught_up_fmt", effectiveLanguage), formatNumber(caughtUp)))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Theme.islamicGreen))
                                .offset(y: -30)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                }
                .frame(width: 240, height: 240)
                .contentShape(Circle())
                .onTapGesture {
                    handleCircleTap()
                }

                // Freier Bereich unterhalb des Zählkreises (symmetrisch zum oberen Bereich)
                Spacer(minLength: 8)

                // Symmetrische Buttons unten mit sanften, zum Design passenden Farben
                HStack(alignment: .center) {
                    // Links: Korrektur-Button (Minus, sanftes Rot – gedimmt, falls keine korrigierbare Sitzung > 1 vorliegt)
                    let minusAvailable = canTriggerMinusButton
                    Button(action: {
                        handleMinusButtonTap()
                    }) {
                        Image(systemName: "minus")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(Color.red.opacity(minusAvailable ? 0.85 : 0.32))
                            .frame(width: 58, height: 58)
                            .background(Color.red.opacity(minusAvailable ? 0.14 : 0.06))
                            .clipShape(Circle())
                            .overlay(
                                Circle()
                                    .stroke(Color.red.opacity(minusAvailable ? 0.25 : 0.12), lineWidth: 1.5)
                            )
                    }
                    .padding(.leading, 30)
                    
                    Spacer(minLength: 8)
                    
                    // Mitte: Kompakte Drei-Stufen-Auswahl (Langsam / Normal / Schnell)
                    CompactTasbihSpeedSelector(
                        currentStep: currentSpeedStep,
                        language: effectiveLanguage,
                        onSelectStep: { newStep in
                            saveSpeedStep(newStep, forIndex: selectedIndex)
                        }
                    )
                    
                    Spacer(minLength: 8)
                    
                    // Rechts: Plus-Button für manuelles Eintragen (sanftes Grün)
                    Button(action: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            showManualAddAlert = true
                        }
                    }) {
                        Image(systemName: "plus")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(Theme.islamicGreen)
                            .frame(width: 58, height: 58)
                            .background(Theme.islamicGreen.opacity(0.14))
                            .clipShape(Circle())
                            .overlay(
                                Circle()
                                    .stroke(Theme.islamicGreen.opacity(0.25), lineWidth: 1.5)
                            )
                    }
                    .padding(.trailing, 30)
                }
                .padding(.bottom, 24)
            }
            
            if showMashaAllah {
                Color.black.opacity(0.3).ignoresSafeArea()
                Text("ما شاء الله")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(Theme.islamicGreen)
                    .transition(.scale.combined(with: .opacity))
            }
            
            if showResetToast {
                VStack {
                    Spacer()
                    Text(L10n.tr("reset_msg", lang))
                        .font(.subheadline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.black.opacity(0.8))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .padding(.bottom, 50)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            
            if showMaghribCountdownToast {
                VStack {
                    Spacer()
                    Text(L10n.tr("tasbih_maghrib_reset_info", lang))
                        .font(.subheadline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.black.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .padding(.bottom, 50)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showNoSessionToast {
                VStack {
                    Spacer()
                    Text(L10n.tr("tasbih_no_session_for_minus", lang))
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.black.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .padding(.bottom, 50)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            
            // Custom-Overlay für manuelles Hinzufügen (minimalistisches Pop-up)
            if showManualAddAlert {
                ZStack {
                    Color.black.opacity(0.5)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissManualAdd()
                        }
                    
                    VStack(spacing: 20) {
                        ManualAddTextField(manualAddAmount: $manualAddAmount, isTextFieldFocused: $isTextFieldFocused)
                        
                        Button(action: {
                            if let amount = Int(manualAddAmount), amount > 0 {
                                addManualCount(amount)
                            }
                            dismissManualAdd()
                        }) {
                            Text(L10n.tr("add", lang))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Theme.islamicGreen)
                                .cornerRadius(12)
                                .shadow(color: Theme.islamicGreen.opacity(0.3), radius: 6, x: 0, y: 3)
                        }
                    }
                    .padding(20)
                    .frame(width: 180)
                    .background(Theme.cardBackground)
                    .cornerRadius(24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.6), radius: 20, x: 0, y: 10)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                .zIndex(10)
            }
            
            // Custom-Overlay für Beenden & Korrektur (Prozente auf letzte Sitzung + >5 Min Sperr-Bestätigung)
            if showStopSessionSheet {
                let targetSession = currentMinusTargetSession
                let hasAdjustableSession = (targetSession != nil)
                ZStack {
                    Color.black.opacity(0.5)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissStopSessionSheet()
                        }
                    
                    VStack(spacing: 16) {
                        if let credited = lockConfirmationCreditedCount {
                            VStack(spacing: 6) {
                                Text(L10n.tr("session_finish", lang))
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(.primary)
                                    .multilineTextAlignment(.center)
                                
                                Text(String(format: L10n.tr("session_finish_msg", lang), credited))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else if let target = targetSession {
                            Text(String(format: L10n.tr("tasbih_last_session_fmt", lang), formatNumber(target.remainingAmount)))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        
                        // Prozentuale Abzüge der laufenden Sitzung
                        HStack(spacing: 8) {
                            let discounts = [10, 30, 50, 100]
                            ForEach(discounts, id: \.self) { pct in
                                Button(action: {
                                    saveSession(discountPercent: pct)
                                    dismissStopSessionSheet()
                                }) {
                                    Text("-\(pct)%")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundColor(Color.red.opacity(hasAdjustableSession ? 0.9 : 0.4))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Color.red.opacity(hasAdjustableSession ? 0.12 : 0.05))
                                        .cornerRadius(10)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .stroke(Color.red.opacity(hasAdjustableSession ? 0.25 : 0.1), lineWidth: 1)
                                        )
                                }
                                .disabled(!hasAdjustableSession)
                            }
                        }
                        
                        Divider()
                            .background(Color.primary.opacity(0.15))
                        
                        if lockConfirmationCreditedCount != nil {
                            Button(action: {
                                dismissStopSessionSheet()
                            }) {
                                Text(L10n.tr("done", lang))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Theme.islamicGreen)
                                    .cornerRadius(12)
                                    .shadow(color: Theme.islamicGreen.opacity(0.25), radius: 4, x: 0, y: 2)
                            }
                        } else {
                            Button(action: {
                                dismissStopSessionSheet()
                            }) {
                                Text(L10n.tr("cancel", lang))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(Color.primary.opacity(0.6))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                    .padding(20)
                    .frame(width: 280)
                    .background(Theme.cardBackground)
                    .cornerRadius(24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.6), radius: 20, x: 0, y: 10)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                .zIndex(10)
            }
        }
        .navigationTitle(localizedTitle)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        .toolbar {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        showInfoSheet = true
                    }) {
                        Image(systemName: "info.circle")
                            .foregroundColor(Theme.islamicGreen)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        showInfoSheet = true
                    }) {
                        Image(systemName: "info.circle")
                            .foregroundColor(Theme.islamicGreen)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear {
            if type == .istighfar {
                let active = activeIstighfarCases
                if let savedVersion = IstighfarForm(rawValue: settings.istighfarVersion),
                   let idx = active.firstIndex(of: savedVersion) {
                    selectedIndex = idx
                } else {
                    selectedIndex = 0
                }
            } else if type == .salawat {
                let active = activeSalawatCases
                if let savedVersion = SalawatForm(rawValue: settings.salawatVersion),
                   let idx = active.firstIndex(of: savedVersion) {
                    selectedIndex = idx
                } else {
                    selectedIndex = 0
                }
            }
            restorePersistedLockStateOnAppearIfNeeded()
        }
        .onDisappear {
            updateProximityMonitoring(forceDisable: true)
            if scenePhase == .active {
                if counterState == .running {
                    tickForegroundTimeBasedCounter(at: Date())
                    try? modelContext.save()
                }
                pauseTimer()
                lockController.reset()
                TasbihLockSessionStore.clearActiveSession()
                counterState = .idle
                sessionCount = 0
                activeSessionId = nil
                activeSessionStartDate = nil
            } else if lockController.state != .locked {
                autoTimer?.invalidate()
                autoTimer = nil
                lockedBeadActiveSession = nil
                liveActivityThrottler.reset()
                TasbihBeadClickPlayer.shared.stopSession()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            handleScenePhaseChange(newPhase)
        }
        .onChange(of: settings.tasbihPocketModeEnabled) { _, _ in
            updateProximityMonitoring()
        }
        .onChange(of: settings.tasbihBeadClickEnabled) { _, enabled in
            if counterState == .running && settings.tasbihAutoCount {
                let now = Date()
                if enabled {
                    let maghrib = solarManager.getMaghribDate(for: now)
                    let stopLimit = (maghrib != nil && maghrib! > now) ? maghrib : nil
                    configureBeadClickCadence(
                        anchorDate: runStartDate ?? now,
                        intervalSeconds: interval,
                        stopAtDate: stopLimit,
                        now: now
                    )
                } else {
                    TasbihBeadClickPlayer.shared.stopSession()
                    liveActivityThrottler.reset()
                }
                syncLiveActivity(
                    at: now,
                    countdownAnchor: runStartDate ?? now,
                    intervalAnchorDate: runStartDate ?? now,
                    intervalAnchorExactCount: Double(runStartCount),
                    isNewStart: false
                )
            } else if !enabled {
                TasbihBeadClickPlayer.shared.stopSession()
                liveActivityThrottler.reset()
            }
        }
        .onChange(of: settings.tasbihAutoCount) { _, isAuto in
            if !isAuto && counterState == .running {
                tickForegroundTimeBasedCounter(at: Date())
                try? modelContext.save()
                counterState = .idle
                pauseTimer()
            } else {
                updateProximityMonitoring()
            }
        }
        .onChange(of: solarManager.currentTrackingDate) { _, _ in
            // Während einer bestätigten Sperre übernimmt applyConfirmedLockSession die Vor-Maghrib-Gutschrift vor dem Reset
            if lockController.state != .locked {
                handleMaghribReset()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MaghribDayResetTriggered"))) { _ in
            if lockController.state != .locked {
                handleMaghribReset()
            }
        }
        #if os(iOS) && !SKIP
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            handleDeviceLockSignal()
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("TasbihLiveActivityStopRequested"))) { notification in
            let stoppedAt = (notification.userInfo?["stoppedAt"] as? Date) ?? Date()
            handleLiveActivityStopRequest(stoppedAt: stoppedAt)
        }
        .onChange(of: effectiveLanguage) { _, _ in
            let now = Date()
            updateInAppGoalCountdown(at: now)
            if counterState == .running {
                syncLiveActivity(at: now, countdownAnchor: runStartDate ?? now, isNewStart: false)
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            TranslationSheet(
                language: effectiveLanguage,
                title: localizedTitle,
                translation: currentTranslation
            )
        }
    }
    
    private func dismissStopSessionSheet() {
        withAnimation(.easeOut(duration: 0.2)) {
            showStopSessionSheet = false
        }
        lockConfirmationCreditedCount = nil
        lockConfirmationSessionId = nil
    }
    
    private func handleMaghribReset() {
        if counterState == .running {
            pauseTimer()
            counterState = .idle
        }
        sessionCount = 0
        activeSessionId = nil
        activeSessionStartDate = nil
        lockConfirmationCreditedCount = nil
        lockConfirmationSessionId = nil
        withAnimation(.easeInOut(duration: 0.3)) {
            showResetToast = true
        }
        #if os(iOS) && !SKIP
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation(.easeInOut(duration: 0.3)) {
                showResetToast = false
            }
        }
    }
    
    // MARK: - Actions
    
    private func handleCircleTap() {
        let useAuto = settings.tasbihAutoCount
        if useAuto {
            switch counterState {
            case .idle, .paused:
                counterState = .running
                startTimer()
            case .running:
                tickForegroundTimeBasedCounter(at: Date())
                try? modelContext.save()
                counterState = .paused
                pauseTimer()
            }
        } else {
            incrementCount(isAuto: false)
        }
    }
    
    private var currentTargetIdentifier: String {
        if let custom = customTasbih {
            return "custom_\(custom.id)"
        } else if let type = type {
            return "type_\(type.rawValue)"
        }
        return "unknown"
    }
    
    private func currentExactProgressCount(at date: Date = Date()) -> Double {
        let base = Double(getCurrentCount())
        guard counterState == .running, let anchor = runStartDate else { return base }
        let elapsed = max(0, date.timeIntervalSince(anchor))
        let exact = Double(max(0, runStartCount)) + (elapsed * runTempoPerMinute) / 60.0
        return max(base, exact)
    }
    
    private func syncLiveActivity(
        at anchorDate: Date,
        countdownAnchor: Date? = nil,
        intervalAnchorDate: Date? = nil,
        intervalAnchorExactCount: Double? = nil,
        countOverride: Int? = nil,
        isNewStart: Bool,
        exactProgressOverride: Double? = nil
    ) {
        guard counterState == .running && settings.tasbihAutoCount else { return }
        let maghrib = solarManager.getMaghribDate(for: anchorDate)
        let displayedCount = countOverride ?? getCurrentCount()
        let exactCount = exactProgressOverride ?? currentExactProgressCount(at: anchorDate)
        let isBeadClickLive = settings.tasbihBeadClickEnabled
        let unifiedTempo = activeTempoPerMinute
        if isNewStart {
            liveActivityThrottler.recordImmediateAnchorPush(count: displayedCount, at: anchorDate)
            TasbihLiveActivityManager.shared.startSession(
                anchorDate: anchorDate,
                dhikrTitle: localizedTitle,
                currentCount: displayedCount,
                exactProgressCount: exactCount,
                goalCount: currentGoal,
                tempoPerMinute: unifiedTempo,
                isLiveCountingActive: isBeadClickLive,
                maxBackgroundDuration: maxBackgroundAutoCountDuration,
                maghribDate: maghrib,
                language: effectiveLanguage
            )
        } else {
            TasbihLiveActivityManager.shared.updateSession(
                anchorDate: anchorDate,
                countdownAnchor: countdownAnchor ?? anchorDate,
                intervalAnchorDate: intervalAnchorDate,
                intervalAnchorExactCount: intervalAnchorExactCount,
                dhikrTitle: localizedTitle,
                currentCount: displayedCount,
                exactProgressCount: exactCount,
                goalCount: currentGoal,
                tempoPerMinute: unifiedTempo,
                isLiveCountingActive: isBeadClickLive,
                maxBackgroundDuration: maxBackgroundAutoCountDuration,
                maghribDate: maghrib,
                language: effectiveLanguage
            )
        }
    }
    
    private func handleLiveActivityStopRequest(stoppedAt: Date) {
        let (bgState, bgSession) = lockController.consumeOnForegroundReturn()
        if bgState == .locked, let session = bgSession ?? TasbihLockSessionStore.loadConfirmedLockSession() {
            applyConfirmedLockSession(session, explicitStopOverride: stoppedAt)
        } else if let persisted = TasbihLockSessionStore.loadConfirmedLockSession(),
                  persisted.targetIdentifier == currentTargetIdentifier {
            applyConfirmedLockSession(persisted, explicitStopOverride: stoppedAt)
        } else {
            if counterState == .running {
                tickForegroundTimeBasedCounter(at: stoppedAt)
                try? modelContext.save()
            }
            TasbihLockSessionStore.clearActiveSession()
            counterState = .paused
            pauseTimer()
        }
    }
    
    private func showCaughtUpFeedback(_ count: Int) {
        guard count > 0 else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            caughtUpCountBadge = count
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeInOut(duration: 0.25)) {
                if self.caughtUpCountBadge == count {
                    self.caughtUpCountBadge = nil
                }
            }
        }
    }
    
    private func setRecordCount(_ newCount: Int, on record: DailyRecord) {
        let clamped = min(max(0, newCount), 500_000)
        if let custom = customTasbih {
            record.setCustomTasbihCount(for: custom.id, count: clamped)
        } else if let type = type {
            switch type {
            case .istighfar: record.istighfarCount = clamped
            case .salawat: record.salawatCount = clamped
            case .subhanAllah: record.subhanAllahCount = clamped
            case .alhamdulillah: record.alhamdulillahCount = clamped
            case .allahuAkbar: record.allahuAkbarCount = clamped
            case .laIlahaIllallah: record.laIlahaIllallahCount = clamped
            }
        }
    }
    
    private var currentMinusTargetSession: TasbihSessionEntry? {
        todayRecord.eligibleTasbihSessionForMinus(
            targetIdentifier: currentTargetIdentifier,
            specificSessionId: lockConfirmationSessionId
        )
    }

    private var canTriggerMinusButton: Bool {
        if counterState == .running {
            let liveAdded = TasbihLockCounter.addedCount(
                elapsedSeconds: max(0, Date().timeIntervalSince(runStartDate ?? Date())),
                tempoPerMinute: activeTempoPerMinute
            )
            if sessionCount + liveAdded > 1 {
                return true
            }
        }
        return todayRecord.eligibleTasbihSessionForMinus(targetIdentifier: currentTargetIdentifier) != nil
    }

    private func makeCurrentLockSessionSnapshot(at date: Date) -> TasbihPersistedLockSession {
        let resolvedSessionId: String
        if let existing = activeSessionId {
            resolvedSessionId = existing
        } else {
            let generated = UUID().uuidString
            activeSessionId = generated
            activeSessionStartDate = date
            resolvedSessionId = generated
        }
        let resolvedStart = activeSessionStartDate ?? date
        return TasbihPersistedLockSession(
            targetIdentifier: currentTargetIdentifier,
            lockStartTimestamp: date.timeIntervalSince1970,
            startCount: getCurrentCount(),
            sessionBaseCount: sessionCount,
            tempoPerMinute: activeTempoPerMinute,
            dailyGoal: currentGoal,
            stopsAtDailyGoal: false,
            trackingDateTimestamp: solarManager.currentTrackingDate.timeIntervalSince1970,
            sessionId: resolvedSessionId,
            sessionStartTimestamp: resolvedStart.timeIntervalSince1970
        )
    }
    
    // MARK: - Zeitbasierter Auto-Counter (Vordergrund & Display-Sperre)
    
    private func updateInAppGoalCountdown(at now: Date = Date()) {
        guard settings.tasbihAutoCount,
              counterState == .running,
              getCurrentCount() < currentGoal else {
            if inAppGoalCountdownText != nil {
                inAppGoalCountdownText = nil
            }
            return
        }
        let exact = currentExactProgressCount(at: now)
        let nextText = TasbihLockCounter.formattedGoalCountdownText(
            currentCount: exact,
            dailyGoal: currentGoal,
            tempoPerMinute: activeTempoPerMinute,
            language: effectiveLanguage
        )
        if inAppGoalCountdownText != nextText {
            inAppGoalCountdownText = nextText
        }
    }
    
    private func updateProximityMonitoring(forceDisable: Bool = false) {
        #if os(iOS) && !SKIP
        let shouldEnable: Bool
        if forceDisable {
            shouldEnable = false
        } else {
            shouldEnable = TasbihLockCounter.shouldEnableProximityMonitoring(
                isRunning: counterState == .running,
                isAutoCount: settings.tasbihAutoCount,
                isPocketModeEnabled: settings.tasbihPocketModeEnabled,
                isSceneActive: scenePhase == .active
            )
        }
        if UIDevice.current.isProximityMonitoringEnabled != shouldEnable {
            UIDevice.current.isProximityMonitoringEnabled = shouldEnable
        }
        #endif
    }

    private func scheduleTickTimer() {
        autoTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            DispatchQueue.main.async {
                self.tickForegroundTimeBasedCounter(at: Date())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoTimer = timer
    }

    private func configureBeadClickCadence(
        anchorDate: Date,
        intervalSeconds: TimeInterval,
        stopAtDate: Date?,
        now: Date
    ) {
        TasbihBeadClickPlayer.shared.onScheduledClickPlayed = {
            guard counterState == .running && settings.tasbihBeadClickEnabled else { return }
            tickForegroundTimeBasedCounter(at: Date())
        }
        TasbihBeadClickPlayer.shared.startCadence(
            intervalSeconds: intervalSeconds,
            anchorDate: anchorDate,
            stopAtDate: stopAtDate,
            now: now
        )
    }

    private func startLockedBeadCountingLoop(session: TasbihPersistedLockSession) {
        guard settings.tasbihBeadClickEnabled && settings.tasbihAutoCount else {
            BeadClickDebugLogger.log(
                "startLockedBeadCountingLoop uebersprungen | beadClick=\(settings.tasbihBeadClickEnabled) | autoCount=\(settings.tasbihAutoCount)"
            )
            return
        }
        lockedBeadActiveSession = session

        let lockStart = Date(timeIntervalSince1970: session.lockStartTimestamp)
        if activeSessionId == nil {
            activeSessionId = session.sessionId ?? UUID().uuidString
        }
        if activeSessionStartDate == nil {
            activeSessionStartDate = session.sessionStartTimestamp.map { Date(timeIntervalSince1970: $0) } ?? lockStart
        }
        runStartDate = lockStart
        runStartCount = session.startCount
        runStartSessionCount = session.sessionBaseCount
        runTempoPerMinute = session.tempoPerMinute
        counterState = .running

        let now = Date()
        var earliestStop = lockStart.addingTimeInterval(maxBackgroundAutoCountDuration)
        if let maghrib = solarManager.getMaghribDate(for: lockStart), maghrib > lockStart, maghrib < earliestStop {
            earliestStop = maghrib
        }
        let lockInterval = 60.0 / max(0.1, session.tempoPerMinute)
        BeadClickDebugLogger.log(
            "startLockedBeadCountingLoop AKTIV | startCount=\(session.startCount) | interval=\(String(format: "%.3f", lockInterval))s | tempo=\(String(format: "%.2f", session.tempoPerMinute))/Min | stopLimit=\(BeadClickDebugLogger.timestamp(earliestStop))",
            at: now
        )
        configureBeadClickCadence(
            anchorDate: lockStart,
            intervalSeconds: lockInterval,
            stopAtDate: earliestStop,
            now: now
        )

        tickForegroundTimeBasedCounter(at: now)
        guard counterState == .running, lockedBeadActiveSession != nil else { return }

        liveActivityThrottler.recordImmediateAnchorPush(count: getCurrentCount(), at: now)
        syncLiveActivity(
            at: now,
            countdownAnchor: lockStart,
            intervalAnchorDate: lockStart,
            intervalAnchorExactCount: Double(session.startCount),
            isNewStart: false
        )
        scheduleTickTimer()
    }

    private func startTimer(
        preserveExistingLiveActivity: Bool = false,
        continuingSessionId: String? = nil,
        continuingSessionStart: Date? = nil
    ) {
        autoTimer?.invalidate()
        autoTimer = nil
        lockedBeadActiveSession = nil
        lockController.reset()
        
        let now = Date()
        if let continuingId = continuingSessionId {
            activeSessionId = continuingId
            activeSessionStartDate = continuingSessionStart ?? activeSessionStartDate ?? now
        } else {
            activeSessionId = UUID().uuidString
            activeSessionStartDate = now
            sessionCount = 0
        }
        runStartDate = now
        runStartCount = getCurrentCount()
        runStartSessionCount = sessionCount
        runTempoPerMinute = currentTempoPerMinute

        BeadClickDebugLogger.log(
            "Counter START | dhikr='\(localizedTitle)' | tasbihBeadClickEnabled=\(settings.tasbihBeadClickEnabled) | autoCount=\(settings.tasbihAutoCount) | vibrationEnabled=\(settings.tasbihVibrationEnabled) (strength=\(settings.tasbihVibrationStrength)) | count=\(runStartCount)/\(currentGoal) | interval=\(String(format: "%.3f", interval))s (\(String(format: "%.2f", runTempoPerMinute))/Min) | allSettingsCount=\(allSettings.count)",
            at: now
        )

        if settings.tasbihBeadClickEnabled {
            let maghrib = solarManager.getMaghribDate(for: now)
            let stopLimit = (maghrib != nil && maghrib! > now) ? maghrib : nil
            configureBeadClickCadence(
                anchorDate: now,
                intervalSeconds: interval,
                stopAtDate: stopLimit,
                now: now
            )
        } else {
            TasbihBeadClickPlayer.shared.stopSession(reason: "beadClick disabled at start")
        }
        
        updateInAppGoalCountdown(at: now)
        liveActivityThrottler.recordImmediateAnchorPush(count: runStartCount, at: now)
        syncLiveActivity(
            at: now,
            countdownAnchor: now,
            intervalAnchorDate: now,
            intervalAnchorExactCount: Double(runStartCount),
            isNewStart: !preserveExistingLiveActivity
        )
        #if os(iOS) && !SKIP
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        updateProximityMonitoring()
        
        // Sichtbarer Timer dient der Anzeige-Aktualisierung und Haptik; Perlen-Klicks sind sample-genau über AVAudioTime vorgeplant.
        scheduleTickTimer()
    }
    
    private func reanchorRunningTimer() {
        guard counterState == .running else { return }
        let now = Date()
        runStartDate = now
        runStartCount = getCurrentCount()
        runStartSessionCount = sessionCount
        runTempoPerMinute = currentTempoPerMinute
        if settings.tasbihBeadClickEnabled {
            let maghrib = solarManager.getMaghribDate(for: now)
            let stopLimit = (maghrib != nil && maghrib! > now) ? maghrib : nil
            // Tempo- oder Varianten-Wechsel: alle vorgeplanten Klicks sofort verwerfen und ab `now` neu einplanen
            configureBeadClickCadence(
                anchorDate: now,
                intervalSeconds: interval,
                stopAtDate: stopLimit,
                now: now
            )
        }
        updateInAppGoalCountdown(at: now)
        liveActivityThrottler.recordImmediateAnchorPush(count: runStartCount, at: now)
        syncLiveActivity(
            at: now,
            countdownAnchor: now,
            intervalAnchorDate: now,
            intervalAnchorExactCount: Double(runStartCount),
            isNewStart: false
        )
    }
    
    private func tickForegroundTimeBasedCounter(at now: Date) {
        guard counterState == .running, let anchorDate = runStartDate else { return }
        let isLockedWithBeadClick = (lockedBeadActiveSession != nil)

        // Falls wir mit aktivem Perlen-Klick bei gesperrtem Display weiterzählen, Grenzen (Maghrib & 30 Min.) sofort live prüfen
        // und Audio-Session unmittelbar deaktivieren, sobald eine Grenze erreicht ist!
        if let lockSession = lockedBeadActiveSession {
            let lockStart = Date(timeIntervalSince1970: lockSession.lockStartTimestamp)
            let prevTrackingDate = Date(timeIntervalSince1970: lockSession.trackingDateTimestamp)
            let liveTrackingDate = solarManager.getTrackingDate(for: now)

            // Grenze c (live bei Sperre): Maghrib / islamischer Tageswechsel erreicht -> sofort stoppen & Audio deaktivieren
            if !Calendar.current.isDate(prevTrackingDate, inSameDayAs: liveTrackingDate) {
                lockedBeadActiveSession = nil
                lockController.reset()
                pauseTimer() // Deaktiviert sofort AVAudioEngine + AVAudioSession!
                solarManager.checkMaghribCountdownAndTransitions()
                handleMaghribReset()
                // Vergangene Tage nie ändern: kein Minus-Korrekturdialog für den Vortag öffnen.
                return
            }

            // Grenze b (live bei Sperre): Maximal 30 Minuten gesperrt -> exakt kappen, sofort stoppen & Audio deaktivieren
            let lockedElapsed = now.timeIntervalSince(lockStart)
            if lockedElapsed >= maxBackgroundAutoCountDuration {
                let cappedTarget = TasbihLockCounter.countAt(
                    startCount: lockSession.startCount,
                    elapsedSeconds: maxBackgroundAutoCountDuration,
                    tempoPerMinute: lockSession.tempoPerMinute
                )
                let lockSessionId = lockSession.sessionId ?? activeSessionId ?? UUID().uuidString
                let lockSessStart = lockSession.sessionStartTimestamp.map { Date(timeIntervalSince1970: $0) } ?? lockStart
                let prevCount = getCurrentCount()
                if cappedTarget > prevCount {
                    todayRecord.recordTasbihSessionProgress(
                        sessionId: lockSessionId,
                        targetIdentifier: currentTargetIdentifier,
                        addedDelta: cappedTarget - prevCount,
                        fieldCountBeforeDelta: prevCount,
                        startDate: lockSessStart,
                        endDate: lockStart.addingTimeInterval(maxBackgroundAutoCountDuration)
                    )
                    setRecordCount(cappedTarget, on: todayRecord)
                    if settings.tasbihVibrationEnabled && TasbihLockCounter.shouldTriggerLockedVibration(
                        forCount: cappedTarget,
                        stepInterval: lockedVibrationStepInterval
                    ) {
                        #if os(iOS) && !SKIP
                        VibrationHelper.triggerCountHaptic(
                            strength: settings.tasbihVibrationStrength,
                            isAuto: true,
                            forceBackgroundSystemVibrate: true
                        )
                        #endif
                    }
                    try? modelContext.save()
                }
                let totalCredited = max(0, cappedTarget - lockSession.startCount)
                lockedBeadActiveSession = nil
                lockController.reset()
                counterState = .paused
                pauseTimer() // Deaktiviert sofort AVAudioEngine + AVAudioSession!
                if totalCredited > 0 {
                    lockConfirmationCreditedCount = totalCredited
                    lockConfirmationSessionId = lockSessionId
                    showStopSessionSheet = true
                }
                return
            }
        }

        let elapsed = max(0, now.timeIntervalSince(anchorDate))
        let targetCount = TasbihLockCounter.countAt(
            startCount: runStartCount,
            elapsedSeconds: elapsed,
            tempoPerMinute: runTempoPerMinute
        )
        let previousCount = getCurrentCount()
        guard targetCount > previousCount else {
            if !isLockedWithBeadClick {
                updateInAppGoalCountdown(at: now)
            }
            return
        }
        
        let delta = targetCount - previousCount
        let resolvedSessionId: String
        if let existing = activeSessionId {
            resolvedSessionId = existing
        } else {
            let generated = UUID().uuidString
            activeSessionId = generated
            activeSessionStartDate = anchorDate
            resolvedSessionId = generated
        }
        todayRecord.recordTasbihSessionProgress(
            sessionId: resolvedSessionId,
            targetIdentifier: currentTargetIdentifier,
            addedDelta: delta,
            fieldCountBeforeDelta: previousCount,
            startDate: activeSessionStartDate ?? anchorDate,
            endDate: now
        )
        setRecordCount(targetCount, on: todayRecord)
        sessionCount = runStartSessionCount + (targetCount - runStartCount)
        if !isLockedWithBeadClick {
            updateInAppGoalCountdown(at: now)
        }
        
        if settings.tasbihBeadClickEnabled {
            TasbihBeadClickPlayer.shared.ensureCadenceHealthy(now: now)
        }
        
        let shouldVibrateStep = !isLockedWithBeadClick || TasbihLockCounter.shouldTriggerLockedVibration(
            forCount: targetCount,
            stepInterval: lockedVibrationStepInterval
        )
        if settings.tasbihVibrationEnabled && shouldVibrateStep {
            #if os(iOS) && !SKIP
            VibrationHelper.triggerCountHaptic(
                strength: settings.tasbihVibrationStrength,
                isAuto: true,
                forceBackgroundSystemVibrate: isLockedWithBeadClick
            )
            #endif
        }
        
        if !isLockedWithBeadClick {
            triggerGreenFlash()
        }
        
        let goal = currentGoal
        let justReachedGoal = (previousCount < goal && targetCount >= goal)
        if targetCount >= goal {
            AdhkarReminderManager.shared.scheduleReminders(container: modelContext.container)
            if justReachedGoal && !isLockedWithBeadClick {
                withAnimation {
                    showMashaAllah = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    withAnimation {
                        showMashaAllah = false
                    }
                }
            }
        }
        
        try? modelContext.save()
        
        guard counterState == .running else { return }
        if settings.tasbihBeadClickEnabled {
            // Mit Perlen-Klick: große Zahl in Live Activity live aktualisieren, gebündelt auf max. 1 Update pro Sekunde
            let segmentAnchor = anchorDate
            let segmentBaseCount = Double(runStartCount)
            if justReachedGoal {
                liveActivityThrottler.recordImmediateAnchorPush(count: targetCount, at: now)
                syncLiveActivity(
                    at: now,
                    countdownAnchor: segmentAnchor,
                    intervalAnchorDate: segmentAnchor,
                    intervalAnchorExactCount: segmentBaseCount,
                    countOverride: targetCount,
                    isNewStart: false
                )
            } else {
                liveActivityThrottler.submit(count: targetCount, now: now) { bundledCount, sendDate in
                    guard self.counterState == .running && self.settings.tasbihBeadClickEnabled else { return }
                    self.syncLiveActivity(
                        at: sendDate,
                        countdownAnchor: segmentAnchor,
                        intervalAnchorDate: segmentAnchor,
                        intervalAnchorExactCount: segmentBaseCount,
                        countOverride: bundledCount,
                        isNewStart: false
                    )
                }
            }
        } else if justReachedGoal {
            // Ohne Perlen-Klick: wie bisher nur beim einmaligen Übergang auf "Ziel erreicht ✓" aktualisieren
            syncLiveActivity(at: now, countdownAnchor: anchorDate, isNewStart: false)
        }
    }
    
    private func pauseTimer() {
        BeadClickDebugLogger.log("pauseTimer aufgerufen -> stoppe Timer, Live Activity & Audio-Session")
        autoTimer?.invalidate()
        autoTimer = nil
        runStartDate = nil
        lockedBeadActiveSession = nil
        activeSessionId = nil
        activeSessionStartDate = nil
        sessionCount = 0
        inAppGoalCountdownText = nil
        liveActivityThrottler.reset()
        TasbihBeadClickPlayer.shared.stopSession(reason: "pauseTimer")
        TasbihLockSessionStore.clearActiveSession()
        TasbihLiveActivityManager.shared.endSession()
        updateProximityMonitoring(forceDisable: true)
        #if os(iOS) && !SKIP
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }
    
    private func handleDeviceLockSignal() {
        BeadClickDebugLogger.log(
            "Sperr-Signal (protectedDataWillBecomeUnavailable) empfangen | counterState=\(counterState) | lockState=\(lockController.state) | hasAutoTimer=\(autoTimer != nil) | hasLockedBeadSession=\(lockedBeadActiveSession != nil) | beadClick=\(settings.tasbihBeadClickEnabled)"
        )
        updateProximityMonitoring(forceDisable: true)
        guard settings.tasbihAutoCount else { return }
        guard counterState == .running || lockController.state == .pausedUnclear else { return }
        
        if let activeBeadSession = lockedBeadActiveSession {
            // Perlen-Klick-Schleife lief bereits nahtlos seit .background weiter -> nur Sperr-Status offiziell bestätigen (ohne Audio-Unterbrechung!)
            lockController.confirmLocked(fallbackSession: activeBeadSession)
            BeadClickDebugLogger.log("Sperr-Signal bestaetigt -> laufende Perlen-Klick-Schleife bleibt unterbrechungsfrei aktiv")
        } else if autoTimer != nil {
            // Fall A: Sperr-Signal traf bereits vor handleScenePhaseChange(.background) ein -> hier einmalig fest verankern
            let now = Date()
            let segmentStart = runStartDate ?? now
            let exactAtLock = currentExactProgressCount(at: now)
            tickForegroundTimeBasedCounter(at: now)
            autoTimer?.invalidate()
            autoTimer = nil
            runStartDate = nil
            try? modelContext.save()
            
            let snapshot = makeCurrentLockSessionSnapshot(at: now)
            lockController.confirmLocked(fallbackSession: snapshot)
            
            if settings.tasbihBeadClickEnabled {
                startLockedBeadCountingLoop(session: snapshot)
            } else {
                syncLiveActivity(
                    at: now,
                    countdownAnchor: segmentStart,
                    isNewStart: false,
                    exactProgressOverride: max(Double(getCurrentCount()), exactAtLock)
                )
            }
        } else {
            // Fall B (ohne Perlen-Klick): handleScenePhaseChange(.background) hat Zähler, Snapshot und Live Activity bereits verankert.
            let fallback = makeCurrentLockSessionSnapshot(at: Date())
            lockController.confirmLocked(fallbackSession: fallback)
            if settings.tasbihBeadClickEnabled,
               let confirmedSession = lockController.activeSession {
                startLockedBeadCountingLoop(session: confirmedSession)
            }
        }
    }
    
    private func restorePersistedLockStateOnAppearIfNeeded() {
        if let persisted = TasbihLockSessionStore.loadConfirmedLockSession(),
           persisted.targetIdentifier == currentTargetIdentifier {
            applyConfirmedLockSession(persisted)
            return
        }
        
        if let pending = TasbihLockSessionStore.consumePendingConfirmation(for: currentTargetIdentifier),
           pending.creditedCount > 0,
           pending.targetTrackingDateTimestamp == nil {
            counterState = .paused
            lockConfirmationCreditedCount = pending.creditedCount
            lockConfirmationSessionId = pending.sessionId
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                showStopSessionSheet = true
            }
        }
    }
    
    private func applyConfirmedLockSession(
        _ session: TasbihPersistedLockSession,
        explicitStopOverride: Date? = nil
    ) {
        autoTimer?.invalidate()
        autoTimer = nil
        runStartDate = nil
        lockedBeadActiveSession = nil
        liveActivityThrottler.reset()

        let storedStop = TasbihLockSessionStore.consumeExplicitStopDate()
        let explicitStopDate = explicitStopOverride ?? storedStop
        TasbihLockSessionStore.clearActiveSession()
        
        let now = Date()
        solarManager.checkMaghribCountdownAndTransitions()
        
        let lockStart = Date(timeIntervalSince1970: session.lockStartTimestamp)
        let prevTrackingDate = Date(timeIntervalSince1970: session.trackingDateTimestamp)
        let didDayChange = !Calendar.current.isDate(prevTrackingDate, inSameDayAs: solarManager.currentTrackingDate)
        let resolvedSessionId = session.sessionId ?? activeSessionId ?? UUID().uuidString
        let resolvedSessionStart = session.sessionStartTimestamp.map { Date(timeIntervalSince1970: $0) } ?? lockStart
        
        let maghribBoundary: Date? = {
            guard didDayChange else { return nil }
            if let maghrib = solarManager.getMaghribDate(for: prevTrackingDate), maghrib > lockStart {
                return maghrib
            }
            if let maghribFromBg = solarManager.getMaghribDate(for: lockStart), maghribFromBg > lockStart {
                return maghribFromBg
            }
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: prevTrackingDate))
        }()
        
        let result = TasbihLockCounter.evaluateLockCatchUp(
            TasbihLockCatchUpInput(
                startDate: lockStart,
                unlockDate: now,
                explicitStopDate: explicitStopDate,
                startCount: session.startCount,
                tempoPerMinute: session.tempoPerMinute,
                dailyGoal: session.dailyGoal,
                stopsAtDailyGoal: session.stopsAtDailyGoal,
                didIslamicDayChange: didDayChange,
                maghribBoundaryDate: maghribBoundary,
                maxLockDuration: maxBackgroundAutoCountDuration
            )
        )
        
        // Grenze c: Islamischer Tag (Maghrib) hat während der Sperre gewechselt
        if result.crossedMaghrib {
            if result.creditedToPreviousDay > 0 {
                let oldRecord = DailyRecord.current(in: modelContext, allRecords: allDailyRecords, date: prevTrackingDate)
                let expectedOldFinal = min(max(0, session.startCount) + result.creditedToPreviousDay, 500_000)
                let alreadyOnOld = TasbihLockSessionStore.readCount(targetIdentifier: currentTargetIdentifier, from: oldRecord)
                let remainingDelta = max(0, expectedOldFinal - alreadyOnOld)
                if remainingDelta > 0 {
                    oldRecord.recordTasbihSessionProgress(
                        sessionId: resolvedSessionId,
                        targetIdentifier: currentTargetIdentifier,
                        addedDelta: remainingDelta,
                        fieldCountBeforeDelta: alreadyOnOld,
                        startDate: resolvedSessionStart,
                        endDate: maghribBoundary ?? now
                    )
                    TasbihLockSessionStore.applyCountDelta(
                        remainingDelta,
                        targetIdentifier: currentTargetIdentifier,
                        to: oldRecord
                    )
                    try? modelContext.save()
                }
                showCaughtUpFeedback(result.creditedToPreviousDay)
            }
            
            handleMaghribReset()
            TasbihBeadClickPlayer.shared.stopSession(reason: "crossedMaghrib")
            // Vergangene Tage nie ändern: kein Minus-Korrekturdialog für den Vortag öffnen.
            return
        }
        
        // Gleicher islamischer Tag
        if result.creditedToCurrentDay > 0 {
            let alreadyOnCurrent = getCurrentCount()
            let remainingDelta = max(0, result.finalCurrentDayCount - alreadyOnCurrent)
            if remainingDelta > 0 {
                todayRecord.recordTasbihSessionProgress(
                    sessionId: resolvedSessionId,
                    targetIdentifier: currentTargetIdentifier,
                    addedDelta: remainingDelta,
                    fieldCountBeforeDelta: alreadyOnCurrent,
                    startDate: resolvedSessionStart,
                    endDate: lockStart.addingTimeInterval(result.effectiveCountedSeconds)
                )
            }
            setRecordCount(result.finalCurrentDayCount, on: todayRecord)
            sessionCount = session.sessionBaseCount + result.creditedToCurrentDay
            try? modelContext.save()
            showCaughtUpFeedback(result.creditedToCurrentDay)
        } else {
            sessionCount = session.sessionBaseCount
        }
        
        if result.reachedDailyGoal {
            AdhkarReminderManager.shared.scheduleReminders(container: modelContext.container)
            withAnimation {
                showMashaAllah = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                withAnimation {
                    showMashaAllah = false
                }
            }
        }
        
        // Grenze d: Sperre > 5 Minuten -> vorhandenen Korrekturdialog mit session_finish_msg zeigen (wirkt nur auf diese eine Sitzung)
        if result.shouldShowConfirmationDialog {
            counterState = .paused
            pauseTimer()
            lockConfirmationCreditedCount = result.creditedToCurrentDay
            lockConfirmationSessionId = resolvedSessionId
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                showStopSessionSheet = true
            }
            return
        }
        
        if result.shouldStopCounter {
            counterState = .paused
            pauseTimer()
        } else {
            counterState = .running
            startTimer(
                preserveExistingLiveActivity: true,
                continuingSessionId: resolvedSessionId,
                continuingSessionStart: resolvedSessionStart
            )
        }
    }
    
    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        BeadClickDebugLogger.log(
            "scenePhase -> \(newPhase) | counterState=\(counterState) | lockState=\(lockController.state) | beadClick=\(settings.tasbihBeadClickEnabled)"
        )
        switch newPhase {
        case .background:
            updateProximityMonitoring(forceDisable: true)
            guard counterState == .running && settings.tasbihAutoCount else { return }
            guard lockController.state != .locked, lockedBeadActiveSession == nil, autoTimer != nil else { return }
            let now = Date()
            let segmentStart = runStartDate ?? now
            let exactAtBg = currentExactProgressCount(at: now)
            // Zählerstand bis zum Hintergrund-Eintritt exakt berechnen und sofort in SwiftData speichern
            tickForegroundTimeBasedCounter(at: now)
            try? modelContext.save()

            let snapshot = makeCurrentLockSessionSnapshot(at: now)

            if settings.tasbihBeadClickEnabled {
                // WICHTIG fuer iOS-Hintergrund-Audio: AVAudioEngine & clickNode duerfen beim Wechsel nach .background NICHT
                // gestoppt werden, da iOS sonst das spaetere Starten nach ~10s (protectedDataWillBecomeUnavailable) mit '!pla'
                // blockiert und auf dem Sperrbildschirm weder Klick noch Vibration noch Live-Zahl-Updates stattfinden.
                // Daher laeuft die Perlen-Klick-Schleife nahtlos weiter; kommt innerhalb von 15s kein Sperr-Signal ("App verlassen"),
                // wird sofort gestoppt und auf snapshot.startCount zurueckgesetzt.
                startLockedBeadCountingLoop(session: snapshot)
                lockController.beginBackgroundUnclear(
                    session: snapshot,
                    onConfirmedLocked: { confirmed in
                        if self.lockedBeadActiveSession == nil && self.settings.tasbihBeadClickEnabled {
                            self.startLockedBeadCountingLoop(session: confirmed)
                        }
                    },
                    onConfirmedLeftApp: {
                        // "App verlassen" (kein Sperr-Signal): auf Austritts-Stand zuruecksetzen, alle Klicks sofort verwerfen & Session beenden
                        self.autoTimer?.invalidate()
                        self.autoTimer = nil
                        self.runStartDate = nil
                        if let sid = snapshot.sessionId {
                            self.todayRecord.rollbackTasbihSession(sessionId: sid, toCountedAmount: snapshot.sessionBaseCount)
                        }
                        self.setRecordCount(snapshot.startCount, on: self.todayRecord)
                        self.sessionCount = 0
                        self.activeSessionId = nil
                        self.activeSessionStartDate = nil
                        try? self.modelContext.save()
                        self.counterState = .paused
                        self.lockedBeadActiveSession = nil
                        self.liveActivityThrottler.reset()
                        TasbihBeadClickPlayer.shared.stopSession(reason: "confirmedLeftApp")
                        self.updateProximityMonitoring(forceDisable: true)
                        #if os(iOS) && !SKIP
                        UIApplication.shared.isIdleTimerDisabled = false
                        #endif
                    }
                )
            } else {
                autoTimer?.invalidate()
                autoTimer = nil
                runStartDate = nil
                // Live Activity einmalig beim Sperren mit den festen Anker-Zeitpunkten aktualisieren
                syncLiveActivity(
                    at: now,
                    countdownAnchor: segmentStart,
                    isNewStart: false,
                    exactProgressOverride: max(Double(getCurrentCount()), exactAtBg)
                )
                lockController.beginBackgroundUnclear(session: snapshot) {
                    self.counterState = .paused
                    self.lockedBeadActiveSession = nil
                    self.liveActivityThrottler.reset()
                    TasbihBeadClickPlayer.shared.stopSession(reason: "confirmedLeftApp (silent mode)")
                    self.updateProximityMonitoring(forceDisable: true)
                    #if os(iOS) && !SKIP
                    UIApplication.shared.isIdleTimerDisabled = false
                    #endif
                }
            }
            
        case .active:
            let (bgState, bgSession) = lockController.consumeOnForegroundReturn()
            BeadClickDebugLogger.log("Wiederaufnahme im Vordergrund (.active) | bgState=\(bgState) | hasBgSession=\(bgSession != nil)")
            switch bgState {
            case .locked:
                if let session = bgSession ?? TasbihLockSessionStore.loadConfirmedLockSession() {
                    applyConfirmedLockSession(session)
                } else {
                    counterState = .paused
                    pauseTimer()
                }
            case .pausedUnclear, .leftApp:
                // App verlassen (oder Rückkehr vor Sperr-Bestätigung ohne Sperre) -> gestoppt, Zählerstand bleibt exakt beim Verlassen
                if settings.tasbihBeadClickEnabled, let session = bgSession {
                    if let sid = session.sessionId {
                        todayRecord.rollbackTasbihSession(sessionId: sid, toCountedAmount: session.sessionBaseCount)
                    }
                    setRecordCount(session.startCount, on: todayRecord)
                    try? modelContext.save()
                }
                TasbihLockSessionStore.clearActiveSession()
                counterState = .paused
                pauseTimer()
            case .none:
                restorePersistedLockStateOnAppearIfNeeded()
            }
            updateProximityMonitoring()
            
        default:
            break
        }
    }
    
    private func handleMinusButtonTap() {
        if counterState == .running {
            tickForegroundTimeBasedCounter(at: Date())
            try? modelContext.save()
            counterState = .paused
            pauseTimer()
        } else {
            // Manuelle Tipp-Sitzung abschließen, bevor Minus ausgewertet wird
            activeSessionId = nil
            activeSessionStartDate = nil
            sessionCount = 0
        }
        lockConfirmationCreditedCount = nil
        lockConfirmationSessionId = nil

        guard todayRecord.eligibleTasbihSessionForMinus(targetIdentifier: currentTargetIdentifier) != nil else {
            withAnimation(.easeInOut(duration: 0.25)) {
                showNoSessionToast = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showNoSessionToast = false
                }
            }
            return
        }

        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            showStopSessionSheet = true
        }
    }
    
    private func saveSession(discountPercent: Int) {
        guard let _ = todayRecord.applyTasbihMinusDiscount(
            percent: discountPercent,
            targetIdentifier: currentTargetIdentifier,
            specificSessionId: lockConfirmationSessionId
        ) else {
            return
        }
        try? modelContext.save()
        
        counterState = .idle
        sessionCount = 0
        activeSessionId = nil
        activeSessionStartDate = nil
        lockConfirmationCreditedCount = nil
        lockConfirmationSessionId = nil
        
        withAnimation(.easeInOut(duration: 0.2)) {
            flashGreen = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            withAnimation(.easeInOut(duration: 0.2)) {
                flashGreen = false
            }
        }
        
        #if os(iOS) && !SKIP
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
    
    private func resetCurrentCountToZero() {
        let record = todayRecord
        if let custom = customTasbih {
            record.setCustomTasbihCount(for: custom.id, count: 0)
        } else if let type = type {
            switch type {
            case .istighfar:
                record.istighfarCount = 0
                record.istighfarMediumCount = 0
                record.istighfarSayyidCount = 0
            case .salawat:
                record.salawatCount = 0
                record.salawatCombinedCount = 0
                record.salawatIbrahimiyahCount = 0
            case .subhanAllah: record.subhanAllahCount = 0
            case .alhamdulillah: record.alhamdulillahCount = 0
            case .allahuAkbar: record.allahuAkbarCount = 0
            case .laIlahaIllallah: record.laIlahaIllallahCount = 0
            }
        }
        record.clearTasbihSessions(for: currentTargetIdentifier)
        sessionCount = 0
        activeSessionId = nil
        activeSessionStartDate = nil
        try? modelContext.save()
    }
    
    private func getCurrentCount() -> Int {
        let record = todayRecord
        let rawCount: Int
        if let custom = customTasbih {
            rawCount = record.getCustomTasbihCount(for: custom.id)
        } else if let type = type {
            switch type {
            case .istighfar: rawCount = record.istighfarCount
            case .salawat: rawCount = record.salawatCount
            case .subhanAllah: rawCount = record.subhanAllahCount
            case .alhamdulillah: rawCount = record.alhamdulillahCount
            case .allahuAkbar: rawCount = record.allahuAkbarCount
            case .laIlahaIllallah: rawCount = record.laIlahaIllallahCount
            }
        } else {
            rawCount = 0
        }
        
        // Automatische Selbstheilung: Falls der Zählerstand z.B. durch Fehleingabe extrem hoch ist (> 500.000)
        if rawCount > 500_000 {
            DispatchQueue.main.async {
                self.resetCurrentCountToZero()
            }
            return 0
        }
        return max(0, rawCount)
    }
    
    private func dismissManualAdd() {
        withAnimation(.easeOut(duration: 0.2)) {
            showManualAddAlert = false
        }
        manualAddAmount = ""
        isTextFieldFocused = false
    }
    
    private func addManualCount(_ amount: Int) {
        let now = Date()
        if counterState == .running {
            tickForegroundTimeBasedCounter(at: now)
        } else {
            activeSessionId = nil
            activeSessionStartDate = nil
            sessionCount = 0
        }
        let safeAmount = min(max(1, amount), 5_000)
        let record = todayRecord
        let previousFieldCount = getCurrentCount()
        let updatedTotal = min(previousFieldCount + safeAmount, 500_000)
        let actualAdded = max(0, updatedTotal - previousFieldCount)
        if actualAdded > 0 {
            record.appendCompletedTasbihSession(
                targetIdentifier: currentTargetIdentifier,
                countedAmount: actualAdded,
                fieldCountBeforeAddition: previousFieldCount,
                startDate: now,
                endDate: now
            )
            setRecordCount(updatedTotal, on: record)
        }
        if counterState == .running {
            reanchorRunningTimer()
        }
        checkCompletion()
        try? modelContext.save()
    }
    
    private func incrementCount(isAuto: Bool = false) {
        let now = Date()
        let record = todayRecord
        
        if settings.tasbihVibrationEnabled {
            #if os(iOS) && !SKIP
            VibrationHelper.triggerCountHaptic(strength: settings.tasbihVibrationStrength, isAuto: isAuto)
            #endif
        }
        
        let previousFieldCount = getCurrentCount()
        let updatedTotal = min(previousFieldCount + 1, 500_000)
        let actualAdded = max(0, updatedTotal - previousFieldCount)
        if actualAdded > 0 {
            let sid: String
            if let existing = activeSessionId {
                sid = existing
            } else {
                let generated = UUID().uuidString
                activeSessionId = generated
                activeSessionStartDate = now
                sid = generated
            }
            record.recordTasbihSessionProgress(
                sessionId: sid,
                targetIdentifier: currentTargetIdentifier,
                addedDelta: actualAdded,
                fieldCountBeforeDelta: previousFieldCount,
                startDate: activeSessionStartDate ?? now,
                endDate: now
            )
            setRecordCount(updatedTotal, on: record)
        }
        
        sessionCount += actualAdded
        
        triggerGreenFlash()
        
        checkCompletion()
        try? modelContext.save()
    }
    
    private func triggerGreenFlash() {
        let now = CACurrentMediaTime()
        let interval: Double
        if lastIncrementTime > 0 {
            interval = max(0.01, now - lastIncrementTime)
        } else {
            interval = Theme.tasbihFlashSlowIntervalThreshold
        }
        lastIncrementTime = now
        
        // 1. Stärke proportional zum Intervall berechnen (bei ruhigem Tempo >= 2.0s 100%, bei 0,5s ca. 35%)
        let strengthFactor: Double
        if interval >= Theme.tasbihFlashSlowIntervalThreshold {
            strengthFactor = 1.0
        } else if interval <= Theme.tasbihFlashFastIntervalThreshold {
            strengthFactor = Theme.tasbihFlashMinStrengthFactor
        } else {
            let progress = (interval - Theme.tasbihFlashFastIntervalThreshold) /
                           (Theme.tasbihFlashSlowIntervalThreshold - Theme.tasbihFlashFastIntervalThreshold)
            strengthFactor = Theme.tasbihFlashMinStrengthFactor + progress * (1.0 - Theme.tasbihFlashMinStrengthFactor)
        }
        
        // 2. Dauer proportional berechnen und auf max. 40% des Abstands begrenzen
        let baseTotalDuration = Theme.tasbihFlashBaseHoldDuration + Theme.tasbihFlashBaseFadeOutDuration
        let durationFactor: Double
        if interval >= Theme.tasbihFlashSlowIntervalThreshold {
            durationFactor = 1.0
        } else if interval <= Theme.tasbihFlashFastIntervalThreshold {
            durationFactor = Theme.tasbihFlashMinDurationFactor
        } else {
            let progress = (interval - Theme.tasbihFlashFastIntervalThreshold) /
                           (Theme.tasbihFlashSlowIntervalThreshold - Theme.tasbihFlashFastIntervalThreshold)
            durationFactor = Theme.tasbihFlashMinDurationFactor + progress * (1.0 - Theme.tasbihFlashMinDurationFactor)
        }
        
        let targetTotalDuration = baseTotalDuration * durationFactor
        let maxAllowedDuration = interval * Theme.tasbihFlashMaxDurationRatio
        let finalTotalDuration = min(targetTotalDuration, maxAllowedDuration)
        
        let holdDelay = finalTotalDuration * (Theme.tasbihFlashBaseHoldDuration / baseTotalDuration)
        let fadeOutDuration = finalTotalDuration * (Theme.tasbihFlashBaseFadeOutDuration / baseTotalDuration)
        let fadeInDuration = finalTotalDuration * (Theme.tasbihFlashBaseFadeInDuration / baseTotalDuration)
        
        flashOpacity = strengthFactor
        flashToken &+= 1
        let currentToken = flashToken
        withAnimation(.easeIn(duration: fadeInDuration)) {
            flashGreen = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + holdDelay) {
            guard self.flashToken == currentToken else { return }
            withAnimation(.easeOut(duration: fadeOutDuration)) {
                self.flashGreen = false
            }
        }
    }
    
    private func checkCompletion() {
        if getCurrentCount() >= currentGoal {
            AdhkarReminderManager.shared.scheduleReminders(container: modelContext.container)
            if getCurrentCount() == currentGoal {
                withAnimation {
                    showMashaAllah = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    withAnimation {
                        showMashaAllah = false
                    }
                }
            }
        }
    }
    
    private func updateTempo(to newValue: Int) {
        let currentStatus = counterState
        if currentStatus == .running {
            tickForegroundTimeBasedCounter(at: Date())
        }
        
        if let _ = customTasbih {
            if currentStatus == .running {
                reanchorRunningTimer()
            }
            return
        }
        
        guard let type = type else { return }
        let s = UserSettings.ensureSingleInstance(in: modelContext)
        switch type {
        case .istighfar:
            guard selectedIndex < activeIstighfarCases.count else { break }
            let form = activeIstighfarCases[selectedIndex]
            switch form {
            case .kurz: s.istighfarKurzBpm = newValue
            case .extended: s.istighfarExtendedBpm = newValue
            case .gewaltig: s.istighfarGewaltigBpm = newValue
            case .yunus: s.istighfarYunusBpm = newValue
            case .lang: s.istighfarLangBpm = newValue
            }
        case .salawat:
            guard selectedIndex < activeSalawatCases.count else { break }
            let form = activeSalawatCases[selectedIndex]
            switch form {
            case .waSallim: s.salawatWaSallimBpm = newValue
            case .kurz: s.salawatKurzBpm = newValue
            case .lang: s.salawatLangBpm = newValue
            }
        case .subhanAllah: s.subhanAllahPerMinute = newValue
        case .alhamdulillah: s.alhamdulillahPerMinute = newValue
        case .allahuAkbar: s.allahuAkbarPerMinute = newValue
        case .laIlahaIllallah: s.laIlahaIllallahPerMinute = newValue
        }
        s.touchUpdatedAt()
        try? modelContext.save()
        
        if currentStatus == .running {
            reanchorRunningTimer()
        }
    }
}

struct TranslationSheet: View {
    @Environment(\.dismiss) var dismiss
    let language: String
    let title: String
    let translation: String
    
    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(title)
                                .font(.headline)
                                .foregroundColor(.gray)
                                .padding(.top, 16)
                        }
                        
                        if language != "ar" {
                            Text(translation)
                                .font(.body)
                                .foregroundColor(.primary)
                                .lineSpacing(6)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.cardBackground)
                                .cornerRadius(16)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .navigationTitle("")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("done", language)) {
                        dismiss()
                    }
                    .foregroundColor(Theme.islamicGreen)
                }
            }
            #if os(iOS)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
        }
    }
}

struct CompactTasbihSpeedSelector: View {
    let currentStep: Int
    let language: String
    let onSelectStep: (Int) -> Void
    
    var body: some View {
        HStack(spacing: 2) {
            // Option 0: Schildkröte (Langsam)
            segmentButton(stepIndex: 0, accessibilityText: L10n.tr("tempo_slow", language)) {
                Image(systemName: "tortoise.fill")
                    .font(.system(size: 13, weight: currentStep == 0 ? .semibold : .medium))
            }
            
            // Option 1: "Normal"
            segmentButton(stepIndex: 1, accessibilityText: L10n.tr("tempo_normal", language)) {
                Text(L10n.tr("tempo_normal", language))
                    .font(.system(size: 12, weight: currentStep == 1 ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            
            // Option 2: Hase (Schnell)
            segmentButton(stepIndex: 2, accessibilityText: L10n.tr("tempo_fast", language)) {
                Image(systemName: "hare.fill")
                    .font(.system(size: 13, weight: currentStep == 2 ? .semibold : .medium))
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
    
    @ViewBuilder
    private func segmentButton<V: View>(stepIndex: Int, accessibilityText: String, @ViewBuilder content: () -> V) -> some View {
        let isSelected = currentStep == stepIndex
        Button(action: {
            if stepIndex != currentStep {
                #if os(iOS) && !SKIP
                let generator = UISelectionFeedbackGenerator()
                generator.selectionChanged()
                #endif
                onSelectStep(stepIndex)
            }
        }) {
            content()
                .foregroundColor(isSelected ? Theme.islamicGreen : Color.gray)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(
                    Group {
                        if isSelected {
                            Capsule()
                                .fill(Theme.islamicGreen.opacity(0.18))
                        } else {
                            Color.clear
                        }
                    }
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .frame(minHeight: 44)
    }
}

struct ManualAddTextField: View {
    @Binding var manualAddAmount: String
    @FocusState.Binding var isTextFieldFocused: Bool
    
    var body: some View {
        #if os(iOS)
        TextField("0", text: $manualAddAmount)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.system(size: 32, weight: .bold, design: .rounded))
            .foregroundColor(.primary)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05))
            .cornerRadius(12)
            .focused($isTextFieldFocused)
            .frame(width: 140)
            .onChange(of: manualAddAmount) { _, newValue in
                let filtered = newValue.filter { "0123456789".contains($0) }
                if let val = Int(filtered), val > 5000 {
                    manualAddAmount = "5000"
                } else if filtered != newValue || filtered.count > 4 {
                    manualAddAmount = String(filtered.prefix(4))
                }
            }
            .onAppear {
                isTextFieldFocused = true
            }
        #else
        TextField("0", text: $manualAddAmount)
            .focused($isTextFieldFocused)
            .frame(width: 140)
            .onChange(of: manualAddAmount) { _, newValue in
                let filtered = newValue.filter { "0123456789".contains($0) }
                if let val = Int(filtered), val > 5000 {
                    manualAddAmount = "5000"
                } else if filtered != newValue || filtered.count > 4 {
                    manualAddAmount = String(filtered.prefix(4))
                }
            }
        #endif
    }
}
