//
//  PrayerTimeDayRolloverTests.swift
//  ImanTrackTests
//

import Testing
import Foundation
import CoreLocation
import UserNotifications
@testable import ImanTrack

/// Unabhängige Referenz-Implementierung nach dem PrayTimes.org-Algorithmus
/// Quelle: Hamid Zarrabi-Zadeh, "PrayTimes: Prayer Times Calculation" (https://praytimes.org/calculation),
/// basierend auf den J2000.0-Sonnenkoordinaten des U.S. Naval Observatory (Astronomical Almanac).
private enum PrayTimesReference {
    struct DailyTimes {
        let fajr: Date
        let sunrise: Date
        let dhuhr: Date
        let asr: Date
        let maghrib: Date
        let isha: Date
    }

    private static func dtr(_ deg: Double) -> Double { deg * .pi / 180.0 }
    private static func rtd(_ rad: Double) -> Double { rad * 180.0 / .pi }

    private static func fixAngle(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 360.0)
        if x < 0 { x += 360.0 }
        return x
    }

    private static func fixHour(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 24.0)
        if x < 0 { x += 24.0 }
        return x
    }

    private static func julianDate(year: Int, month: Int, day: Int) -> Double {
        var y = year
        var m = month
        if m <= 2 {
            y -= 1
            m += 12
        }
        let a = floor(Double(y) / 100.0)
        let b = 2.0 - a + floor(a / 4.0)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(day) + b - 1524.5
    }

    private static func sunPosition(jd: Double) -> (declination: Double, equationOfTime: Double) {
        let d = jd - 2451545.0
        let g = fixAngle(357.529 + 0.98560028 * d)
        let q = fixAngle(280.459 + 0.98564736 * d)
        let l = fixAngle(q + 1.915 * sin(dtr(g)) + 0.020 * sin(dtr(2.0 * g)))
        let e = 23.439 - 0.00000036 * d
        let ra = rtd(atan2(cos(dtr(e)) * sin(dtr(l)), cos(dtr(l)))) / 15.0
        let eqt = q / 15.0 - fixHour(ra)
        let decl = rtd(asin(sin(dtr(e)) * sin(dtr(l))))
        return (decl, eqt)
    }

    static func calculate(
        year: Int,
        month: Int,
        day: Int,
        latitude: Double,
        longitude: Double,
        timeZone: TimeZone,
        method: CalculationMethod
    ) -> DailyTimes {
        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = timeZone
        let localStartOfDay = localCal.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0))!
        let localNoon = localCal.date(from: DateComponents(year: year, month: month, day: day, hour: 12, minute: 0, second: 0))!
        let tzHours = Double(timeZone.secondsFromGMT(for: localNoon)) / 3600.0

        let jDate = julianDate(year: year, month: month, day: day) - longitude / (15.0 * 24.0)

        func midDay(_ t: Double) -> Double {
            let eqt = sunPosition(jd: jDate + t).equationOfTime
            return fixHour(12.0 - eqt)
        }

        func sunAngleTime(_ angle: Double, _ t: Double, counterClockwise: Bool) -> Double? {
            let decl = sunPosition(jd: jDate + t).declination
            let noon = midDay(t)
            let numerator = -sin(dtr(angle)) - sin(dtr(decl)) * sin(dtr(latitude))
            let denominator = cos(dtr(decl)) * cos(dtr(latitude))
            let cosVal = numerator / denominator
            if cosVal < -1.0 || cosVal > 1.0 { return nil }
            let diff = rtd(acos(cosVal)) / 15.0
            return noon + (counterClockwise ? -diff : diff)
        }

        func asrTime(_ shadowFactor: Double, _ t: Double) -> Double {
            let decl = sunPosition(jd: jDate + t).declination
            let angle = -rtd(atan(1.0 / (shadowFactor + tan(dtr(abs(latitude - decl))))))
            return sunAngleTime(angle, t, counterClockwise: false) ?? (midDay(t) + 3.5)
        }

        let sunriseLMT = sunAngleTime(0.833, 6.0 / 24.0, counterClockwise: true)!
        let sunsetLMT = sunAngleTime(0.833, 18.0 / 24.0, counterClockwise: false)!
        let dhuhrLMT = midDay(12.0 / 24.0)
        let asrLMT = asrTime(1.0, 13.0 / 24.0)
        let nightLength = (24.0 - sunsetLMT) + sunriseLMT

        var fajrLMT = sunAngleTime(method.fajrAngle, 5.0 / 24.0, counterClockwise: true) ?? (sunriseLMT - nightLength * 0.3)
        if sunriseLMT - fajrLMT > nightLength * 0.3 {
            fajrLMT = sunriseLMT - nightLength * 0.3
        }

        let ishaLMT: Double
        if let intervalMinutes = method.ishaIntervalMinutes {
            ishaLMT = sunsetLMT + intervalMinutes / 60.0
        } else if let ishaAngle = method.ishaAngle, let rawIsha = sunAngleTime(ishaAngle, 18.0 / 24.0, counterClockwise: false) {
            if abs(latitude) > 50.0 && (rawIsha - sunsetLMT > nightLength * 0.3) {
                ishaLMT = sunsetLMT + nightLength * 0.3
            } else {
                ishaLMT = rawIsha
            }
        } else {
            ishaLMT = sunsetLMT + 1.5
        }

        let zoneShiftHours = tzHours - (longitude / 15.0)
        func toDate(_ lmtHours: Double) -> Date {
            localStartOfDay.addingTimeInterval((lmtHours + zoneShiftHours) * 3600.0)
        }

        return DailyTimes(
            fajr: toDate(fajrLMT),
            sunrise: toDate(sunriseLMT),
            dhuhr: toDate(dhuhrLMT),
            asr: toDate(asrLMT),
            maghrib: toDate(sunsetLMT),
            isha: toDate(ishaLMT)
        )
    }
}

// Eingebunden in die serialisierte Suite `ImanTrackerTests`, damit Zugriffe auf `UserDefaults` niemals parallel kollidieren.
extension ImanTrackerTests {

    struct GlobalCitySpec {
        let name: String
        let latitude: Double
        let longitude: Double
        let timeZoneId: String
        let method: CalculationMethod
    }

    private static let globalCities: [GlobalCitySpec] = [
        GlobalCitySpec(name: "Berlin", latitude: 52.5200, longitude: 13.4050, timeZoneId: "Europe/Berlin", method: .mwl),
        GlobalCitySpec(name: "Düsseldorf", latitude: 51.2277, longitude: 6.7735, timeZoneId: "Europe/Berlin", method: .mwl),
        GlobalCitySpec(name: "Mekka", latitude: 21.3891, longitude: 39.8579, timeZoneId: "Asia/Riyadh", method: .ummAlQura),
        GlobalCitySpec(name: "Istanbul", latitude: 41.0082, longitude: 28.9784, timeZoneId: "Europe/Istanbul", method: .diyanet),
        GlobalCitySpec(name: "Jakarta", latitude: -6.2088, longitude: 106.8456, timeZoneId: "Asia/Jakarta", method: .indonesia),
        GlobalCitySpec(name: "Kuala Lumpur", latitude: 3.1390, longitude: 101.6869, timeZoneId: "Asia/Kuala_Lumpur", method: .malaysia),
        GlobalCitySpec(name: "Dhaka", latitude: 23.8103, longitude: 90.4125, timeZoneId: "Asia/Dhaka", method: .karachi),
        GlobalCitySpec(name: "Sydney", latitude: -33.8688, longitude: 151.2093, timeZoneId: "Australia/Sydney", method: .mwl),
        GlobalCitySpec(name: "Tokio", latitude: 35.6762, longitude: 139.6503, timeZoneId: "Asia/Tokyo", method: .mwl),
        GlobalCitySpec(name: "New York", latitude: 40.7128, longitude: -74.0060, timeZoneId: "America/New_York", method: .isna),
        GlobalCitySpec(name: "Los Angeles", latitude: 34.0522, longitude: -118.2437, timeZoneId: "America/Los_Angeles", method: .isna),
    ]

    @MainActor
    private func withIsolatedSolarEnvironment<T>(
        latitude: Double,
        longitude: Double,
        method: CalculationMethod,
        asrSchool: String = "standard",
        timeZone: TimeZone,
        body: (Calendar) throws -> T
    ) rethrows -> T {
        let defaults = UserDefaults.standard
        let savedLat = defaults.object(forKey: "last_latitude")
        let savedLon = defaults.object(forKey: "last_longitude")
        let savedMethod = defaults.object(forKey: "calculationMethodRaw")
        let savedSchool = defaults.object(forKey: "asrSchoolRaw")
        let offsetKeys = ["fajr", "dhuhr", "asr", "maghrib", "isha"].map { "prayer_offset_\($0)" }
        let savedOffsets = Dictionary(uniqueKeysWithValues: offsetKeys.map { ($0, defaults.object(forKey: $0)) })

        defer {
            if let v = savedLat { defaults.set(v, forKey: "last_latitude") } else { defaults.removeObject(forKey: "last_latitude") }
            if let v = savedLon { defaults.set(v, forKey: "last_longitude") } else { defaults.removeObject(forKey: "last_longitude") }
            if let v = savedMethod { defaults.set(v, forKey: "calculationMethodRaw") } else { defaults.removeObject(forKey: "calculationMethodRaw") }
            if let v = savedSchool { defaults.set(v, forKey: "asrSchoolRaw") } else { defaults.removeObject(forKey: "asrSchoolRaw") }
            for (k, v) in savedOffsets {
                if let v = v { defaults.set(v, forKey: k) } else { defaults.removeObject(forKey: k) }
            }
        }

        defaults.set(latitude, forKey: "last_latitude")
        defaults.set(longitude, forKey: "last_longitude")
        defaults.set(method.rawValue, forKey: "calculationMethodRaw")
        defaults.set(asrSchool, forKey: "asrSchoolRaw")
        for k in offsetKeys {
            defaults.set(0, forKey: k)
        }

        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = timeZone
        return try body(localCalendar)
    }

    @Test @MainActor
    func testGlobalCitiesSummerAndWinterSolsticeOrderingDayAndReference() throws {
        let solstices: [(label: String, year: Int, month: Int, day: Int)] = [
            ("Sommersonnenwende", 2026, 6, 21),
            ("Wintersonnenwende", 2026, 12, 21),
        ]

        let solarManager = LocationAndSolarManager.shared

        for city in Self.globalCities {
            let tz = try #require(TimeZone(identifier: city.timeZoneId))

            try withIsolatedSolarEnvironment(
                latitude: city.latitude,
                longitude: city.longitude,
                method: city.method,
                timeZone: tz
            ) { localCalendar in
                let dateTimeFmt = DateFormatter()
                dateTimeFmt.dateFormat = "yyyy-MM-dd HH:mm"
                dateTimeFmt.timeZone = tz

                for solstice in solstices {
                    let targetNoon = try #require(
                        localCalendar.date(from: DateComponents(year: solstice.year, month: solstice.month, day: solstice.day, hour: 12, minute: 0, second: 0))
                    )
                    let nextLocalDay = try #require(localCalendar.date(byAdding: .day, value: 1, to: targetNoon))
                    let nextDayComps = localCalendar.dateComponents([.year, .month, .day], from: nextLocalDay)

                    let fajr = try #require(solarManager.getFajrDate(for: targetNoon, method: city.method, calendar: localCalendar), "\(city.name) \(solstice.label): Fajr nil")
                    let sunrise = try #require(solarManager.getSunriseDate(for: targetNoon, calendar: localCalendar), "\(city.name) \(solstice.label): Sunrise nil")
                    let dhuhr = try #require(solarManager.getDhuhrDate(for: targetNoon, calendar: localCalendar), "\(city.name) \(solstice.label): Dhuhr nil")
                    let asr = try #require(solarManager.getAsrDate(for: targetNoon, school: "standard", calendar: localCalendar), "\(city.name) \(solstice.label): Asr nil")
                    let maghrib = try #require(solarManager.getMaghribDate(for: targetNoon, calendar: localCalendar), "\(city.name) \(solstice.label): Maghrib nil")
                    let isha = try #require(solarManager.getIshaDate(for: targetNoon, method: city.method, calendar: localCalendar), "\(city.name) \(solstice.label): Isha nil")

                    // 1. Strikte chronologische Reihenfolge Fajr < Sunrise < Dhuhr < Asr < Maghrib < Isha
                    #expect(fajr < sunrise, "\(city.name) \(solstice.label): Fajr (\(dateTimeFmt.string(from: fajr))) !< Sunrise (\(dateTimeFmt.string(from: sunrise)))")
                    #expect(sunrise < dhuhr, "\(city.name) \(solstice.label): Sunrise (\(dateTimeFmt.string(from: sunrise))) !< Dhuhr (\(dateTimeFmt.string(from: dhuhr)))")
                    #expect(dhuhr < asr, "\(city.name) \(solstice.label): Dhuhr (\(dateTimeFmt.string(from: dhuhr))) !< Asr (\(dateTimeFmt.string(from: asr)))")
                    #expect(asr < maghrib, "\(city.name) \(solstice.label): Asr (\(dateTimeFmt.string(from: asr))) !< Maghrib (\(dateTimeFmt.string(from: maghrib)))")
                    #expect(maghrib < isha, "\(city.name) \(solstice.label): Maghrib (\(dateTimeFmt.string(from: maghrib))) !< Isha (\(dateTimeFmt.string(from: isha)))")

                    // 2. Alle Tagesgebete (Fajr bis Maghrib) exakt am selben lokalen Kalendertag
                    for (prayerName, prayerDate) in [("Fajr", fajr), ("Sunrise", sunrise), ("Dhuhr", dhuhr), ("Asr", asr), ("Maghrib", maghrib)] {
                        let comps = localCalendar.dateComponents([.year, .month, .day], from: prayerDate)
                        #expect(
                            comps.year == solstice.year && comps.month == solstice.month && comps.day == solstice.day,
                            "\(city.name) \(solstice.label) [\(prayerName)] falscher lokaler Tag: \(dateTimeFmt.string(from: prayerDate))"
                        )
                    }

                    // Isha am selben lokalen Tag oder astronomisch kurz nach Mitternacht am Folgetag
                    let ishaComps = localCalendar.dateComponents([.year, .month, .day], from: isha)
                    let isSameLocalDay = (ishaComps.year == solstice.year && ishaComps.month == solstice.month && ishaComps.day == solstice.day)
                    let isAstronomicalPostMidnight = (ishaComps.year == nextDayComps.year && ishaComps.month == nextDayComps.month && ishaComps.day == nextDayComps.day && isha.timeIntervalSince(maghrib) <= 6.0 * 3600.0)
                    #expect(
                        isSameLocalDay || isAstronomicalPostMidnight,
                        "\(city.name) \(solstice.label) [Isha] falscher lokaler Tag: \(dateTimeFmt.string(from: isha))"
                    )

                    // 3. Abweichung höchstens ±2 Minuten (120s) zur unabhängigen PrayTimes.org-Referenz (inkl. vollem Datum)
                    let ref = PrayTimesReference.calculate(
                        year: solstice.year,
                        month: solstice.month,
                        day: solstice.day,
                        latitude: city.latitude,
                        longitude: city.longitude,
                        timeZone: tz,
                        method: city.method
                    )

                    let comparisons: [(String, Date, Date)] = [
                        ("Fajr", fajr, ref.fajr),
                        ("Sunrise", sunrise, ref.sunrise),
                        ("Dhuhr", dhuhr, ref.dhuhr),
                        ("Asr", asr, ref.asr),
                        ("Maghrib", maghrib, ref.maghrib),
                        ("Isha", isha, ref.isha),
                    ]

                    for (name, actual, expected) in comparisons {
                        let diffSeconds = abs(actual.timeIntervalSince(expected))
                        #expect(
                            diffSeconds <= 120.0,
                            "\(city.name) \(solstice.label) [\(name)]: Berechnet=\(dateTimeFmt.string(from: actual)), PrayTimesRef=\(dateTimeFmt.string(from: expected)), Diff=\(String(format: "%.1f", diffSeconds))s > 120s"
                        )
                    }
                }
            }
        }
    }

    @Test @MainActor
    func testGermanyAndMekkaExactIdentityBeforeAndAfterFix() throws {
        struct PreFixSnapshot {
            let city: String
            let lat: Double
            let lon: Double
            let method: CalculationMethod
            let year: Int
            let month: Int
            let day: Int
            let tzId: String
            let fajr: TimeInterval
            let sunrise: TimeInterval
            let dhuhr: TimeInterval
            let asr: TimeInterval
            let maghrib: TimeInterval
            let isha: TimeInterval
        }

        // Exakte Vorher-Zeitstempel (timeIntervalSince1970) aus dem unveränderten Live-Algorithmus vor dem Hotfix
        let snapshots: [PreFixSnapshot] = [
            PreFixSnapshot(city: "Berlin", lat: 52.5200, lon: 13.4050, method: .mwl, year: 2026, month: 3, day: 21, tzId: "Europe/Berlin", fajr: 1774062664.209910, sunrise: 1774069665.993621, dhuhr: 1774091654.584071, asr: 1774103489.947465, maghrib: 1774113643.174521, isha: 1774120220.484794),
            PreFixSnapshot(city: "Berlin", lat: 52.5200, lon: 13.4050, method: .mwl, year: 2026, month: 6, day: 21, tzId: "Europe/Berlin", fajr: 1782002035.827104, sunrise: 1782009776.028510, dhuhr: 1782040082.998523, asr: 1782055980.508024, maghrib: 1782070389.968536, isha: 1782075789.968536),
            PreFixSnapshot(city: "Berlin", lat: 52.5200, lon: 13.4050, method: .mwl, year: 2026, month: 9, day: 21, tzId: "Europe/Berlin", fajr: 1789959146.426056, sunrise: 1789966187.680348, dhuhr: 1789988342.885161, asr: 1790000289.138444, maghrib: 1790010498.089975, isha: 1790017091.388720),
            PreFixSnapshot(city: "Berlin", lat: 52.5200, lon: 13.4050, method: .mwl, year: 2026, month: 12, day: 21, tzId: "Europe/Berlin", fajr: 1797829616.789237, sunrise: 1797837286.985343, dhuhr: 1797851060.269077, asr: 1797856708.847808, maghrib: 1797864833.552810, isha: 1797872093.943824),
            PreFixSnapshot(city: "Düsseldorf", lat: 51.2277, lon: 6.7735, method: .mwl, year: 2026, month: 3, day: 21, tzId: "Europe/Berlin", fajr: 1774064483.633117, sunrise: 1774071265.884253, dhuhr: 1774093244.410593, asr: 1774105161.074728, maghrib: 1774115222.936932, isha: 1774121595.795074),
            PreFixSnapshot(city: "Düsseldorf", lat: 51.2277, lon: 6.7735, method: .mwl, year: 2026, month: 6, day: 21, tzId: "Europe/Berlin", fajr: 1782003805.665761, sunrise: 1782011812.844707, dhuhr: 1782041674.770365, asr: 1782057408.963227, maghrib: 1782071536.696023, isha: 1782076936.696023),
            PreFixSnapshot(city: "Düsseldorf", lat: 51.2277, lon: 6.7735, method: .mwl, year: 2026, month: 9, day: 21, tzId: "Europe/Berlin", fajr: 1789960985.584744, sunrise: 1789967802.219826, dhuhr: 1789989935.438757, asr: 1790001954.584605, maghrib: 1790012068.657688, isha: 1790018455.146588),
            PreFixSnapshot(city: "Düsseldorf", lat: 51.2277, lon: 6.7735, method: .mwl, year: 2026, month: 12, day: 21, tzId: "Europe/Berlin", fajr: 1797831071.747428, sunrise: 1797838475.920219, dhuhr: 1797852652.432009, asr: 1797858665.036993, maghrib: 1797866828.943798, isha: 1797873834.979467),
            PreFixSnapshot(city: "Mekka", lat: 21.3891, lon: 39.8579, method: .ummAlQura, year: 2026, month: 3, day: 21, tzId: "Asia/Riyadh", fajr: 1774058891.131446, sunrise: 1774063458.685215, dhuhr: 1774085285.562507, asr: 1774097574.545350, maghrib: 1774107112.439799, isha: 1774112512.439799),
            PreFixSnapshot(city: "Mekka", lat: 21.3891, lon: 39.8579, method: .ummAlQura, year: 2026, month: 6, day: 21, tzId: "Asia/Riyadh", fajr: 1782004265.328802, sunrise: 1782009545.435285, dhuhr: 1782033733.209152, asr: 1782045725.832029, maghrib: 1782057920.983020, isha: 1782063320.983020),
            PreFixSnapshot(city: "Mekka", lat: 21.3891, lon: 39.8579, method: .ummAlQura, year: 2026, month: 9, day: 21, tzId: "Asia/Riyadh", fajr: 1789955562.426687, sunrise: 1789960135.324790, dhuhr: 1789982017.062351, asr: 1789994314.039816, maghrib: 1790003898.799911, isha: 1790009298.799911),
            PreFixSnapshot(city: "Mekka", lat: 21.3891, lon: 39.8579, method: .ummAlQura, year: 2026, month: 12, day: 21, tzId: "Asia/Riyadh", fajr: 1797820310.946408, sunrise: 1797825211.725177, dhuhr: 1797844709.841573, asr: 1797855751.773155, maghrib: 1797864207.957968, isha: 1797869607.957968),
        ]

        let solarManager = LocationAndSolarManager.shared

        for snap in snapshots {
            let tz = try #require(TimeZone(identifier: snap.tzId))
            try withIsolatedSolarEnvironment(latitude: snap.lat, longitude: snap.lon, method: snap.method, timeZone: tz) { cal in
                let noon = try #require(cal.date(from: DateComponents(year: snap.year, month: snap.month, day: snap.day, hour: 12)))
                let fajr = try #require(solarManager.getFajrDate(for: noon, method: snap.method, calendar: cal))
                let sunrise = try #require(solarManager.getSunriseDate(for: noon, calendar: cal))
                let dhuhr = try #require(solarManager.getDhuhrDate(for: noon, calendar: cal))
                let asr = try #require(solarManager.getAsrDate(for: noon, school: "standard", calendar: cal))
                let maghrib = try #require(solarManager.getMaghribDate(for: noon, calendar: cal))
                let isha = try #require(solarManager.getIshaDate(for: noon, method: snap.method, calendar: cal))

                #expect(abs(fajr.timeIntervalSince1970 - snap.fajr) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Fajr geändert")
                #expect(abs(sunrise.timeIntervalSince1970 - snap.sunrise) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Sunrise geändert")
                #expect(abs(dhuhr.timeIntervalSince1970 - snap.dhuhr) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Dhuhr geändert")
                #expect(abs(asr.timeIntervalSince1970 - snap.asr) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Asr geändert")
                #expect(abs(maghrib.timeIntervalSince1970 - snap.maghrib) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Maghrib geändert")
                #expect(abs(isha.timeIntervalSince1970 - snap.isha) < 0.001, "\(snap.city) \(snap.year)-\(snap.month)-\(snap.day) Isha geändert")
            }
        }
    }

    @Test @MainActor
    func testJakartaIslamicDayTransitionNightStatusAndNotificationSchedule() throws {
        let jakartaTZ = try #require(TimeZone(identifier: "Asia/Jakarta"))
        let solarManager = LocationAndSolarManager.shared
        let savedHasPermission = solarManager.hasLocationPermission
        defer { solarManager.hasLocationPermission = savedHasPermission }
        solarManager.hasLocationPermission = true

        try withIsolatedSolarEnvironment(
            latitude: -6.2088,
            longitude: 106.8456,
            method: .indonesia,
            timeZone: jakartaTZ
        ) { cal in
            let jakartaLoc = CLLocation(latitude: -6.2088, longitude: 106.8456)
            let dateFmt = DateFormatter()
            dateFmt.dateFormat = "yyyy-MM-dd"
            dateFmt.timeZone = jakartaTZ

            // 1. Islamischer Tageswechsel ab Maghrib & Tag/Nacht-Erkennung für Jakarta am 21.06.2026 (Maghrib ~17:47 WIB)
            let preFajr = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 4, minute: 0)))
            let midday = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 12, minute: 0)))
            let maghrib = try #require(solarManager.getMaghribDate(for: midday, calendar: cal))
            let beforeMaghrib = maghrib.addingTimeInterval(-60)
            let atMaghrib = maghrib
            let afterMaghrib = maghrib.addingTimeInterval(60)

            let expectedJune21 = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 0, minute: 0)))
            let expectedJune22 = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: 22, hour: 0, minute: 0)))

            #expect(LocationAndSolarManager.getTrackingDateStatic(for: preFajr, location: jakartaLoc, calendar: cal) == expectedJune21)
            #expect(LocationAndSolarManager.getTrackingDateStatic(for: midday, location: jakartaLoc, calendar: cal) == expectedJune21)
            #expect(LocationAndSolarManager.getTrackingDateStatic(for: beforeMaghrib, location: jakartaLoc, calendar: cal) == expectedJune21)
            #expect(LocationAndSolarManager.getTrackingDateStatic(for: atMaghrib, location: jakartaLoc, calendar: cal) == expectedJune22)
            #expect(LocationAndSolarManager.getTrackingDateStatic(for: afterMaghrib, location: jakartaLoc, calendar: cal) == expectedJune22)

            #expect(dateFmt.string(from: solarManager.getTrackingDate(for: beforeMaghrib, calendar: cal)) == "2026-06-21")
            #expect(dateFmt.string(from: solarManager.getTrackingDate(for: afterMaghrib, calendar: cal)) == "2026-06-22")

            // Vor dem Fix war `now < fajrToday` um 12:00 Uhr mittags true, weil `fajrToday` auf dem Folgetag lag!
            #expect(solarManager.calculateIsNightTime(now: preFajr, calendar: cal) == true, "04:00 WIB vor Fajr muss Nacht sein")
            #expect(solarManager.calculateIsNightTime(now: midday, calendar: cal) == false, "12:00 WIB mittags darf in Jakarta nicht als Nacht gelten")
            #expect(solarManager.calculateIsNightTime(now: beforeMaghrib, calendar: cal) == false, "1 Minute vor Maghrib muss Tag sein")
            #expect(solarManager.calculateIsNightTime(now: afterMaghrib, calendar: cal) == true, "Nach Maghrib muss Nacht zum Folgetag sein")

            // 2. Prüfung der 4-Tage-Planungslogik wie in PrayerNotificationManager (dayOffset 0..<4 ab 04:00 WIB)
            for dayOffset in 0..<4 {
                let targetDate = try #require(cal.date(byAdding: .day, value: dayOffset, to: preFajr))
                let expectedDayComps = cal.dateComponents([.year, .month, .day], from: targetDate)

                let fajrDate = try #require(solarManager.getFajrDate(for: targetDate, method: .indonesia, calendar: cal))
                let dhuhrDate = try #require(solarManager.getDhuhrDate(for: targetDate, calendar: cal))
                let asrDate = try #require(solarManager.getAsrDate(for: targetDate, school: "standard", calendar: cal))
                let maghribDate = try #require(solarManager.getMaghribDate(for: targetDate, calendar: cal))
                let ishaDate = try #require(solarManager.getIshaDate(for: targetDate, method: .indonesia, calendar: cal))

                let scheduledPrayers: [(PrayerNotificationManager.PrayerType, Date, ClosedRange<Int>)] = [
                    (.fajr, fajrDate, 4...5),
                    (.dhuhr, dhuhrDate, 11...12),
                    (.asr, asrDate, 14...16),
                    (.maghrib, maghribDate, 17...18),
                    (.isha, ishaDate, 18...20),
                ]

                for (prayer, prayerDate, expectedHourRange) in scheduledPrayers {
                    #expect(prayerDate > preFajr, "Jakarta Tag +\(dayOffset) \(prayer.rawValue) muss nach 04:00 WIB in der Zukunft liegen")
                    let triggerComps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: prayerDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComps, repeats: false)
                    #expect(trigger.dateComponents.year == expectedDayComps.year)
                    #expect(trigger.dateComponents.month == expectedDayComps.month)
                    #expect(trigger.dateComponents.day == expectedDayComps.day, "Jakarta \(prayer.rawValue) Notification fällt auf falschen Kalendertag")
                    let hour = try #require(trigger.dateComponents.hour)
                    #expect(expectedHourRange.contains(hour), "Jakarta \(prayer.rawValue) Stunde \(hour) außerhalb \(expectedHourRange)")
                }

                // 5-Minuten-Maghrib-Tageswechsel-Warnung & 10-Minuten-Vorab-Erinnerung
                let fiveMinWarning = maghribDate.addingTimeInterval(-5 * 60)
                let warningComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fiveMinWarning)
                #expect(warningComps.day == expectedDayComps.day)
                #expect(warningComps.hour == 17)
            }
        }
    }
}
