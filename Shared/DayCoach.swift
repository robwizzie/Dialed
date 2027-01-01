//
//  DayCoach.swift
//  Dialed (app + widgets)
//
//  Answers the two questions a watch never does: "so what does that mean
//  for today?" and "what do I do next?" The call turns last night into one
//  of four plain words with a reason and a change to make; the moves rank
//  everything still open and put one first. The app and every widget run
//  this same code, so they always say the same thing. Pure Foundation,
//  tested.
//

import Foundation

enum DayCoach {

    // MARK: - Inputs

    struct Facts: Equatable {
        var now: Date
        /// The overnight numbers belong to last night, not an older one.
        var bodyIsFresh = false
        var sleepHours: Double?
        var hrv: Double?
        var hrvBaseline: Double?
        var readiness: Int?
        var illness = false

        var waterOz: Double = 0
        var waterTargetOz: Double = 0
        var protein: Double = 0
        var proteinTarget: Double = 0
        var miles: Double = 0
        var mileGoal: Double = 1
        var mileStreak = 0

        /// You own a scale (there's a weight on file) and haven't used it today.
        var weighInOpen = false
        var workoutTitle: String?
        /// Lifting or intervals, as opposed to a walk or a light day.
        var workoutIsHard = true
        var workoutDue = false
        var workoutDone = false
        /// When to be asleep tonight, minutes past midnight.
        var bedtimeMinutes: Int?

        var mileDone: Bool { miles >= mileGoal - 0.005 }
    }

    // MARK: - The call

    enum Level: String, Codable, Equatable { case waiting, easy, steady, ready, primed }

    struct Call: Equatable {
        var level: Level
        /// "Go easy"
        var title: String
        /// "5.4 h of sleep. HRV 18% under your normal."
        var why: String
        /// "Swap the hard session for a walk."
        var change: String
    }

    /// Same cut-offs as ReadinessCoach, so Home, the logger and the widgets
    /// never disagree about a number.
    static func level(readiness: Int) -> Level {
        switch readiness {
        case ..<45: return .easy
        case ..<70: return .steady
        case ..<80: return .ready
        default:    return .primed
        }
    }

    static func call(_ f: Facts) -> Call {
        guard f.bodyIsFresh, f.readiness != nil || f.sleepHours != nil || f.illness else {
            return Call(level: .waiting, title: "No read yet",
                        why: "Last night hasn't synced from your watch.",
                        change: f.workoutDue && !f.workoutDone ? "Warm up first, then go by feel." : "Go by how you feel for now.")
        }

        let level: Level
        if f.illness {
            level = .easy
        } else if let r = f.readiness {
            level = Self.level(readiness: r)
        } else if let h = f.sleepHours, h < 5.5 {
            level = .easy
        } else {
            level = .steady
        }

        var reasons: [String] = []
        if f.illness { reasons.append("Your body may be fighting something") }
        if let h = f.sleepHours { reasons.append("\(hours(h)) of sleep") }
        if let hrv = f.hrv, let base = f.hrvBaseline, base > 0 {
            let pct = Int(((hrv - base) / base * 100).rounded())
            if pct <= -5 { reasons.append("HRV \(-pct)% under your normal") }
            else if pct >= 5 { reasons.append("HRV \(pct)% over your normal") }
            else { reasons.append("HRV right at your normal") }
        }
        if reasons.isEmpty, let r = f.readiness { reasons.append("Readiness \(r)") }

        let training = f.workoutDue && !f.workoutDone
        let change: String
        switch level {
        case .easy:
            change = training && f.workoutIsHard ? "Swap the hard session for an easy walk." : "Keep it light and get to bed early."
        case .steady:
            change = training && f.workoutIsHard ? "Train lighter: about 85%, one fewer set." : "Normal day. Nothing heroic needed."
        case .ready:
            change = training ? "Train as planned." : "You're recovered. Move a little extra."
        case .primed:
            change = training ? "Push today: add weight or go longer." : "You've got extra in the tank. Use it."
        case .waiting:
            change = ""
        }
        return Call(level: level, title: title(level), why: reasons.joined(separator: ". ") + ".", change: change)
    }

    static func title(_ level: Level) -> String {
        switch level {
        case .waiting: return "No read yet"
        case .easy:    return "Go easy"
        case .steady:  return "Steady"
        case .ready:   return "Ready"
        case .primed:  return "Primed"
        }
    }

    // MARK: - Next moves

    struct Move: Equatable, Identifiable {
        var id: String
        var title: String
        var detail: String
        var icon: String
        /// Where acting on it goes; nil for a ritual you just tap done.
        var link: WidgetLink?
        var ritualID: String?
        var priority: Int = 0
    }

    /// Everything still worth doing, best first. `open` is what's left of
    /// your list; self-checking rituals are covered by the moves below.
    static func moves(_ f: Facts, open: [Ritual] = [], calendar: Calendar = .current) -> [Move] {
        let c = calendar.dateComponents([.hour, .minute], from: f.now)
        var hour = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        // Before 4 AM is still last night.
        if hour < Double(WidgetBridge.dayCutoffHour) { hour += 24 }
        let pace = max(0, min(1, (hour - 7) / 14))
        let winding = hour >= 21
        let easy = call(f).level == .easy
        var out: [Move] = []

        if f.weighInOpen, hour < 11 {
            out.append(Move(id: "weighIn", title: "Step on the scale", detail: "Before coffee and breakfast.",
                            icon: "scalemass.fill", link: .weighIn, priority: 100))
        }

        // The mile: a long streak outranks everything once the day runs short.
        if !f.mileDone, f.mileGoal > 0, hour < 24 {
            let minutes = max(5, Int((max(0, f.mileGoal - f.miles) * 20 / 5).rounded(.up)) * 5)
            let priority = hour >= 19 ? 110 : (hour >= 16 ? 88 : 45)
            out.append(Move(id: "mile", title: "Walk \(minutes) min",
                            detail: f.mileStreak > 1 ? "Finishes your mile and saves a \(f.mileStreak)-day streak." : "That finishes your mile.",
                            icon: "figure.walk", link: .mile, priority: priority))
        }

        // On an easy day the walk above replaces a hard session.
        if f.workoutDue, !f.workoutDone, !winding, !(easy && f.workoutIsHard) {
            out.append(Move(id: "workout", title: f.workoutTitle ?? "Train", detail: call(f).change,
                            icon: "dumbbell.fill", link: .workout, priority: hour >= 15 ? 92 : 55))
        }

        if f.proteinTarget > 0, hour >= 8, hour < 22 {
            let left = f.proteinTarget - f.protein
            let behind = f.proteinTarget * pace - f.protein
            if left >= 15, behind >= 15 || (hour < 11 && f.protein < 15) {
                let grams = Int((min(60, max(25, behind)) / 5).rounded()) * 5
                out.append(Move(id: "protein", title: "Eat \(min(grams, Int(left.rounded(.up)))) g of protein",
                                detail: "\(Int(f.protein)) of \(Int(f.proteinTarget)) g so far.",
                                icon: "fork.knife", link: .meal, priority: hour < 11 ? 75 : (hour >= 17 ? 90 : 72)))
            }
        }

        if f.waterTargetOz > 0, hour < 21 {
            let behind = f.waterTargetOz * pace - f.waterOz
            if behind >= 12 {
                // One bottle at a time; never a flood before bed.
                let ounces = Int((min(hour >= 19 ? 12 : 24, behind) / 4).rounded()) * 4
                out.append(Move(id: "water", title: "Drink \(ounces) oz",
                                detail: "\(Int(f.waterOz)) of \(Int(f.waterTargetOz)) oz so far.",
                                icon: "drop.fill", link: .water, priority: hour >= 19 ? 50 : 70))
            }
        }

        for (i, r) in open.enumerated() where r.auto == nil {
            let priority: Int
            switch r.moment {
            case .morning: priority = hour < 11 ? 85 : 30
            case .evening: priority = hour >= 19 ? 95 : 10
            case .anytime: priority = hour >= 17 ? 60 : 40
            }
            out.append(Move(id: "ritual." + r.id, title: r.title, detail: "\(r.area.title) · tap when it's done.",
                            icon: r.icon, ritualID: r.id, priority: priority - min(i, 4)))
        }

        if winding || out.isEmpty {
            let bed = f.bedtimeMinutes.map { "Lights out by \(clock($0))." }
            out.append(Move(id: "rest", title: winding ? "Head to bed" : "You're on track",
                            detail: winding ? (bed ?? "Tonight's sleep is tomorrow's energy.") : "Nothing needs you right now.",
                            icon: winding ? "moon.zzz.fill" : "checkmark.seal.fill", link: winding ? .sleep : nil,
                            priority: winding ? 80 : 0))
        }
        return out.sorted { $0.priority > $1.priority }
    }

    // MARK: - Text

    /// 5.4 → "5h 24m"
    static func hours(_ h: Double) -> String {
        let minutes = Int((h * 60).rounded())
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// Minutes past midnight → "10:30 PM" (may wrap the day).
    static func clock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let h = m / 60
        return "\(h % 12 == 0 ? 12 : h % 12):\(String(format: "%02d", m % 60)) \(h < 12 ? "AM" : "PM")"
    }
}

// MARK: - My day, resolved

/// Everything the Home card and the widgets draw, worked out in one place
/// from what the app last published.
struct MyDay: Equatable {
    struct Row: Equatable, Identifiable {
        var ritual: Ritual
        var done: Bool
        /// Dialed checked it off; there's nothing to tap.
        var seen: Bool
        var id: String { ritual.id }
    }

    var day: Date
    var call: DayCoach.Call
    var moves: [DayCoach.Move]
    var rows: [Row]
    var needed: Int
    var chain: RitualChain.Status
    var reason: String
    var isSetUp: Bool

    /// There's always at least one (see DayCoach.moves).
    var next: DayCoach.Move? { moves.first }
    var doneCount: Int { rows.filter(\.done).count }
    var isKept: Bool { !rows.isEmpty && doneCount >= needed }
    var left: Int { max(0, needed - doneCount) }
    var progress: Double { needed > 0 ? min(1, Double(doneCount) / Double(needed)) : 0 }

    /// "2 more keeps today" / "Day 12 kept"
    var statusLine: String {
        if rows.isEmpty { return "Nothing due today" }
        if isKept { return doneCount == rows.count ? "All \(rows.count) done" : "Today's kept" }
        if chain.atRisk { return "Missed yesterday. \(left) more saves your streak" }
        return "\(left) more keeps today"
    }

    static func facts(today: WidgetSnapshot, insights: WidgetInsights?, miles: Double, mileGoal: Double,
                      mileStreak: Int, now: Date, calendar: Calendar = .current) -> DayCoach.Facts {
        let day = WidgetBridge.logicalDay(for: now, calendar: calendar)
        var f = DayCoach.Facts(now: now)
        f.waterOz = today.waterOz
        f.waterTargetOz = today.waterTargetOz
        f.protein = today.protein
        f.proteinTarget = today.proteinTarget
        f.miles = miles
        f.mileGoal = mileGoal
        f.mileStreak = mileStreak
        guard let i = insights else { return f }
        f.bodyIsFresh = i.bodyDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        if f.bodyIsFresh {
            f.sleepHours = i.sleepHours
            f.hrv = i.hrv
            f.hrvBaseline = i.hrvBaseline
            f.readiness = i.readiness
            f.illness = i.illness ?? false
        }
        f.weighInOpen = i.weight != nil && !(i.weighedInToday ?? false)
        f.workoutTitle = i.workoutTitle
        f.workoutIsHard = i.workoutIsHard ?? true
        f.workoutDue = i.workoutTitle != nil
        f.workoutDone = i.workoutDone ?? false
        f.bedtimeMinutes = i.bedtimeMinutes
        return f
    }

    static func ritualFacts(_ f: DayCoach.Facts, today: WidgetSnapshot, weighedIn: Bool) -> RitualFacts {
        var done: Set<Ritual.Auto> = weighedIn ? [.weighIn] : []
        if f.mileDone { done.insert(.mile) }
        if f.workoutDone { done.insert(.workout) }
        if f.proteinTarget > 0, f.protein >= f.proteinTarget { done.insert(.protein) }
        if f.waterTargetOz > 0, f.waterOz >= f.waterTargetOz { done.insert(.water) }
        // Same bar as HabitDays.Day.logged.
        if (today.meals?.count ?? 0) >= 2 || today.calories >= 800 { done.insert(.foodLog) }
        if let h = f.sleepHours, h >= 7 { done.insert(.sleep) }
        return RitualFacts(done: done, workoutDue: f.workoutDue || f.workoutDone)
    }

    /// Gallery / preview data.
    static var sample: MyDay {
        let day = WidgetBridge.logicalDay(for: Date())
        let done: Set<String> = ["mile", "skinAM"]
        let rows = RitualCatalog.starter.map { Row(ritual: $0, done: done.contains($0.id), seen: $0.id == "mile") }
        return MyDay(
            day: day,
            call: DayCoach.Call(level: .ready, title: "Ready", why: "7h 24m of sleep. HRV 11% over your normal.",
                                change: "Train as planned."),
            moves: [DayCoach.Move(id: "protein", title: "Eat 40 g of protein", detail: "70 of 190 g so far.",
                                  icon: "fork.knife", link: .meal)],
            rows: rows, needed: 3,
            chain: RitualChain.Status(days: 12, best: 12, atRisk: false,
                                      week: [.kept, .kept, .missed, .kept, .kept, .kept, .pending]),
            reason: "", isSetUp: true)
    }

    static func make(today: WidgetSnapshot, insights: WidgetInsights?, miles: Double, mileGoal: Double,
                     mileStreak: Int, store: RitualStore = RitualStore(), now: Date = Date(),
                     calendar: Calendar = .current) -> MyDay {
        let day = WidgetBridge.logicalDay(for: now, calendar: calendar)
        let f = facts(today: today, insights: insights, miles: miles, mileGoal: mileGoal,
                      mileStreak: mileStreak, now: now, calendar: calendar)
        let seen = ritualFacts(f, today: today, weighedIn: insights?.weighedInToday ?? false)

        var records = store.records
        let key = RitualChain.key(day, calendar: calendar)
        let ticked = records[key]?.done ?? []
        let due = store.due(on: day, workoutDue: seen.workoutDue, calendar: calendar)
        let rows = due.map { r -> Row in
            let auto = r.auto.map(seen.done.contains) ?? false
            return Row(ritual: r, done: auto || ticked.contains(r.id), seen: auto)
        }
        // Count what's true right now, even before the app has recorded it.
        if records[key]?.due != 0 || records[key] == nil {
            records[key] = RitualChain.Record(done: Set(rows.filter(\.done).map(\.id)), due: rows.count)
        }
        return MyDay(
            day: day, call: DayCoach.call(f),
            moves: DayCoach.moves(f, open: rows.filter { !$0.done }.map(\.ritual), calendar: calendar),
            rows: rows, needed: RitualChain.needed(due: rows.count),
            chain: RitualChain.status(records: records, startedAt: store.startedAt ?? day, today: day, calendar: calendar),
            reason: store.reason, isSetUp: store.isSetUp)
    }
}
