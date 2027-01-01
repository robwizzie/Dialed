//
//  RitualsEditorView.swift
//  Dialed
//
//  Choose what goes on My day: a few things for your body, your look and
//  your life, plus anything of your own, and one line on why. Nothing is
//  saved until Done.
//

import SwiftUI
import WidgetKit

struct RitualsEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String>
    @State private var mine: [Ritual]
    @State private var reason: String
    @State private var drafts: [Ritual.Area: String] = [:]

    init() {
        let store = RitualStore()
        let saved = store.rituals
        let known = Set(RitualCatalog.all.map(\.id))
        _picked = State(initialValue: store.isSetUp ? Set(saved.map(\.id)) : RitualCatalog.starterIDs)
        _mine = State(initialValue: saved.filter { !known.contains($0.id) })
        _reason = State(initialValue: store.reason)
    }

    private var chosen: [Ritual] { (RitualCatalog.all + mine).filter { picked.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Why I'm doing this", text: $reason, axis: .vertical)
                        .lineLimit(1...3)
                } footer: {
                    Text("Shows under your list on the days you need it.")
                }
                ForEach(Ritual.Area.allCases) { area in
                    section(area)
                }
            }
            .navigationTitle("My day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .fontWeight(.semibold)
                        .disabled(chosen.isEmpty && draftsAreEmpty)
                }
            }
        }
    }

    private func section(_ area: Ritual.Area) -> some View {
        Section {
            ForEach((RitualCatalog.all + mine).filter { $0.area == area }) { ritual in
                row(ritual)
            }
            TextField("Add your own", text: draft(area))
                .submitLabel(.done)
                .onSubmit { add(area) }
        } header: {
            Text("\(area.title): \(area.subtitle.lowercased())")
        } footer: {
            if area == .life {
                Text("Any three keep the day. Miss one day and your streak survives; miss two in a row and it starts over. Untick one of your own to remove it.")
            }
        }
    }

    private func row(_ ritual: Ritual) -> some View {
        let on = picked.contains(ritual.id)
        return Button {
            if on { picked.remove(ritual.id) } else { picked.insert(ritual.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: ritual.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HomeMyDayCard.tint(ritual.area))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ritual.title)
                        .foregroundColor(Neka.ink)
                    if let note = note(ritual) {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundColor(Neka.inkSecondary)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21))
                    .foregroundColor(on ? Neka.green : Neka.inkTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(on ? "On my list" : "Not on my list")
    }

    private func note(_ ritual: Ritual) -> String? {
        if ritual.auto == .workout { return "Checks itself off. Skipped on rest days" }
        if ritual.auto != nil { return "Checks itself off" }
        if let days = ritual.weekdays?.sorted(), !days.isEmpty {
            return days.map { Calendar.current.weekdaySymbols[$0 - 1] + "s" }.joined(separator: ", ")
        }
        return nil
    }

    // MARK: - Your own

    private func draft(_ area: Ritual.Area) -> Binding<String> {
        Binding(get: { drafts[area] ?? "" }, set: { drafts[area] = $0 })
    }

    private var draftsAreEmpty: Bool {
        drafts.values.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func add(_ area: Ritual.Area) {
        let title = (drafts[area] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let ritual = Ritual(id: "mine.\(UUID().uuidString)", title: title, icon: "star.fill", area: area)
        mine.append(ritual)
        picked.insert(ritual.id)
        drafts[area] = ""
    }

    private func save() {
        // Something typed but not submitted still counts.
        Ritual.Area.allCases.forEach(add)
        let store = RitualStore()
        store.reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        store.save(chosen)
        WidgetCenter.shared.reloadAllTimelines()
        dismiss()
    }
}
