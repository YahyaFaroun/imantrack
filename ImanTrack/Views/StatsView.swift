import SwiftUI
import SwiftData
import Charts

enum PeriodFilter: String, CaseIterable, Identifiable {
    case week = "Woche"
    case month = "Monat"
    
    var id: String { self.rawValue }
    
    func localizedName(for lang: String) -> String {
        switch self {
        case .week: return L10n.tr("period_week", lang)
        case .month: return L10n.tr("period_month", lang)
        }
    }
}

extension TasbihCategory: Identifiable {
    public var id: String { self.rawValue }
    
    func localizedName(for lang: String) -> String {
        switch self {
        case .istighfar: return L10n.tr("tasbih_type_istighfar", lang)
        case .salawat: return L10n.tr("tasbih_type_salawat", lang)
        case .subhanAllah: return L10n.tr("tasbih_type_subhanallah", lang)
        case .alhamdulillah: return L10n.tr("tasbih_type_alhamdulillah", lang)
        case .allahuAkbar: return L10n.tr("tasbih_type_lahawla", lang)
        case .laIlahaIllallah: return L10n.tr("tasbih_type_lailahaillallah", lang)
        }
    }
    
    func shortLocalizedName(for lang: String) -> String {
        let title = self.localizedName(for: lang)
        let lower = title.lowercased()
        if lower.contains("istighfar") || lower.contains("vergebung") || lower.contains("forgiveness") { return "Istighfar" }
        if lower.contains("salawat") || lower.contains("segne") || lower.contains("bless") { return "Salawat" }
        if lower.contains("subhan allahi wa bihamdihi") { return "Subhanallahi wa bihamdihi" }
        if lower.contains("subhan allah") && !lower.contains("wa bihamdihi") { return "Subhanallah" }
        if lower.contains("alhamdulillah") { return "Alhamdulillah" }
        if lower.contains("allahu akbar") { return "Allahu Akbar" }
        if lower.contains("la ilaha") { return "La ilaha illallah" }
        if lower.contains("hawla") { return "La hawla" }
        return title
    }
    
    func getValue(from record: DailyRecord) -> Double {
        switch self {
        case .istighfar: return Double(record.totalIstighfarCount)
        case .salawat: return Double(record.totalSalawatCount)
        case .subhanAllah: return Double(record.subhanAllahCount)
        case .alhamdulillah: return Double(record.alhamdulillahCount)
        case .allahuAkbar: return Double(record.allahuAkbarCount)
        case .laIlahaIllallah: return Double(record.laIlahaIllallahCount)
        }
    }
    
    func getGoal(from settings: UserSettings) -> Int {
        switch self {
        case .istighfar: return settings.istighfarGoal
        case .salawat: return settings.salawatGoal
        case .subhanAllah: return settings.subhanAllahGoal
        case .alhamdulillah: return settings.alhamdulillahGoal
        case .allahuAkbar: return settings.allahuAkbarGoal
        case .laIlahaIllallah: return settings.laIlahaIllallahGoal
        }
    }
    
    func isEnabled(in settings: UserSettings) -> Bool {
        switch self {
        case .istighfar: return settings.istighfarEnabled
        case .salawat: return settings.salawatEnabled
        case .subhanAllah: return settings.subhanAllahEnabled
        case .alhamdulillah: return settings.alhamdulillahEnabled
        case .allahuAkbar: return settings.allahuAkbarEnabled
        case .laIlahaIllallah: return settings.laIlahaIllallahEnabled
        }
    }
}

struct ChartDataPoint: Identifiable {
    let id = UUID()
    let label: String
    let date: Date?
    let value: Double
}

enum TrendDirection {
    case up, down, flat
}

struct TrendInfo {
    let percentage: Int
    let direction: TrendDirection
}



struct TasbihRowData: Identifiable {
    var id: String { type.rawValue }
    let type: TasbihCategory
    let totalCount: Double
    let safeGoal: Double
    let progress: Double
    let percentage: Int
    let pColor: Color
}

struct ComputedPeriodStats {
    var cardPeriodLabel: String? = nil
    
    // Koran
    var quranPoints: [ChartDataPoint] = []
    var quranHasNoData: Bool = true
    var quranTrend: TrendInfo? = nil
    var currentQuranGoalValue: Double = 1.0
    var khatmCount: Int = 0
    
    // Adhkar
    var morningCount: Int = 0
    var eveningCount: Int = 0
    var sleepCount: Int = 0
    var fridaysCount: Int = 0
    var fajrCount: Int = 0
    var totalDaysInPeriod: Int = 7
    var totalFridaysInPeriod: Int = 1
    
    // Tasbih
    var tasbihTrend: TrendInfo? = nil
    var tasbihRows: [TasbihRowData] = []
}

struct ComputedStats {
    var periodString: String = ""
    var daysSinceStart: Int = 1
    var daysGoalReached: Int = 0
    var periods: [ComputedPeriodStats] = [ComputedPeriodStats(), ComputedPeriodStats(), ComputedPeriodStats()]
    
    func period(at offset: Int) -> ComputedPeriodStats {
        let clamped = min(max(0, offset), periods.count - 1)
        return periods.isEmpty ? ComputedPeriodStats() : periods[clamped]
    }
}

struct StatsView: View {
    @Binding var selectedTab: Int
    @Query(sort: \DailyRecord.date, order: .forward) private var allDailyRecords: [DailyRecord]
    @Query private var allSettings: [UserSettings]
    
    @State private var selectedPeriod: PeriodFilter = .week
    @StateObject private var solarManager = LocationAndSolarManager.shared
    
    @State private var computedData = ComputedStats()
    @State private var isDirty: Bool = true
    @State private var hasComputedOnce: Bool = false
    
    // Unabhängiger Blätter-Zustand pro Karte (0 = aktuell, 1 = vorletzter Zeitraum, 2 = 2 Zeiträume zurück)
    private let maxPeriodOffset: Int = 2
    @State private var quranOffset: Int = 0
    @State private var adhkarOffset: Int = 0
    @State private var tasbihOffset: Int = 0
    
    @State private var quranDragX: CGFloat = 0
    @State private var adhkarDragX: CGFloat = 0
    @State private var tasbihDragX: CGFloat = 0
    
    init(selectedTab: Binding<Int> = .constant(4)) {
        self._selectedTab = selectedTab
    }
    
    private var settings: UserSettings {
        allSettings.first ?? UserSettings()
    }
    
    private var headerSummaryView: some View {
        VStack(spacing: 4) {
            Text(String(format: L10n.tr("today_day_counter", settings.language), "\(computedData.daysSinceStart)"))
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(Theme.islamicGreen)
            
            Text(String(format: L10n.tr("stats_days_goal_reached", settings.language), computedData.daysGoalReached))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.bottom, 4)
    }
    
    private func startOfCurrentWeekMonday(for date: Date, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: dayStart)
        let daysFromMonday = (weekday + 5) % 7
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -daysFromMonday, to: dayStart) ?? dayStart)
    }

    private func startOfCurrentMonth(for date: Date, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        var components = calendar.dateComponents([.year, .month], from: dayStart)
        components.day = 1
        return calendar.startOfDay(for: calendar.date(from: components) ?? dayStart)
    }

    private func hasData(in period: DateInterval) -> Bool {
        let calendar = Calendar.current
        return allDailyRecords.contains { record in
            let recordDay = calendar.startOfDay(for: record.date)
            return recordDay >= period.start && recordDay < period.end
        }
    }

    private func computeTrend(offset: Int = 0, for valueExtractor: @escaping (DailyRecord) -> Double) -> TrendInfo? {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: solarManager.currentTrackingDate)
        
        var currentStart: Date
        var currentEnd: Date
        var previousStart: Date
        var previousEnd: Date
        
        switch selectedPeriod {
        case .week:
            let baseMonday = startOfCurrentWeekMonday(for: todayStart, calendar: calendar)
            guard let targetMondayRaw = calendar.date(byAdding: .day, value: -7 * offset, to: baseMonday) else { return nil }
            let mondayStart = calendar.startOfDay(for: targetMondayRaw)
            
            let compareDays: Int
            if offset == 0 {
                let elapsedDays = (calendar.dateComponents([.day], from: mondayStart, to: todayStart).day ?? 0) + 1
                // Trend im laufenden Zeitraum erst ab dem 3. Tag der Woche anzeigen
                guard elapsedDays >= 3 else { return nil }
                compareDays = elapsedDays
            } else {
                // Vergangene, abgeschlossene Woche vollständig (7 Tage) mit der Woche davor vergleichen
                compareDays = 7
            }
            guard let curEnd = calendar.date(byAdding: .day, value: compareDays, to: mondayStart),
                  let prevMonday = calendar.date(byAdding: .day, value: -7, to: mondayStart),
                  let prevEnd = calendar.date(byAdding: .day, value: compareDays, to: prevMonday) else { return nil }
            currentStart = mondayStart
            currentEnd = calendar.startOfDay(for: curEnd)
            previousStart = calendar.startOfDay(for: prevMonday)
            previousEnd = calendar.startOfDay(for: prevEnd)
            
        case .month:
            let baseMonth = startOfCurrentMonth(for: todayStart, calendar: calendar)
            guard let targetMonthRaw = calendar.date(byAdding: .month, value: -offset, to: baseMonth) else { return nil }
            let monthStart = calendar.startOfDay(for: targetMonthRaw)
            guard let rawPrevMonthStart = calendar.date(byAdding: .month, value: -1, to: monthStart) else { return nil }
            let prevMonthStart = calendar.startOfDay(for: rawPrevMonthStart)
            let prevMonthMaxDays = calendar.range(of: .day, in: .month, for: prevMonthStart)?.count ?? 30
            
            if offset == 0 {
                let elapsedDays = (calendar.dateComponents([.day], from: monthStart, to: todayStart).day ?? 0) + 1
                // Trend im laufenden Zeitraum erst ab dem 3. Tag des Monats anzeigen
                guard elapsedDays >= 3 else { return nil }
                let prevCompareDays = min(elapsedDays, prevMonthMaxDays)
                guard let curEnd = calendar.date(byAdding: .day, value: elapsedDays, to: monthStart),
                      let prevEnd = calendar.date(byAdding: .day, value: prevCompareDays, to: prevMonthStart) else { return nil }
                currentStart = monthStart
                currentEnd = calendar.startOfDay(for: curEnd)
                previousStart = prevMonthStart
                previousEnd = calendar.startOfDay(for: prevEnd)
            } else {
                // Vergangener, abgeschlossener Monat vollständig mit dem vollen Monat davor vergleichen
                let curMonthDays = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
                guard let curEnd = calendar.date(byAdding: .day, value: curMonthDays, to: monthStart),
                      let prevEnd = calendar.date(byAdding: .day, value: prevMonthMaxDays, to: prevMonthStart) else { return nil }
                currentStart = monthStart
                currentEnd = calendar.startOfDay(for: curEnd)
                previousStart = prevMonthStart
                previousEnd = calendar.startOfDay(for: prevEnd)
            }
        }
        
        let previousInterval = DateInterval(start: previousStart, end: previousEnd)
        guard hasData(in: previousInterval) else { return nil }

        let currentRecords = allDailyRecords.filter {
            let d = calendar.startOfDay(for: $0.date)
            return d >= currentStart && d < currentEnd
        }
        let prevRecords = allDailyRecords.filter {
            let d = calendar.startOfDay(for: $0.date)
            return d >= previousStart && d < previousEnd
        }
        
        let currentTotal = currentRecords.map(valueExtractor).reduce(0.0, +)
        let prevTotal = prevRecords.map(valueExtractor).reduce(0.0, +)
        
        if prevTotal == 0 { return nil }
        
        let diff = currentTotal - prevTotal
        let percentage = (diff / prevTotal) * 100
        let intPercentage = Int(round(percentage))
        
        let direction: TrendDirection
        if intPercentage > 0 { direction = .up }
        else if intPercentage < 0 { direction = .down }
        else { direction = .flat }
        
        return TrendInfo(percentage: abs(intPercentage), direction: direction)
    }
    
    private func trendRow(for trend: TrendInfo?) -> some View {
        guard let trend = trend else { return AnyView(EmptyView()) }
        let color: Color
        let icon: String
        let sign: String
        switch trend.direction {
        case .up:
            color = Theme.islamicGreen
            icon = "arrow.up"
            sign = "+"
        case .down:
            color = .orange
            icon = "arrow.down"
            sign = "-"
        case .flat:
            color = .gray
            icon = "equal"
            sign = "±"
        }
        let periodStr: String
        switch selectedPeriod {
        case .week: periodStr = L10n.tr("stats_prev_week", settings.language)
        case .month: periodStr = L10n.tr("stats_prev_month", settings.language)
        }
        return AnyView(
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text("\(sign)\(trend.percentage)% vs. \(periodStr)")
            }
            .font(.caption2)
            .fontWeight(.semibold)
            .foregroundColor(color)
        )
    }
    
    private func chartDataPoints(offset: Int = 0, for valueExtractor: @escaping (DailyRecord) -> Double) -> [ChartDataPoint] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: solarManager.currentTrackingDate)
        
        switch selectedPeriod {
        case .week:
            let baseMonday = startOfCurrentWeekMonday(for: todayStart, calendar: calendar)
            let monday = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -7 * offset, to: baseMonday) ?? baseMonday)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: settings.language)
            formatter.dateFormat = "E"
            
            var points: [ChartDataPoint] = []
            for i in 0..<7 {
                guard let dayDate = calendar.date(byAdding: .day, value: i, to: monday) else { continue }
                let dayStart = calendar.startOfDay(for: dayDate)
                let value: Double
                if offset > 0 || dayStart <= todayStart {
                    let record = allDailyRecords.first { calendar.isDate($0.date, inSameDayAs: dayStart) }
                    value = record.map(valueExtractor) ?? 0.0
                } else {
                    value = 0.0
                }
                points.append(ChartDataPoint(label: formatter.string(from: dayStart), date: dayStart, value: value))
            }
            return points
            
        case .month:
            // Tage des gewählten Monats nach Wochenblöcken gruppiert (1–7, 8–14, 15–21, 22–28, 29–Ende),
            // damit auf dem Smartphone-Display keine 30 Einzelbalken und Beschriftungen kollidieren.
            let baseMonth = startOfCurrentMonth(for: todayStart, calendar: calendar)
            let monthStart = calendar.startOfDay(for: calendar.date(byAdding: .month, value: -offset, to: baseMonth) ?? baseMonth)
            let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
            let monthEndInclusive: Date
            if offset == 0 {
                monthEndInclusive = todayStart
            } else {
                monthEndInclusive = calendar.startOfDay(for: calendar.date(byAdding: .day, value: daysInMonth - 1, to: monthStart) ?? monthStart)
            }
            let monthRecords = allDailyRecords.filter { record in
                let recDay = calendar.startOfDay(for: record.date)
                return recDay >= monthStart && recDay <= monthEndInclusive
            }
            
            var weekRanges: [(Int, Int)] = [
                (1, min(7, daysInMonth)),
                (8, min(14, daysInMonth)),
                (15, min(21, daysInMonth)),
                (22, min(28, daysInMonth))
            ]
            if daysInMonth > 28 {
                weekRanges.append((29, daysInMonth))
            }
            
            var points: [ChartDataPoint] = []
            for (startDay, endDay) in weekRanges {
                let bucketRecords = monthRecords.filter { record in
                    let day = calendar.component(.day, from: calendar.startOfDay(for: record.date))
                    return day >= startDay && day <= endDay
                }
                let totalValue = bucketRecords.map(valueExtractor).reduce(0.0, +)
                let label = startDay == endDay ? "\(startDay)." : "\(startDay).–\(endDay)."
                let bucketDate = calendar.date(byAdding: .day, value: startDay - 1, to: monthStart)
                points.append(ChartDataPoint(label: label, date: bucketDate, value: totalValue))
            }
            return points
        }
    }
    
    private func computePeriodStats(offset: Int, todayStart: Date, calendar: Calendar, lang: String) -> ComputedPeriodStats {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: lang)
        
        let periodStart: Date
        let periodEndInclusive: Date
        let totalDays: Int
        let cardLabel: String?
        
        switch selectedPeriod {
        case .week:
            let baseMonday = startOfCurrentWeekMonday(for: todayStart, calendar: calendar)
            let mondayStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -7 * offset, to: baseMonday) ?? baseMonday)
            periodStart = mondayStart
            if offset == 0 {
                let diff = calendar.dateComponents([.day], from: mondayStart, to: todayStart).day ?? 0
                totalDays = min(7, max(1, diff + 1))
                periodEndInclusive = todayStart
            } else {
                totalDays = 7
                periodEndInclusive = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 6, to: mondayStart) ?? mondayStart)
            }
            formatter.dateFormat = "w"
            let weekNum = formatter.string(from: mondayStart)
            cardLabel = String(format: L10n.tr("calendar_week_short", lang), weekNum)
            
        case .month:
            let baseMonth = startOfCurrentMonth(for: todayStart, calendar: calendar)
            let monthStart = calendar.startOfDay(for: calendar.date(byAdding: .month, value: -offset, to: baseMonth) ?? baseMonth)
            periodStart = monthStart
            let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
            if offset == 0 {
                let diff = calendar.dateComponents([.day], from: monthStart, to: todayStart).day ?? 0
                totalDays = min(daysInMonth, max(1, diff + 1))
                periodEndInclusive = todayStart
            } else {
                totalDays = daysInMonth
                periodEndInclusive = calendar.startOfDay(for: calendar.date(byAdding: .day, value: daysInMonth - 1, to: monthStart) ?? monthStart)
            }
            formatter.dateFormat = "LLLL yyyy"
            cardLabel = formatter.string(from: monthStart)
        }
        
        let periodRecords = allDailyRecords.filter { record in
            let recordDay = calendar.startOfDay(for: record.date)
            return recordDay >= periodStart && recordDay <= periodEndInclusive
        }
        
        var elapsedFridays = 0
        for i in 0..<totalDays {
            if let d = calendar.date(byAdding: .day, value: i, to: periodStart),
               calendar.component(.weekday, from: d) == 6 {
                elapsedFridays += 1
            }
        }
        let totalFridays = max(1, elapsedFridays)
        
        let quranGoalVal: Double
        switch selectedPeriod {
        case .week: quranGoalVal = Double(max(1, settings.quranDailyGoal))
        case .month: quranGoalVal = Double(max(1, settings.quranDailyGoal * 7))
        }
        
        let qPoints = chartDataPoints(offset: offset, for: { Double($0.quranPagesRead) })
        let qNoData = periodRecords.isEmpty || qPoints.allSatisfy { $0.value == 0 }
        let qTrend = computeTrend(offset: offset, for: { Double($0.quranPagesRead) })
        let khatm = UserDefaults.standard.integer(forKey: "quranKhatmCount")
        
        let mCount = min(periodRecords.filter { $0.morgenAdhkarDone }.count, totalDays)
        let eCount = min(periodRecords.filter { $0.abendAdhkarDone }.count, totalDays)
        let sCount = min(periodRecords.filter { $0.schlafAdhkarDone }.count, totalDays)
        let frCount = min(periodRecords.filter { record in
            calendar.component(.weekday, from: calendar.startOfDay(for: record.date)) == 6 && record.surahAlKahfDone
        }.count, elapsedFridays)
        let fCount = min(periodRecords.filter { $0.fajrPrayerStatus == "onTime" || $0.fajrPrayerStatus == "late" || $0.isFajrPrayed }.count, totalDays)
        
        let enabledTasbihCategories = TasbihCategory.allCases.filter { $0.isEnabled(in: settings) }
        let tTrend = computeTrend(offset: offset, for: { record in
            enabledTasbihCategories.map { $0.getValue(from: record) }.reduce(0, +)
        })
        
        var tRows: [TasbihRowData] = []
        for type in enabledTasbihCategories {
            let totalCount = periodRecords.map { type.getValue(from: $0) }.reduce(0, +)
            let periodGoal: Double
            if type == .salawat && settings.salawatFridayGoalEnabled {
                let normalDays = max(0, totalDays - elapsedFridays)
                periodGoal = Double(normalDays * settings.salawatGoal + elapsedFridays * settings.salawatFridayGoal)
            } else {
                let dailyGoal = Double(max(1, type.getGoal(from: settings)))
                periodGoal = dailyGoal * Double(totalDays)
            }
            let safeGoal = max(1, periodGoal)
            let progress = min(totalCount / safeGoal, 1.0)
            let percentage = Int(round(progress * 100))
            let pColor = progressColor(percentage: progress)
            tRows.append(TasbihRowData(type: type, totalCount: totalCount, safeGoal: safeGoal, progress: progress, percentage: percentage, pColor: pColor))
        }
        
        return ComputedPeriodStats(
            cardPeriodLabel: cardLabel,
            quranPoints: qPoints,
            quranHasNoData: qNoData,
            quranTrend: qTrend,
            currentQuranGoalValue: quranGoalVal,
            khatmCount: khatm,
            morningCount: mCount,
            eveningCount: eCount,
            sleepCount: sCount,
            fridaysCount: frCount,
            fajrCount: fCount,
            totalDaysInPeriod: totalDays,
            totalFridaysInPeriod: totalFridays,
            tasbihTrend: tTrend,
            tasbihRows: tRows
        )
    }

    private func recomputeData() {
        let calendar = Calendar.current
        let now = solarManager.currentTrackingDate
        let todayStart = calendar.startOfDay(for: now)
        let lang = settings.language

        // 1. Period String (Seiten-Header oben)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: lang)
        let periodStr: String
        switch selectedPeriod {
        case .week:
            formatter.dateFormat = "w"
            let weekNum = formatter.string(from: todayStart)
            periodStr = String(format: L10n.tr("calendar_week", lang), weekNum)
        case .month:
            formatter.dateFormat = "LLLL yyyy"
            periodStr = formatter.string(from: todayStart)
        }

        // 2. Days since start
        let daysSince: Int
        if let firstRecord = allDailyRecords.min(by: { $0.date < $1.date }) {
            let components = calendar.dateComponents([.day], from: calendar.startOfDay(for: firstRecord.date), to: todayStart)
            daysSince = max(1, (components.day ?? 0) + 1)
        } else {
            daysSince = 1
        }

        // 3. Aktueller Zeitraum für "An X Tagen Ziele erreicht" im Seiten-Header
        let currentPeriodStart: Date
        let currentTotalDays: Int
        switch selectedPeriod {
        case .week:
            let mondayStart = startOfCurrentWeekMonday(for: todayStart, calendar: calendar)
            currentPeriodStart = mondayStart
            let diff = calendar.dateComponents([.day], from: mondayStart, to: todayStart).day ?? 0
            currentTotalDays = min(7, max(1, diff + 1))
        case .month:
            let monthStart = startOfCurrentMonth(for: todayStart, calendar: calendar)
            currentPeriodStart = monthStart
            let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
            let diff = calendar.dateComponents([.day], from: monthStart, to: todayStart).day ?? 0
            currentTotalDays = min(daysInMonth, max(1, diff + 1))
        }

        let currentRecords = allDailyRecords.filter { record in
            let recordDay = calendar.startOfDay(for: record.date)
            return recordDay >= currentPeriodStart && recordDay <= todayStart
        }
        let daysGoal = min(currentRecords.filter { $0.quranPagesRead >= settings.quranDailyGoal }.count, currentTotalDays)

        // 4. Alle 3 blätterbaren Zeiträume (offset 0, 1, 2) vorab berechnen
        let allPeriodStats = (0...maxPeriodOffset).map { offset in
            computePeriodStats(offset: offset, todayStart: todayStart, calendar: calendar, lang: lang)
        }

        self.computedData = ComputedStats(
            periodString: periodStr,
            daysSinceStart: daysSince,
            daysGoalReached: daysGoal,
            periods: allPeriodStats
        )
        self.isDirty = false
        self.hasComputedOnce = true
    }
    
    var body: some View {
        let (sState, sT0) = QuranPerf.shared.begin("2d_StatsView_body")
        defer {
            QuranPerf.shared.end("2d_StatsView_body", state: sState, t0: sT0)
        }
        return NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        Picker(L10n.tr("stats_period_picker", settings.language), selection: $selectedPeriod) {
                            ForEach(PeriodFilter.allCases) { period in
                                Text(period.localizedName(for: settings.language)).tag(period)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        
                        VStack(spacing: 2) {
                            Text(computedData.periodString)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundColor(.primary)
                            headerSummaryView
                        }
                        
                        quranCardView
                        adhkarCardView
                        tasbihCardView
                    }
                    .padding()
                }
            }
            .navigationTitle(L10n.tr("tab_stats", settings.language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .onAppear {
                if selectedTab == 4 && (isDirty || !hasComputedOnce) {
                    recomputeData()
                }
            }
            .onChange(of: selectedTab) { oldTab, newTab in
                if newTab == 4 && (isDirty || !hasComputedOnce) {
                    recomputeData()
                }
            }
            .onChange(of: selectedPeriod) { _, _ in
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    quranOffset = 0
                    adhkarOffset = 0
                    tasbihOffset = 0
                    quranDragX = 0
                    adhkarDragX = 0
                    tasbihDragX = 0
                }
                recomputeData()
            }
            .onChange(of: allDailyRecords) { _, _ in
                if selectedTab == 4 {
                    recomputeData()
                } else {
                    isDirty = true
                }
            }
            .onChange(of: allSettings) { _, _ in
                if selectedTab == 4 {
                    recomputeData()
                } else {
                    isDirty = true
                }
            }
        }
    }
    
    // MARK: - Card Swipe Navigation
    
    private func triggerLightHaptic() {
        #if os(iOS) && !SKIP
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }
    
    private func handleCardDragChanged(_ value: DragGesture.Value, offset: Int, dragX: Binding<CGFloat>) {
        let dx = value.translation.width
        let dy = value.translation.height
        guard abs(dx) > abs(dy) else { return }
        
        if dx > 0 {
            // Nach rechts wischen -> frühere Zeiträume (offset + 1)
            if offset < maxPeriodOffset {
                dragX.wrappedValue = min(dx * 0.4, 56)
            } else {
                // Spürbarer Stopp an der hinteren Grenze (max. 2 Zeiträume zurück)
                dragX.wrappedValue = min(dx * 0.06, 8)
            }
        } else {
            // Nach links wischen -> wieder nach vorn Richtung Gegenwart (offset - 1)
            if offset > 0 {
                dragX.wrappedValue = max(dx * 0.4, -56)
            } else {
                // Spürbarer Stopp an der vorderen Grenze (aktueller Zeitraum)
                dragX.wrappedValue = max(dx * 0.06, -8)
            }
        }
    }
    
    private func handleCardDragEnded(_ value: DragGesture.Value, offset: Binding<Int>, dragX: Binding<CGFloat>) {
        let dx = value.translation.width
        let dy = value.translation.height
        let threshold: CGFloat = 42
        
        guard abs(dx) > abs(dy) else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                dragX.wrappedValue = 0
            }
            return
        }
        
        if dx > threshold {
            if offset.wrappedValue < maxPeriodOffset {
                triggerLightHaptic()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                    offset.wrappedValue += 1
                    dragX.wrappedValue = 0
                }
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    dragX.wrappedValue = 0
                }
            }
        } else if dx < -threshold {
            if offset.wrappedValue > 0 {
                triggerLightHaptic()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                    offset.wrappedValue -= 1
                    dragX.wrappedValue = 0
                }
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    dragX.wrappedValue = 0
                }
            }
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                dragX.wrappedValue = 0
            }
        }
    }
    
    // MARK: - Subviews
    
    private var quranCardView: some View {
        let qStats = computedData.period(at: quranOffset)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "book.fill")
                    .foregroundColor(Theme.islamicGreen)
                    .font(.title2)
                Text(L10n.tr("koran_sec", settings.language))
                    .font(.headline)
                    .foregroundColor(.primary)
                Spacer()
                if let label = qStats.cardPeriodLabel {
                    Text(label)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                }
            }
            
            trendRow(for: qStats.quranTrend)
            
            if qStats.quranHasNoData {
                emptyStateView
            } else {
                Chart {
                    ForEach(qStats.quranPoints) { point in
                        BarMark(
                            x: .value("Day", point.label),
                            y: .value("Pages", point.value)
                        )
                        .foregroundStyle(progressColor(percentage: point.value / qStats.currentQuranGoalValue).gradient)
                        .cornerRadius(4)
                        .annotation(position: .top, alignment: .center) {
                            if point.value > 0 {
                                Text("\(Int(point.value))")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(progressColor(percentage: point.value / qStats.currentQuranGoalValue))
                            }
                        }
                    }
                    
                    RuleMark(
                        y: .value("Goal", qStats.currentQuranGoalValue)
                    )
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
                    .foregroundStyle(.orange)
                    .annotation(position: .top, alignment: .trailing) {
                        Text(L10n.tr("stats_goal", settings.language) + ": \(Int(qStats.currentQuranGoalValue))")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange)
                            .cornerRadius(4)
                            .offset(y: -4)
                    }
                }
                .frame(height: 160)
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .foregroundStyle(.gray)
                    }
                }
                .chartYAxis(.hidden)
                .animation(.spring(), value: selectedPeriod)
                .animation(.spring(response: 0.34, dampingFraction: 0.82), value: quranOffset)
            }
            
            Divider()
                .background(Color.gray.opacity(0.2))
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("stats_khatm_count", settings.language))
                        .font(.subheadline)
                        .foregroundColor(.primary)
                    Text(L10n.tr("stats_khatm_count_desc", settings.language))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text("\(qStats.khatmCount)")
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundColor(Theme.islamicGreen)
            }
        }
        .padding()
        .background(Theme.cardBackground)
        .cornerRadius(16)
        .offset(x: quranDragX)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .local)
                .onChanged { value in
                    handleCardDragChanged(value, offset: quranOffset, dragX: $quranDragX)
                }
                .onEnded { value in
                    handleCardDragEnded(value, offset: $quranOffset, dragX: $quranDragX)
                }
        )
    }
    
    private var adhkarCardView: some View {
        let aStats = computedData.period(at: adhkarOffset)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "book.closed.fill")
                    .foregroundColor(Theme.islamicGreen)
                    .font(.title2)
                Text(L10n.tr("tab_adhkar", settings.language))
                    .font(.headline)
                    .foregroundColor(.primary)
                Spacer()
                if let label = aStats.cardPeriodLabel {
                    Text(label)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                }
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                adhkarStatRing(
                    title: L10n.tr("adhkar_sleep", settings.language),
                    count: aStats.sleepCount,
                    total: aStats.totalDaysInPeriod
                )
                
                adhkarStatRing(
                    title: L10n.tr("adhkar_morning", settings.language),
                    count: aStats.morningCount,
                    total: aStats.totalDaysInPeriod
                )
                
                adhkarStatRing(
                    title: L10n.tr("adhkar_evening", settings.language),
                    count: aStats.eveningCount,
                    total: aStats.totalDaysInPeriod
                )
                
                adhkarStatRing(
                    title: L10n.tr("surah_alkahf", settings.language),
                    count: aStats.fridaysCount,
                    total: aStats.totalFridaysInPeriod
                )
                
                adhkarStatRing(
                    title: L10n.tr("fajr_prayer", settings.language),
                    count: aStats.fajrCount,
                    total: aStats.totalDaysInPeriod
                )
            }
            
        }
        .padding()
        .background(Theme.cardBackground)
        .cornerRadius(16)
        .offset(x: adhkarDragX)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .local)
                .onChanged { value in
                    handleCardDragChanged(value, offset: adhkarOffset, dragX: $adhkarDragX)
                }
                .onEnded { value in
                    handleCardDragEnded(value, offset: $adhkarOffset, dragX: $adhkarDragX)
                }
        )
    }
    
    private var tasbihCardView: some View {
        let tStats = computedData.period(at: tasbihOffset)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .foregroundColor(Theme.islamicGreen)
                        .font(.title2)
                    Text(L10n.tr("tasbih_sec", settings.language))
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    if let label = tStats.cardPeriodLabel {
                        Text(label)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                    }
                }
                trendRow(for: tStats.tasbihTrend)
            }
            
            VStack(spacing: 20) {
                ForEach(tStats.tasbihRows) { row in
                    tasbihRowView(for: row)
                }
            }
            .padding(.top, 8)
        }
        .padding()
        .background(Theme.cardBackground)
        .cornerRadius(16)
        .offset(x: tasbihDragX)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .local)
                .onChanged { value in
                    handleCardDragChanged(value, offset: tasbihOffset, dragX: $tasbihDragX)
                }
                .onEnded { value in
                    handleCardDragEnded(value, offset: $tasbihOffset, dragX: $tasbihDragX)
                }
        )
    }

    private func tasbihRowView(for row: TasbihRowData) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(row.type.shortLocalizedName(for: settings.language))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                Spacer()
                Text("\(row.percentage)%")
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundColor(row.pColor)
            }
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(0.1))
                        .frame(height: 6)
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(row.pColor)
                        .frame(width: geometry.size.width * CGFloat(row.progress), height: 6)
                        .animation(.easeOut, value: row.progress)
                }
            }
            .frame(height: 6)
            
            Text("\(Int(row.totalCount))/\(Int(row.safeGoal))")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 32))
                .foregroundColor(.secondary.opacity(0.6))
            Text(L10n.tr("stats_no_data", settings.language))
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
    }
    
    private func adhkarStatRing(title: String, count: Int, total: Int) -> some View {
        let safeTotal = max(1, total)
        let safeCount = min(max(0, count), safeTotal)
        let progress = min(Double(safeCount) / Double(safeTotal), 1.0)
        let pColor = progressColor(percentage: progress)
        
        return VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.1), lineWidth: 6)
                    .frame(width: 70, height: 70)
                
                Circle()
                    .trim(from: 0.0, to: progress)
                    .stroke(pColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 70, height: 70)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut, value: progress)
                
                Text("\(safeCount)/\(safeTotal)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.primary)
            }
            
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
