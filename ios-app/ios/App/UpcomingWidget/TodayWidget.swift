// Hardin Trips — Today home-screen widget.
//
// The current trip day at a glance: the city and weather, then what's still
// ahead today, with the next activity highlighted. Large puts the weather
// in a table (today and the next 3 days) and adds today's flights, drive
// times and tomorrow's plans. Reads the Worker's
// /widget-data (the same feed widget.js uses). Between trips it shows a
// countdown to the next one instead.
//
// Like UpcomingWidget, this is compiled into the build: a change here ships
// with the next TestFlight upload, not with the website.

import WidgetKit
import SwiftUI

private let todayEndpoint = "https://hardin-trips-ai.erikchardin.workers.dev/widget-data"

// An activity stays on the widget this long after it starts
private let activityGrace: TimeInterval = 30 * 60

// ── Data ─────────────────────────────────────────────────────────────────────

struct TodayTrip: Decodable, Hashable {
    let name: String?
    let emoji: String?
    let status: String?
    let daysUntil: Int?
    var id: String? = nil   // for the links a tap opens
}

// A drive activity's time: from the app's saved drive times, or the push
// cron's live traffic estimate (then also when to leave)
struct DriveInfo: Decodable, Hashable {
    let mins: Int?
    let leaveBy: String?
    let live: Bool?
    var leaveAt: Double? = nil   // when to leave, ms since 1970

    var leaveDate: Date? { leaveAt.map { Date(timeIntervalSince1970: $0 / 1000) } }

    // "2:47pm" while it's time to think about leaving: from an hour before
    // until 15 minutes after. Without leaveAt (an older Worker), whenever sent.
    func relevantLeaveBy(at now: Date) -> String? {
        guard let leave = leaveBy else { return nil }
        guard let at = leaveDate else { return leave }
        return now >= at.addingTimeInterval(-leaveLead) && now <= at.addingTimeInterval(leaveGrace) ? leave : nil
    }
}

private let leaveLead: TimeInterval = 60 * 60
private let leaveGrace: TimeInterval = 15 * 60

struct TodayActivity: Decodable, Hashable {
    let time: String?
    let timeSort: String?   // "HH:mm", or "" when untimed
    let emoji: String?
    let text: String?
    var booking: String? = nil   // booking status emoji: 📆 💲 🗓️ 🚫 🚶🏼
    var drive: DriveInfo? = nil
    var driving: Bool? = nil     // a drive in the itinerary, whether or not its time is known

    // "Darling Wines tasting 💲": the name with its booking status after it,
    // joined by a no-break space so a wrapped name never leaves the status
    // alone on a line of its own
    var name: String {
        [text ?? "", booking ?? ""].filter { !$0.isEmpty }.joined(separator: "\u{00A0}")
    }

    // Start time on the given day, or nil when the activity has no time
    func start(on day: Date) -> Date? {
        guard let parts = timeSort?.split(separator: ":"), parts.count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: day)
    }
}

struct DayWeather: Decodable, Hashable {
    let text: String?   // "🌤️ Partly cloudy"
    let hi: Int?
    let lo: Int?
    var summary: String? = nil   // "Showers this morning, storms this afternoon"
    var rain: Int? = nil         // chance of rain, %, when 20+
    var sunset: String? = nil    // "7:28pm"
    var sun: [SunEvent]? = nil   // today's sunrise and sunset, tomorrow's sunrise
    var forecast: [NextWeatherDay]? = nil   // the next 3 days, each at its own city
    var city: String? = nil   // where today's weather is for

    // Just the icon, which is the first word
    var icon: String { (text ?? "").split(separator: " ").first.map(String.init) ?? "" }

    // "🌤️ 64°/51°"
    var short: String {
        guard let hi = hi, let lo = lo else { return icon }
        return icon + " \(hi)°/\(lo)°"
    }

    // Whichever comes next: "🌅 Sunset 6:43pm", or after it "🌄 Sunrise 7:02am"
    func sunText(at date: Date) -> String? {
        if let next = (sun ?? []).first(where: { $0.date.map { $0 > date } ?? false }), let label = next.label {
            return next.rise == true ? "🌄 Sunrise " + label : "🌅 Sunset " + label
        }
        return sun == nil ? sunset.map { "🌅 Sunset " + $0 } : nil
    }

    // "☔ 100% · 🌅 Sunset 6:43pm", or nil when neither is known
    func details(at date: Date) -> String? {
        let parts = [rain.map { "☔ \($0)%" }, sunText(at: date)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct SunEvent: Decodable, Hashable {
    let at: Double?      // epoch ms
    let label: String?   // "6:43pm", the place's local time
    let rise: Bool?

    var date: Date? { at.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

// "BA286 · SFO → LHR · 5:10pm" / "Delayed 30 min · Gate A12"
struct TodayFlight: Decodable, Hashable {
    let line: String?
    let detail: String?
    let alert: Bool?
}

// A day's flights joined into journeys (worker: widgetJourneys): one traveler's
// connecting flights together, with the layover between them
//   Erik · MAD → DUB → CLE / 10:40am – 7:15pm · 1 stop · On time
//     EI593 MAD → DUB · 10:40am – 12:20pm · Gate S
//     3h 35m layover in DUB
//     EI87 DUB → CLE · 3:55pm – 7:15pm
struct JourneyLeg: Decodable, Hashable {
    let num: String?
    let text: String?
    let alert: Bool?
    let layover: String?
}

struct TodayJourney: Decodable, Hashable {
    let who: String?
    let route: String?
    let summary: String?
    let alert: Bool?
    let legs: [JourneyLeg]?
    // A one-flight journey also carries the usual flight row
    let line: String?
    let detail: String?
    // Its place in the day's timeline: local departure "HH:mm", and -1 when it
    // left the day before. nil from an older Worker: then it goes first.
    var depSort: String? = nil
    var depDay: Int? = nil

    var isConnection: Bool { (legs?.count ?? 0) > 1 }

    // Minutes into the day it leaves, for ordering among the day's plans;
    // nil puts it before them all
    var departs: Int? {
        if (depDay ?? 0) < 0 { return nil }
        guard let parts = depSort?.split(separator: ":"), parts.count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }
}

// One row of today's large timeline: a plan, or a flight (a journey) placed
// by when it leaves among them
private enum DayItem: Hashable {
    case act(Int)
    case trip(Int)

    var isTrip: Bool { if case .trip = self { return true } else { return false } }
}

// The trip ahead, for the large widget between trips (worker: widgetNextTrip)
struct NextWeatherDay: Decodable, Hashable {
    let label: String?   // "WED 7"
    let icon: String?
    let hi: Int?
    let lo: Int?
    var city: String? = nil   // where the trip is that day
}

// One stop of a longer multi-city trip: "LISBON / Nov 6–8 / 🌦️ / 68° 54° / rain Sun".
// hi/lo are nil until the stop is within the forecast; forecastFrom says when.
struct CityWeather: Decodable, Hashable {
    let city: String?
    let dates: String?
    let icon: String?
    let hi: Int?
    let lo: Int?
    let note: String?
    let forecastFrom: String?
}

struct NextFlight: Decodable, Hashable {
    let name: String?     // who's on it, when the trip says
    let num: String?
    let route: String?    // "DEN → PVR"
    let time: String?     // departure, local
    let arrives: String?
    let status: String?   // "On time", "Delayed 25 min", "Canceled", "Scheduled"
    let gate: String?     // "Gate B31 · T2"
    let alert: Bool?
    let ok: Bool?
}

struct NextTripInfo: Decodable, Hashable {
    let datesLabel: String?   // "Wed Oct 7 – Sat Oct 17 · 10 nights"
    let weather: [NextWeatherDay]?
    let cities: [CityWeather]?   // a longer multi-city trip: one tile per stop
    let forecastFrom: String? // "Oct 14", when the trip is beyond the forecast
    let hotel: String?
    let checkIn: String?
    let flights: [NextFlight]?
    var firstDay: NextFirstDay? = nil    // nil from a Worker that predates it
    var secondDay: NextFirstDay? = nil   // shown under the first where there's room
}

// One of the trip's first two days, for under the flights: "WED DEC 9 · KOHALA
// COAST" and its plans (the first day's less the flights already shown above)
struct NextFirstDay: Decodable, Hashable {
    let date: String?     // "Wed Dec 9"
    let city: String?
    let dayId: String?
    let activities: [TodayActivity]?
}

private struct TodayDay: Decodable {
    let city: String?
    let description: String?
    let activities: [TodayActivity]?
    let weather: DayWeather?
    let hotel: String?
    let flights: [TodayFlight]?
    let journeys: [TodayJourney]?   // nil from a Worker without journeys
    let dayId: String?

    var label: String? { (description?.isEmpty == false) ? description : city }
}

private struct TodayPayload: Decodable {
    let trip: TodayTrip?
    let today: TodayDay?
    let tomorrow: TodayDay?
    let next: NextTripInfo?
    let error: String?
}

struct TomorrowPreview: Hashable {
    let city: String?
    let activities: [TodayActivity]
    var dayId: String? = nil
    var flights: [TodayFlight] = []
    var journeys: [TodayJourney]? = nil
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let trip: TodayTrip?
    let city: String?
    let activities: [TodayActivity]?   // nil: no trip day today
    var weather: DayWeather? = nil
    var hotel: String? = nil
    var flights: [TodayFlight] = []
    var journeys: [TodayJourney]? = nil   // when the Worker sends them, shown instead of flights
    var tomorrow: TomorrowPreview? = nil
    var next: NextTripInfo? = nil
    var dayId: String? = nil
    let failed: Bool
    var stale = false   // today's last good plan, shown when a refresh failed

    // What's still ahead at this entry's time. A timed activity drops off a
    // while after it starts; an untimed one ("Check in") once a timed activity
    // after it in the itinerary has dropped off.
    var remaining: [TodayActivity] {
        let acts = activities ?? []
        let gone: (TodayActivity) -> Bool = { a in
            guard let start = a.start(on: date) else { return false }
            return start.addingTimeInterval(activityGrace) <= date
        }
        return acts.indices.filter { i in
            if acts[i].start(on: date) != nil { return !gone(acts[i]) }
            return !acts[(i + 1)...].contains(where: gone)
        }.map { acts[$0] }
    }

    // The next activity yet to start, for the "in 25 min" highlight
    var nextUp: TodayActivity? {
        remaining.first { ($0.start(on: date) ?? .distantPast) > date }
    }

    func at(_ date: Date) -> TodayEntry {
        TodayEntry(date: date, trip: trip, city: city, activities: activities,
                   weather: weather, hotel: hotel, flights: flights, journeys: journeys, tomorrow: tomorrow, next: next,
                   dayId: dayId, failed: failed, stale: stale)
    }

    // What a tap opens: hardintrips://open?trip=…&day=…, the trip at that day
    // in the app. A drive's row adds its text and time (&maps=1), and the app
    // also offers its directions (SceneDelegate.swift, handleWidgetLink).
    func link(day: String?, for activity: TodayActivity? = nil) -> URL? {
        guard let tripId = trip?.id else { return nil }
        var items = [("trip", tripId)]
        if let day = day { items.append(("day", day)) }
        if let a = activity, a.driving == true {
            items += [("text", a.text ?? ""), ("time", a.time ?? ""), ("maps", "1")]
        }
        return Self.openURL(items)
    }

    // A tap on a 🍷 row's emoji: the trip at that day with the activity's Wine
    // sheet open (&wine=1). The app opens the sheet for admins only.
    func wineLink(day: String?, for a: TodayActivity) -> URL? {
        guard let tripId = trip?.id, let day = day, (a.emoji ?? "").hasPrefix("🍷") else { return nil }
        return Self.openURL([("trip", tripId), ("day", day), ("text", a.text ?? ""), ("time", a.time ?? ""), ("wine", "1")])
    }

    private static func openURL(_ items: [(String, String)]) -> URL? {
        // Everything but unreserved ASCII encoded, so a name's "&" or "+" survives
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let query = items.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")
        }.joined(separator: "&")
        return URL(string: "hardintrips://open?" + query)
    }

    static let sample = TodayEntry(
        date: Date(),
        trip: TodayTrip(name: "London", emoji: "🇬🇧", status: "active", daysUntil: 0),
        city: "London",
        activities: [
            TodayActivity(time: "", timeSort: "", emoji: "🏨", text: "Check in at The Hoxton"),
            TodayActivity(time: "11am", timeSort: "", emoji: "☕", text: "Brunch at Dishoom King's Cross"),
            TodayActivity(time: "1pm", timeSort: "", emoji: "🏛️", text: "Explore the British Museum"),
            TodayActivity(time: "4pm", timeSort: "", emoji: "🍸", text: "Drinks at the Museum Tavern"),
            TodayActivity(time: "7:30pm", timeSort: "", emoji: "🚗", text: "Dinner in Windsor",
                          drive: DriveInfo(mins: 55, leaveBy: "6:25pm", live: true)),
        ],
        weather: DayWeather(text: "🌤️ Partly cloudy", hi: 64, lo: 51,
                            summary: "Showers this afternoon", rain: 40, sunset: "7:12pm",
                            sun: [SunEvent(at: Date().addingTimeInterval(8 * 3600).timeIntervalSince1970 * 1000,
                                           label: "7:12pm", rise: false)],
                            forecast: [NextWeatherDay(label: "THU 8", icon: "🌧️", hi: 61, lo: 50, city: "Paris"),
                                       NextWeatherDay(label: "FRI 9", icon: "🌤️", hi: 66, lo: 52, city: "Paris"),
                                       NextWeatherDay(label: "SAT 10", icon: "☀️", hi: 70, lo: 54, city: "Paris")],
                            city: "London"),
        hotel: "The Hoxton, Holborn",
        flights: [],
        tomorrow: TomorrowPreview(city: "Paris", activities: [
            TodayActivity(time: "9am", timeSort: "", emoji: "🚄", text: "Eurostar to Paris"),
            TodayActivity(time: "1pm", timeSort: "", emoji: "🖼️", text: "The Louvre"),
        ]),
        failed: false
    )
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        // The widget gallery preview shouldn't wait on the network
        if context.isPreview { completion(.sample); return }
        fetch(completion: completion)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        fetch { entry in
            let now = Date()
            // An entry now, then one as each activity starts (the highlight moves
            // on) and as each drops off, so the list keeps up through the day
            // without waiting on a refresh
            let starts = (entry.activities ?? []).compactMap { $0.start(on: now) }
            // and at sunrise and sunset, when the weather's sun time switches
            let sun = (entry.weather?.sun ?? []).compactMap { $0.date }
            // and as each "leave by" comes into view and drops off
            let leaves = (entry.activities ?? []).compactMap { $0.drive?.leaveDate }
                .flatMap { [$0.addingTimeInterval(-leaveLead), $0.addingTimeInterval(leaveGrace)] }
            let changes = (starts + starts.map { $0.addingTimeInterval(activityGrace) } + sun + leaves).filter { $0 > now }
            let entries = [entry] + Set(changes).sorted().map { entry.at($0) }

            // Refetch every 30 minutes on a trip day (drive times and flights
            // change), hourly otherwise, sooner after a failure, and just after
            // midnight for the new day. iOS treats this as a request, not a promise.
            // (also the day before a trip, when flight status and gates change)
            let soon = (entry.trip?.daysUntil ?? 99) <= 1
            let minutes = entry.failed || entry.stale ? 15 : (entry.activities != nil || soon ? 30 : 60)
            let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86400 + 60)
            let next = min(now.addingTimeInterval(TimeInterval(minutes * 60)), midnight)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }

    private static let cacheKey = "todayPayload", cacheDateKey = "todayPayloadDate"

    private func fetch(completion: @escaping (TodayEntry) -> Void) {
        // The phone's date, not the Worker's (UTC is already tomorrow on a US evening)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        var components = URLComponents(string: todayEndpoint)!
        components.queryItems = [URLQueryItem(name: "date", value: today)]

        var request = URLRequest(url: components.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        load(request, retries: 1) { fresh in
            let defaults = UserDefaults.standard
            if let fresh = fresh {
                defaults.set(fresh.data, forKey: Self.cacheKey)
                defaults.set(today, forKey: Self.cacheDateKey)
                completion(Self.entry(from: fresh.payload, stale: false))
                return
            }
            // A refresh often fails while the phone's network is waking up. Rather
            // than blank the widget until iOS next lets it refresh (often well past
            // the 15 minutes it asks for), keep today's last good plan on screen
            if defaults.string(forKey: Self.cacheDateKey) == today,
               let data = defaults.data(forKey: Self.cacheKey),
               let payload = Self.decode(data) {
                completion(Self.entry(from: payload, stale: true))
                return
            }
            completion(TodayEntry(date: Date(), trip: nil, city: nil, activities: nil, failed: true))
        }
    }

    // The Worker's answer, tried again once a few seconds after a failure
    private func load(_ request: URLRequest, retries: Int, completion: @escaping ((data: Data, payload: TodayPayload)?) -> Void) {
        URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data = data, let payload = Self.decode(data) {
                completion((data: data, payload: payload))
            } else if retries > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                    load(request, retries: retries - 1, completion: completion)
                }
            } else {
                completion(nil)
            }
        }.resume()
    }

    private static func decode(_ data: Data) -> TodayPayload? {
        guard let payload = try? JSONDecoder().decode(TodayPayload.self, from: data), payload.error == nil else { return nil }
        return payload
    }

    private static func entry(from payload: TodayPayload, stale: Bool) -> TodayEntry {
        let day = payload.today
        let tomorrow = payload.tomorrow.flatMap { t -> TomorrowPreview? in
            let acts = t.activities ?? [], flights = t.flights ?? []
            return acts.isEmpty && flights.isEmpty ? nil
                : TomorrowPreview(city: t.label, activities: acts, dayId: t.dayId, flights: flights, journeys: t.journeys)
        }
        return TodayEntry(date: Date(),
                          trip: payload.trip,
                          city: day?.label,
                          activities: day.map { $0.activities ?? [] },
                          weather: day?.weather,
                          hotel: day?.hotel,
                          flights: day?.flights ?? [],
                          journeys: day?.journeys,
                          tomorrow: tomorrow,
                          next: payload.next,
                          dayId: day?.dayId,
                          failed: false,
                          stale: stale)
    }
}

// ── Views ────────────────────────────────────────────────────────────────────

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        content
            .padding(.vertical, family == .systemLarge ? 14 : 10)
            .padding(.horizontal, family == .systemLarge ? 16 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(Palette.background, for: .widget)
            // A tap anywhere else (and on the small widget, any tap) opens today
            .widgetURL(entry.link(day: entry.dayId))
    }

    @ViewBuilder private var content: some View {
        if entry.failed {
            CenterMessage(text: "⚠️  Can't reach trips")
        } else if entry.activities == nil {
            // Not a trip day: count down to the next trip instead
            if let trip = entry.trip {
                if family == .systemLarge, let next = entry.next {
                    NextTripLarge(entry: entry, trip: trip, next: next)
                } else {
                    NextTripMessage(trip: trip)
                }
            } else {
                CenterMessage(text: "✈️  No upcoming trips")
            }
        } else if family == .systemLarge {
            largeDay
        } else {
            compactDay
        }
    }

    // Small and medium: the header, then the next few activities, one line each
    private var compactDay: some View {
        let remaining = entry.remaining
        let small = family == .systemSmall
        let limit = small ? 2 : 4
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                SectionLabel(text: header, extra: max(0, remaining.count - limit))
                if !small, let weather = entry.weather {
                    Spacer(minLength: 4)
                    WeatherText(weather: weather, size: 12)
                }
            }
            if remaining.isEmpty {
                DoneForToday()
            } else {
                ForEach(Array(remaining.prefix(limit)), id: \.self) { a in
                    ActivityRow(activity: a, size: small ? .small : .medium,
                                isNext: !small && a == entry.nextUp, now: entry.date,
                                wineURL: small ? nil : entry.wineLink(day: entry.dayId, for: a))
                        .tapOpens(small ? nil : entry.link(day: entry.dayId, for: a))
                }
            }
        }
    }

    // Large: the trip, a weather table (today and the next 3 days), then the
    // day as a timeline: plans already done in gray, the next one with an
    // orange dot and its countdown, then tomorrow under it, as full rows once
    // today is done. FitRows measures the rows and shows as many as fit:
    // today's plans still ahead first, then tomorrow's, then today's done
    // plans, newest first, with "+2 more" under any group that doesn't fit.
    private var largeDay: some View {
        let all = entry.activities ?? []
        let remaining = entry.remaining
        let done = all.filter { !remaining.contains($0) }
        // Journeys (connections together) when the Worker sends them, else
        // one row per flight
        let todayTrips = flightRows(journeys: entry.journeys, flights: entry.flights)
        let tomorrowFlights = flightRows(journeys: entry.tomorrow?.journeys, flights: entry.tomorrow?.flights ?? [])
        let tomorrowActs = entry.tomorrow?.activities ?? []
        let tomorrowCap = min(tomorrowActs.count, remaining.isEmpty ? 3 : 4)
        let tomorrowRank = remaining.count + 1
        let doneRank = tomorrowRank + tomorrowFlights.count + tomorrowCap
        // A light day (4 rows or fewer, flights included) has room to spare:
        // the timeline's text steps up a size and names wrap rather than
        // being cut short. FitRows still drops what doesn't fit.
        let roomy = todayTrips.count + all.count + tomorrowFlights.count + tomorrowCap <= 4
        let items = Self.dayItems(all, todayTrips)
        // The timeline's line starts and ends at the day's ends and either side of a flight
        let lineStarts = Set(items.indices.compactMap { n -> Int? in
            if case .act(let i) = items[n], n == 0 || items[n - 1].isTrip { return i }
            return nil
        })
        let lineEnds = Set(items.indices.compactMap { n -> Int? in
            if case .act(let i) = items[n], n == items.count - 1 || items[n + 1].isTrip { return i }
            return nil
        })
        return VStack(alignment: .leading, spacing: roomy ? 8 : 6) {
            if let trip = entry.trip {
                Text((trip.emoji ?? "✈️") + "  " + (trip.name ?? "Trip"))
                    .font(.system(size: roomy ? 19 : 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            if let weather = entry.weather { WeatherTable(weather: weather, now: entry.date, roomy: roomy) }
            SectionLabel(text: header, extra: 0, color: Palette.terracotta, size: roomy ? 11 : 9)
                .padding(.top, 2)
            FitRows(totals: [.today: remaining.count, .tomorrow: tomorrowFlights.count + tomorrowActs.count]) {
                // Plans and flights in time order: a red-eye tonight after
                // dinner, a morning flight first. Flights always show (rank 0);
                // a flight between plans breaks the timeline's line there.
                ForEach(items, id: \.self) { item in
                    switch item {
                    case .trip(let k):
                        JourneyRow(journey: todayTrips[k])
                            .padding(.vertical, 3)
                            .fit(rank: 0)
                    case .act(let i):
                        let a = all[i]
                        let first = lineStarts.contains(i), last = lineEnds.contains(i)
                        if let ahead = remaining.firstIndex(of: a) {
                            TimelineRow(activity: a, style: a == entry.nextUp ? .next : .ahead,
                                        first: first, last: last, now: entry.date, roomy: roomy,
                                        wineURL: entry.wineLink(day: entry.dayId, for: a))
                                .tapOpens(entry.link(day: entry.dayId, for: a))
                                .fit(rank: 1 + ahead, group: .today)
                        } else {
                            TimelineRow(activity: a, style: .done,
                                        first: first, last: last, now: entry.date, roomy: roomy,
                                        wineURL: entry.wineLink(day: entry.dayId, for: a))
                                .tapOpens(entry.link(day: entry.dayId, for: a))
                                .fit(rank: doneRank + (done.count - 1 - (done.firstIndex(of: a) ?? 0)))
                        }
                    }
                }
                moreRows(.today, upTo: remaining.count)
                // "Nothing else today" only when no flight is still to come after the plans
                if remaining.isEmpty, !((items.last?.isTrip ?? false) && !all.isEmpty) {
                    NothingElseRow(roomy: roomy)
                        .padding(.top, all.isEmpty ? 0 : 6)
                        .fit(rank: 0)
                }
                if tomorrowFlights.count + tomorrowCap > 0 {
                    // The divider and label go with tomorrow's first row: its
                    // flights, then its plans
                    Rectangle().fill(Palette.ink.opacity(0.1)).frame(height: 1)
                        .padding(.vertical, 6)
                        .fit(rank: tomorrowRank)
                    SectionLabel(text: tomorrowHeader, extra: 0, size: roomy ? 11 : 9)
                        .padding(.bottom, 2)
                        .fit(rank: tomorrowRank)
                    ForEach(Array(tomorrowFlights.enumerated()), id: \.offset) { i, flight in
                        JourneyRow(journey: flight)
                            .padding(.bottom, 4)
                            .tapOpens(entry.link(day: entry.tomorrow?.dayId))
                            .fit(rank: tomorrowRank + i, group: .tomorrow)
                    }
                    ForEach(Array(tomorrowActs.prefix(tomorrowCap).enumerated()), id: \.offset) { i, a in
                        TimelineRow(activity: a, style: remaining.isEmpty ? .ahead : .later,
                                    first: i == 0, last: i == tomorrowCap - 1, roomy: roomy,
                                    wineURL: entry.wineLink(day: entry.tomorrow?.dayId, for: a))
                            .tapOpens(entry.link(day: entry.tomorrow?.dayId, for: a))
                            .fit(rank: tomorrowRank + tomorrowFlights.count + i, group: .tomorrow)
                    }
                    moreRows(.tomorrow, upTo: tomorrowFlights.count + tomorrowActs.count)
                }
            }
            .clipped()
        }
    }

    // Today's plans with each flight placed before the first timed plan that
    // starts after it leaves (after them all when none does). A flight with
    // no time, or one that left yesterday, goes first.
    fileprivate static func dayItems(_ acts: [TodayActivity], _ trips: [TodayJourney]) -> [DayItem] {
        let startMin: (TodayActivity) -> Int? = { a in
            guard let p = a.timeSort?.split(separator: ":"), p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
            return h * 60 + m
        }
        var slot = [Int: [Int]]()   // activity index a flight goes before (acts.count: the end)
        for (k, j) in trips.enumerated() {
            let at = j.departs.map { d in acts.indices.first { (startMin(acts[$0]) ?? -1) > d } ?? acts.count } ?? 0
            slot[at, default: []].append(k)
        }
        var out: [DayItem] = []
        for i in 0...acts.count {
            out += (slot[i] ?? []).map { DayItem.trip($0) }
            if i < acts.count { out.append(.act(i)) }
        }
        return out
    }

    // What to draw for a day's flights: the Worker's journeys, or for an older
    // Worker each flight as a one-flight journey
    private func flightRows(journeys: [TodayJourney]?, flights: [TodayFlight]) -> [TodayJourney] {
        if let journeys = journeys { return journeys }
        return flights.map { TodayJourney(who: nil, route: nil, summary: nil, alert: $0.alert, legs: nil,
                                          line: $0.line, detail: $0.detail) }
    }

    // A "+N more" line for each N a group could leave out; FitRows shows the
    // one that matches
    @ViewBuilder private func moreRows(_ group: FitGroup, upTo total: Int) -> some View {
        ForEach(Array(stride(from: 1, through: total, by: 1)), id: \.self) { n in
            MoreRow(count: n).layoutValue(key: FitKey.self, value: FitInfo(group: group, more: n))
        }
    }

    // "TOMORROW · PARIS"
    private var tomorrowHeader: String {
        guard let city = entry.tomorrow?.city, !city.isEmpty else { return "TOMORROW" }
        return "TOMORROW  ·  " + city.uppercased()
    }

    // "TODAY · OAXACA"
    private var header: String {
        guard let city = entry.city, !city.isEmpty else { return "TODAY" }
        return "TODAY  ·  " + city.uppercased()
    }
}

private enum RowSize { case small, medium, large }

// Medium/large: "9:00am  🥞 Breakfast at the hotel", with its drive time under
// it on large. Small, where it's narrow, puts the time on its own line above.
// The next activity to start is highlighted with how long until it does.
private struct ActivityRow: View {
    let activity: TodayActivity
    let size: RowSize
    var isNext = false
    var now = Date()
    var wineURL: URL? = nil   // the emoji's own tap target, on 🍷 rows

    private var large: Bool { size == .large }

    var body: some View {
        let time = activity.time ?? ""
        let label = HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(String((activity.emoji ?? "📌").prefix(1)))
                .font(.system(size: large ? 14 : 11))
                .fixedSize()
                .tapOpens(wineURL)
            VStack(alignment: .leading, spacing: 1) {
                PlanName(activity: activity, lines: large ? 2 : 1)
                    .font(.system(size: large ? 14 : 12, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: large)
                if large, let drive = activity.drive, let line = driveLine(drive) {
                    Text(line)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(drive.relevantLeaveBy(at: now) != nil ? Palette.terracotta : Palette.muted)
                        .lineLimit(1)
                }
            }
            if !large, size == .medium, let mins = activity.drive?.mins {
                Spacer(minLength: 2)
                Text("🚗 \(mins)m")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .fixedSize()
            }
        }
        Group {
            if size == .small {
                VStack(alignment: .leading, spacing: 0) {
                    if !time.isEmpty { timeText(time) }
                    label
                }
                .padding(.vertical, 2)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        timeText(time)
                        if isNext, let start = activity.start(on: now) {
                            (Text("in ") + Text(start, style: .relative))
                                .font(.system(size: large ? 10 : 9, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .frame(width: large ? 66 : 56, alignment: .leading)
                    label
                }
            }
        }
        .padding(.vertical, isNext ? 3 : 0)
        .padding(.horizontal, isNext ? 5 : 0)
        .background(RoundedRectangle(cornerRadius: 7).fill(isNext ? Palette.sand : Color.clear))
        .padding(.horizontal, isNext ? -5 : 0)
    }

    // "🚗 55 min · leave by 6:25pm" (live traffic) or "🚗 55 min drive"
    private func driveLine(_ drive: DriveInfo) -> String? {
        guard let mins = drive.mins else { return nil }
        if let leave = drive.relevantLeaveBy(at: now) { return "🚗 \(mins) min · leave by \(leave)" }
        return "🚗 \(mins) min drive"
    }

    private func timeText(_ time: String) -> some View {
        Text(time)
            .font(.system(size: large ? 13 : 10, weight: .bold))
            .foregroundStyle(Palette.terracotta)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

// "🌤️ 64°/51°"
private struct WeatherText: View {
    let weather: DayWeather
    let size: CGFloat

    var body: some View {
        Text(weather.short)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .fixedSize()
    }
}

// The large widget's weather, kept short so more of the day fits under it:
// today (highlighted) and the next 3 days, each at that day's city (named
// beside the day where the trip moves on; the days stop when the trip ends),
// with what to expect today on one line under them
//     TODAY    │ SPAIN · SAT │    SUN
//  ⛈️ 87° 75°  │ 🌧️ 84° 77°  │ ⛈️ 81° 74°
//   Storms this evening · ☔ 100% · 🌅 6:43pm
private struct WeatherTable: View {
    let weather: DayWeather
    let now: Date
    var roomy = false   // a light day: two days ahead instead of three, in larger type

    var body: some View {
        let days = Array((weather.forecast ?? []).prefix(roomy ? 2 : 3))
        // A day in a different city from the one before it is labeled with
        // the city; the row of labels only appears when the trip moves on
        let cities = [weather.city] + days.map { $0.city }
        let moves = cities.indices.map { i in i > 0 && cities[i] != nil && cities[i - 1] != nil && cities[i] != cities[i - 1] }
        let labeled = moves.contains(true)
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                column(label: "TODAY", icon: weather.icon, hi: weather.hi, lo: weather.lo, today: true, city: nil)
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    Rectangle().fill(Palette.ink.opacity(moves[i + 1] ? 0.25 : 0.1)).frame(width: 1, height: 26)
                    column(label: (d.label ?? "").split(separator: " ").first.map(String.init) ?? "",
                           icon: d.icon ?? "", hi: d.hi, lo: d.lo, today: false,
                           city: labeled && moves[i + 1] ? d.city : nil)
                }
            }
            outlook
                .font(.system(size: roomy ? 12.5 : 11, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 8)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.sand))
    }

    // "Storms this evening · ☔ 100% · 🌅 6:43pm" on one line: the rain and sun
    // always whole, the summary shrinking a little and then cut short with "…"
    // when the line is too long
    @ViewBuilder private var outlook: some View {
        let details = weather.details(at: now)?
            .replacingOccurrences(of: "Sunset ", with: "")
            .replacingOccurrences(of: "Sunrise ", with: "")
        if weather.summary != nil || details != nil {
            HStack(spacing: 0) {
                if let summary = weather.summary {
                    Text(summary + (details != nil ? " · " : ""))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                        .truncationMode(.tail)
                }
                if let details = details {
                    Text(details).lineLimit(1).fixedSize().layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // Two short lines: "SPAIN · SAT" (the city only where the trip moves on),
    // then the icon beside the high and low
    private func column(label: String, icon: String, hi: Int?, lo: Int?, today: Bool, city: String?) -> some View {
        VStack(spacing: 1) {
            Group {
                if let city = city, !city.isEmpty {
                    Text(city.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundColor(Palette.terracotta)
                        + Text(" · " + label).font(.system(size: 9, weight: .bold)).foregroundColor(Palette.muted)
                } else {
                    Text(label)
                        .font(.system(size: roomy ? 10 : 9, weight: .bold))
                        .foregroundColor(today ? Palette.terracotta : Palette.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 2)
            HStack(spacing: 3) {
                Text(icon)
                    .font(.system(size: (today ? 15 : 13) + (roomy ? 2 : 0)))
                (Text(hi.map { "\($0)° " } ?? "").foregroundColor(Palette.ink)
                    + Text(lo.map { "\($0)°" } ?? "").foregroundColor(Palette.muted))
                    .font(.system(size: (today ? 12.5 : 11.5) + (roomy ? 2 : 0), weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// "WED 7 / ☀️ / 88° 76°" for each day, on a sand strip. When the days span
// more than one city they're grouped under the city's name, with a divider
// where the trip moves on:
//      AMSTERDAM     │      MADRID
//   THU 5   FRI 6    │  SAT 7   SUN 8
private struct ForecastStrip: View {
    let days: [NextWeatherDay]

    // Runs of consecutive days in the same city
    private var groups: [(city: String, days: [NextWeatherDay])] {
        var out: [(city: String, days: [NextWeatherDay])] = []
        for d in days {
            let city = d.city ?? ""
            if let last = out.last, last.city == city { out[out.count - 1].days.append(d) }
            else { out.append((city: city, days: [d])) }
        }
        return out
    }

    var body: some View {
        let groups = self.groups
        let labeled = groups.count > 1 && !groups.contains { $0.city.isEmpty }
        WeightedRow {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 {
                    Rectangle().fill(Palette.ink.opacity(0.18)).frame(width: 1).padding(.vertical, 2)
                }
                VStack(spacing: 4) {
                    if labeled {
                        Text(group.city.uppercased())
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Palette.terracotta)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 3)
                    }
                    HStack(spacing: 0) {
                        ForEach(group.days, id: \.self) { d in dayColumn(d) }
                    }
                }
                // Each day gets the same width, whichever city it's in
                .layoutValue(key: DayWeight.self, value: group.days.count)
            }
        }
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.sand))
    }

    private func dayColumn(_ d: NextWeatherDay) -> some View {
        VStack(spacing: 1) {
            Text(d.label ?? "")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Palette.muted)
            Text(d.icon ?? "")
                .font(.system(size: 15))
            (Text("\(d.hi ?? 0)° ").foregroundColor(Palette.ink)
                + Text("\(d.lo ?? 0)°").foregroundColor(Palette.muted))
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DayWeight: LayoutValueKey { static let defaultValue = 0 }

// Lays its children side by side, sharing the width out by each one's
// DayWeight (its number of days); a child without one (a divider) keeps its
// own width. A plain HStack would give each city the same width instead.
private struct WeightedRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let height = zip(subviews, widths(width, subviews))
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(bounds.width, subviews)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }

    private func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let weights = subviews.map { CGFloat($0[DayWeight.self]) }
        let fixed = zip(subviews, weights).map { $1 > 0 ? 0 : $0.sizeThatFits(.unspecified).width }
        let free = max(0, total - fixed.reduce(0, +))
        let sum = max(1, weights.reduce(0, +))
        return zip(fixed, weights).map { $1 > 0 ? free * $1 / sum : $0 }
    }
}

// A longer multi-city trip: one tile per stop, with its dates, the warmest
// high and coolest low there, and a note when a day there turns wet
//   LISBON  │  PORTO  │ MADRID  │ BARCELONA
//  Nov 6–8  │ Nov 9–10│Nov 11–12│ Nov 13–14
//    🌦️     │   🌧️    │   ☀️    │    🌤️
//  68° 54°  │ 61° 49° │ 59° 39° │  65° 50°
//  rain Sun │ rain Mon│         │
private struct CityStrip: View {
    let cities: [CityWeather]

    var body: some View {
        let shown = Array(cities.prefix(5))
        let notes = shown.contains { ($0.note ?? "").isEmpty == false }
        HStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, c in
                if index > 0 {
                    Rectangle().fill(Palette.ink.opacity(0.18)).frame(width: 1).padding(.vertical, 2)
                }
                VStack(spacing: 1) {
                    Text((c.city ?? "").uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Palette.terracotta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(c.dates ?? "")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let hi = c.hi, let lo = c.lo {
                        Text(c.icon ?? "")
                            .font(.system(size: 15))
                        (Text("\(hi)° ").foregroundColor(Palette.ink)
                            + Text("\(lo)°").foregroundColor(Palette.muted))
                            .font(.system(size: 11, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        // Not in the forecast yet
                        Text("🗓️")
                            .font(.system(size: 15))
                            .opacity(0.6)
                        Text(c.forecastFrom.map { "from " + $0 } ?? "—")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    if notes {
                        Text(c.note ?? " ")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Palette.terracotta)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.sand))
    }
}

// ✈️ "BA286 · SFO → LHR · 5:10pm" / "Delayed 30 min · Gate A12 · T2"
private struct FlightRow: View {
    let flight: TodayFlight
    var who: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("✈️").font(.system(size: 13))
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(flight.line ?? "Flight")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let who = who, !who.isEmpty {
                        Spacer(minLength: 4)
                        Text(who)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.terracotta)
                            .lineLimit(1)
                    }
                }
                if let detail = flight.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(flight.alert == true ? Palette.terracotta : Palette.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.sand))
    }
}

// A journey: connecting flights in one card — who, the whole route and times,
// then each flight with its own times and gate and the layover between them.
// A one-flight journey is the usual flight row, with the name on the right.
private struct JourneyRow: View {
    let journey: TodayJourney

    var body: some View {
        if journey.isConnection {
            connection
        } else {
            FlightRow(flight: TodayFlight(line: journey.line ?? journey.route, detail: journey.detail ?? journey.summary,
                                          alert: journey.alert), who: journey.who)
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("✈️").font(.system(size: 13))
                Text(journey.route ?? "")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if let who = journey.who, !who.isEmpty {
                    Text(who)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.terracotta)
                        .lineLimit(1)
                }
            }
            if let summary = journey.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(journey.alert == true ? Palette.terracotta : Palette.muted)
                    .lineLimit(1)
                    .padding(.leading, 23)
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array((journey.legs ?? []).enumerated()), id: \.offset) { _, leg in
                    if let layover = leg.layover {
                        Text(layover)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.gold)
                            .lineLimit(1)
                    }
                    (Text((leg.num ?? "") + " ").font(.system(size: 11.5, weight: .bold)).foregroundColor(Palette.ink)
                        + Text(leg.text ?? "").font(.system(size: 11.5)).foregroundColor(leg.alert == true ? Palette.terracotta : Palette.muted))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.leading, 8)
            .overlay(alignment: .leading) {
                Rectangle().fill(Palette.ink.opacity(0.15)).frame(width: 2)
            }
            .padding(.leading, 23)
            .padding(.top, 4)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.sand))
    }
}

// Which of the large widget's plans fit under the weather, measured at their
// real height. Rows are tried in rank order and shown while they fit; rows
// that share a rank go together (tomorrow's label with its first row), and
// rank 0 always shows. Once one of a group's rows doesn't fit, the rest of
// that group stays off, and nothing goes after today's. A group with rows
// left off gets its "+N more" line, room for which comes from the last rows
// fitted. Rows are stacked in their own order, whatever their rank.
private enum FitGroup: Hashable { case none, today, tomorrow }

private struct FitInfo {
    var rank = 0
    var group = FitGroup.none
    var more: Int? = nil   // a "+N more" line, for when N of the group's plans are left off
}

private struct FitKey: LayoutValueKey { static let defaultValue = FitInfo() }

extension View {
    // A tap here opens the URL (medium and large widgets only)
    @ViewBuilder fileprivate func tapOpens(_ url: URL?) -> some View {
        if let url = url { Link(destination: url) { self } } else { self }
    }

    fileprivate func fit(rank: Int, group: FitGroup = .none) -> some View {
        layoutValue(key: FitKey.self, value: FitInfo(rank: rank, group: group))
    }
}

private struct FitRows: Layout {
    // Each group's plans, shown or not (tomorrow's beyond the few offered too)
    let totals: [FitGroup: Int]
    // Keep a group's first rows (and its header) when they fit but its
    // "+N more" doesn't, leaving the line off, rather than drop the group
    var keepsFirst = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let all = heights(subviews, width: width).reduce(0, +)
        let height = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? all
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let h = heights(subviews, width: bounds.width)
        let shown = chosen(subviews, heights: h, room: bounds.height)
        var y = bounds.minY
        for i in subviews.indices {
            if shown.contains(i) {
                subviews[i].place(at: CGPoint(x: bounds.minX, y: y),
                                  proposal: ProposedViewSize(width: bounds.width, height: h[i]))
                y += h[i]
            } else {
                // Off the bottom, where the widget clips it
                subviews[i].place(at: CGPoint(x: bounds.minX, y: bounds.maxY + 2000), proposal: .zero)
            }
        }
    }

    private func heights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    private func chosen(_ subviews: Subviews, heights: [CGFloat], room: CGFloat) -> Set<Int> {
        let info = subviews.map { $0[FitKey.self] }
        let rows = info.indices.filter { info[$0].more == nil }
        func total(_ ids: [Int]) -> CGFloat { ids.reduce(0) { $0 + heights[$1] } }

        var shown = Set(rows.filter { info[$0].rank == 0 })
        var used = total(Array(shown))
        var picked: [[Int]] = []
        var full: Set<FitGroup> = []
        for rank in Set(rows.map { info[$0].rank }).filter({ $0 > 0 }).sorted() {
            let bundle = rows.filter { info[$0].rank == rank }
            let group = bundle.map { info[$0].group }.first { $0 != .none } ?? .none
            if full.contains(group) { continue }
            if used + total(bundle) > room {
                if group == .today { break }
                full.insert(group)
                continue
            }
            shown.formUnion(bundle)
            used += total(bundle)
            picked.append(bundle)
        }

        // "+N more" for each group with plans left off, giving back the last
        // rows fitted until it fits too
        func more(_ shown: Set<Int>) -> [Int] {
            var lines: [Int] = []
            for (group, count) in totals {
                let fitted = shown.filter { info[$0].group == group }.count
                guard fitted > 0, count > fitted else { continue }
                if let line = info.indices.first(where: { info[$0].group == group && info[$0].more == count - fitted }) {
                    lines.append(line)
                }
            }
            return lines
        }
        while true {
            let extra = more(shown)
            if picked.isEmpty || used + total(extra) <= room { return shown.union(extra) }
            if keepsFirst, let last = picked.last,
               let group = last.map({ info[$0].group }).first(where: { $0 != .none }),
               shown.filter({ info[$0].group == group }).count == last.filter({ info[$0].group == group }).count {
                let others = extra.filter { info[$0].group != group }
                if used + total(others) <= room { return shown.union(others) }
            }
            let last = picked.removeLast()
            shown.subtract(last)
            used -= total(last)
        }
    }
}

// "+2 more", under the last plan that fits, in the names' column
private struct MoreRow: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 72, height: 1)
            Text("+\(count) more")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.muted)
        }
        .padding(.bottom, 2)
    }
}

// A plan's name with its booking status after it: "Ridge Vineyards 📆". On one
// line the status stays and the name is cut short instead; when the name can
// wrap, the status follows its last word.
private struct PlanName: View {
    let activity: TodayActivity
    let lines: Int

    var body: some View {
        if lines == 1, let booking = activity.booking, !booking.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(activity.text ?? "").lineLimit(1)
                Text(booking).fixedSize()
            }
        } else {
            Text(activity.name).lineLimit(lines)
        }
    }
}

// The timeline's columns, at the usual size or a light day's larger one
private struct TimelineMetrics {
    let roomy: Bool
    var timeWidth: CGFloat { roomy ? 64 : 54 }
    var dot: CGFloat { roomy ? 11 : 9 }
    // The joining line's x: the time column, the gap (8), then the dot's
    // middle, less half the line's width
    var lineX: CGFloat { timeWidth + 8 + (dot + 1) / 2 - 0.5 }
    // Where a row's emoji starts: time, gap, dot, gap
    var indent: CGFloat { timeWidth + 8 + dot + 1 }
}

// One plan on the large widget's timeline:
//   11am  ●  🚗 Drive to Sayulita
//         │  in 40 min
//         │  🚗 38 min · leave by 10:15am
//    1pm  ○  🌮 Lunch at Don Pedro's
// The next plan's name can wrap; the rest are one line, cut short. Done plans
// and tomorrow's (while today is still going) are gray.
private struct TimelineRow: View {
    enum Style { case done, next, ahead, later }

    let activity: TodayActivity
    let style: Style
    var first = false
    var last = false
    var now = Date()
    var roomy = false         // a light day: larger type, and every name may wrap
    var wineURL: URL? = nil   // the emoji's own tap target, on 🍷 rows

    private var gray: Bool { style == .done || style == .later }
    private var metrics: TimelineMetrics { TimelineMetrics(roomy: roomy) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(activity.time ?? "")
                .font(.system(size: roomy ? 13 : 11, weight: .bold))
                .foregroundStyle(gray ? Palette.muted : Palette.terracotta)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: metrics.timeWidth, alignment: .trailing)
            // The dot; the line joining it to the rows above and below is drawn
            // behind the row, so it runs the row's full height
            VStack(spacing: 0) {
                Rectangle().fill(first ? Color.clear : Palette.ink.opacity(0.15)).frame(width: 1, height: roomy ? 5 : 3)
                Circle()
                    .strokeBorder(style == .next ? Palette.terracotta : Palette.muted, lineWidth: 1.5)
                    .background(Circle().fill(style == .next ? Palette.terracotta : Palette.background))
                    .frame(width: metrics.dot, height: metrics.dot)
            }
            .frame(width: metrics.dot + 1)
            VStack(alignment: .leading, spacing: 1) {
                // The emoji apart, so a wrapped name lines up under itself
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String((activity.emoji ?? "📌").prefix(1)))
                        .fixedSize()
                        .tapOpens(wineURL)
                    PlanName(activity: activity, lines: roomy || style == .next ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: roomy || style == .next)
                }
                .font(.system(size: roomy ? 14 : (gray ? 11.5 : 12), weight: gray ? .medium : .bold))
                .foregroundStyle(gray ? Palette.muted : Palette.ink)
                if !gray {
                    ForEach(Array(sublines.enumerated()), id: \.offset) { _, line in
                        line
                            .font(.system(size: roomy ? 11.5 : 10, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .padding(.bottom, last ? 0 : (roomy ? 6 : 4))
            Spacer(minLength: 0)
        }
        .background(alignment: .topLeading) {
            // x: the time column and the gap (8), to the dot's middle
            if !last {
                Rectangle()
                    .fill(Palette.ink.opacity(0.15))
                    .frame(width: 1)
                    .padding(.top, first ? (roomy ? 10 : 7) : 0)
                    .offset(x: metrics.lineX)
            }
        }
    }

    // The next plan: "in 40 min · 🚗 38 min drive", or, once it's time to
    // think about leaving, two lines, since the ticking countdown and the
    // leave-by time don't both fit on one:
    //   in 40 min
    //   🚗 38 min · leave by 10:15am
    // A later drive: its drive time. Orange when it's next or time to leave.
    private var sublines: [Text] {
        let leave = activity.drive?.relevantLeaveBy(at: now)
        let drive: String? = activity.drive?.mins.map { mins in
            leave.map { "🚗 \(mins) min · leave by \($0)" } ?? "🚗 \(mins) min drive"
        }
        if style == .next, let start = activity.start(on: now) {
            let countdown = Text("in ") + Text(start, style: .relative)
            if leave != nil, let drive = drive {
                return [countdown.foregroundColor(Palette.terracotta), Text(drive).foregroundColor(Palette.terracotta)]
            }
            return [(countdown + Text(drive.map { " · " + $0 } ?? "")).foregroundColor(Palette.terracotta)]
        }
        guard let drive = drive else { return [] }
        return [Text(drive).foregroundColor(leave != nil ? Palette.terracotta : Palette.muted)]
    }
}

// Large: "✓ Nothing else planned today", in the activity rows' columns
private struct NothingElseRow: View {
    var roomy = false

    var body: some View {
        // Lined up with the timeline's emoji: time, gap, dot, gap
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Color.clear.frame(width: TimelineMetrics(roomy: roomy).indent, height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("✓").font(.system(size: 14, weight: .bold))
                Text("Nothing else planned today").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Palette.muted)
        }
    }
}

private struct DoneForToday: View {
    var body: some View {
        Text("That's everything for today")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.muted)
            .padding(.top, 4)
    }
}

// "🇫🇷  France" / "in 13 days"
private struct NextTripMessage: View {
    let trip: TodayTrip

    var body: some View {
        VStack(spacing: 4) {
            Text(String((trip.emoji ?? "✈️").prefix(2)) + "  " + (trip.name ?? "Next trip"))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
            Text(tripCountdown(trip))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Palette.terracotta)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// "in 13 days" / "Tomorrow" / "Today" / "Under way"
private func tripCountdown(_ trip: TodayTrip) -> String {
    if trip.status == "active" { return "Under way" }
    switch trip.daysUntil ?? 0 {
    case 0: return "Today"
    case 1: return "Tomorrow"
    case let days: return "in \(days) days"
    }
}

private let okGreen = Color(hex: 0x9FD3A8)

// Large, between trips: the trip itself across the top, then the first five
// days' weather, the first night's hotel, the outbound flights (two fit; any
// more are counted), and the first two days' plans in whatever room is left:
// the first day's first, then the second's under a divider, as many as fit,
// with "+N more" under a day cut short. Rows the trip has no data for are left
// out. Without plans the trip's name takes the spare room, centered above.
private struct NextTripLarge: View {
    let entry: TodayEntry
    let trip: TodayTrip
    let next: NextTripInfo

    private var flights: [NextFlight] { next.flights ?? [] }
    private var day1: [TodayActivity] { next.firstDay?.activities ?? [] }
    private var day2: [TodayActivity] { next.secondDay?.activities ?? [] }
    private var plans: [TodayActivity] { day1 + day2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
                .frame(maxWidth: .infinity)
                .frame(maxHeight: plans.isEmpty ? CGFloat.infinity : nil)
                .padding(.bottom, 10)
            weatherRow
            if let hotel = next.hotel, !hotel.isEmpty {
                hotelRow(hotel).padding(.top, 10)
            }
            if !flights.isEmpty { flightsBox.padding(.top, 8) }
            if !plans.isEmpty {
                firstDayPlans
                    .padding(.top, 10)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var title: some View {
        VStack(spacing: 3) {
            Text(String((trip.emoji ?? "✈️").prefix(4)))
                .font(.system(size: plans.isEmpty ? 38 : 30))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(trip.name ?? "Next trip")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let label = next.datesLabel, !label.isEmpty {
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(tripCountdown(trip))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.terracotta)
        }
    }

    private func hotelRow(_ hotel: String) -> some View {
        HStack(spacing: 8) {
            Text("🏨").font(.system(size: 14))
            Text(hotel)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let checkIn = next.checkIn {
                Text(checkIn)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    // "WED DEC 9 · KOHALA COAST" and the first day's plans on the timeline,
    // then the second day's under a divider and a gray header, which go with
    // its first plan: as many as fit, first day first, "+N more" under a day
    // cut short (left off when it alone would not fit: a day keeps the plans
    // that do). When none of the second day fits it's left off altogether.
    // Headers and the divider carry no group, so "+N more" counts plans only.
    private var firstDayPlans: some View {
        let first = next.firstDay, second = next.secondDay
        let secondRank = day1.count + 1
        return FitRows(totals: [.today: day1.count, .tomorrow: day2.count], keepsFirst: true) {
            if !day1.isEmpty {
                SectionLabel(text: dayLabel(first), extra: 0, color: Palette.terracotta)
                    .padding(.bottom, 4)
                    .fit(rank: 1)
            }
            ForEach(Array(day1.enumerated()), id: \.offset) { i, a in
                TimelineRow(activity: a, style: .ahead, first: i == 0, last: i == day1.count - 1,
                            wineURL: entry.wineLink(day: first?.dayId, for: a))
                    .tapOpens(entry.link(day: first?.dayId, for: a))
                    .fit(rank: 1 + i, group: .today)
            }
            moreRows(.today, upTo: day1.count)
            if !day2.isEmpty {
                if !day1.isEmpty {
                    Rectangle().fill(Palette.ink.opacity(0.1)).frame(height: 1)
                        .padding(.vertical, 4)
                        .fit(rank: secondRank)
                }
                SectionLabel(text: dayLabel(second), extra: 0, color: day1.isEmpty ? Palette.terracotta : Palette.muted)
                    .padding(.bottom, 4)
                    .fit(rank: secondRank)
            }
            ForEach(Array(day2.enumerated()), id: \.offset) { i, a in
                TimelineRow(activity: a, style: .ahead, first: i == 0, last: i == day2.count - 1,
                            wineURL: entry.wineLink(day: second?.dayId, for: a))
                    .tapOpens(entry.link(day: second?.dayId, for: a))
                    .fit(rank: secondRank + i, group: .tomorrow)
            }
            moreRows(.tomorrow, upTo: day2.count)
        }
        .clipped()
    }

    // "WED DEC 9 · DAY 1 - ARRIVAL"
    private func dayLabel(_ day: NextFirstDay?) -> String {
        let label = [day?.date ?? "", day?.city ?? ""].filter { !$0.isEmpty }
            .joined(separator: "  ·  ").uppercased()
        return label.isEmpty ? "FIRST DAY" : label
    }

    // A "+N more" line for each N a day could leave out; FitRows shows the one
    // that matches
    @ViewBuilder private func moreRows(_ group: FitGroup, upTo total: Int) -> some View {
        ForEach(Array(stride(from: 1, through: total, by: 1)), id: \.self) { n in
            MoreRow(count: n).layoutValue(key: FitKey.self, value: FitInfo(group: group, more: n))
        }
    }

    // A tile per stop on a longer multi-city trip, else "WED 7 / ☀️ / 88° 76°"
    // per day (grouped by city), or when the forecast starts
    @ViewBuilder private var weatherRow: some View {
        let days = Array((next.weather ?? []).prefix(5))
        if let cities = next.cities, !cities.isEmpty {
            CityStrip(cities: cities)
        } else if !days.isEmpty {
            ForecastStrip(days: days)
        } else if let from = next.forecastFrom {
            Text("🌤️  Forecast appears 16 days out (\(from))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.sand))
        }
    }

    private var flightsBox: some View {
        let shown = Array(flights.prefix(2))
        let more = flights.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, flight in
                if index > 0 {
                    Rectangle()
                        .fill(Palette.background.opacity(0.6))
                        .frame(height: 1)
                        .padding(.leading, 24)
                }
                FlightLegRow(flight: flight)
            }
            if more > 0 {
                Text("+\(more) more flight\(more == 1 ? "" : "s")")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 24)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.sand))
    }
}

// ✈️ "Erik · UA1652 · DEN → PVR          9:40am"
//    "On time · Gate B31 · arrives 1:50pm"
private struct FlightLegRow: View {
    let flight: NextFlight

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 7) {
                Text("✈️").font(.system(size: 13))
                Text([flight.name, flight.num, flight.route]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(flight.time ?? "")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
            }
            details
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.leading, 24)
        }
    }

    // Status in green (on time) or terracotta (delayed, canceled), then the rest
    private var details: Text {
        let status = flight.status ?? "Scheduled"
        let color = flight.ok == true ? okGreen : flight.alert == true ? Palette.terracotta : Palette.muted
        var rest: [String] = []
        if let gate = flight.gate, !gate.isEmpty { rest.append(gate) }
        else if status == "Scheduled" { rest.append("gate shown the day before") }
        if let arrives = flight.arrives, !arrives.isEmpty { rest.append("arrives " + arrives) }
        return Text(status).foregroundColor(color)
            + Text(rest.isEmpty ? "" : " · " + rest.joined(separator: " · ")).foregroundColor(Palette.muted)
    }
}

// ── Widget ───────────────────────────────────────────────────────────────────

struct TodayWidget: Widget {
    let kind = "TodayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Today's city and what's still ahead on the trip.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
