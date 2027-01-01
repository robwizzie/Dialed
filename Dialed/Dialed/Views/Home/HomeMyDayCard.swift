//
//  HomeMyDayCard.swift
//  Dialed
//
//  The first thing on Home: what last night means for today, the one thing
//  to do next, and your own short list for body, look and life. Same coach
//  as the widgets (Shared/DayCoach.swift), and a tick in either place shows
//  up in both.
//

import SwiftUI
import WidgetKit

struct HomeMyDayCard: View {
    let inputs: MyDayInputs
    var onOpen: (WidgetLink) -> Void
    var onEdit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    /// Bumped after a tick here (or on a widget) to re-read the list.
    @State private var version = 0

    var body: some View {
        // Rechecked every few minutes so the next move follows the clock.
        SwiftUI.TimelineView(.periodic(from: .now, by: 300)) { context in
            let _ = version
            content(inputs.myDay(now: max(context.date, Date())))
        }
        .padding(18)
        .nekaCard()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { version += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: RitualStore.didChange)) { _ in
            version += 1
        }
    }

    private func content(_ day: MyDay) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            call(day)
            if let next = day.next { nextMove(next, day: day) }
            if day.isSetUp { list(day) } else { setUp }
        }
    }

    // MARK: - The call

    private func call(_ day: MyDay) -> some View {
        let look = Self.look(day.call.level)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                NekaIconBadge(systemName: look.icon, tint: look.tint, fill: look.fill, size: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Today")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Neka.inkSecondary)
                    Text(day.call.title)
                        .font(Neka.display(26, weight: .bold))
                        .foregroundColor(Neka.ink)
                }
                Spacer(minLength: 8)
                if day.chain.days > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .foregroundColor(day.chain.atRisk ? Neka.inkTertiary : Neka.orange)
                        Text("\(day.chain.days)")
                            .foregroundColor(Neka.ink)
                            .contentTransition(.numericText(value: Double(day.chain.days)))
                    }
                    .font(.system(size: 17, weight: .bold))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.chain.days) days kept")
                }
            }
            Text(day.call.change)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Neka.ink)
            Text(day.call.why)
                .font(.system(size: 13))
                .foregroundColor(Neka.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { onOpen(.body) }
    }

    static func look(_ level: DayCoach.Level) -> (icon: String, tint: Color, fill: Color) {
        switch level {
        case .waiting: return ("applewatch", Neka.inkSecondary, Neka.track)
        case .easy:    return ("leaf.fill", Neka.lavenderText, Neka.lavenderSoft)
        case .steady:  return ("equal", Neka.skyText, Neka.skySoft)
        case .ready:   return ("checkmark", Neka.greenText, Neka.greenSoft)
        case .primed:  return ("bolt.fill", Neka.orangeText, Neka.orangeSoft)
        }
    }

    // MARK: - Next move

    private func nextMove(_ move: DayCoach.Move, day: MyDay) -> some View {
        Button {
            if let id = move.ritualID {
                toggle(id, day: day)
            } else if let link = move.link {
                onOpen(link)
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: move.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(move.title)
                        .font(.system(size: 18, weight: .bold))
                        .multilineTextAlignment(.leading)
                    Text(move.detail)
                        .font(.system(size: 13))
                        .opacity(0.7)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if move.ritualID != nil {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 22, weight: .semibold))
                } else if move.link != nil {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .bold))
                }
            }
            .foregroundColor(Neka.onInk)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Neka.ink))
        }
        .buttonStyle(.dialedScale)
        .accessibilityLabel("Next: \(move.title). \(move.detail)")
    }

    // MARK: - Your list

    private func list(_ day: MyDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(day.statusLine)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(day.isKept ? Neka.greenText : Neka.ink)
                    .contentTransition(.opacity)
                Spacer(minLength: 8)
                week(day.chain.week)
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Neka.inkSecondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit my list")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(day.rows) { row in tick(row, day: day) }
            }
            if !day.reason.isEmpty {
                Text(day.reason)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Neka.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tick(_ row: MyDay.Row, day: MyDay) -> some View {
        let tint = Self.tint(row.ritual.area)
        return Button { toggle(row.id, day: day) } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(row.done ? Color.clear : tint.opacity(0.7), lineWidth: 2)
                    if row.done {
                        Circle().fill(tint)
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 22, height: 22)
                Text(row.ritual.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(row.done ? Neka.inkSecondary : Neka.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Neka.track))
        }
        .buttonStyle(.dialedScale)
        .disabled(row.seen)
        .accessibilityLabel(row.ritual.title)
        .accessibilityValue(row.done ? "Done" : "Not done")
    }

    private func week(_ days: [RitualChain.DayState]) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, state in
                Circle()
                    .fill(state == .kept ? Neka.green : (state == .missed ? Neka.muted : Color.clear))
                    .overlay(Circle().stroke(state == .pending ? Neka.green : (state == .off ? Neka.track : Color.clear), lineWidth: 1.5))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days.filter { $0 == .kept }.count) of the last 7 days kept")
    }

    static func tint(_ area: Ritual.Area) -> Color {
        switch area {
        case .body: return Neka.green
        case .look: return Neka.lavender
        case .life: return Neka.orange
        }
    }

    private var setUp: some View {
        Button(action: onEdit) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pick your daily list")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Neka.ink)
                    Text("A few things for your body, your look and your life. Three a day keeps the day.")
                        .font(.system(size: 12))
                        .foregroundColor(Neka.inkSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Neka.greenText)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Neka.greenSoft))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.dialedScale)
    }

    // MARK: - Ticking

    private func toggle(_ id: String, day: MyDay) {
        // Ticked for the day that's on screen, unless the day line passed.
        let today = WidgetBridge.logicalDay(for: Date())
        guard day.day == today else {
            version += 1
            return
        }
        RitualStore().toggle(id, on: today, due: day.rows.count)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { version += 1 }
        let keptNow = !day.isKept && inputs.myDay().isKept
        #if os(iOS)
        if keptNow {
            SmartReminders.cancelKeepMyDay()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        #endif
        WidgetCenter.shared.reloadAllTimelines()
    }
}
