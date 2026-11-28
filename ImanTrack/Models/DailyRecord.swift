import Foundation
import SwiftData

/// Protokolliert eine einzelne Tasbih-Sitzung (Auto-Counter-Lauf von Start bis Stopp inkl. Sperrzeit oder einzelne manuelle "+"-Eingabe).
struct TasbihSessionEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Gleiche Zuordnung wie die Zählerfelder: z. B. "type_istighfar", "type_salawat", ..., oder "custom_<UUID>"
    var targetIdentifier: String
    var startDate: Date
    var endDate: Date
    var countedAmount: Int
    var deductedAmount: Int
    /// Kennzeichnet eine am Update-Tag einmalig übernommene bisherige unprotokollierte Tageszählung (älteste Sitzung)
    var isLegacyUnlogged: Bool = false

    nonisolated init(
        id: String = UUID().uuidString,
        targetIdentifier: String,
        startDate: Date,
        endDate: Date,
        countedAmount: Int,
        deductedAmount: Int = 0,
        isLegacyUnlogged: Bool = false
    ) {
        self.id = id
        self.targetIdentifier = targetIdentifier
        self.startDate = startDate
        self.endDate = endDate
        self.countedAmount = max(0, countedAmount)
        self.deductedAmount = max(0, deductedAmount)
        self.isLegacyUnlogged = isLegacyUnlogged
    }

    nonisolated var remainingAmount: Int {
        max(0, countedAmount - deductedAmount)
    }

    /// Berechnet den Minus-Abzug: Prozent der verbleibenden Anzahl dieser Sitzung, auf ganze Zahl gerundet, mindestens 1.
    /// Nur gültig für Sitzungen mit `remainingAmount > 1`.
    nonisolated static func calculateDiscountDeduction(remainingAmount: Int, percent: Int) -> Int {
        guard remainingAmount > 1, percent > 0 else { return 0 }
        if percent >= 100 {
            return remainingAmount
        }
        let raw = (Double(remainingAmount) * Double(percent)) / 100.0
        let rounded = Int(raw.rounded())
        return min(remainingAmount, max(1, rounded))
    }
}

struct TasbihMinusResult: Equatable, Sendable {
    let sessionId: String
    let deductedAmount: Int
    let remainingInSession: Int
    let updatedFieldTotal: Int
}

/// Bündelt aufeinanderfolgende manuelle Antipp-Zählungen (`tasbihAutoCount = false`) desselben Dhikrs/derselben Variante
/// zu einer einzigen Sitzung. Eine neue Sitzung beginnt nach >= 60 s ohne Tippen, beim Verlassen der Ansicht,
/// beim Wechsel des Dhikrs / der Variante, nach einer manuellen "+"-Eingabe oder sobald ein Minus angewendet wurde.
struct TasbihManualTapSessionTracker: Equatable, Sendable {
    nonisolated static let defaultInactivityTimeout: TimeInterval = 60.0

    let inactivityTimeout: TimeInterval
    private(set) var activeSessionId: String? = nil
    private(set) var activeStartDate: Date? = nil
    private(set) var lastTapDate: Date? = nil
    private(set) var activeScopeKey: String? = nil

    nonisolated init(inactivityTimeout: TimeInterval = defaultInactivityTimeout) {
        self.inactivityTimeout = max(1.0, inactivityTimeout)
    }

    nonisolated mutating func reset() {
        activeSessionId = nil
        activeStartDate = nil
        lastTapDate = nil
        activeScopeKey = nil
    }

    @MainActor
    @discardableResult
    mutating func recordTap(
        on record: DailyRecord,
        targetIdentifier: String,
        variantScopeKey: String? = nil,
        at now: Date = Date()
    ) -> String? {
        let effectiveScope = variantScopeKey ?? targetIdentifier

        let needsNewSession: Bool = {
            guard let existingId = activeSessionId,
                  let prevTap = lastTapDate,
                  let prevScope = activeScopeKey else {
                return true
            }
            if prevScope != effectiveScope {
                return true
            }
            if now.timeIntervalSince(prevTap) >= inactivityTimeout {
                return true
            }
            if let existingEntry = record.tasbihSession(withId: existingId), existingEntry.deductedAmount > 0 {
                return true
            }
            return false
        }()

        if needsNewSession {
            activeSessionId = UUID().uuidString
            activeStartDate = now
            activeScopeKey = effectiveScope
        }

        guard let sessionId = activeSessionId else { return nil }
        let startDate = activeStartDate ?? now
        lastTapDate = now

        let previousFieldCount = record.getTasbihFieldCount(for: targetIdentifier)
        let updatedTotal = min(previousFieldCount + 1, 500_000)
        let actualAdded = max(0, updatedTotal - previousFieldCount)
        guard actualAdded > 0 else { return nil }

        record.recordTasbihSessionProgress(
            sessionId: sessionId,
            targetIdentifier: targetIdentifier,
            addedDelta: actualAdded,
            fieldCountBeforeDelta: previousFieldCount,
            startDate: startDate,
            endDate: now
        )
        record.setTasbihFieldCount(updatedTotal, for: targetIdentifier)
        return sessionId
    }
}

@Model
final class DailyRecord {
    @Attribute(.unique) var dateString: String
    var date: Date
    var isFajrPrayed: Bool = false
    var fajrPrayerStatus: String = "none"
    
    // Quran
    var quranPagesRead: Int = 0
    var quranVersesRead: Int = 0
    
    // Adhkar
    var morgenAdhkarDone: Bool = false
    var morgenAdhkarTime: Date? = nil
    var abendAdhkarDone: Bool = false
    var abendAdhkarTime: Date? = nil
    var schlafAdhkarDone: Bool = false
    var schlafAdhkarTime: Date? = nil
    var surahAlKahfDone: Bool = false
    var surahAlKahfTime: Date? = nil
    var surahBaqarahDone: Bool = false
    var surahBaqarahTime: Date? = nil
    var surahBaqarahProgress: Int = 0
    
    // Tasbih
    var istighfarCount: Int = 0
    var istighfarMediumCount: Int = 0
    var istighfarSayyidCount: Int = 0
    
    var salawatCount: Int = 0
    var salawatCombinedCount: Int = 0
    var salawatIbrahimiyahCount: Int = 0
    
    var subhanAllahCount: Int = 0
    var alhamdulillahCount: Int = 0
    var allahuAkbarCount: Int = 0
    var laIlahaIllallahCount: Int = 0
    
    var adhkarProgressJSON: String = "{}"
    var customTasbihCountsJSON: String = "{}"
    var adhkarSnapshotsJSON: String = "{}"
    var tasbihSessionsJSON: String = "[]"
    
    var totalIstighfarCount: Int {
        istighfarCount + istighfarMediumCount + istighfarSayyidCount
    }
    
    var totalSalawatCount: Int {
        salawatCount + salawatCombinedCount + salawatIbrahimiyahCount
    }
    
    
    func getAdhkarCount(for key: String) -> Int {
        guard let data = adhkarProgressJSON.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: Int].self, from: data) else {
            return 0
        }
        return dict[key] ?? 0
    }
    
    func setAdhkarCount(for key: String, count: Int) {
        var dict: [String: Int] = [:]
        if let data = adhkarProgressJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            dict = decoded
        }
        dict[key] = count
        if let data = try? JSONEncoder().encode(dict),
           let jsonString = String(data: data, encoding: .utf8) {
            adhkarProgressJSON = jsonString
        }
    }
    
    func getCustomTasbihCount(for id: String) -> Int {
        guard let data = customTasbihCountsJSON.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: Int].self, from: data) else {
            return 0
        }
        return dict[id] ?? 0
    }
    
    func setCustomTasbihCount(for id: String, count: Int) {
        var dict: [String: Int] = [:]
        if let data = customTasbihCountsJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            dict = decoded
        }
        dict[id] = count
        if let data = try? JSONEncoder().encode(dict),
           let jsonString = String(data: data, encoding: .utf8) {
            customTasbihCountsJSON = jsonString
        }
    }
    
    // MARK: - Adhkar Snapshot & Single-Tap Completion / Reversion
    
    struct AdhkarCompletionSnapshot: Codable {
        var previousCounts: [String: Int] = [:]
        var creditedTasbih: [String: Int] = [:]
    }
    
    func getAdhkarSnapshot(for typeId: String) -> AdhkarCompletionSnapshot? {
        guard let data = adhkarSnapshotsJSON.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: AdhkarCompletionSnapshot].self, from: data) else {
            return nil
        }
        return dict[typeId]
    }
    
    func saveAdhkarSnapshot(for typeId: String, snapshot: AdhkarCompletionSnapshot) {
        var dict: [String: AdhkarCompletionSnapshot] = [:]
        if let data = adhkarSnapshotsJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: AdhkarCompletionSnapshot].self, from: data) {
            dict = decoded
        }
        dict[typeId] = snapshot
        if let data = try? JSONEncoder().encode(dict),
           let jsonString = String(data: data, encoding: .utf8) {
            adhkarSnapshotsJSON = jsonString
        }
    }
    
    func clearAdhkarSnapshot(for typeId: String) {
        guard let data = adhkarSnapshotsJSON.data(using: .utf8),
              var dict = try? JSONDecoder().decode([String: AdhkarCompletionSnapshot].self, from: data) else {
            return
        }
        dict.removeValue(forKey: typeId)
        if let data = try? JSONEncoder().encode(dict),
           let jsonString = String(data: data, encoding: .utf8) {
            adhkarSnapshotsJSON = jsonString
        }
    }
    
    func isAdhkarDone(type: AdhkarSessionType) -> Bool {
        switch type {
        case .sleep: return schlafAdhkarDone
        case .morning: return morgenAdhkarDone
        case .evening: return abendAdhkarDone
        }
    }
    
    func markAllAdhkarCompleted(type: AdhkarSessionType) {
        let items = adhkarItems(for: type)
        var snapshot = AdhkarCompletionSnapshot()
        
        for item in items {
            let key = safeAdhkarKey(typeId: type.idStr, item: item)
            let current = getAdhkarCount(for: key)
            snapshot.previousCounts[key] = current
            
            if current < item.count {
                let diff = item.count - current
                setAdhkarCount(for: key, count: item.count)
                
                if let category = item.linkedTasbihCategory {
                    snapshot.creditedTasbih[category.rawValue, default: 0] += diff
                    switch category {
                    case .istighfar: self.istighfarCount += diff
                    case .salawat: self.salawatCount += diff
                    case .subhanAllah: self.subhanAllahCount += diff
                    case .alhamdulillah: self.alhamdulillahCount += diff
                    case .allahuAkbar: self.allahuAkbarCount += diff
                    case .laIlahaIllallah: self.laIlahaIllallahCount += diff
                    }
                }
            }
        }
        
        saveAdhkarSnapshot(for: type.idStr, snapshot: snapshot)
        
        let now = Date()
        switch type {
        case .sleep:
            self.schlafAdhkarDone = true
            self.schlafAdhkarTime = now
        case .morning:
            self.morgenAdhkarDone = true
            self.morgenAdhkarTime = now
        case .evening:
            self.abendAdhkarDone = true
            self.abendAdhkarTime = now
        }
    }
    
    func markAdhkarUncompleted(type: AdhkarSessionType) {
        let items = adhkarItems(for: type)
        let snapshot = getAdhkarSnapshot(for: type.idStr)
        
        // 1. Genau die beim Abhaken gutgeschriebene Tasbih-Differenz wieder abziehen
        if let snapshot = snapshot {
            for (categoryRaw, creditedAmount) in snapshot.creditedTasbih {
                if let category = TasbihCategory(rawValue: categoryRaw) {
                    switch category {
                    case .istighfar: self.istighfarCount = max(0, self.istighfarCount - creditedAmount)
                    case .salawat: self.salawatCount = max(0, self.salawatCount - creditedAmount)
                    case .subhanAllah: self.subhanAllahCount = max(0, self.subhanAllahCount - creditedAmount)
                    case .alhamdulillah: self.alhamdulillahCount = max(0, self.alhamdulillahCount - creditedAmount)
                    case .allahuAkbar: self.allahuAkbarCount = max(0, self.allahuAkbarCount - creditedAmount)
                    case .laIlahaIllallah: self.laIlahaIllallahCount = max(0, self.laIlahaIllallahCount - creditedAmount)
                    }
                }
            }
        }
        
        // 2. Einzelzähler auf den Stand VOR dem Abhaken zurücksetzen
        for item in items {
            let key = safeAdhkarKey(typeId: type.idStr, item: item)
            let prev = snapshot?.previousCounts[key] ?? 0
            setAdhkarCount(for: key, count: prev)
        }
        
        // 3. Snapshot löschen
        clearAdhkarSnapshot(for: type.idStr)
        
        // 4. Flag zurück auf false, Zeitstempel entfernen
        switch type {
        case .sleep:
            self.schlafAdhkarDone = false
            self.schlafAdhkarTime = nil
        case .morning:
            self.morgenAdhkarDone = false
            self.morgenAdhkarTime = nil
        case .evening:
            self.abendAdhkarDone = false
            self.abendAdhkarTime = nil
        }
    }
    
    // MARK: - Tasbih-Sitzungs-Protokoll & Minus-Korrektur

    func getTasbihSessions() -> [TasbihSessionEntry] {
        guard let data = tasbihSessionsJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([TasbihSessionEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    func setTasbihSessions(_ sessions: [TasbihSessionEntry]) {
        if let data = try? JSONEncoder().encode(sessions),
           let jsonString = String(data: data, encoding: .utf8) {
            tasbihSessionsJSON = jsonString
        }
    }

    func tasbihSession(withId id: String) -> TasbihSessionEntry? {
        getTasbihSessions().first(where: { $0.id == id })
    }

    func getTasbihFieldCount(for targetIdentifier: String) -> Int {
        if targetIdentifier.hasPrefix("custom_") {
            let customId = String(targetIdentifier.dropFirst("custom_".count))
            return max(0, getCustomTasbihCount(for: customId))
        } else if targetIdentifier.hasPrefix("type_") {
            let rawType = String(targetIdentifier.dropFirst("type_".count))
            guard let category = TasbihCategory(rawValue: rawType) else { return 0 }
            switch category {
            case .istighfar: return max(0, istighfarCount)
            case .salawat: return max(0, salawatCount)
            case .subhanAllah: return max(0, subhanAllahCount)
            case .alhamdulillah: return max(0, alhamdulillahCount)
            case .allahuAkbar: return max(0, allahuAkbarCount)
            case .laIlahaIllallah: return max(0, laIlahaIllallahCount)
            }
        }
        return 0
    }

    func setTasbihFieldCount(_ newValue: Int, for targetIdentifier: String) {
        let clamped = min(max(0, newValue), 500_000)
        if targetIdentifier.hasPrefix("custom_") {
            let customId = String(targetIdentifier.dropFirst("custom_".count))
            setCustomTasbihCount(for: customId, count: clamped)
        } else if targetIdentifier.hasPrefix("type_") {
            let rawType = String(targetIdentifier.dropFirst("type_".count))
            guard let category = TasbihCategory(rawValue: rawType) else { return }
            switch category {
            case .istighfar: istighfarCount = clamped
            case .salawat: salawatCount = clamped
            case .subhanAllah: subhanAllahCount = clamped
            case .alhamdulillah: alhamdulillahCount = clamped
            case .allahuAkbar: allahuAkbarCount = clamped
            case .laIlahaIllallah: laIlahaIllallahCount = clamped
            }
        }
    }

    /// Berechnet die über Adhkar gutgeschriebene Tasbih-Anzahl für dieses Ziel (Adhkar-Gutschriften sind keine Sitzungen).
    func adhkarCreditedTasbihCount(for targetIdentifier: String) -> Int {
        guard targetIdentifier.hasPrefix("type_") else { return 0 }
        let rawType = String(targetIdentifier.dropFirst("type_".count))
        guard let targetCategory = TasbihCategory(rawValue: rawType) else { return 0 }

        var total = 0
        for sessionType in [AdhkarSessionType.morning, .evening, .sleep] {
            let items = adhkarItems(for: sessionType)
            for item in items where item.linkedTasbihCategory == targetCategory {
                let key = safeAdhkarKey(typeId: sessionType.idStr, item: item)
                total += max(0, getAdhkarCount(for: key))
            }
        }
        return total
    }

    /// Übernimmt am Update-Tag einmalig eine bisherige, nicht protokollierte Tageszählung (exkl. Adhkar-Gutschriften)
    /// als älteste Sitzung am Listenanfang, damit sie erst nach allen neuen Sitzungen an die Reihe kommt.
    func ensureLegacySessionMaterializedIfNeeded(
        for targetIdentifier: String,
        fieldCountOverride: Int? = nil
    ) {
        var sessions = getTasbihSessions()
        let hasExisting = sessions.contains(where: { $0.targetIdentifier == targetIdentifier })
        guard !hasExisting else { return }

        let currentField = max(0, fieldCountOverride ?? getTasbihFieldCount(for: targetIdentifier))
        let adhkarCredit = adhkarCreditedTasbihCount(for: targetIdentifier)
        let unlogged = max(0, currentField - adhkarCredit)
        guard unlogged > 0 else { return }

        let legacyEntry = TasbihSessionEntry(
            id: "legacy_\(targetIdentifier)",
            targetIdentifier: targetIdentifier,
            startDate: self.date,
            endDate: self.date,
            countedAmount: unlogged,
            deductedAmount: 0,
            isLegacyUnlogged: true
        )
        sessions.insert(legacyEntry, at: 0)
        setTasbihSessions(sessions)
    }

    /// Legt eine abgeschlossene Einzel-Sitzung an (z. B. eine einzelne manuelle "+"-Eingabe).
    @discardableResult
    func appendCompletedTasbihSession(
        id: String = UUID().uuidString,
        targetIdentifier: String,
        countedAmount: Int,
        fieldCountBeforeAddition: Int,
        startDate: Date = Date(),
        endDate: Date = Date()
    ) -> TasbihSessionEntry? {
        guard countedAmount > 0 else { return nil }
        ensureLegacySessionMaterializedIfNeeded(for: targetIdentifier, fieldCountOverride: fieldCountBeforeAddition)
        var sessions = getTasbihSessions()
        let entry = TasbihSessionEntry(
            id: id,
            targetIdentifier: targetIdentifier,
            startDate: startDate,
            endDate: max(startDate, endDate),
            countedAmount: countedAmount,
            deductedAmount: 0,
            isLegacyUnlogged: false
        )
        sessions.append(entry)
        setTasbihSessions(sessions)
        return entry
    }

    /// Aktualisiert eine laufende Tasbih-Sitzung (Auto-Counter-Lauf inkl. Sperrzeit oder manuelles Tippen) um `addedDelta`.
    func recordTasbihSessionProgress(
        sessionId: String,
        targetIdentifier: String,
        addedDelta: Int,
        fieldCountBeforeDelta: Int,
        startDate: Date,
        endDate: Date
    ) {
        guard addedDelta > 0 else { return }
        ensureLegacySessionMaterializedIfNeeded(for: targetIdentifier, fieldCountOverride: fieldCountBeforeDelta)
        var sessions = getTasbihSessions()
        if let idx = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[idx].countedAmount += addedDelta
            sessions[idx].endDate = max(sessions[idx].endDate, endDate)
        } else {
            let entry = TasbihSessionEntry(
                id: sessionId,
                targetIdentifier: targetIdentifier,
                startDate: startDate,
                endDate: max(startDate, endDate),
                countedAmount: addedDelta,
                deductedAmount: 0,
                isLegacyUnlogged: false
            )
            sessions.append(entry)
        }
        setTasbihSessions(sessions)
    }

    /// Setzt eine laufende Sitzung bei einem Hintergrund-Abbruch ("App verlassen") auf den vorherigen Sitzungsstand zurück.
    func rollbackTasbihSession(sessionId: String, toCountedAmount previousSessionCount: Int) {
        var sessions = getTasbihSessions()
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        if previousSessionCount <= 0 {
            sessions.remove(at: idx)
        } else {
            sessions[idx].countedAmount = previousSessionCount
            sessions[idx].deductedAmount = min(sessions[idx].deductedAmount, previousSessionCount)
        }
        setTasbihSessions(sessions)
    }

    func clearTasbihSessions(for targetIdentifier: String) {
        let filtered = getTasbihSessions().filter { $0.targetIdentifier != targetIdentifier }
        setTasbihSessions(filtered)
    }

    /// Ermittelt rein lesend (ohne SwiftData-Mutation in View.body) die Ziel-Sitzung für die Minus-Korrektur:
    /// letzte Sitzung desselben Dhikrs mit `remainingAmount > 1` (Sitzungen mit 0 oder 1 verbleibend werden übersprungen).
    @MainActor
    func eligibleTasbihSessionForMinus(
        targetIdentifier: String,
        specificSessionId: String? = nil,
        currentIslamicDateString: String? = nil
    ) -> TasbihSessionEntry? {
        let todayStr = currentIslamicDateString ?? getIslamicDateString(for: LocationAndSolarManager.shared.currentTrackingDate)
        guard self.dateString == todayStr else { return nil }

        var sessions = getTasbihSessions()
        if !sessions.contains(where: { $0.targetIdentifier == targetIdentifier }) {
            let unlogged = max(0, getTasbihFieldCount(for: targetIdentifier) - adhkarCreditedTasbihCount(for: targetIdentifier))
            if unlogged > 0 {
                sessions.insert(
                    TasbihSessionEntry(
                        id: "legacy_\(targetIdentifier)",
                        targetIdentifier: targetIdentifier,
                        startDate: self.date,
                        endDate: self.date,
                        countedAmount: unlogged,
                        deductedAmount: 0,
                        isLegacyUnlogged: true
                    ),
                    at: 0
                )
            }
        }

        if let specificId = specificSessionId {
            return sessions.last(where: {
                $0.id == specificId && $0.targetIdentifier == targetIdentifier && $0.remainingAmount > 1
            })
        }
        return sessions.last(where: {
            $0.targetIdentifier == targetIdentifier && $0.remainingAmount > 1
        })
    }

    /// Wendet einen prozentualen Minus-Abzug auf die letzte passende Sitzung (`remainingAmount > 1`) desselben Dhikrs
    /// ausschließlich am aktuellen islamischen Tag an. Vergangene Tage werden niemals verändert.
    @MainActor
    @discardableResult
    func applyTasbihMinusDiscount(
        percent: Int,
        targetIdentifier: String,
        specificSessionId: String? = nil,
        currentIslamicDateString: String? = nil
    ) -> TasbihMinusResult? {
        let todayStr = currentIslamicDateString ?? getIslamicDateString(for: LocationAndSolarManager.shared.currentTrackingDate)
        // Vergangene Tage niemals ändern!
        guard self.dateString == todayStr else { return nil }

        ensureLegacySessionMaterializedIfNeeded(for: targetIdentifier)
        var sessions = getTasbihSessions()

        let targetIndex: Int?
        if let specificId = specificSessionId {
            targetIndex = sessions.lastIndex(where: {
                $0.id == specificId && $0.targetIdentifier == targetIdentifier && $0.remainingAmount > 1
            })
        } else {
            targetIndex = sessions.lastIndex(where: {
                $0.targetIdentifier == targetIdentifier && $0.remainingAmount > 1
            })
        }

        guard let idx = targetIndex else { return nil }

        let remaining = sessions[idx].remainingAmount
        let deduction = TasbihSessionEntry.calculateDiscountDeduction(remainingAmount: remaining, percent: percent)
        guard deduction > 0 else { return nil }

        sessions[idx].deductedAmount += deduction
        let newRemaining = sessions[idx].remainingAmount
        let sessionId = sessions[idx].id
        setTasbihSessions(sessions)

        let currentField = getTasbihFieldCount(for: targetIdentifier)
        let updatedField = max(0, currentField - deduction)
        setTasbihFieldCount(updatedField, for: targetIdentifier)

        return TasbihMinusResult(
            sessionId: sessionId,
            deductedAmount: deduction,
            remainingInSession: newRemaining,
            updatedFieldTotal: updatedField
        )
    }

    @MainActor
    init(date: Date = Date()) {
        let trackingDate = LocationAndSolarManager.shared.getTrackingDate(for: date)
        self.date = trackingDate
        self.dateString = getIslamicDateString(for: date)
        self.isFajrPrayed = false
        self.fajrPrayerStatus = "none"
        self.customTasbihCountsJSON = "{}"
        self.tasbihSessionsJSON = "[]"
    }
}
