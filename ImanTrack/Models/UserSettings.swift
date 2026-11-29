import Foundation
import SwiftData

@Model
final class UserSettings {
    // Quran
    var quranDailyGoal: Int = 5
    
    // Tasbih
    var subhanAllahPerMinute: Int = 60
    var alhamdulillahPerMinute: Int = 60
    var allahuAkbarPerMinute: Int = 60
    var istighfarPerMinute: Int = 60
    var salawatPerMinute: Int = 60
    var laIlahaIllallahPerMinute: Int = 60
    var globalTasbihTempo: Int = 60
    
    // Tasbih Enabled
    var istighfarEnabled: Bool = true
    var salawatEnabled: Bool = true
    var subhanAllahEnabled: Bool = true
    var alhamdulillahEnabled: Bool = true
    var allahuAkbarEnabled: Bool = true
    var laIlahaIllallahEnabled: Bool = true
    var surahBaqarahEnabled: Bool = true
    
    // Tasbih Goals
    var istighfarGoal: Int = 1000
    var salawatGoal: Int = 500
    var salawatFridayGoalEnabled: Bool = false
    var salawatFridayGoal: Int = 1000
    var subhanAllahGoal: Int = 100
    var alhamdulillahGoal: Int = 100
    var allahuAkbarGoal: Int = 100
    var laIlahaIllallahGoal: Int = 100
    var surahBaqarahGoal: Int = 100
    
    var istighfarVersion: String = "mittel"
    var salawatVersion: String = "mittel"
    
    // Tasbih Version Visibility
    var showIstighfarKurz: Bool = true
    var showIstighfarExtended: Bool = true
    var showIstighfarGewaltig: Bool = true
    var showIstighfarLang: Bool = true
    var showIstighfarQuranisch: Bool = true
    var showIstighfarYunus: Bool = true
    
    var showSalawatWaSallim: Bool = true
    var showSalawatKurz: Bool = true
    var showSalawatLang: Bool = true
    
    // Individual Tempos (BPM)
    var istighfarKurzBpm: Int = 60
    var istighfarExtendedBpm: Int = 50
    var istighfarGewaltigBpm: Int = 40
    var istighfarLangBpm: Int = 40
    var istighfarQuranischBpm: Int = 40
    var istighfarYunusBpm: Int = 40
    
    var salawatWaSallimBpm: Int = 60
    var salawatKurzBpm: Int = 60
    var salawatLangBpm: Int = 40
    
    // Appearance
    var isDarkMode: Bool = true
    var language: String = "en"
    var showTransliteration: Bool = true
    
    // Adhkar counting mode
    var adhkarAutoCount: Bool = true
    
    // Tasbih counting mode
    var tasbihAutoCount: Bool = true
    var tasbihPocketModeEnabled: Bool = true
    
    // Adhkar auto advance to next item
    var adhkarAutoAdvance: Bool = true
    
    // Adhkar Voice Mode
    var adhkarVoiceEnabled: Bool = false
    var adhkarReciter: String = "iapetus"
    
    // Tasbih vibration & bead click
    var tasbihVibrationEnabled: Bool = true
    var tasbihVibrationStrength: Int = 0 // 0 = Standard, 1 = Stark, 2 = Sehr stark
    var tasbihBeadClickEnabled: Bool = false
    
    // Default Adhkar Playback Tempo Step (0 = Langsam, 1 = Normal, 2 = Schnell)
    var defaultAdhkarSpeedStep: Int = 1
    
    // Quran Tajweed Harakat Option
    var useTajweedHarakat: Bool = false
    
    // Prayer Calculation Settings
    var calculationMethodRaw: String = "mwl"
    var asrSchoolRaw: String = "standard"
    
    // Prayer Notifications & Adhan
    var prayerAdhanEnabled: Bool = false
    var prayerReminder10MinEnabled: Bool = false
    var prayerAdhanSound: String = "azan-1.caf"
    var prayerFajrEnabled: Bool = true
    var prayerDhuhrEnabled: Bool = true
    var prayerAsrEnabled: Bool = true
    var prayerMaghribEnabled: Bool = true
    var prayerIshaEnabled: Bool = true
    
    // Metadata for single-instance deduplication
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    
    init() {
        let now = Date()
        self.createdAt = now
        self.updatedAt = now
        let locale = Locale.current.language.languageCode?.identifier ?? "en"
        if ["de", "en", "ar", "tr", "id", "ms", "fr", "es", "ur", "ru", "bn"].contains(locale) {
            self.language = locale
        } else {
            self.language = "en"
        }
    }
    
    func touchUpdatedAt(_ date: Date = Date()) {
        self.updatedAt = date
    }
    
    /// Übernimmt sämtliche fachlichen Einstellungen eines anderen Datensatzes (behält die eigene `createdAt`-Identität).
    func copyValues(from other: UserSettings) {
        quranDailyGoal = other.quranDailyGoal
        subhanAllahPerMinute = other.subhanAllahPerMinute
        alhamdulillahPerMinute = other.alhamdulillahPerMinute
        allahuAkbarPerMinute = other.allahuAkbarPerMinute
        istighfarPerMinute = other.istighfarPerMinute
        salawatPerMinute = other.salawatPerMinute
        laIlahaIllallahPerMinute = other.laIlahaIllallahPerMinute
        globalTasbihTempo = other.globalTasbihTempo
        
        istighfarEnabled = other.istighfarEnabled
        salawatEnabled = other.salawatEnabled
        subhanAllahEnabled = other.subhanAllahEnabled
        alhamdulillahEnabled = other.alhamdulillahEnabled
        allahuAkbarEnabled = other.allahuAkbarEnabled
        laIlahaIllallahEnabled = other.laIlahaIllallahEnabled
        surahBaqarahEnabled = other.surahBaqarahEnabled
        
        istighfarGoal = other.istighfarGoal
        salawatGoal = other.salawatGoal
        salawatFridayGoalEnabled = other.salawatFridayGoalEnabled
        salawatFridayGoal = other.salawatFridayGoal
        subhanAllahGoal = other.subhanAllahGoal
        alhamdulillahGoal = other.alhamdulillahGoal
        allahuAkbarGoal = other.allahuAkbarGoal
        laIlahaIllallahGoal = other.laIlahaIllallahGoal
        surahBaqarahGoal = other.surahBaqarahGoal
        
        istighfarVersion = other.istighfarVersion
        salawatVersion = other.salawatVersion
        
        showIstighfarKurz = other.showIstighfarKurz
        showIstighfarExtended = other.showIstighfarExtended
        showIstighfarGewaltig = other.showIstighfarGewaltig
        showIstighfarLang = other.showIstighfarLang
        showIstighfarQuranisch = other.showIstighfarQuranisch
        showIstighfarYunus = other.showIstighfarYunus
        
        showSalawatWaSallim = other.showSalawatWaSallim
        showSalawatKurz = other.showSalawatKurz
        showSalawatLang = other.showSalawatLang
        
        istighfarKurzBpm = other.istighfarKurzBpm
        istighfarExtendedBpm = other.istighfarExtendedBpm
        istighfarGewaltigBpm = other.istighfarGewaltigBpm
        istighfarLangBpm = other.istighfarLangBpm
        istighfarQuranischBpm = other.istighfarQuranischBpm
        istighfarYunusBpm = other.istighfarYunusBpm
        
        salawatWaSallimBpm = other.salawatWaSallimBpm
        salawatKurzBpm = other.salawatKurzBpm
        salawatLangBpm = other.salawatLangBpm
        
        isDarkMode = other.isDarkMode
        language = other.language
        showTransliteration = other.showTransliteration
        
        adhkarAutoCount = other.adhkarAutoCount
        tasbihAutoCount = other.tasbihAutoCount
        tasbihPocketModeEnabled = other.tasbihPocketModeEnabled
        adhkarAutoAdvance = other.adhkarAutoAdvance
        
        adhkarVoiceEnabled = other.adhkarVoiceEnabled
        adhkarReciter = other.adhkarReciter
        
        tasbihVibrationEnabled = other.tasbihVibrationEnabled
        tasbihVibrationStrength = other.tasbihVibrationStrength
        tasbihBeadClickEnabled = other.tasbihBeadClickEnabled
        defaultAdhkarSpeedStep = other.defaultAdhkarSpeedStep
        useTajweedHarakat = other.useTajweedHarakat
        
        calculationMethodRaw = other.calculationMethodRaw
        asrSchoolRaw = other.asrSchoolRaw
        prayerAdhanEnabled = other.prayerAdhanEnabled
        prayerReminder10MinEnabled = other.prayerReminder10MinEnabled
        prayerAdhanSound = other.prayerAdhanSound
        prayerFajrEnabled = other.prayerFajrEnabled
        prayerDhuhrEnabled = other.prayerDhuhrEnabled
        prayerAsrEnabled = other.prayerAsrEnabled
        prayerMaghribEnabled = other.prayerMaghribEnabled
        prayerIshaEnabled = other.prayerIshaEnabled
    }
    
    /// Für Bestandsdaten ohne `updatedAt` (vor Einführung der Zeitstempel): übernimmt nur vom Standard abweichende Werte,
    /// damit ein später irrtümlich leer angelegter Datensatz keine bereits angepassten Einstellungen überschreibt.
    private func mergeLegacyNonDefaultValues(from other: UserSettings, baseline: UserSettings) {
        func applyIfChanged<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<UserSettings, T>) {
            let candidate = other[keyPath: keyPath]
            if candidate != baseline[keyPath: keyPath] {
                self[keyPath: keyPath] = candidate
            }
        }
        applyIfChanged(\.quranDailyGoal)
        applyIfChanged(\.subhanAllahPerMinute)
        applyIfChanged(\.alhamdulillahPerMinute)
        applyIfChanged(\.allahuAkbarPerMinute)
        applyIfChanged(\.istighfarPerMinute)
        applyIfChanged(\.salawatPerMinute)
        applyIfChanged(\.laIlahaIllallahPerMinute)
        applyIfChanged(\.globalTasbihTempo)
        applyIfChanged(\.istighfarEnabled)
        applyIfChanged(\.salawatEnabled)
        applyIfChanged(\.subhanAllahEnabled)
        applyIfChanged(\.alhamdulillahEnabled)
        applyIfChanged(\.allahuAkbarEnabled)
        applyIfChanged(\.laIlahaIllallahEnabled)
        applyIfChanged(\.surahBaqarahEnabled)
        applyIfChanged(\.istighfarGoal)
        applyIfChanged(\.salawatGoal)
        applyIfChanged(\.salawatFridayGoalEnabled)
        applyIfChanged(\.salawatFridayGoal)
        applyIfChanged(\.subhanAllahGoal)
        applyIfChanged(\.alhamdulillahGoal)
        applyIfChanged(\.allahuAkbarGoal)
        applyIfChanged(\.laIlahaIllallahGoal)
        applyIfChanged(\.surahBaqarahGoal)
        applyIfChanged(\.istighfarVersion)
        applyIfChanged(\.salawatVersion)
        applyIfChanged(\.showIstighfarKurz)
        applyIfChanged(\.showIstighfarExtended)
        applyIfChanged(\.showIstighfarGewaltig)
        applyIfChanged(\.showIstighfarLang)
        applyIfChanged(\.showIstighfarQuranisch)
        applyIfChanged(\.showIstighfarYunus)
        applyIfChanged(\.showSalawatWaSallim)
        applyIfChanged(\.showSalawatKurz)
        applyIfChanged(\.showSalawatLang)
        applyIfChanged(\.istighfarKurzBpm)
        applyIfChanged(\.istighfarExtendedBpm)
        applyIfChanged(\.istighfarGewaltigBpm)
        applyIfChanged(\.istighfarLangBpm)
        applyIfChanged(\.istighfarQuranischBpm)
        applyIfChanged(\.istighfarYunusBpm)
        applyIfChanged(\.salawatWaSallimBpm)
        applyIfChanged(\.salawatKurzBpm)
        applyIfChanged(\.salawatLangBpm)
        applyIfChanged(\.isDarkMode)
        applyIfChanged(\.language)
        applyIfChanged(\.showTransliteration)
        applyIfChanged(\.adhkarAutoCount)
        applyIfChanged(\.tasbihAutoCount)
        applyIfChanged(\.tasbihPocketModeEnabled)
        applyIfChanged(\.adhkarAutoAdvance)
        applyIfChanged(\.adhkarVoiceEnabled)
        applyIfChanged(\.adhkarReciter)
        applyIfChanged(\.tasbihVibrationEnabled)
        applyIfChanged(\.tasbihVibrationStrength)
        applyIfChanged(\.tasbihBeadClickEnabled)
        applyIfChanged(\.defaultAdhkarSpeedStep)
        applyIfChanged(\.useTajweedHarakat)
        applyIfChanged(\.calculationMethodRaw)
        applyIfChanged(\.asrSchoolRaw)
        applyIfChanged(\.prayerAdhanEnabled)
        applyIfChanged(\.prayerReminder10MinEnabled)
        applyIfChanged(\.prayerAdhanSound)
        applyIfChanged(\.prayerFajrEnabled)
        applyIfChanged(\.prayerDhuhrEnabled)
        applyIfChanged(\.prayerAsrEnabled)
        applyIfChanged(\.prayerMaghribEnabled)
        applyIfChanged(\.prayerIshaEnabled)
    }
    
    /// Einzige zentrale Stelle zum Anlegen und Bereinigen von `UserSettings` in SwiftData:
    /// - Existiert kein Eintrag -> legt genau einen neuen an.
    /// - Existiert genau ein Eintrag -> gibt ihn unverändert zurück.
    /// - Existieren Duplikate -> behält den ältesten Eintrag, übernimmt die Werte des zuletzt geänderten und löscht alle Duplikate.
    @MainActor
    @discardableResult
    static func ensureSingleInstance(in context: ModelContext, logStartupSummary: Bool = false) -> UserSettings {
        let fetched = (try? context.fetch(FetchDescriptor<UserSettings>())) ?? []
        let now = Date()
        
        if fetched.isEmpty {
            let created = UserSettings()
            context.insert(created)
            try? context.save()
            #if DEBUG
            if logStartupSummary {
                print("[UserSettings] Startup-Check: 0 Einträge gefunden -> 1 neuen UserSettings-Datensatz angelegt.")
            }
            #endif
            return created
        }
        
        if fetched.count == 1 {
            let single = fetched[0]
            var didInitTimestamps = false
            if single.createdAt == nil {
                single.createdAt = now
                didInitTimestamps = true
            }
            if single.updatedAt == nil {
                single.updatedAt = single.createdAt ?? now
                didInitTimestamps = true
            }
            if didInitTimestamps {
                try? context.save()
            }
            #if DEBUG
            if logStartupSummary {
                print("[UserSettings] Startup-Check: Exakt 1 UserSettings-Datensatz vorhanden (keine Duplikate).")
            }
            #endif
            return single
        }
        
        // Mehrere Datensätze gefunden -> ältesten behalten, Werte des zuletzt geänderten übernehmen, Rest löschen
        let indexed = Array(fetched.enumerated())
        let oldestPair = indexed.min { lhs, rhs in
            let lCreated = lhs.element.createdAt ?? .distantPast
            let rCreated = rhs.element.createdAt ?? .distantPast
            if lCreated != rCreated {
                return lCreated < rCreated
            }
            return lhs.offset < rhs.offset
        }!
        let oldest = oldestPair.element
        
        let hasExplicitUpdatedAt = fetched.contains { $0.updatedAt != nil }
        if hasExplicitUpdatedAt {
            let latestPair = indexed.max { lhs, rhs in
                let lUpdated = lhs.element.updatedAt ?? lhs.element.createdAt ?? .distantPast
                let rUpdated = rhs.element.updatedAt ?? rhs.element.createdAt ?? .distantPast
                if lUpdated != rUpdated {
                    return lUpdated < rUpdated
                }
                return lhs.offset < rhs.offset
            }!
            let latest = latestPair.element
            if latest !== oldest {
                oldest.copyValues(from: latest)
            }
            oldest.updatedAt = latest.updatedAt ?? now
        } else {
            // Bestandsdaten ohne Zeitstempel: nicht-Standard-Änderungen jüngerer Einträge übernehmen
            let baseline = UserSettings()
            for (_, candidate) in indexed where candidate !== oldest {
                oldest.mergeLegacyNonDefaultValues(from: candidate, baseline: baseline)
            }
            if let savedLang = UserDefaults.standard.string(forKey: "language"), !savedLang.isEmpty {
                oldest.language = savedLang
            }
            oldest.updatedAt = now
        }
        
        if oldest.createdAt == nil {
            oldest.createdAt = now
        }
        
        let duplicateCount = fetched.count - 1
        for item in fetched where item !== oldest {
            context.delete(item)
        }
        try? context.save()
        
        #if DEBUG
        print("[UserSettings] Startup-Check: WARNUNG – \(fetched.count) UserSettings-Datensätze gefunden! Ältesten behalten, Werte des zuletzt geänderten übernommen und \(duplicateCount) Duplikat(e) gelöscht.")
        #endif
        return oldest
    }
    
    func isIslamicFriday(for date: Date = Date()) -> Bool {
        let trackingDate = LocationAndSolarManager.shared.getTrackingDate(for: date)
        return Calendar.current.component(.weekday, from: trackingDate) == 6
    }
    
    func effectiveSalawatGoal(for date: Date = Date()) -> Int {
        if salawatFridayGoalEnabled && isIslamicFriday(for: date) {
            return salawatFridayGoal
        }
        return salawatGoal
    }
}

enum IstighfarForm: String, CaseIterable, Codable {
    case kurz = "kurz"
    case extended = "mittel"
    case gewaltig = "gewaltig"
    case yunus = "yunus"
    case lang = "lang"
    
    var displayName: String {
        displayName(for: "de")
    }
    
    func displayName(for lang: String) -> String {
        switch self {
        case .kurz: return L10n.tr("istighfar_kurz_title", lang)
        case .extended: return L10n.tr("istighfar_extended_title", lang)
        case .gewaltig: return L10n.tr("istighfar_gewaltig_title", lang)
        case .yunus: return L10n.tr("istighfar_yunus_title", lang)
        case .lang: return L10n.tr("istighfar_lang_title", lang)
        }
    }
    
    func shortDisplayName(for lang: String) -> String {
        let full = displayName(for: lang)
        let words = full.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        if words.count <= 4 {
            return full
        } else {
            return words.prefix(4).joined(separator: " ") + "..."
        }
    }
    
    var subtitle: String {
        subtitle(for: "de")
    }
    
    func subtitle(for lang: String) -> String {
        switch self {
        case .kurz: return "Astaghfirullah"
        case .extended: return "Astaghfirullaha wa atubu ilayh"
        case .gewaltig: return "Astaghfirullahal 'Adheemal-ladhi la ilaha illa Huwal-Hayyul-Qayyumu wa atubu ilayh"
        case .yunus: return "La ilaha illa anta, subhanaka inni kuntu minaz-zalimin"
        case .lang: return "Allahumma Anta Rabbi la ilaha illa Ant. Khalaqtani wa ana 'abduka, wa ana 'ala 'ahdika wa wa'dika ma-stata't. A'udhu bika min sharri ma sana't. Abu'u laka bi-ni'matika 'alayy, wa abu'u bi-dhanbi fa-ghfir li, fa-innahu la yaghfiru-dh-dhunuba illa Ant."
        }
    }
    
    var arabic: String {
        switch self {
        case .kurz: return "أَسْتَغْفِرُ اللَّهَ"
        case .extended: return "أَسْتَغْفِرُ اللهَ وَأَتُوبُ إِلَيْهِ"
        case .gewaltig: return "أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ الَّذِي لَا إِلَهَ إِلَّا هُوَ الْحَيَّ الْقَيُّومَ وَأَتُوبُ إِلَيْهِ"
        case .yunus: return "لَا إِلَٰهَ إِلَّا أَنْتَ سُبْحَانَكَ إِنِّي كُنْتُ مِنَ الظَّالِمِينَ"
        case .lang: return "اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلاَّ أَنْتَ، خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ، أَعُوذُ بِكَ مِنْ شَرِّ مَا صَنَعْتُ، أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ، وَأَبُوءُ بِذَنْبِي فَاغْفِرْ لِي فَإِنَّهُ لاَ يَغْفِرُ الذُّنوبَ إِلاَّ أَنْتَ"
        }
    }
    
    var defaultBpm: Int {
        switch self {
        case .kurz: return 60
        case .extended: return 50
        case .gewaltig: return 40
        case .yunus: return 40
        case .lang: return 40
        }
    }
}

enum AdhkarReciter: String, CaseIterable, Identifiable, Codable {
    case iapetus = "iapetus"
    case duraihim = "duraihim"
    
    var id: String { rawValue }
    
    func title(for lang: String) -> String {
        switch self {
        case .iapetus: return L10n.tr("reader_iapetus", lang)
        case .duraihim: return L10n.tr("reader_al_duraihim", lang)
        }
    }
    
    func subtitle(for lang: String) -> String {
        switch self {
        case .iapetus: return L10n.tr("reader_iapetus_desc", lang)
        case .duraihim: return L10n.tr("reader_al_duraihim_desc", lang)
        }
    }
}

enum SalawatForm: String, CaseIterable, Codable {
    case waSallim = "waSallim"
    case kurz = "kurz"
    case lang = "lang"
    
    var displayName: String {
        displayName(for: "de")
    }
    
    func displayName(for lang: String) -> String {
        switch self {
        case .waSallim: return L10n.tr("salawat_wa_sallim_title", lang)
        case .kurz: return L10n.tr("salawat_kurz_title", lang)
        case .lang: return L10n.tr("salawat_lang_title", lang)
        }
    }
    
    func shortDisplayName(for lang: String) -> String {
        let full = displayName(for: lang)
        let words = full.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        if words.count <= 4 {
            return full
        } else {
            return words.prefix(4).joined(separator: " ") + "..."
        }
    }
    
    var subtitle: String {
        subtitle(for: "de")
    }
    
    func subtitle(for lang: String) -> String {
        switch self {
        case .waSallim: return "Allahumma salli wa sallim 'ala Muhammad"
        case .kurz: return "Allahumma salli 'ala Muhammadin wa 'ala ali Muhammad"
        case .lang: return "Allahumma salli 'ala Muhammadin wa 'ala ali Muhammad, kama sallayta 'ala Ibrahima wa 'ala ali Ibrahim, innaka Hamidun Majid. Allahumma barik 'ala Muhammadin wa 'ala ali Muhammad, kama barakta 'ala Ibrahima wa 'ala ali Ibrahim, innaka Hamidun Majid."
        }
    }
    
    var arabic: String {
        switch self {
        case .waSallim: return "اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى مُحَمَّدٍ"
        case .kurz: return "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ"
        case .lang: return "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ كَمَا صَلَّيْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ إِنَّكَ حَمِيدٌ مَجِيدٌ، اللَّهُمَّ بَارِكْ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ كَمَا بَارَكْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ إِنَّكَ حَمِيدٌ مَجِيدٌ"
        }
    }
    
    var defaultBpm: Int {
        switch self {
        case .waSallim: return 60
        case .kurz: return 60
        case .lang: return 40
        }
    }
}

#if os(iOS) && !SKIP
import UIKit
import AudioToolbox

enum VibrationHelper {
    /// Löst das haptische Feedback entsprechend der gewählten Stärke aus:
    /// - Im aktiven Vordergrund: `UIImpactFeedbackGenerator` (Taptic Engine, Stufen 0–2).
    /// - Bei gesperrtem Display / im Hintergrund (`UIApplication.shared.applicationState != .active`):
    ///   Da UIKit `UIImpactFeedbackGenerator` im Hintergrund verwirft, wird `AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)` genutzt.
    /// Gibt `true` zurück, wenn der Hintergrund-/Sperr-Vibrationspfad (`kSystemSoundID_Vibrate`) verwendet wurde.
    @discardableResult
    static func triggerCountHaptic(
        strength: Int,
        isAuto: Bool = false,
        forceBackgroundSystemVibrate: Bool = false
    ) -> Bool {
        let appState = UIApplication.shared.applicationState
        let appStateLabel: String = {
            switch appState {
            case .active: return "active"
            case .inactive: return "inactive"
            case .background: return "background"
            @unknown default: return "unknown"
            }
        }()
        let useSystemVibrate = forceBackgroundSystemVibrate || (appState != .active)
        if useSystemVibrate {
            BeadClickDebugLogger.log(
                "Vibration -> AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) | appState=\(appStateLabel) | forceBg=\(forceBackgroundSystemVibrate) | strength=\(strength)"
            )
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            return true
        }
        BeadClickDebugLogger.log(
            "Vibration -> UIImpactFeedbackGenerator | appState=\(appStateLabel) | strength=\(strength) | isAuto=\(isAuto)"
        )
        switch strength {
        case 1:
            let style: UIImpactFeedbackGenerator.FeedbackStyle = isAuto ? .medium : .heavy
            let gen = UIImpactFeedbackGenerator(style: style)
            gen.prepare()
            gen.impactOccurred(intensity: 1.0)
        case 2:
            if isAuto {
                let gen = UIImpactFeedbackGenerator(style: .heavy)
                gen.prepare()
                gen.impactOccurred(intensity: 1.0)
            } else {
                let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
                heavyGen.prepare()
                heavyGen.impactOccurred(intensity: 1.0)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                    let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
                    rigidGen.impactOccurred(intensity: 1.0)
                }
            }
        default:
            let gen = UIImpactFeedbackGenerator(style: isAuto ? .light : .medium)
            gen.prepare()
            gen.impactOccurred()
        }
        return false
    }
}
#endif
