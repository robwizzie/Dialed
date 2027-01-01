//
//  Rituals.swift
//  Dialed (app + widgets)
//
//  "My day": the short list of things you've decided to do for your body,
//  your look and your life. Dialed checks off the ones it can see (the
//  mile, protein, water…); the rest are one tap, in the app or right on a
//  widget. Three a day keeps the day, and one missed day never breaks the
//  chain, only two in a row do. Stored in the App Group so the app and the
//  widgets read and write the same list. Pure Foundation, tested.
//

import Foundation

struct Ritual: Codable, Equatable, Identifiable {
    enum Area: String, Codable, CaseIterable, Identifiable {
        case body, look, life
        var id: String { rawValue }

        var title: String {
            switch self {
            case .body: return "Body"
            case .look: return "Look"
            case .life: return "Life"
            }
        }

        var subtitle: String {
            switch self {
            case .body: return "Train, eat, recover"
            case .look: return "Skin, hair, style"
            case .life: return "The things you like"
            }
        }
    }

    /// What Dialed can check off by itself.
    enum Auto: String, Codable, CaseIterable {
        case mile, workout, protein, water, foodLog, weighIn, sleep
    }

    enum Moment: String, Codable, CaseIterable { case morning, anytime, evening }

    var id: String
    var title: String
    var icon: String
    var area: Area
    var moment: Moment = .anytime
    var auto: Auto? = nil
    /// Calendar weekdays (1 = Sunday); nil = every day.
    var weekdays: Set<Int>? = nil

    func isScheduled(on day: Date, calendar: Calendar = .current) -> Bool {
        guard let weekdays, !weekdays.isEmpty else { return true }
        return weekdays.contains(calendar.component(.weekday, from: day))
    }
}

enum RitualCatalog {
    static let all: [Ritual] = [
        // Body
        Ritual(id: "mile", title: "Get my mile in", icon: "figure.walk", area: .body, auto: .mile),
        Ritual(id: "workout", title: "Train", icon: "dumbbell.fill", area: .body, auto: .workout),
        Ritual(id: "protein", title: "Hit my protein", icon: "bolt.fill", area: .body, auto: .protein),
        Ritual(id: "water", title: "Finish my water", icon: "drop.fill", area: .body, auto: .water),
        Ritual(id: "sleep", title: "Sleep 7+ hours", icon: "moon.fill", area: .body, moment: .morning, auto: .sleep),
        Ritual(id: "weighIn", title: "Weigh in", icon: "scalemass.fill", area: .body, moment: .morning, auto: .weighIn),
        Ritual(id: "foodLog", title: "Log what I eat", icon: "fork.knife", area: .body, auto: .foodLog),
        Ritual(id: "stretch", title: "Stretch 10 min", icon: "figure.flexibility", area: .body, moment: .evening),
        // Look
        Ritual(id: "skinAM", title: "Morning skincare", icon: "sun.max.fill", area: .look, moment: .morning),
        Ritual(id: "skinPM", title: "Night skincare", icon: "moon.stars.fill", area: .look, moment: .evening),
        Ritual(id: "fit", title: "Lay out tomorrow's fit", icon: "tshirt.fill", area: .look, moment: .evening),
        Ritual(id: "groom", title: "Hair & beard cleanup", icon: "scissors", area: .look, weekdays: [1]),
        Ritual(id: "floss", title: "Floss", icon: "mouth.fill", area: .look, moment: .evening),
        Ritual(id: "photo", title: "Progress photo", icon: "camera.fill", area: .look, moment: .morning, weekdays: [1]),
        // Life
        Ritual(id: "enjoy", title: "One thing I love", icon: "heart.fill", area: .life),
        Ritual(id: "outside", title: "20 min outside", icon: "leaf.fill", area: .life),
        Ritual(id: "read", title: "Read 10 pages", icon: "book.fill", area: .life, moment: .evening),
        Ritual(id: "people", title: "Reach out to someone", icon: "message.fill", area: .life),
        Ritual(id: "phoneFree", title: "No phone first 30 min", icon: "iphone.slash", area: .life, moment: .morning),
        Ritual(id: "tidy", title: "10-minute tidy", icon: "sparkles", area: .life, moment: .evening)
    ]

    /// Preselected the first time: two taps to start, something in each area.
    static let starterIDs: Set<String> = ["mile", "workout", "protein", "skinAM", "fit", "enjoy"]
    static var starter: [Ritual] { all.filter { starterIDs.contains($0.id) } }
}

/// What Dialed can see about today, for the self-checking rituals.
struct RitualFacts: Equatable {
    var done: Set<Ritual.Auto> = []
    /// False on rest days, so "Train" isn't asked for.
    var workoutDue = true
}

// MARK: - The chain

enum RitualChain {
    /// Three a day keeps the day (fewer when fewer are due).
    static let keepCount = 3

    struct Record: Codable, Equatable {
        var done: Set<String> = []
        /// How many were due that day (0 = a day off).
        var due: Int = 0

        var needed: Int { RitualChain.needed(due: due) }
        var isKept: Bool { due > 0 && done.count >= needed }
    }

    static func needed(due: Int) -> Int { min(keepCount, max(0, due)) }

    enum DayState: Equatable { case kept, missed, off, pending }

    struct Status: Equatable {
        /// Kept days in the running chain.
        var days: Int
        var best: Int
        /// You missed yesterday: today decides whether the chain lives.
        var atRisk: Bool
        /// The last seven days, oldest → today.
        var week: [DayState]
    }

    /// Kept days in a row, where a single miss is forgiven and two in a
    /// row start over. Today only counts once it's kept.
    static func status(records: [String: Record], startedAt: Date, today: Date,
                       calendar: Calendar = .current) -> Status {
        let first = calendar.startOfDay(for: startedAt)
        let last = calendar.startOfDay(for: today)

        func state(_ day: Date) -> DayState {
            guard day >= first else { return .off }
            guard let r = records[key(day, calendar: calendar)] else { return day == last ? .pending : .missed }
            if r.isKept { return .kept }
            if day == last { return .pending }
            return r.due == 0 ? .off : .missed
        }

        var run = 0, best = 0, misses = 0
        var day = min(first, last)
        while day <= last {
            switch state(day) {
            case .kept:
                run += 1
                misses = 0
            case .missed:
                misses += 1
                if misses >= 2 { run = 0 }
            case .off, .pending:
                break
            }
            best = max(best, run)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        let week = (0..<7).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: last).map(state)
        }
        return Status(days: run, best: best,
                      atRisk: run > 0 && misses == 1 && state(last) != .kept, week: week)
    }

    static func key(_ day: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - Storage

/// Your list, what you've checked off, and why you're doing it.
struct RitualStore {
    private static let listKey = "rituals.list.v1"
    private static let logKey = "rituals.log.v1"
    private static let reasonKey = "rituals.reason.v1"
    private static let startKey = "rituals.startedAt.v1"
    static let didChange = Notification.Name("RitualStore.didChange")

    let defaults: UserDefaults

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: WidgetBridge.appGroupID) ?? .standard
    }

    var isSetUp: Bool { defaults.data(forKey: Self.listKey) != nil && !rituals.isEmpty }

    var rituals: [Ritual] {
        guard let data = defaults.data(forKey: Self.listKey) else { return [] }
        return (try? JSONDecoder().decode([Ritual].self, from: data)) ?? []
    }

    /// The line you wrote to yourself.
    var reason: String {
        get { defaults.string(forKey: Self.reasonKey) ?? "" }
        nonmutating set { defaults.set(newValue, forKey: Self.reasonKey) }
    }

    var startedAt: Date? { defaults.object(forKey: Self.startKey) as? Date }

    var records: [String: RitualChain.Record] {
        guard let data = defaults.data(forKey: Self.logKey) else { return [:] }
        return (try? JSONDecoder().decode([String: RitualChain.Record].self, from: data)) ?? [:]
    }

    func save(_ rituals: [Ritual], now: Date = Date(), calendar: Calendar = .current) {
        guard let data = try? JSONEncoder().encode(rituals) else { return }
        defaults.set(data, forKey: Self.listKey)
        if startedAt == nil {
            defaults.set(WidgetBridge.logicalDay(for: now, calendar: calendar), forKey: Self.startKey)
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The rituals asked of you on `day`, in morning → evening order.
    func due(on day: Date, workoutDue: Bool = true, calendar: Calendar = .current) -> [Ritual] {
        let order = Ritual.Moment.allCases
        return rituals.enumerated()
            .filter { $0.element.isScheduled(on: day, calendar: calendar) && ($0.element.auto != .workout || workoutDue) }
            .sorted {
                let a = order.firstIndex(of: $0.element.moment) ?? 0, b = order.firstIndex(of: $1.element.moment) ?? 0
                return a == b ? $0.offset < $1.offset : a < b
            }
            .map(\.element)
    }

    /// Tap: done ⇄ not done. `due` keeps the day's count current.
    func toggle(_ id: String, on day: Date, due: Int, calendar: Calendar = .current) {
        update(day, calendar: calendar) { r in
            r.due = due
            if r.done.contains(id) { r.done.remove(id) } else { r.done.insert(id) }
        }
    }

    /// Records what Dialed saw, so the day still counts later. Never unchecks.
    func sync(day: Date, facts: RitualFacts, isDayOff: Bool = false, calendar: Calendar = .current) {
        guard isSetUp else { return }
        let due = due(on: day, workoutDue: facts.workoutDue, calendar: calendar)
        let seen = due.filter { $0.auto.map(facts.done.contains) ?? false }.map(\.id)
        update(day, calendar: calendar) { r in
            r.due = isDayOff ? 0 : due.count
            r.done.formUnion(seen)
        }
    }

    private func update(_ day: Date, calendar: Calendar, _ change: (inout RitualChain.Record) -> Void) {
        var all = records
        let key = RitualChain.key(day, calendar: calendar)
        let old = all[key]
        var record = old ?? RitualChain.Record()
        change(&record)
        guard record != old else { return }
        all[key] = record
        guard let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: Self.logKey)
    }
}
