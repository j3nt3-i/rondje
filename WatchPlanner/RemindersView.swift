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
                        Text("Met wat je gaat doen. De avond voor je race krijg je er ook een.")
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

/// Before Apple's question: why Rondje would like to send you something. Shown once.
struct RemindersIntro: View {
    @Environment(Reminders.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var asking = false

    /// You said no to the iPhone before.
    private var denied: Bool { reminders.status == .denied }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.black)
                            .frame(width: 64, height: 64)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                        Text("Mis geen training")
                            .font(.system(size: 34, weight: .bold))
                        Text("Mag Rondje je een seintje geven op de dagen dat je loopt?")
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        row("sun.max.fill", "Op de dag zelf",
                            "Een seintje in de ochtend met wat je gaat doen. Hoe laat kies je zelf.")
                        row("flag.checkered", "De avond voor je race",
                            "Nog één seintje: startnummer klaarleggen en op tijd naar bed.")
                        row("moon.zzz.fill", "Verder niks",
                            "Geen seintjes op rustdagen en geen reclame.")
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    Button {
                        if denied {
                            // The iPhone asks only once: from here on it is a switch in Settings.
                            reminders.on = true
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            dismiss()
                            return
                        }
                        asking = true
                        Task {
                            await reminders.turnOn()
                            if !reminders.on { reminders.declined = true }
                            dismiss()
                        }
                    } label: {
                        (denied ? Text("Zet aan in Instellingen") : Text("Zet aan"))
                            .font(.headline)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.accent, in: Capsule())
                    }
                    .disabled(asking)
                    Button("Niet nu") { dismiss() }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .disabled(asking)
                    (denied
                        ? Text("Meldingen van Rondje staan uit op je iPhone. Zet ze aan bij Meldingen en kom dan terug.")
                        : Text("Hierna vraagt je iPhone of Rondje meldingen mag sturen. Later aanpassen kan bij Herinneringen in het menu."))
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(.background)
            }
            .navigationTitle("Herinneringen")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(asking)
        // However you leave, it asks only once.
        .onDisappear { if !reminders.on { reminders.declined = true } }
    }

    private func row(_ icon: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
