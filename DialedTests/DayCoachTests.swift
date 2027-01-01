//
//  DayCoachTests.swift
//  DialedTests
//
//  The call is honest about missing data, matches ReadinessCoach's words,
//  and the first move is the right one for the hour.
//

import XCTest
@testable import Dialed

final class DayCoachTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 4) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    private func facts(_ hour: Int, _ change: (inout DayCoach.Facts) -> Void = { _ in }) -> DayCoach.Facts {
        var f = DayCoach.Facts(now: at(hour))
        f.bodyIsFresh = true
        f.sleepHours = 7.5
        f.hrv = 50
        f.hrvBaseline = 50
        f.readiness = 72
        f.waterTargetOz = 120
        f.proteinTarget = 190
        f.workoutTitle = "Strength A"
        f.workoutDue = true
        change(&f)
        return f
    }

    private func first(_ f: DayCoach.Facts, open: [Ritual] = []) -> String? {
        DayCoach.moves(f, open: open, calendar: calendar).first?.id
    }

    // MARK: - Call

    func testLevelsMatchReadinessCoach() {
        for r in [0, 44, 45, 69, 70, 79, 80, 100] {
            XCTAssertEqual(DayCoach.title(DayCoach.level(readiness: r)), ReadinessCoach.label(r))
        }
    }

    func testOldNightsNeverCallToday() {
        let call = DayCoach.call(facts(9) { $0.bodyIsFresh = false; $0.readiness = 90 })
        XCTAssertEqual(call.level, .waiting)
    }

    func testIllnessWinsOverAGoodNumber() {
        let call = DayCoach.call(facts(9) { $0.illness = true; $0.readiness = 88 })
        XCTAssertEqual(call.level, .easy)
        XCTAssertTrue(call.change.contains("walk"))
    }

    func testWhyNamesSleepAndHRV() {
        let call = DayCoach.call(facts(9) { $0.sleepHours = 5.4; $0.hrv = 41; $0.readiness = 40 })
        XCTAssertEqual(call.title, "Go easy")
        XCTAssertEqual(call.why, "5h 24m of sleep. HRV 18% under your normal.")
    }

    // MARK: - Moves

    func testMorningStartsWithTheScale() {
        XCTAssertEqual(first(facts(7) { $0.weighInOpen = true }), "weighIn")
        XCTAssertNotEqual(first(facts(13) { $0.weighInOpen = true }), "weighIn")
    }

    func testAfternoonIsTrainingUnlessItsAnEasyDay() {
        let onPace: (inout DayCoach.Facts) -> Void = { $0.waterOz = 120; $0.protein = 190 }
        XCTAssertEqual(first(facts(16, onPace)), "workout")
        XCTAssertEqual(first(facts(16) { onPace(&$0); $0.readiness = 30 }), "mile")
        XCTAssertEqual(first(facts(16) { onPace(&$0); $0.workoutDone = true; $0.miles = 1 }), "rest")
    }

    func testLateMileProtectsTheStreak() {
        let moves = DayCoach.moves(facts(20) { $0.mileStreak = 534; $0.miles = 0.4 }, calendar: calendar)
        XCTAssertEqual(moves.first?.id, "mile")
        XCTAssertEqual(moves.first?.title, "Walk 15 min")
        XCTAssertTrue(moves.first!.detail.contains("534-day"))
    }

    func testEveningRitualsThenBed() {
        let skin = RitualCatalog.all.first { $0.id == "skinPM" }!
        let done: (inout DayCoach.Facts) -> Void = {
            $0.miles = 1; $0.workoutDone = true; $0.protein = 190; $0.waterOz = 120; $0.bedtimeMinutes = 22 * 60 + 30
        }
        XCTAssertEqual(first(facts(21, done), open: [skin]), "ritual.skinPM")
        let bed = DayCoach.moves(facts(21, done), calendar: calendar).first
        XCTAssertEqual(bed?.id, "rest")
        XCTAssertEqual(bed?.detail, "Lights out by 10:30 PM.")
    }

    func testThereIsAlwaysAMoveAndNeverAFloodOfWater() {
        for hour in 0..<24 {
            for m in [facts(hour), DayCoach.Facts(now: at(hour))].map({ DayCoach.moves($0, calendar: calendar) }) {
                XCTAssertFalse(m.isEmpty, "hour \(hour)")
                XCTAssertEqual(Set(m.map(\.id)).count, m.count)
            }
            let water = DayCoach.moves(facts(hour), calendar: calendar).first { $0.id == "water" }
            if let water { XCTAssertTrue(["Drink 12 oz", "Drink 16 oz", "Drink 20 oz", "Drink 24 oz"].contains(water.title)) }
        }
    }

    // MARK: - My day

    private func withStore(_ body: (RitualStore) -> Void) {
        let suite = "DayCoachTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        body(RitualStore(defaults: defaults))
    }

    private func snapshot(protein: Double) -> WidgetSnapshot {
        WidgetSnapshot(waterOz: 60, waterTargetOz: 120, protein: protein, proteinTarget: 190,
                       calories: 500, calorieTarget: 2_200, favorites: [], updatedAt: at(12))
    }

    private func insights() -> WidgetInsights {
        WidgetInsights(steps: 0, stepGoal: 10_000, stepsWeek: [], waterWeek: [], sleepHours: 7.5, sleepWeek: [],
                       hrv: 50, hrvBaseline: 50, restingHR: 55, weight: 186, weightTrend: [], score: nil,
                       challenge: nil, goal: nil, updatedAt: at(12), readiness: 82, bodyDay: at(0),
                       workoutTitle: "Strength A", workoutDone: true)
    }

    func testMyDayChecksWhatItSeesAndKeepsAtThree() {
        withStore { store in
            store.save(RitualCatalog.starter, now: at(8), calendar: calendar)
            func make() -> MyDay {
                MyDay.make(today: snapshot(protein: 195), insights: insights(), miles: 0.2, mileGoal: 1,
                           mileStreak: 5, store: store, now: at(12), calendar: calendar)
            }
            var day = make()
            XCTAssertEqual(day.call.title, "Primed")
            XCTAssertEqual(Set(day.rows.filter(\.seen).map(\.id)), ["workout", "protein"])
            XCTAssertEqual(day.left, 1)
            XCTAssertEqual(day.statusLine, "1 more keeps today")
            XCTAssertEqual(day.chain.days, 0)

            store.toggle("skinAM", on: day.day, due: day.rows.count, calendar: calendar)
            day = make()
            XCTAssertTrue(day.isKept)
            XCTAssertEqual(day.chain.days, 1)
            XCTAssertFalse(day.moves.contains { $0.ritualID == "skinAM" })
        }
    }

    func testYesterdaysNumbersDropAtTheDayLine() {
        withStore { store in
            store.save(RitualCatalog.starter, now: at(8), calendar: calendar)
            let next = at(7, day: 5)
            let day = MyDay.make(today: snapshot(protein: 195).display(with: [], now: next, calendar: calendar),
                                 insights: insights().display(now: next, calendar: calendar),
                                 miles: 0, mileGoal: 1, mileStreak: 5, store: store, now: next, calendar: calendar)
            XCTAssertEqual(day.call.level, .waiting)
            XCTAssertEqual(day.doneCount, 0)
        }
    }
}
