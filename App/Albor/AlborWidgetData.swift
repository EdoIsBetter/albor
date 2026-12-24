// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWidgetData.swift
//  Albor
//
//  What the new tab widgets and the toolbar glances read (docs/albor/widgets-plan.md):
//   - weather from Open-Meteo for a typed city or, when switched on, where the Mac is
//     (AlborLocation; no key, nothing but the city or a rounded position leaves the Mac);
//   - today's events and reminders through EventKit, asked for only when you turn on a widget
//     that needs them, never at launch;
//   - a countdown to a date you set;
//   - continue reading: pages from today's history that aren't open.
//

import AppKit
import EventKit
import NookWeb
import SwiftUI

// MARK: - Settings

enum AlborWidgetKeys {
    static let enabled = "albor.widgets.enabled"
    static let layout = "albor.widgets.layout"            // quiet, columns, lock (AlborNewTabLayout)
    static let order = "albor.widgets.order"              // widget ids, comma-separated: the order they take places in
    static let card = "albor.widgets.card"                // glass, albor, none
    static let weather = "albor.widgets.weather"
    static let weatherSize = "albor.widgets.weatherSize"  // small, medium, large
    static let city = "albor.widgets.city"
    static let useLocation = "albor.widgets.useLocation"  // the weather follows the Mac, the city is kept
    static let today = "albor.widgets.today"
    static let todaySize = "albor.widgets.todaySize"      // medium (up next), large (today)
    static let clock = "albor.widgets.clock"
    static let clockStyle = "albor.widgets.clockStyle"    // A, C
    static let digital = "albor.widgets.digital"
    static let digitalStyle = "albor.widgets.digitalStyle" // A, B, C
    static let focus = "albor.widgets.focus"
    static let focusStyle = AlborFocusKeys.style          // A, B, C
    static let countdown = "albor.widgets.countdown"
    static let countdownTitle = "albor.widgets.countdownTitle"
    static let countdownDate = "albor.widgets.countdownDate"   // seconds since 1970
    static let reading = "albor.widgets.reading"
    // While browsing (Customize › While browsing)
    static let chipMeeting = "albor.glance.meeting"
    static let chipRain = "albor.glance.rain"
    static let chipCountdown = "albor.glance.countdown"
    static let readingInSearch = "albor.glance.readingInSearch"

    static func register() {
        UserDefaults.standard.register(defaults: [
            enabled: true, layout: "quiet", card: "glass",
            weather: true, weatherSize: "medium", city: "",
            today: false, todaySize: "medium",
            clock: true, clockStyle: "A",
            digital: false, digitalStyle: "A",
            focus: true,
            countdown: false, countdownTitle: "Holiday",
            countdownDate: Calendar.current.date(byAdding: .day, value: 14, to: Date())!.timeIntervalSince1970,
            reading: false,
            chipMeeting: true, chipRain: true, chipCountdown: true, readingInSearch: true,
        ])
    }
}

// MARK: - Weather

enum AlborWeatherKind: String {
    case sun, moon, partly, nightcloud, cloudy, rain, storm, snow, fog

    /// WMO weather codes, as Open-Meteo gives them.
    init(code: Int, isDay: Bool) {
        switch code {
        case 0, 1: self = isDay ? .sun : .moon
        case 2: self = isDay ? .partly : .nightcloud
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51...67, 80...82: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        default: self = .cloudy
        }
    }

    var name: String {
        switch self {
        case .sun: "Clear"
        case .moon: "Clear night"
        case .partly: "Partly cloudy"
        case .nightcloud: "Cloudy night"
        case .cloudy: "Cloudy"
        case .rain: "Rain"
        case .storm: "Storm"
        case .snow: "Snow"
        case .fog: "Fog"
        }
    }
}

struct AlborWeatherDay: Identifiable {
    let id: Int
    let date: Date
    let kind: AlborWeatherKind
    let high: Int
    let low: Int
    let rain: Int   // chance, %
}

struct AlborWeatherNow {
    var city: String
    var kind: AlborWeatherKind
    var temp: Int
    var feels: Int
    var humidity: Int
    var wind: Int
    var rainNow: Int
    var sunrise: Date?
    var sunset: Date?
    var days: [AlborWeatherDay]
    /// When rain is expected to start within the hour (nil if it's raining or dry).
    var rainStarts: Date?
}

@MainActor @Observable
final class AlborWeather {
    static let shared = AlborWeather()
    private(set) var now: AlborWeatherNow?
    private(set) var problem: String?
    /// What the last fetch was for: a city, or `here`.
    private var lastPlace = ""
    private static let here = "\u{1}here"
    private var lastFetch = Date.distantPast
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            MainActor.assumeIsolated { AlborWeather.shared.refresh(force: true) }
        }
    }

    var city: String { UserDefaults.standard.string(forKey: AlborWidgetKeys.city)?.trimmingCharacters(in: .whitespaces) ?? "" }

    var usesLocation: Bool { UserDefaults.standard.bool(forKey: AlborWidgetKeys.useLocation) }

    /// False until a city is typed or "Use my location" is on.
    var hasPlace: Bool { usesLocation || !city.isEmpty }

    /// Fetches at most every 15 minutes, or at once when the place changed.
    func refresh(force: Bool = false) {
        guard hasPlace else { now = nil; problem = nil; lastPlace = ""; return }
        let place = usesLocation ? Self.here : city
        guard force || place != lastPlace || Date().timeIntervalSince(lastFetch) > 15 * 60 else { return }
        if place != lastPlace { problem = nil }
        lastPlace = place
        lastFetch = Date()
        Task { await load(place) }
    }

    private func find(_ city: String) async throws -> AlborLocation.Place? {
        var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        geo.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1")]
        let (data, _) = try await URLSession.shared.data(from: geo.url!)
        return try JSONDecoder().decode(Geo.self, from: data).results?.first
            .map { AlborLocation.Place(name: $0.name, latitude: $0.latitude, longitude: $0.longitude) }
    }

    private func load(_ wanted: String) async {
        do {
            let place = wanted == Self.here ? try await AlborLocation.shared.place() : try await find(wanted)
            guard wanted == lastPlace else { return }   // changed meanwhile: that fetch owns the widget
            guard let place else { problem = "Couldn't find \(wanted)"; now = nil; return }

            var f = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            f.queryItems = [
                .init(name: "latitude", value: String(place.latitude)),
                .init(name: "longitude", value: String(place.longitude)),
                .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,wind_speed_10m,precipitation"),
                .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
                .init(name: "minutely_15", value: "precipitation"),
                .init(name: "forecast_minutely_15", value: "8"),
                .init(name: "timezone", value: "auto"),
                .init(name: "timeformat", value: "unixtime"),
                .init(name: "forecast_days", value: "7"),
            ]
            let (fData, _) = try await URLSession.shared.data(from: f.url!)
            let r = try JSONDecoder().decode(Forecast.self, from: fData)
            guard wanted == lastPlace else { return }
            let isDay = r.current.is_day == 1
            let days = r.daily.time.indices.map { i in
                AlborWeatherDay(id: i, date: Date(timeIntervalSince1970: r.daily.time[i]),
                                kind: AlborWeatherKind(code: r.daily.weather_code[i] ?? 3, isDay: true),
                                high: Int((r.daily.temperature_2m_max[i] ?? 0).rounded()),
                                low: Int((r.daily.temperature_2m_min[i] ?? 0).rounded()),
                                rain: r.daily.precipitation_probability_max[i] ?? 0)
            }
            var starts: Date?
            if (r.current.precipitation ?? 0) < 0.1, let m = r.minutely_15 {
                for (i, t) in m.time.enumerated() where t > Date().timeIntervalSince1970 && t < Date().timeIntervalSince1970 + 3600 {
                    if (m.precipitation[i] ?? 0) >= 0.2 { starts = Date(timeIntervalSince1970: t); break }
                }
            }
            now = AlborWeatherNow(
                city: place.name,
                kind: AlborWeatherKind(code: r.current.weather_code, isDay: isDay),
                temp: Int(r.current.temperature_2m.rounded()),
                feels: Int(r.current.apparent_temperature.rounded()),
                humidity: r.current.relative_humidity_2m,
                wind: Int(r.current.wind_speed_10m.rounded()),
                rainNow: days.first?.rain ?? 0,
                sunrise: r.daily.sunrise.first.map { Date(timeIntervalSince1970: $0) },
                sunset: r.daily.sunset.first.map { Date(timeIntervalSince1970: $0) },
                days: days, rainStarts: starts)
            problem = nil
        } catch {
            guard wanted == lastPlace else { return }
            switch error as? AlborLocation.Problem {
            case .refused: problem = "Location is off for Albor"; now = nil
            case .notAsked: problem = "Waiting for your OK to use your location"; now = nil
            case .unavailable: problem = "Couldn't find where you are"
            case nil: problem = "Weather isn't available right now"
            }
        }
    }

    private struct Geo: Decodable {
        struct Place: Decodable { let name: String; let latitude: Double; let longitude: Double }
        let results: [Place]?
    }

    private struct Forecast: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let is_day: Int
            let relative_humidity_2m: Int
            let wind_speed_10m: Double
            let precipitation: Double?
        }
        struct Daily: Decodable {
            let time: [Double]
            let weather_code: [Int?]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Int?]
            let sunrise: [Double]
            let sunset: [Double]
        }
        struct Minutely: Decodable {
            let time: [Double]
            let precipitation: [Double?]
        }
        let current: Current
        let daily: Daily
        let minutely_15: Minutely?
    }
}

// MARK: - Calendar and reminders

struct AlborAgendaEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendar: String
    let color: Color
    let joinURL: URL?
}

struct AlborAgendaReminder: Identifiable {
    let id: String
    let title: String
    let due: Date?
}

@MainActor @Observable
final class AlborAgenda {
    static let shared = AlborAgenda()
    private let store = EKEventStore()
    private(set) var events: [AlborAgendaEvent] = []
    private(set) var reminders: [AlborAgendaReminder] = []
    private(set) var weekWithEvents: Set<Int> = []   // day offsets 0...6 from the week's Sunday that have events
    private var observer: NSObjectProtocol?
    private var timer: Timer?

    var eventsAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var remindersAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    var eventsUndecided: Bool { EKEventStore.authorizationStatus(for: .event) == .notDetermined }

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { AlborAgenda.shared.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { AlborAgenda.shared.reload() }
        }
        reload()
    }

    /// Asks once for Calendar, then Reminders, from a button the user pressed.
    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            _ = try? await store.requestFullAccessToReminders()
            reload()
        }
    }

    func reload() {
        let cal = Calendar.current
        let now = Date()
        if eventsAllowed {
            let startOfDay = cal.startOfDay(for: now)
            let end = cal.date(byAdding: .day, value: 1, to: startOfDay)!
            let pred = store.predicateForEvents(withStart: startOfDay, end: end, calendars: nil)
            events = store.events(matching: pred)
                .filter { $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
                .map { e in
                    AlborAgendaEvent(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Event",
                                     start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                                     calendar: e.calendar?.title ?? "",
                                     color: e.calendar.map { Color(nsColor: $0.color) } ?? AlborWidgetStyle.blue,
                                     joinURL: Self.joinURL(e))
                }
            let week = cal.dateInterval(of: .weekOfYear, for: now)!
            let weekEvents = store.events(matching: store.predicateForEvents(withStart: week.start, end: week.end, calendars: nil))
            weekWithEvents = Set(weekEvents.map { cal.dateComponents([.day], from: week.start, to: $0.startDate).day ?? 0 })
        } else {
            events = []
            weekWithEvents = []
        }
        if remindersAllowed {
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
            let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
            store.fetchReminders(matching: pred) { found in
                let list = (found ?? []).map { r in
                    AlborAgendaReminder(id: r.calendarItemIdentifier, title: r.title ?? "Reminder",
                                        due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { AlborAgenda.shared.reminders = list } }
            }
        } else {
            reminders = []
        }
    }

    func complete(_ reminder: AlborAgendaReminder) {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        reminders.removeAll { $0.id == reminder.id }
    }

    /// The next timed event that starts within 15 minutes or began less than 10 minutes ago.
    var upcoming: AlborAgendaEvent? {
        let now = Date()
        return events.first { !$0.isAllDay && $0.start.timeIntervalSince(now) < 15 * 60 && now.timeIntervalSince($0.start) < 10 * 60 }
    }

    /// A video call link from the event's URL, location or notes.
    private static func joinURL(_ e: EKEvent) -> URL? {
        if let url = e.url, isCall(url) { return url }
        let text = [e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let url = match.url, isCall(url) { return url }
        }
        return nil
    }

    private static func isCall(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "facetime.apple.com"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

// MARK: - Countdown

enum AlborCountdown {
    static var title: String {
        let t = UserDefaults.standard.string(forKey: AlborWidgetKeys.countdownTitle)?.trimmingCharacters(in: .whitespaces) ?? ""
        return t.isEmpty ? "Countdown" : t
    }
    static var date: Date { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: AlborWidgetKeys.countdownDate)) }
    static var daysLeft: Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
    }
}

// MARK: - Continue reading

struct AlborReadingItem: Identifiable {
    let id: UUID
    let url: URL
    let title: String
    let visited: Date
}

@MainActor @Observable
final class AlborReading {
    static let shared = AlborReading()
    private(set) var items: [AlborReadingItem] = []

    /// Today's pages that aren't open in any tab, newest first, one per site.
    func refresh(history: HistoryManager, openURLs: Set<String>) {
        Task {
            let found = await history.getHistory(days: 1, offset: 0, limit: 60).entries
            var hosts = Set<String>()
            var list: [AlborReadingItem] = []
            for e in found.sorted(by: { $0.lastVisited > $1.lastVisited }) {
                guard let scheme = e.url.scheme, scheme.hasPrefix("http"), let host = e.url.host,
                      !openURLs.contains(e.url.absoluteString), !hosts.contains(host),
                      !e.title.isEmpty, e.url.path.count > 1 else { continue }
                hosts.insert(host)
                list.append(AlborReadingItem(id: e.id, url: e.url, title: e.title, visited: e.lastVisited))
                if list.count == 3 { break }
            }
            items = list
        }
    }
}
