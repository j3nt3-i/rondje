import SwiftUI

// Reminders and the Live Activity: on or off, and when.

struct RemindersView: View {
    @Environment(Reminders.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(Router.self) private var router
    @State private var sent = false

    var body: some View {
        @Bindable var reminders = reminders
        NavigationStack {
            Form {
                Section {
                    Toggle("Herinner me op de dag zelf", isOn: Binding(
                        get: { reminders.on },
                        set: { on in
                            if on { Task { await reminders.turnOn() } } else { reminders.on = false }
                        }))
                        .tint(Theme.accent)
                    if reminders.on {
                        DatePicker("Hoe laat", selection: time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if reminders.status == .denied {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Meldingen van Rondje staan uit op je iPhone.")
                            Button("Open Instellingen") {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            }
                            .font(.footnote.bold())
                        }
                    } else {
                        Text("Elke keer een andere tekst, met wat je gaat doen. De avond voor je race krijg je er ook een.")
                    }
                }

                Section {
                    Toggle("Live Activity op je lockscreen", isOn: $reminders.liveActivity)
                        .tint(Theme.accent)
                } footer: {
                    Text("Op een trainingsdag staat je training op je lockscreen zodra je Rondje opent of op de herinnering tikt. Heeft hij een route, dan tik je erop en zie je meteen de kaart.")
                }

                Section {
                    Button(sent ? "Komt eraan…" as LocalizedStringKey : "Stuur een voorbeeld", systemImage: "bell.badge") {
                        sent = true
                        Task {
                            await reminders.sendExample()
                            try? await Task.sleep(for: .seconds(6))
                            sent = false
                        }
                    }
                    .disabled(sent)
                } footer: {
                    Text("Over 5 seconden, zoals je hem krijgt voor je volgende training.")
                }
            }
            .navigationTitle("Herinneringen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klaar") { dismiss() }
                }
            }
            .task { await reminders.refreshStatus() }
            // A tap on the example opens the run, which is under this sheet.
            .onChange(of: router.target) { if router.target != nil { dismiss() } }
        }
    }

    private var time: Binding<Date> {
        Binding {
            ScheduleDates.calendar.date(bySettingHour: reminders.minutes / 60, minute: reminders.minutes % 60,
                                        second: 0, of: .now) ?? .now
        } set: { date in
            let c = ScheduleDates.calendar.dateComponents([.hour, .minute], from: date)
            reminders.minutes = (c.hour ?? 7) * 60 + (c.minute ?? 30)
        }
    }
}

/// On the goal screen while reminders are off: asks once.
struct RemindersCard: View {
    @Environment(Reminders.self) private var reminders

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Herinner me op de dag zelf", systemImage: "bell.fill")
                    .font(.headline)
                Text("Een seintje op de ochtend van elke training, elke keer met een andere tekst. Op de dag zelf staat je training ook op je lockscreen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    Button {
                        Task { await reminders.turnOn() }
                    } label: {
                        Text("Zet aan")
                            .font(.subheadline.bold())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.borderless)
                    Button("Niet nu") { withAnimation { reminders.declined = true } }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
    }
}
