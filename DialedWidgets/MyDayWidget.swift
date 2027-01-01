//
//  MyDayWidget.swift
//  DialedWidgets
//
//  The widget to look at every day: today's call, the next move, and your
//  list to tick off in place. Runs the same coach as Home
//  (Shared/DayCoach.swift). Small is the next move; medium adds your list;
//  large has the whole day. The Lock Screen gets a ring and the next move.
//

import AppIntents
import SwiftUI
import WidgetKit

struct DialedMyDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DialedMyDayWidget", provider: DialedProvider()) { entry in
            MyDayWidgetView(day: entry.myDay)
        }
        .configurationDisplayName("My day")
        .description("What today calls for, your next move, and your daily list to check off right here.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct MyDayWidgetView: View {
    let day: MyDay
    @Environment(\.widgetFamily) private var family

    /// Tapping the widget goes where the next move happens.
    private var destination: URL { (day.next?.link ?? .home).url }

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
                .widgetURL(WidgetLink.home.url)
        case .accessoryRectangular:
            rectangular
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(destination)
        case .accessoryInline:
            Label(day.next?.title ?? day.call.title, systemImage: day.next?.icon ?? "checkmark")
                .containerBackground(for: .widget) { Color.clear }
        case .systemLarge:
            large
                .dialedBackground(wash)
                .widgetURL(WidgetLink.home.url)
        case .systemMedium:
            medium
                .dialedBackground(wash)
                .widgetURL(destination)
        default:
            small
                .dialedBackground(wash)
                .widgetURL(destination)
        }
    }

    // MARK: - Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                callName(size: 13)
                Spacer(minLength: 2)
                streak
            }
            Spacer(minLength: 4)
            if let next = day.next {
                Image(systemName: next.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                Text(next.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 5)
            }
            Spacer(minLength: 6)
            progress
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    callName(size: 13)
                    streak
                }
                Spacer(minLength: 4)
                if let next = day.next {
                    Text(next.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(next.detail)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
                Spacer(minLength: 6)
                progress
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 5) {
                if day.rows.isEmpty {
                    pickList
                } else {
                    ForEach(openFirst.prefix(4)) { tick($0, height: 29) }
                    if day.rows.count < 4 { Spacer(minLength: 0) }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    callName(size: 24)
                    Spacer(minLength: 4)
                    streak
                }
                Text(day.call.change)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(day.call.why)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            if let next = day.next { nextMove(next) }

            if day.rows.isEmpty {
                pickList
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(openFirst.prefix(8)) { tick($0, height: 34) }
                }
            }
            Spacer(minLength: 0)
            HStack {
                progress
                Spacer(minLength: 8)
                week
            }
        }
    }

    /// A ritual ticks in place; anything else opens where it happens.
    @ViewBuilder
    private func nextMove(_ move: DayCoach.Move) -> some View {
        if let id = move.ritualID {
            Button(intent: ToggleRitualWidgetIntent(ritualID: id, due: day.rows.count)) {
                nextLabel(move, trailing: "checkmark.circle")
            }
            .buttonStyle(.plain)
        } else if let link = move.link {
            Link(destination: link.url) { nextLabel(move, trailing: "arrow.right") }
        } else {
            nextLabel(move, trailing: nil)
        }
    }

    private func nextLabel(_ move: DayCoach.Move, trailing: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: move.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                Text(move.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(move.detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.inkSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let trailing {
                Image(systemName: trailing)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .widgetTile(Theme.surface.opacity(0.9), radius: 16)
    }

    // MARK: - Pieces

    private var openFirst: [MyDay.Row] { day.rows.filter { !$0.done } + day.rows.filter(\.done) }

    private func callName(size: CGFloat) -> some View {
        Text(day.call.title)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .widgetAccentable()
    }

    @ViewBuilder
    private var streak: some View {
        if day.chain.days > 0 {
            HStack(spacing: 2) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(day.chain.atRisk ? Theme.inkTertiary : Theme.orange)
                Text("\(day.chain.days)")
                    .foregroundStyle(Theme.ink)
            }
            .font(.system(size: 12, weight: .bold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(day.chain.days) days kept")
        }
    }

    /// One pip per thing needed to keep the day.
    private var progress: some View {
        HStack(spacing: 6) {
            if day.isSetUp, day.needed > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<day.needed, id: \.self) { i in
                        Capsule()
                            .fill(i < day.doneCount ? Theme.green : Theme.track)
                            .frame(width: 14, height: 5)
                            .widgetAccentable(i < day.doneCount)
                    }
                }
            }
            Text(day.isSetUp ? shortStatus : "Pick your list")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var shortStatus: String {
        if day.rows.isEmpty { return "Nothing due" }
        return day.isKept ? "Day kept" : "\(day.left) to go"
    }

    @ViewBuilder
    private func tick(_ row: MyDay.Row, height: CGFloat) -> some View {
        if row.seen {
            tickLabel(row, height: height)
        } else {
            Button(intent: ToggleRitualWidgetIntent(ritualID: row.id, due: day.rows.count)) {
                tickLabel(row, height: height)
            }
            .buttonStyle(.plain)
        }
    }

    private func tickLabel(_ row: MyDay.Row, height: CGFloat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(areaTint(row.ritual.area))
                .widgetAccentable()
            Text(row.ritual.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(row.done ? Theme.inkSecondary : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .widgetTile(Theme.surface.opacity(0.65), radius: 10)
        .contentShape(Rectangle())
        .accessibilityValue(row.done ? "Done" : "Not done")
    }

    private var pickList: some View {
        Text(day.isSetUp ? "Nothing on your list today" : "Open Dialed to pick your daily list")
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var week: some View {
        HStack(spacing: 4) {
            ForEach(Array(day.chain.week.enumerated()), id: \.offset) { _, state in
                Circle()
                    .fill(state == .kept ? Theme.green : (state == .missed ? Theme.inkTertiary.opacity(0.5) : Color.clear))
                    .overlay(Circle().stroke(state == .pending ? Theme.green : (state == .off ? Theme.track : Color.clear),
                                             lineWidth: 1.5))
                    .frame(width: 9, height: 9)
                    .widgetAccentable(state == .kept)
            }
        }
        .accessibilityHidden(true)
    }

    private func areaTint(_ area: Ritual.Area) -> Color {
        switch area {
        case .body: return Theme.green
        case .look: return Theme.lavender
        case .life: return Theme.orange
        }
    }

    private var tint: Color {
        switch day.call.level {
        case .waiting: return Theme.inkSecondary
        case .easy:    return Theme.lavenderText
        case .steady:  return Theme.skyText
        case .ready:   return Theme.greenText
        case .primed:  return Theme.orangeText
        }
    }

    private var wash: Theme.Wash {
        switch day.call.level {
        case .waiting: return .paper
        case .easy:    return .lavender
        case .steady:  return .sky
        case .ready:   return .mint
        case .primed:  return .peach
        }
    }

    // MARK: - Lock Screen

    private var circular: some View {
        Gauge(value: day.progress) {
            Image(systemName: "checkmark")
        } currentValueLabel: {
            if day.isKept {
                Image(systemName: "checkmark").fontWeight(.bold)
            } else {
                Text("\(day.doneCount)/\(day.needed)")
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(day.call.title)
                Spacer(minLength: 2)
                if day.chain.days > 0 { Label("\(day.chain.days)", systemImage: "flame.fill") }
            }
            .font(.system(size: 13, weight: .semibold))
            .widgetAccentable()
            Text(day.next?.title ?? "You're on track")
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(day.isSetUp ? day.statusLine : day.call.change)
                .font(.system(size: 12))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

#Preview("Small", as: .systemSmall) { DialedMyDayWidget() } timeline: { DialedEntry.preview }
#Preview("Medium", as: .systemMedium) { DialedMyDayWidget() } timeline: { DialedEntry.preview }
#Preview("Large", as: .systemLarge) { DialedMyDayWidget() } timeline: { DialedEntry.preview }
