//
//  RitualChainTests.swift
//  DialedTests
//
//  Three a day keeps the day, one miss is forgiven, two start over, and
//  what you tick off survives the round trip between app and widget.
//

import XCTest
@testable import Dialed

final class RitualChainTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!
    private var store: RitualStore!

    override func setUp() {
        super.setUp()
        suite = "RitualChainTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        store = RitualStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
    }

    /// "K" kept, "m" missed, "o" day off, "." no record; the last is today.
    private func status(_ days: String) -> RitualChain.Status {
        var records: [String: RitualChain.Record] = [:]
        for (i, c) in days.enumerated() {
            let key = RitualChain.key(date(i + 1), calendar: calendar)
            switch c {
            case "K": records[key] = .init(done: ["a", "b", "c"], due: 5)
            case "m": records[key] = .init(done: ["a"], due: 5)
            case "o": records[key] = .init(done: [], due: 0)
            default: break
            }
        }
        return RitualChain.status(records: records, startedAt: date(1), today: date(days.count), calendar: calendar)
    }

    func testChainForgivesOneMissButNotTwo() {
        XCTAssertEqual(status("KKK").days, 3)
        XCTAssertEqual(status("KKmK").days, 3)
        XCTAssertEqual(status("KKmmK").days, 1)
        XCTAssertEqual(status("KK..K").days, 1)
        XCTAssertEqual(status("KKmKmK").days, 4)
        XCTAssertEqual(status("KKKKmm.").best, 4)
        XCTAssertEqual(status("KKKKmm.").days, 0)
    }

    func testTodayIsPendingUntilKept() {
        XCTAssertEqual(status("KKm").days, 2)
        XCTAssertFalse(status("KKm").atRisk)
        XCTAssertEqual(status("KK.").week.last, .pending)
        XCTAssertTrue(status("KKmm").atRisk)
        XCTAssertFalse(status("KKmK").atRisk)
        XCTAssertFalse(status(".").atRisk)
    }

    func testDaysOffNeitherCountNorBreak() {
        XCTAssertEqual(status("KKooK").days, 3)
        XCTAssertEqual(status("KmomK").days, 1)
    }

    func testNeededShrinksWithAShortList() {
        XCTAssertEqual(RitualChain.needed(due: 6), 3)
        XCTAssertEqual(RitualChain.needed(due: 2), 2)
        XCTAssertFalse(RitualChain.Record(done: [], due: 0).isKept)
        XCTAssertTrue(RitualChain.Record(done: ["a"], due: 1).isKept)
    }

    func testStoreRoundTripToggleAndSync() {
        XCTAssertFalse(store.isSetUp)
        store.save(RitualCatalog.starter, now: date(1, 9), calendar: calendar)
        store.reason = "Feel good in every photo"
        let again = RitualStore(defaults: defaults)
        XCTAssertTrue(again.isSetUp)
        XCTAssertEqual(again.rituals, RitualCatalog.starter)
        XCTAssertEqual(again.startedAt, date(1))
        XCTAssertEqual(again.reason, "Feel good in every photo")

        again.toggle("skinAM", on: date(1), due: 6, calendar: calendar)
        store.sync(day: date(1), facts: RitualFacts(done: [.mile, .water]), calendar: calendar)
        let key = RitualChain.key(date(1), calendar: calendar)
        XCTAssertEqual(store.records[key], .init(done: ["skinAM", "mile"], due: 6))   // water isn't on the list
        store.toggle("skinAM", on: date(1), due: 6, calendar: calendar)
        XCTAssertEqual(store.records[key]?.done, ["mile"])
    }

    func testDueFollowsWeekdaysRestDaysAndTheClock() {
        store.save(RitualCatalog.all, now: date(1), calendar: calendar)
        let friday = store.due(on: date(1), calendar: calendar).map(\.id)
        let sunday = store.due(on: date(3), workoutDue: false, calendar: calendar).map(\.id)
        XCTAssertFalse(friday.contains("groom"))
        XCTAssertTrue(sunday.contains("groom"))
        XCTAssertFalse(sunday.contains("workout"))
        XCTAssertLessThan(friday.firstIndex(of: "skinAM")!, friday.firstIndex(of: "skinPM")!)
    }

    func testCatalogIdsAreUniqueAndStarterCoversEveryArea() {
        XCTAssertEqual(Set(RitualCatalog.all.map(\.id)).count, RitualCatalog.all.count)
        XCTAssertEqual(RitualCatalog.starter.count, RitualCatalog.starterIDs.count)
        XCTAssertEqual(Set(RitualCatalog.starter.map(\.area)), Set(Ritual.Area.allCases))
    }
}
