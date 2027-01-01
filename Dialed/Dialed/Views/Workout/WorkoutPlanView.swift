//
//  WorkoutPlanView.swift
//  Dialed
//
//  The basement plan, day by day: this week's strip, the
//  selected day's session with a "done" check, and the how-to sections.
//  Open it from Home (Today's workout card or the Today menu → Go to).
//

import SwiftUI
import SwiftData

/// Where the plan starts and ends, and which days are checked off.
enum WorkoutPlanStore {
    private static let startKey = "workout.startDate"
    static let doneKey = "workout.doneDays"

    /// First time you open the plan, unless set before.
    static var startDate: Date {
        if let saved = UserDefaults.standard.object(forKey: startKey) as? Date { return saved }
        let today = Calendar.current.startOfDay(for: Date())
        UserDefaults.standard.set(today, forKey: startKey)
        return today
    }

    /// Your goal day, else Nov 19, 2026.
    static var goalDate: Date {
        GoalEvent.load()?.date
            ?? Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 19))
            ?? Date()
    }

    static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The session for a day, after any swaps you made by training
    /// something else (see WeekPlanAdjuster) or took on readiness advice.
    static func session(on date: Date) -> WorkoutProgram.Session {
        ReadinessChoiceStore.overrideSession(for: date) ?? plannedSession(on: date)
    }

    /// The day's session from the plan and swaps, before readiness advice.
    static func plannedSession(on date: Date) -> WorkoutProgram.Session {
        WorkoutProgram.session(on: source(for: date), start: startDate, goal: goalDate)
    }

    // MARK: Swaps

    private static let swapsKey = "workout.swaps"

    /// dayKey → the day whose plan it now runs.
    static var swaps: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: swapsKey) as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: swapsKey) }
    }

    static func source(for day: Date) -> Date {
        guard let sourceKey = swaps[Self.key(day)], let d = Self.day(fromKey: sourceKey) else { return day }
        return d
    }

    static func isSwapped(_ day: Date) -> Bool { swaps[Self.key(day)] != nil }

    /// Trade two days' sessions.
    static func swap(_ a: Date, _ b: Date) {
        var all = swaps
        let sa = Self.key(source(for: a)), sb = Self.key(source(for: b))
        all[Self.key(a)] = sb == Self.key(a) ? nil : sb
        all[Self.key(b)] = sa == Self.key(b) ? nil : sa
        swaps = all
    }

    static func day(fromKey text: String) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
}

struct WorkoutPlanView: View {
    @AppStorage(WorkoutPlanStore.doneKey) private var doneRaw = ""
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var logging: LogTarget?
    /// Bumped when a save swaps days, so the week redraws.
    @State private var planVersion = 0
    @Query(sort: \PlanWorkoutLog.date, order: .reverse) private var logs: [PlanWorkoutLog]

    /// The plan day the logger sheet is open for.
    private struct LogTarget: Identifiable {
        let day: Date
        var id: String { WorkoutPlanStore.key(day) }
    }

    private let calendar = Calendar.current
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var start: Date { WorkoutPlanStore.startDate }
    private var goal: Date { WorkoutPlanStore.goalDate }
    private var done: Set<String> { Set(doneRaw.split(separator: ",").map(String.init)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                weekStrip.id(planVersion)
                sessionCard(for: selected).id("\(planVersion)-\(WorkoutPlanStore.key(selected))")
                progressLinks
                guide
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .nekaPageBackground()
        .navigationTitle("Workout plan")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $logging) { target in
            WorkoutLoggerView(day: target.day, session: WorkoutPlanStore.session(on: target.day),
                              onSaved: { planVersion += 1 })
        }
    }

    // MARK: - Progress links

    private var progressLinks: some View {
        VStack(spacing: 0) {
            NavigationLink { StrengthProgressView() } label: {
                linkRow(icon: "chart.line.uptrend.xyaxis", title: "Strength vs weight",
                        subtitle: "Estimated 1RM per lift next to your scale trend", tint: Neka.sky, fill: Neka.skySoft)
            }
            .buttonStyle(.plain)
            Divider().overlay(Neka.hairline).padding(.leading, 62)
            NavigationLink { ProgressPhotosView() } label: {
                linkRow(icon: "camera.fill", title: "Progress photos",
                        subtitle: "Same spot, same light, same pose — Sunday mornings", tint: Neka.lavender, fill: Neka.lavenderSoft)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .nekaCard()
    }

    private func linkRow(icon: String, title: String, subtitle: String, tint: Color, fill: Color) -> some View {
        HStack(spacing: 14) {
            NekaIconBadge(systemName: icon, tint: tint, fill: fill)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Neka.ink)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(Neka.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Neka.inkTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: - Header

    private var header: some View {
        let phase = WorkoutProgram.phase(on: today, start: start, goal: goal)
        let left = WorkoutProgram.daysToGoal(from: today, goal: goal)
        let thisWeek = week(containing: today)
        let weekDone = thisWeek.filter { done.contains(WorkoutPlanStore.key($0)) && WorkoutPlanStore.session(on: $0).kind != .rest }.count
        let weekPlanned = thisWeek.filter { WorkoutPlanStore.session(on: $0).kind != .rest }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NekaPill(text: phase.title.uppercased(), tint: Neka.green, fill: Neka.greenSoft)
                Spacer()
                Text(left >= 0 ? "\(left) day\(left == 1 ? "" : "s") to go"
                     : (WorkoutProgram.isLighterWeek(today, goal: goal) ? "Lighter week" : "Building week"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Neka.inkSecondary)
            }
            Text(left >= 0 ? (GoalEvent.load()?.name ?? "Wedding shred") : "Your weekly plan")
                .font(Neka.display(28, weight: .bold))
                .foregroundColor(Neka.ink)
            Text(phase.focus)
                .font(.system(size: 13))
                .foregroundColor(Neka.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                NekaProgressBar(progress: weekPlanned > 0 ? Double(weekDone) / Double(weekPlanned) : 0, tint: Neka.green, height: 6)
                Text("\(weekDone)/\(weekPlanned) this week")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Neka.inkSecondary)
                    .fixedSize()
            }
        }
        .padding(16)
        .nekaCard(wash: .mint)
    }

    // MARK: - Week strip

    /// Monday-to-Sunday of the selected day's week.
    private var weekDays: [Date] { week(containing: selected) }

    private func week(containing day: Date) -> [Date] {
        let weekday = calendar.component(.weekday, from: day)   // 1 = Sunday
        let back = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -back, to: day) ?? day
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var weekStrip: some View {
        HStack(spacing: 6) {
            Button { shiftWeek(-1) } label: { Image(systemName: "chevron.left") }
                .foregroundColor(Neka.inkSecondary)
            ForEach(weekDays, id: \.self) { day in
                let s = WorkoutPlanStore.session(on: day)
                let isDone = done.contains(WorkoutPlanStore.key(day))
                let isSelected = calendar.isDate(day, inSameDayAs: selected)
                Button { selected = day } label: {
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(calendar.isDate(day, inSameDayAs: today) ? Neka.green : Neka.inkTertiary)
                        ZStack {
                            Circle().fill(isDone ? Neka.green : (isSelected ? Neka.ink : Neka.track))
                            Image(systemName: isDone ? "checkmark" : s.symbol)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(isDone || isSelected ? Neka.onInk : Neka.inkSecondary)
                        }
                        .frame(width: 38, height: 38)
                        Text(day.formatted(.dateTime.day()))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Neka.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())): \(s.title)\(isDone ? ", done" : "")")
            }
            Button { shiftWeek(1) } label: { Image(systemName: "chevron.right") }
                .foregroundColor(Neka.inkSecondary)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .nekaCard()
    }

    private func shiftWeek(_ by: Int) {
        selected = calendar.date(byAdding: .day, value: by * 7, to: selected) ?? selected
    }

    // MARK: - Session

    private func sessionCard(for day: Date) -> some View {
        let s = WorkoutPlanStore.session(on: day)
        let key = WorkoutPlanStore.key(day)
        let isDone = done.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(calendar.isDate(day, inSameDayAs: today) ? "TODAY" : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(Neka.inkTertiary)
                    Text(s.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Neka.ink)
                    if WorkoutPlanStore.isSwapped(day) {
                        Label("Moved here to fit what you trained", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Neka.lavenderText)
                    }
                }
                Spacer()
                if s.minutes > 0 {
                    NekaPill(text: "\(s.minutes) min", tint: Neka.ink, fill: Neka.track)
                }
            }

            ForEach(s.exercises, id: \.self) { e in
                HStack {
                    Text(e.name)
                        .font(.system(size: 14))
                        .foregroundColor(Neka.ink)
                    Spacer(minLength: 8)
                    Text(e.prescription)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Neka.inkSecondary)
                }
                .padding(.vertical, 2)
            }

            if let walk = s.walk {
                Label(walk, systemImage: "figure.walk")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Neka.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Neka.orangeSoft))
            }
            ForEach(s.notes, id: \.self) { note in
                Text(note)
                    .font(.system(size: 12))
                    .foregroundColor(Neka.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if s.kind != .rest && s.kind != .event {
                let log = logs.first { $0.dayKey == key }
                Button { logging = LogTarget(day: day) } label: {
                    Label(log != nil ? "Edit workout log" : (calendar.isDate(day, inSameDayAs: today) ? "Start workout" : "Log workout"),
                          systemImage: log != nil ? "square.and.pencil" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.nekaPrimary)
                .disabled(day > today)
                if let log {
                    Text(loggedSummary(log))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Neka.green)
                }
            }
            if s.kind != .rest {
                Button { toggle(key) } label: {
                    Label(isDone ? "Done — nice work" : "Mark done without logging", systemImage: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isDone ? Neka.green : Neka.inkSecondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(day > today)
            }
        }
        .padding(16)
        .nekaCard()
    }

    private func loggedSummary(_ log: PlanWorkoutLog) -> String {
        var parts = ["Logged \(log.savedAt.formatted(.dateTime.hour().minute()))"]
        if let m = log.durationMinutes, m > 0 { parts.append("\(Int(m)) min") }
        if let d = log.distanceMiles, d > 0 { parts.append(String(format: "%.2f mi", d)) }
        if !log.notes.isEmpty { parts.append(log.notes) }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ key: String) {
        var set = done
        if set.contains(key) { set.remove(key) } else { set.insert(key) }
        doneRaw = set.sorted().joined(separator: ",")
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    // MARK: - Guide

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How it works")
                .font(Neka.title)
                .foregroundColor(Neka.ink)
            guideItem("calendar", "The week",
                      "Mon Strength A · Tue Bike · Wed Strength B · Thu long walk/run · Fri Circuit C · Sat Bike + long walk · Sun rest. A mile walked or run every day.")
            guideItem("bicycle", "Bike intervals",
                      "Weeks 1–2: 8 × (30 s hard / 90 s easy). Weeks 3–4: 10 × (40 s hard / 80 s easy). 5 min easy either side.")
            guideItem("figure.walk", "Mile a day",
                      "Walk or run at least a mile every single day — Dialed counts it from Apple Health. Week 1 brisk walks only; from week 2, Thursdays are 2 min jog / 3 min walk × 6–8.")
            guideItem("fork.knife", "Food & recovery",
                      "500–750 calories/day deficit (never under 1,500), ~190 g protein, 120 oz water, 7.5+ h sleep, no alcohol until the day.")
            guideItem("sparkles", "Event week",
                      "Last hard session 3 days out, then walks and one light session. No crash dieting, no cutting water, no new foods.")
        }
        .padding(16)
        .nekaCard()
    }

    private func guideItem(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Neka.ink)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Neka.track))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Neka.ink)
                Text(body)
                    .font(.system(size: 12))
                    .foregroundColor(Neka.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Home card: today's session at a glance, what your watch already
/// recorded, and a one-tap "I worked out" that opens the logger with the
/// times filled in.
struct HomeWorkoutCard: View {
    @AppStorage(WorkoutPlanStore.doneKey) private var doneRaw = ""
    @Environment(\.modelContext) private var context
    @State private var detected: [DetectedWorkout] = []
    @State private var lookedAt: Date?
    @StateObject private var signals = HealthDetailModel()
    @State private var advice: ReadinessCoach.Recommendation?
    @State private var choice: ReadinessChoiceStore.Choice?
    var onOpen: () -> Void
    var onLog: ([DetectedWorkout]) -> Void = { _ in }

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let s = WorkoutPlanStore.session(on: today)
        let key = WorkoutPlanStore.key(today)
        let isDone = doneRaw.split(separator: ",").contains { $0 == key }
        return VStack(alignment: .leading, spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 14) {
                    Image(systemName: isDone ? "checkmark" : s.symbol)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(isDone ? Neka.onInk : Neka.ink)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(isDone ? Neka.green : Neka.greenSoft))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isDone ? "TODAY'S WORKOUT · DONE" : "TODAY'S WORKOUT")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundColor(Neka.inkTertiary)
                        Text(s.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Neka.ink)
                            .lineLimit(1)
                        Text([s.minutes > 0 ? "\(s.minutes) min" : nil, s.walk].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundColor(Neka.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Neka.inkTertiary)
                }
            }
            .buttonStyle(.plain)

            if let advice, !isDone {
                ReadinessAdviceView(
                    advice: advice, choice: choice,
                    onUse: { decide(advice, applied: true) },
                    onKeep: { decide(advice, applied: false) },
                    onUndo: {
                        ReadinessAdvice.undo(day: today)
                        withAnimation { choice = nil }
                    })
                    .transition(.opacity)
            }

            ForEach(detected) { w in
                HStack(spacing: 8) {
                    Image(systemName: w.isCardio ? WorkoutLoggerView.cardioSymbol(WorkoutDetector.title(for: w.kind)) : "dumbbell.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Neka.greenText)
                    Text(detectedLine(w))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Neka.inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }

            Button { onLog(detected) } label: {
                HStack(spacing: 6) {
                    Image(systemName: isDone ? "square.and.pencil" : (detected.isEmpty ? "plus" : "checkmark"))
                    Text(isDone ? "Edit today's log" : (detected.isEmpty ? "I worked out" : "Log what you did"))
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(isDone ? Neka.ink : Neka.onInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Capsule().fill(isDone ? Neka.track : Neka.ink))
            }
            .buttonStyle(.dialedScale)
        }
        .padding(14)
        .nekaCard(wash: .mint)
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .dialedDataDidChange)) { _ in
            // Autosave posts this every few seconds; health doesn't change that fast.
            if Date().timeIntervalSince(lookedAt ?? .distantPast) > 120 { Task { await refresh() } }
        }
    }

    /// "Apple Watch · Strength 6:15–6:45 PM · 210 cal"
    private func detectedLine(_ w: DetectedWorkout) -> String {
        var parts = ["\(w.source) · \(w.title) \(w.timeText)"]
        if let mi = w.miles { parts.append(String(format: "%.2f mi", mi)) }
        if let cal = w.calories, cal > 0 { parts.append("\(cal) cal") }
        return parts.joined(separator: " · ")
    }

    private func refresh() async {
        lookedAt = Date()
        let found = await WorkoutDetector.workouts(on: Date(), context: context)
        withAnimation(.easeOut(duration: 0.25)) { detected = found }
        await loadAdvice()
    }

    /// Today's readiness → advice; cached so the logger shows the same.
    private func loadAdvice() async {
        let today = Calendar.current.startOfDay(for: Date())
        signals.day = today
        await signals.loadSignals(context: context)
        let illness = (signals.illness?.level ?? .clear) >= .watch
        let sleep = signals.lastNight.map(HealthInsights.sleepScore)
        ReadinessChoiceStore.cacheReadiness(signals.readiness, illness: illness, sleep: sleep, day: today)
        let made = ReadinessAdvice.make(readiness: signals.readiness, illness: illness, sleep: sleep, day: today, context: context)
        withAnimation(.easeOut(duration: 0.25)) {
            advice = made
            choice = ReadinessChoiceStore.choice(for: today)
        }
    }

    private func decide(_ advice: ReadinessCoach.Recommendation, applied: Bool) {
        let today = Calendar.current.startOfDay(for: Date())
        ReadinessAdvice.choose(advice, applied: applied, day: today)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { choice = ReadinessChoiceStore.choice(for: today) }
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}
