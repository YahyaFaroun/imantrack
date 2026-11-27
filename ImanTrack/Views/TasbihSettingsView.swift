import SwiftUI
import SwiftData
#if canImport(ActivityKit)
import ActivityKit
#endif

struct TasbihSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var settingsList: [UserSettings]
    @Query(sort: \CustomTasbih.createdAt, order: .forward) private var customTasbihs: [CustomTasbih]
    
    @State private var showAddCustomDhikr = false
    @State private var newDhikrTitle = ""
    @State private var newDhikrArabic = ""
    @State private var newDhikrTransliteration = ""
    @State private var newDhikrGoal = 100
    @State private var dhikrToEdit: CustomTasbih?
    
    @State private var tasbihAutoCount: Bool = true
    @State private var tasbihPocketModeEnabled: Bool = true
    @State private var tasbihVibrationEnabled: Bool = true
    @State private var tasbihVibrationStrength: Int = 0
    @State private var tasbihBeadClickEnabled: Bool = false
    @State private var areLiveActivitiesEnabled: Bool = true
    
    @State private var istighfarEnabled: Bool = true
    @State private var istighfarGoal: Int = 1000
    
    @State private var salawatEnabled: Bool = true
    @State private var salawatGoal: Int = 500
    @State private var salawatFridayGoalEnabled: Bool = false
    @State private var salawatFridayGoal: Int = 1000
    
    @State private var subhanAllahEnabled: Bool = true
    @State private var subhanAllahGoal: Int = 100
    
    @State private var alhamdulillahEnabled: Bool = true
    @State private var alhamdulillahGoal: Int = 100
    
    @State private var allahuAkbarEnabled: Bool = true
    @State private var allahuAkbarGoal: Int = 100
    
    @State private var laIlahaIllallahEnabled: Bool = true
    @State private var laIlahaIllallahGoal: Int = 100
    

    

    private var language: String {
        settingsList.first?.language ?? "de"
    }
    
    var body: some View {
        Form {
            Section(header: Text(L10n.tr("tasbih_count_mode", language))) {
                Picker(L10n.tr("tasbih_count_mode", language), selection: $tasbihAutoCount) {
                    Text(L10n.tr("adhkar_count_manual", language)).tag(false)
                    Text(L10n.tr("adhkar_count_auto", language)).tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: tasbihAutoCount) { _, _ in saveSettings() }
                
                Toggle(L10n.tr("tasbih_pocket_mode", language), isOn: $tasbihPocketModeEnabled)
                    .onChange(of: tasbihPocketModeEnabled) { _, _ in saveSettings() }
            }
            
            Section {
                Toggle(L10n.tr("vibration_feedback", language), isOn: $tasbihVibrationEnabled)
                    .onChange(of: tasbihVibrationEnabled) { _, _ in saveSettings() }
                
                if tasbihVibrationEnabled {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.tr("vibration_strength", language))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Picker(L10n.tr("vibration_strength", language), selection: $tasbihVibrationStrength) {
                            Text(L10n.tr("vibration_standard", language)).tag(0)
                            Text(L10n.tr("vibration_strong", language)).tag(1)
                            Text(L10n.tr("vibration_extra_strong", language)).tag(2)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: tasbihVibrationStrength) { _, newValue in
                            saveSettings()
                            #if os(iOS) && !SKIP
                            VibrationHelper.triggerCountHaptic(strength: newValue, isAuto: false)
                            #endif
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Toggle(L10n.tr("tasbih_bead_click", language), isOn: $tasbihBeadClickEnabled)
                    .onChange(of: tasbihBeadClickEnabled) { _, newValue in
                        saveSettings()
                        BeadClickDebugLogger.log("Einstellung tasbihBeadClickEnabled gespeichert -> \(newValue)")
                    }
            }
            
            Section(header: Text(L10n.tr("tasbih_live_activities_header", language))) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.tr("tasbih_live_activities_header", language))
                            .font(.body)
                            .foregroundColor(.primary)
                        Spacer()
                        Text(L10n.tr(areLiveActivitiesEnabled ? "tasbih_live_activities_status_enabled" : "tasbih_live_activities_status_disabled", language))
                            .font(.subheadline)
                            .foregroundColor(areLiveActivitiesEnabled ? Theme.islamicGreen : .secondary)
                    }
                    
                    Text(L10n.tr(areLiveActivitiesEnabled ? "tasbih_live_activities_enabled_desc" : "tasbih_live_activities_disabled_desc", language))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                
                Button(action: {
                    #if os(iOS) && !SKIP
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                    #endif
                }) {
                    HStack {
                        Text(L10n.tr("tasbih_live_activities_open_settings", language))
                            .foregroundColor(Theme.islamicGreen)
                        Spacer()
                        Image(systemName: "arrow.up.forward.app")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Section(header: Text(L10n.tr("versions", language))) {
                tasbihSettingRow(title: L10n.tr("tasbih_type_istighfar", language), arabicLabel: "أستغفر الله", isEnabled: $istighfarEnabled, goal: $istighfarGoal, saveAction: saveSettings, minVal: 100, maxVal: 50000, step: 100)
                
                tasbihSettingRow(title: L10n.tr("tasbih_type_salawat", language), arabicLabel: "اللهم صل على محمد", isEnabled: $salawatEnabled, goal: $salawatGoal, saveAction: saveSettings, minVal: 100, maxVal: 50000, step: 100)
                
                if salawatEnabled {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(L10n.tr("salawat_friday_goal_toggle", language), isOn: $salawatFridayGoalEnabled)
                            .onChange(of: salawatFridayGoalEnabled) { _, _ in saveSettings() }
                        if salawatFridayGoalEnabled {
                            Stepper(value: $salawatFridayGoal, in: 100...50000, step: 100) {
                                HStack {
                                    Text(L10n.tr("salawat_friday_goal_amount", language))
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                    Spacer()
                                    Text("\(formatNumber(salawatFridayGoal))")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundColor(Theme.islamicGreen)
                                }
                            }
                            .padding(.leading)
                            .onChange(of: salawatFridayGoal) { _, _ in saveSettings() }
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                tasbihSettingRow(title: L10n.tr("tasbih_subhanallah", language), arabicLabel: "سبحان الله وبحمده", isEnabled: $subhanAllahEnabled, goal: $subhanAllahGoal, saveAction: saveSettings, minVal: 10, maxVal: 10000, step: 10)
                
                tasbihSettingRow(title: L10n.tr("tasbih_alhamdulillah", language), arabicLabel: "الحمد لله", isEnabled: $alhamdulillahEnabled, goal: $alhamdulillahGoal, saveAction: saveSettings, minVal: 10, maxVal: 10000, step: 10)
                
                tasbihSettingRow(title: L10n.tr("tasbih_lahawla", language), arabicLabel: "لا حول ولا قوة إلا بالله", isEnabled: $allahuAkbarEnabled, goal: $allahuAkbarGoal, saveAction: saveSettings, minVal: 10, maxVal: 10000, step: 10)
                
                tasbihSettingRow(title: L10n.tr("tasbih_type_lailahaillallah", language), arabicLabel: "لا إله إلا الله", isEnabled: $laIlahaIllallahEnabled, goal: $laIlahaIllallahGoal, saveAction: saveSettings, minVal: 10, maxVal: 10000, step: 10)
                
            }
            
            Section(header: Text(L10n.tr("custom_dhikr", language))) {
                ForEach(customTasbihs) { custom in
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(
                            get: { custom.isEnabled },
                            set: { newValue in
                                custom.isEnabled = newValue
                                try? modelContext.save()
                            }
                        )) {
                            HStack {
                                Text(custom.title)
                                Spacer()
                                Button(action: {
                                    dhikrToEdit = custom
                                    newDhikrTitle = custom.title
                                    newDhikrArabic = custom.arabic
                                    newDhikrTransliteration = custom.transliteration
                                    newDhikrGoal = custom.goal
                                    showAddCustomDhikr = true
                                }) {
                                    Image(systemName: "pencil")
                                        .foregroundColor(.blue)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .padding(.trailing, 8)
                                
                                Button(role: .destructive) {
                                    modelContext.delete(custom)
                                    try? modelContext.save()
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                        
                        if custom.isEnabled {
                            Stepper(value: Binding(
                                get: { custom.goal },
                                set: { newValue in
                                    custom.goal = newValue
                                    try? modelContext.save()
                                }
                            ), in: 10...100000, step: 10) {
                                HStack {
                                    if !custom.arabic.isEmpty {
                                        Text(custom.arabic)
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                    Spacer()
                                    Text("\(formatNumber(custom.goal))")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundColor(Theme.islamicGreen)
                                }
                            }
                            .padding(.leading)
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Button(action: { 
                    dhikrToEdit = nil
                    newDhikrTitle = ""
                    newDhikrArabic = ""
                    newDhikrTransliteration = ""
                    newDhikrGoal = 100
                    showAddCustomDhikr = true 
                }) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(Theme.islamicGreen)
                        Text(L10n.tr("add_custom_dhikr", language))
                            .foregroundColor(.primary)
                    }
                }
            }
        }
        .navigationTitle(L10n.tr("tasbih_sec", language))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshLiveActivitiesStatus()
            if let s = settingsList.first {
                tasbihAutoCount = s.tasbihAutoCount
                tasbihPocketModeEnabled = s.tasbihPocketModeEnabled
                tasbihVibrationEnabled = s.tasbihVibrationEnabled
                tasbihVibrationStrength = s.tasbihVibrationStrength
                tasbihBeadClickEnabled = s.tasbihBeadClickEnabled
                
                istighfarEnabled = s.istighfarEnabled
                istighfarGoal = s.istighfarGoal
                
                salawatEnabled = s.salawatEnabled
                salawatGoal = s.salawatGoal
                salawatFridayGoalEnabled = s.salawatFridayGoalEnabled
                salawatFridayGoal = s.salawatFridayGoal == 0 ? 1000 : s.salawatFridayGoal
                
                subhanAllahEnabled = s.subhanAllahEnabled
                subhanAllahGoal = s.subhanAllahGoal
                
                alhamdulillahEnabled = s.alhamdulillahEnabled
                alhamdulillahGoal = s.alhamdulillahGoal
                
                allahuAkbarEnabled = s.allahuAkbarEnabled
                allahuAkbarGoal = s.allahuAkbarGoal
                
                laIlahaIllallahEnabled = s.laIlahaIllallahEnabled
                laIlahaIllallahGoal = (s.laIlahaIllallahGoal == 0 || s.laIlahaIllallahGoal == 500) ? 100 : s.laIlahaIllallahGoal
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshLiveActivitiesStatus()
            }
        }
        #if os(iOS) && !SKIP
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshLiveActivitiesStatus()
        }
        #endif
        .sheet(isPresented: $showAddCustomDhikr) {
            NavigationStack {
                Form {
                    Section(header: Text(L10n.tr("dhikr_details", language))) {
                        TextField(L10n.tr("title_translation", language), text: $newDhikrTitle)
                        TextField(L10n.tr("arabic_text_optional", language), text: $newDhikrArabic)
                            .environment(\.layoutDirection, .rightToLeft)
                        TextField(L10n.tr("transliteration_optional", language), text: $newDhikrTransliteration)
                    }
                    
                    Section(header: Text(L10n.tr("daily_goal", language))) {
                        Stepper(value: $newDhikrGoal, in: 10...100000, step: 10) {
                            HStack {
                                Spacer()
                                Text("\(formatNumber(newDhikrGoal))")
                                    .font(.headline)
                                    .fontWeight(.bold)
                                    .foregroundColor(Theme.islamicGreen)
                            }
                        }
                    }
                }
                .navigationTitle(L10n.tr(dhikrToEdit == nil ? "new_dhikr" : "edit_dhikr", language))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.tr("cancel", language)) {
                            dhikrToEdit = nil
                            showAddCustomDhikr = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.tr("save", language)) {
                            saveCustomTasbih()
                        }
                        .disabled(newDhikrTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
    
    private func refreshLiveActivitiesStatus() {
        #if canImport(ActivityKit) && os(iOS)
        areLiveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        areLiveActivitiesEnabled = false
        #endif
    }
    
    private func saveCustomTasbih() {
        let trimmedTitle = newDhikrTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        
        if let custom = dhikrToEdit {
            custom.title = trimmedTitle
            custom.arabic = newDhikrArabic.trimmingCharacters(in: .whitespacesAndNewlines)
            custom.transliteration = newDhikrTransliteration.trimmingCharacters(in: .whitespacesAndNewlines)
            custom.goal = newDhikrGoal
        } else {
            let newCustom = CustomTasbih(
                title: trimmedTitle,
                arabic: newDhikrArabic.trimmingCharacters(in: .whitespacesAndNewlines),
                transliteration: newDhikrTransliteration.trimmingCharacters(in: .whitespacesAndNewlines),
                goal: newDhikrGoal
            )
            modelContext.insert(newCustom)
        }
        
        try? modelContext.save()
        
        // Reset form
        dhikrToEdit = nil
        newDhikrTitle = ""
        newDhikrArabic = ""
        newDhikrTransliteration = ""
        newDhikrGoal = 100
        showAddCustomDhikr = false
    }
    
    private func saveSettings() {
        let s = UserSettings.ensureSingleInstance(in: modelContext)
        
        s.tasbihAutoCount = tasbihAutoCount
        s.tasbihPocketModeEnabled = tasbihPocketModeEnabled
        s.tasbihVibrationEnabled = tasbihVibrationEnabled
        s.tasbihVibrationStrength = tasbihVibrationStrength
        s.tasbihBeadClickEnabled = tasbihBeadClickEnabled
        
        s.istighfarEnabled = istighfarEnabled
        s.istighfarGoal = istighfarGoal
        
        s.salawatEnabled = salawatEnabled
        s.salawatGoal = salawatGoal
        s.salawatFridayGoalEnabled = salawatFridayGoalEnabled
        s.salawatFridayGoal = salawatFridayGoal
        
        s.subhanAllahEnabled = subhanAllahEnabled
        s.subhanAllahGoal = subhanAllahGoal
        
        s.alhamdulillahEnabled = alhamdulillahEnabled
        s.alhamdulillahGoal = alhamdulillahGoal
        
        s.allahuAkbarEnabled = allahuAkbarEnabled
        s.allahuAkbarGoal = allahuAkbarGoal
        
        s.laIlahaIllallahEnabled = laIlahaIllallahEnabled
        s.laIlahaIllallahGoal = laIlahaIllallahGoal
        s.touchUpdatedAt()
        
        try? modelContext.save()
    }
    
    private func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
    
    private func tasbihSettingRow(title: String, arabicLabel: String, isEnabled: Binding<Bool>, goal: Binding<Int>, saveAction: @escaping () -> Void, minVal: Int, maxVal: Int, step: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: isEnabled)
                .onChange(of: isEnabled.wrappedValue) { _, _ in saveAction() }
            if isEnabled.wrappedValue {
                Stepper(value: goal, in: minVal...maxVal, step: step) {
                    HStack {
                        if language != "ar" {
                            Text(arabicLabel)
                                .font(.caption)
                                .foregroundColor(.gray)
                        }
                        Spacer()
                        Text("\(formatNumber(goal.wrappedValue))")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(Theme.islamicGreen)
                    }
                }
                .padding(.leading)
                .onChange(of: goal.wrappedValue) { _, _ in saveAction() }
            }
        }
        .padding(.vertical, 4)
    }
}
