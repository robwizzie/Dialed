//
//  WidgetSync.swift
//  Dialed
//
//  App side of the widget handshake (Shared/WidgetBridge.swift). Whenever
//  the app comes forward or data changes it: logs the widget taps waiting
//  in the shared queue through QuickLogService, writes a fresh snapshot of
//  today, and asks WidgetKit to redraw. Without the App Group (not yet
//  provisioned) the bridge is a no-op and this quietly does nothing.
//

import SwiftUI
import SwiftData
import WidgetKit

@MainActor
enum WidgetSync {
    private static var isRunning = false
    private static var runAgain = false

    static func refresh(context: ModelContext) async {
        // Logging below posts dialedDataDidChange, which calls back in here;
        // coalesce those into one extra pass instead of overlapping runs.
        guard !isRunning else {
            runAgain = true
            return
        }
        isRunning = true
        defer { isRunning = false }

        repeat {
            runAgain = false
            await runOnce(context: context)
        } while runAgain
    }

    private static func runOnce(context: ModelContext) async {
        let bridge = WidgetBridge()

        // (a) Widget taps → real logs (saved, mirrored to Health).
        for log in bridge.drain() {
            switch log.kind {
            case .water:
                if let oz = log.amount, oz > 0 {
                    QuickLogService.logWater(oz, at: log.date, context: context)
                }
            case .favorite:
                if let id = log.favoriteID, let meal = QuickLogService.favorite(id: id) {
                    QuickLogService.logFavorite(meal, at: log.date, context: context)
                }
            }
        }

        // (b) Fresh snapshot for the widget.
        if bridge.isAvailable {
            let totals = await QuickLogService.todayTotalsIncludingHealth(context: context)
            bridge.writeSnapshot(snapshot(from: totals, meals: todayMeals(context: context)))
        }

        // (c) Redraw, and keep Siri's "Log <favorite>" phrases current.
        WidgetCenter.shared.reloadAllTimelines()
        DialedShortcuts.updateAppShortcutParameters()
    }

    static func snapshot(from totals: QuickLogService.Totals, meals: [WidgetMeal] = [], now: Date = Date()) -> WidgetSnapshot {
        WidgetSnapshot(
            waterOz: totals.waterOz,
            waterTargetOz: totals.waterTargetOz,
            protein: totals.protein,
            proteinTarget: totals.proteinTarget,
            calories: totals.calories,
            calorieTarget: totals.calorieTarget,
            favorites: QuickLogService.favorites().prefix(4).map {
                WidgetFavorite(id: $0.id, name: $0.name, calories: $0.calories, protein: $0.proteinGrams)
            },
            updatedAt: now,
            meals: meals
        )
    }

    /// Meals logged in Dialed today, oldest first.
    private static func todayMeals(context: ModelContext, now: Date = Date()) -> [WidgetMeal] {
        let logical = Calendar.current.logicalStartOfDay(for: now)
        let meal = ContextEvent.Kind.meal.rawValue
        let events = (try? context.fetch(FetchDescriptor<ContextEvent>(
            predicate: #Predicate { $0.logicalDate == logical && $0.kindRaw == meal },
            sortBy: [SortDescriptor(\.timestamp)]))) ?? []
        return events.map {
            WidgetMeal(name: $0.mealName, calories: $0.value ?? 0, protein: $0.secondaryValue ?? 0, time: $0.timestamp)
        }
    }

    // MARK: - Insights

    /// Home's latest read of the day (activity, recovery, weight, score,
    /// challenge) plus today's mood avatar → the data widgets.
    static func publish(_ home: HomeViewModel, insights: WidgetInsights, avatar: UIImage?) {
        let bridge = WidgetBridge()
        guard bridge.isAvailable else { return }
        bridge.writeInsights(insights)
        WidgetBridge.writeAvatar(avatar.flatMap(thumbnail))
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func insights(from home: HomeViewModel, signals: HealthDetailModel, context: ModelContext,
                         now: Date = Date()) -> WidgetInsights {
        let score = home.moodReading.map { reading in
            WidgetInsights.Score(
                value: reading.score,
                mood: reading.mood.rawValue,
                title: reading.mood.title,
                emoji: reading.mood.emoji,
                tagline: reading.mood.tagline,
                accentHex: reading.mood.accentHex,
                parts: reading.components.map { .init(name: $0.name, points: $0.points, maxPoints: $0.maxPoints) },
                boost: reading.boosts.first?.action
            )
        }

        var challenge: WidgetInsights.Challenge?
        if let c = home.challenge, let p = home.progress {
            let percent = c.scoring == .percent
            let leader: String
            switch p.leader {
            case .you:     leader = "you"
            case .friend:  leader = "friend"
            case .tied:    leader = "tied"
            case .unknown: leader = "unknown"
            }
            challenge = WidgetInsights.Challenge(
                friendName: c.friendDisplayName,
                scoresPercent: percent,
                youLost: percent ? p.lostPercent : p.lostLbs,
                friendLost: p.friend.map { percent ? $0.lostPercent : $0.lostLbs },
                leader: leader,
                margin: p.margin,
                dayNumber: p.dayNumber,
                totalDays: p.totalDays,
                daysLeft: p.daysLeft,
                goalLossLbs: p.goalLossLbs,
                lostLbs: p.lostLbs,
                weighedInToday: p.weighedInToday,
                weighInStreak: p.weighInStreak,
                neededPace: home.race?.result.needed,
                yourPace: home.race?.result.current,
                raceStatus: home.race.map { r -> String in
                    switch r.result.status {
                    case .ahead:   return "ahead"
                    case .onTrack: return "onTrack"
                    case .behind:  return "behind"
                    case .unknown: return "unknown"
                    }
                }
            )
        }

        let goal = home.goalEvent.flatMap { event in
            event.date > now
                ? WidgetInsights.Goal(name: event.name, date: event.date, projectedWeight: home.goalProjection?.weight)
                : nil
        }

        var out = WidgetInsights(
            steps: home.steps,
            stepGoal: home.stepGoal,
            stepsWeek: home.stepsSeries,
            waterWeek: home.waterWeek,
            sleepHours: home.sleepHours,
            sleepWeek: home.sleepSeries,
            hrv: home.hrv,
            hrvBaseline: home.hrvBaseline,
            restingHR: home.restingHR,
            weight: home.latestWeight?.pounds,
            weightTrend: WeightChallengeEngine.dailySeries(home.weightReadings).suffix(14).map(\.trend),
            score: score,
            challenge: challenge,
            goal: goal,
            updatedAt: now,
            miles: home.milesToday,
            mileStreak: home.mileStreak
        )
        apply(signals, to: &out)
        // After midnight Home is already on the new date, but it's still the
        // same day for you: keep the read you've been living with.
        if out.bodyDay == nil, let old = WidgetBridge().readInsights(),
           old.bodyDay == WidgetBridge.logicalDay(for: now) {
            out.bodyDay = old.bodyDay
            out.sleepHours = old.sleepHours
            out.readiness = old.readiness
            out.illness = old.illness
        }
        applyTraining(context: context, now: now, to: &out)
        out.weighedInToday = home.latestWeight.map { Calendar.current.isDate($0.date, inSameDayAs: now) }
        return out
    }

    // MARK: - My day

    /// Last night, only when it has actually synced: an older night stays
    /// dated as such, so nothing calls today from it.
    private static func apply(_ signals: HealthDetailModel, to out: inout WidgetInsights) {
        guard let night = signals.lastNight else { return }
        out.bodyDay = night.wakeDay
        out.sleepHours = night.hours
        out.readiness = signals.readiness
        out.illness = signals.illness.map { $0.level >= .watch } ?? false
    }

    private static func applyTraining(context: ModelContext, now: Date, to out: inout WidgetInsights) {
        let calendar = Calendar.current
        let day = calendar.logicalStartOfDay(for: now)
        let session = WorkoutPlanStore.session(on: day)
        let due = session.kind != .rest && session.kind != .event
        out.workoutTitle = due ? session.title : nil
        out.workoutIsHard = session.kind == .strength || session.kind == .bike

        let key = WorkoutPlanStore.key(day)
        let ticked = WeeklyReview.workoutKeys(UserDefaults.standard.string(forKey: WorkoutPlanStore.doneKey) ?? "").contains(key)
        let workout = ContextEvent.Kind.workout.rawValue
        let events = (try? context.fetchCount(FetchDescriptor<ContextEvent>(
            predicate: #Predicate { $0.logicalDate == day && $0.kindRaw == workout }))) ?? 0
        out.workoutDone = ticked || events > 0 || PlanWorkoutLogStore.log(for: key, context: context) != nil

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: day),
           let bed = WakeSchedule.load().bedtime(before: tomorrow, calendar: calendar) {
            let c = calendar.dateComponents([.hour, .minute], from: bed)
            out.bedtimeMinutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    /// Home's live numbers in the widgets' shape, so both run the same coach.
    static func myDayInputs(from home: HomeViewModel, insights: WidgetInsights, now: Date = Date()) -> MyDayInputs {
        let snapshot = WidgetSnapshot(
            waterOz: home.waterOz, waterTargetOz: home.waterTargetOz,
            protein: home.proteinGrams, proteinTarget: home.proteinTarget,
            calories: home.caloriesIn, calorieTarget: home.calorieBudget,
            favorites: [], updatedAt: now)
        return MyDayInputs(today: snapshot, insights: insights, miles: home.milesToday,
                           mileGoal: home.mileGoal, mileStreak: home.mileStreak)
    }

    /// What was last published, so My day is on screen the moment the app
    /// opens instead of after a sync. Nil before Home's first refresh.
    nonisolated static func cachedMyDay(now: Date = Date()) -> MyDayInputs? {
        let bridge = WidgetBridge()
        guard let snapshot = bridge.readSnapshot(), let insights = bridge.readInsights() else { return nil }
        let goal = MileSettings.load().goalMiles
        let mile = MileHistory.load()
        return MyDayInputs(today: snapshot.display(with: bridge.pending(), now: now), insights: insights.display(now: now),
                           miles: mile?.last(7, today: now).last?.miles ?? 0, mileGoal: goal,
                           mileStreak: mile?.currentStreak(today: now, goal: goal) ?? 0)
    }

    private static let backfillKey = "rituals.backfilledOn"

    /// Writes what Dialed saw today into the chain and, once a day, fills in
    /// the week behind it, so a day you hit without opening the app counts.
    static func recordMyDay(_ inputs: MyDayInputs, context: ModelContext, now: Date = Date()) async {
        let store = RitualStore()
        guard store.isSetUp else { return }
        let calendar = Calendar.current
        let today = calendar.logicalStartOfDay(for: now)
        store.sync(day: today, facts: inputs.ritualFacts(now: now), isDayOff: EventModeStore.isEventDay(today))

        let key = WorkoutPlanStore.key(today)
        guard UserDefaults.standard.string(forKey: backfillKey) != key else { return }
        UserDefaults.standard.set(key, forKey: backfillKey)
        let started = store.startedAt ?? today
        for d in await GameService.habitDays(context: context, count: 8, now: now) where d.date >= started && d.date < today {
            var done: Set<Ritual.Auto> = []
            if d.mileDone { done.insert(.mile) }
            if d.workout { done.insert(.workout) }
            if d.proteinHit { done.insert(.protein) }
            if d.waterHit { done.insert(.water) }
            if d.logged { done.insert(.foodLog) }
            if d.weighedIn { done.insert(.weighIn) }
            let planned = WorkoutPlanStore.session(on: d.date).kind
            store.sync(day: d.date, facts: RitualFacts(done: done, workoutDue: d.workout || (planned != .rest && planned != .event)),
                       isDayOff: d.exempt)
        }
    }

    // MARK: - Background

    /// From the background refresh: pull last night off the watch and redraw
    /// the widgets, so they're right before you've opened anything. With the
    /// phone locked Apple Health can't be read, so its numbers are left
    /// alone rather than published as zeros.
    static func refreshInBackground(context: ModelContext, now: Date = Date()) async {
        let bridge = WidgetBridge()
        guard bridge.isAvailable, var insights = bridge.readInsights()?.display(now: now) else { return }

        var watchSteps: [Date: Double] = [:]
        if GoogleHealthSyncService.isConnected {
            let watch = GoogleHealthSyncService(modelContext: context)
            await watch.sync(days: 2)
            watchSteps = await watch.fetchLive().stepsByDay
        }
        guard !Task.isCancelled else { return }
        let signals = HealthDetailModel()
        await signals.loadSignals(context: context)
        apply(signals, to: &insights)
        if signals.lastNight != nil { insights.hrv = signals.value(on: signals.hrv) ?? insights.hrv }
        applyTraining(context: context, now: now, to: &insights)

        let today = Calendar.current.startOfDay(for: now)
        if let steps = try? await HealthKitManager.shared.fetchDailySums(.stepCount, unit: .count(), days: 1) {
            insights.steps = max(insights.steps, Int(max(steps[today] ?? 0, watchSteps[today] ?? 0)))
            // Without the watch's steps a watch-only mile would shrink.
            if !GoogleHealthSyncService.isConnected || !watchSteps.isEmpty {
                let mile = await MileHistoryService.update(context: context, extraSteps: watchSteps, now: now)
                insights.miles = mile.last(7, today: now).last?.miles ?? insights.miles
            }
            let totals = await QuickLogService.todayTotalsIncludingHealth(context: context)
            if !Task.isCancelled {
                bridge.writeSnapshot(snapshot(from: totals, meals: todayMeals(context: context)))
            }
        }
        guard !Task.isCancelled else { return }
        insights.updatedAt = now
        bridge.writeInsights(insights)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Widgets have a tight memory budget — keep the avatar small.
    private static func thumbnail(_ image: UIImage) -> Data? {
        let side: CGFloat = 360
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return small.jpegData(compressionQuality: 0.8)
    }
}

/// What My day is worked out from (see MyDay.make).
struct MyDayInputs: Equatable {
    var today: WidgetSnapshot
    var insights: WidgetInsights
    var miles: Double
    var mileGoal: Double
    var mileStreak: Int

    func myDay(now: Date = Date()) -> MyDay {
        MyDay.make(today: today, insights: insights, miles: miles, mileGoal: mileGoal, mileStreak: mileStreak, now: now)
    }

    func ritualFacts(now: Date = Date()) -> RitualFacts {
        let facts = MyDay.facts(today: today, insights: insights, miles: miles, mileGoal: mileGoal,
                                mileStreak: mileStreak, now: now)
        return MyDay.ritualFacts(facts, today: today, weighedIn: insights.weighedInToday ?? false)
    }
}

// MARK: - Hook

private struct WidgetSyncModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await WidgetSync.refresh(context: modelContext) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await WidgetSync.refresh(context: modelContext) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .dialedDataDidChange)) { _ in
                Task { await WidgetSync.refresh(context: modelContext) }
            }
    }
}

extension View {
    /// Keep the home-screen widget and its tap queue in step with the app.
    func widgetSync() -> some View {
        modifier(WidgetSyncModifier())
    }
}
