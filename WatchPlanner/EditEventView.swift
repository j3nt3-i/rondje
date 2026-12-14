import SwiftUI

// Edit a goal's name, big day and the time you aim for.

struct EditEventView: View {
    let original: TrainingSchedule
    var onSave: (_ newName: String) -> Void = { _ in }

    @Environment(ScheduleStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var hasRaceDate = false
    @State private var raceDate = Date()
    @State private var aim = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naam", text: $name)
                        .font(.headline)
                    Toggle("De grote dag", isOn: $hasRaceDate.animation())
                    if hasRaceDate {
                        DatePicker("Datum", selection: $raceDate, displayedComponents: .date)
                        LabeledContent("Doeltijd") {
                            TextField("bijv. 1:55:00", text: $aim)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numbersAndPunctuation)
                        }
                    }
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(.orange)
                    } else if hasRaceDate {
                        aimFooter
                    }
                }
            }
            .navigationTitle("Doel wijzigen")
            .keyboardHidesOnDrag()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuleer") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar", action: save)
                        .bold()
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: fill)
        }
    }

    /// What Rondje reads in your aim, so "1:55" cannot be taken for 1 minute 55.
    @ViewBuilder
    private var aimFooter: some View {
        let typed = aim.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty {
            Text("Optioneel. Na de grote dag zie je hoe dicht je erbij zat.")
        } else if let seconds = FinishTime.seconds(from: typed) {
            Text("Je doel: \(FinishTime.spoken(seconds))", comment: "The aim time as Rondje reads it, like 1 u 55 min")
        } else {
            Text("Typ je doeltijd als 1:55:00 of 48:30.").foregroundStyle(.orange)
        }
    }

    private func fill() {
        name = original.name
        aim = original.aimSeconds.map(FinishTime.text) ?? ""
        if let day = original.raceDate.flatMap(ScheduleDates.day) {
            hasRaceDate = true
            raceDate = day
        } else {
            raceDate = Calendar.current.date(byAdding: .month, value: 2, to: .now) ?? .now
        }
    }

    private func save() {
        var e = original
        e.name = name.trimmingCharacters(in: .whitespaces)
        if hasRaceDate {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: raceDate)
            e.raceDate = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        } else {
            e.raceDate = nil
        }
        let typed = aim.trimmingCharacters(in: .whitespaces)
        if !hasRaceDate || typed.isEmpty {
            e.aimSeconds = nil
        } else if let seconds = FinishTime.seconds(from: typed) {
            e.aimSeconds = seconds
        } else {
            error = String(localized: "Typ je doeltijd als 1:55:00 of 48:30.")
            return
        }
        do {
            try store.update(original.name, to: e)
            onSave(e.name)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
