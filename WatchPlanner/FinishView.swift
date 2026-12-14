import SwiftUI

// Your goal, wrapped: a few pages to swipe after the big day. Your time, your aim, the road there,
// a short story by Apple Intelligence, and what comes next.

struct FinishView: View {
    @State var finish: GoalFinish
    /// Asks for a new goal, which starts once this screen closed.
    var onNewGoal: (() -> Void)?

    @Environment(ScheduleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var story: String?
    @State private var storyByAI = false
    @State private var aimText = ""
    @State private var aimProblem: String?
    @FocusState private var typingAim: Bool
    @State private var cheered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { finish.style.color }

    /// The pages to swipe; your aim only when Apple Health has your time.
    private var pages: [Int] { finish.seconds != nil ? [0, 1, 2, 3, 4] : [0, 2, 3, 4] }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages, id: \.self) { p in
                    pageView(p)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(p)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding { Optional(page) } set: { page = $0 ?? page })
        .scrollIndicators(.hidden)
        // Edge to edge, so the photo runs up under the status bar. The pages keep clear of it.
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            HStack(spacing: 8) {
                ForEach(pages, id: \.self) { p in
                    Circle()
                        .fill(p == page ? Color.white : Color.white.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.bottom, 8)
            .accessibilityHidden(true)
        }
        .overlay {
            if !reduceMotion { Confetti(colors: [color, .white, Theme.accent]).allowsHitTesting(false).ignoresSafeArea() }
        }
        .sensoryFeedback(.success, trigger: cheered)
        .onAppear { cheered = true }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("Sluit"))
            .padding(.trailing, 16)
        }
        .preferredColorScheme(.dark)
        .task { await writeStory() }
    }

    // MARK: - Pages

    @ViewBuilder
    private func pageView(_ p: Int) -> some View {
        switch p {
        case 0: finished
        case 1: aim
        case 2: road
        case 3: storyPage
        default: next
        }
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 0) {
            GoalPhoto(style: finish.style)
                .frame(height: 440)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Gefinisht!")
                    .font(.system(size: 56, weight: .black))
                    .fontWidth(.condensed)
                    .textCase(.uppercase)
                Text(verbatim: finish.name)
                    .font(.title3.bold())
                Text(Format.day(finish.raceDay))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let seconds = finish.seconds, let run = finish.run {
                    Text(FinishTime.text(seconds))
                        .font(.system(size: 64, weight: .black).monospacedDigit())
                        .fontWidth(.condensed)
                        .foregroundStyle(color)
                        .padding(.top, 14)
                    Text([run.km.flatMap { $0 > 0.05 ? DoneRun.kmText($0) : nil }, run.pace].compactMap { $0 }.joined(separator: " · "))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Rondje vond je race niet in Apple Health. Maar gefinisht is gefinisht.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.top, 14)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, -60)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 80)
    }

    private var aim: some View {
        page(title: Text("Je doeltijd")) {
            if let aimSeconds = finish.aim, let seconds = finish.seconds, let gap = finish.gap {
                VStack(alignment: .leading, spacing: 6) {
                    verdict(gap: gap, aim: aimSeconds)
                        .font(.system(size: 40, weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(gap <= 0 ? color : .white)
                    gapLine(gap)
                        .font(.title3.bold())
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 18) {
                    bar(Text("Je doel"), seconds: aimSeconds, longest: max(aimSeconds, seconds), tint: Color(white: 0.35))
                    bar(Text("Gelopen"), seconds: seconds, longest: max(aimSeconds, seconds), tint: color)
                }
                .padding(.top, 20)
            } else {
                Text("Had je een doeltijd?")
                    .font(.system(size: 40, weight: .black))
                    .fontWidth(.condensed)
                Text("Vul hem in, dan zie je hoe dicht je erbij zat.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    TextField("bijv. 1:55:00", text: $aimText)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($typingAim)
                        .submitLabel(.done)
                        .onSubmit(saveAim)
                        .font(.title3.monospacedDigit())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Theme.pill, in: Capsule())
                    Button(action: saveAim) {
                        Text("Bekijk")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(aimText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 10)
                if let aimProblem {
                    Text(aimProblem).font(.footnote).foregroundStyle(.orange)
                }
            }
        }
    }

    private var road: some View {
        page(title: Text("De weg ernaartoe")) {
            Text("\(finish.weeks) weken training", comment: "Number of weeks")
                .font(.system(size: 40, weight: .black))
                .fontWidth(.condensed)
            if finish.done > 0 {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    tile("\(finish.done)/\(finish.planned)", Text("trainingen gedaan"))
                    tile(DoneRun.kmText(finish.km), Text("gelopen"))
                    tile(DoneRun.timeText(finish.minutes), Text("onderweg"))
                    if let longest = finish.longestKm {
                        tile(DoneRun.kmText(longest), Text("langste loop"))
                    }
                }
                .padding(.top, 14)
            } else {
                Text("\(finish.planned) trainingen in je schema. Koppel Apple Health, dan zie je hier wat je ervan deed.", comment: "Number of planned trainings")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var storyPage: some View {
        page(title: Text("Jouw verhaal")) {
            if let story {
                Text(verbatim: story)
                    .font(.system(size: 26, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                if storyByAI {
                    Label("Geschreven door Apple Intelligence, op je iPhone", systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Je verhaal wordt geschreven…")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .animation(.easeOut(duration: 0.4), value: story)
    }

    private var next: some View {
        page(title: Text("Wat nu?")) {
            Text("Rust lekker uit. En daarna?")
                .font(.system(size: 40, weight: .black))
                .fontWidth(.condensed)
            Text("Je trainingen blijven staan tot je een nieuw doel kiest.")
                .foregroundStyle(.secondary)
            VStack(spacing: 14) {
                if onNewGoal != nil {
                    Button {
                        onNewGoal?()
                        dismiss()
                    } label: {
                        Label("Nieuw doel", systemImage: "flag")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button("Nog even nagenieten") { dismiss() }
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 24)
        }
    }

    // MARK: - Parts

    private func page<Content: View>(title: Text, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title
                .font(.subheadline.bold())
                .foregroundStyle(color)
                .textCase(.uppercase)
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 140)
        .padding(.bottom, 80)
    }

    private func verdict(gap: Int, aim: Int) -> Text {
        if gap <= 0 { return Text("Doel gehaald!") }
        // Within 3 percent of your aim.
        if Double(gap) <= Double(aim) * 0.03 { return Text("Op een haar na!") }
        return Text("Gefinisht, en dat telt")
    }

    private func gapLine(_ gap: Int) -> Text {
        if abs(gap) < 5 { return Text("Precies je doeltijd") }
        return gap < 0
            ? Text("\(FinishTime.gap(gap)) sneller", comment: "Time gap, like 2:14 min sneller")
            : Text("\(FinishTime.gap(gap)) boven je doel", comment: "Time gap, like 48 sec boven je doel")
    }

    private func bar(_ label: Text, seconds: Int, longest: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                label.font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(FinishTime.text(seconds)).font(.headline.monospacedDigit())
            }
            GeometryReader { g in
                Capsule()
                    .fill(tint)
                    .frame(width: max(12, g.size.width * CGFloat(seconds) / CGFloat(max(1, longest))))
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .combine)
    }

    private func tile(_ value: String, _ label: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: value)
                .font(.system(size: 28, weight: .black).monospacedDigit())
                .fontWidth(.condensed)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            label
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    private func writeStory() async {
        guard story == nil else { return }
        if let written = await WorkoutAI.finishStory(finish) {
            storyByAI = true
            story = written
        } else {
            story = finish.plainStory
        }
    }

    private func saveAim() {
        guard let seconds = FinishTime.seconds(from: aimText) else {
            aimProblem = String(localized: "Typ je doeltijd als 1:55:00 of 48:30.")
            return
        }
        aimProblem = nil
        typingAim = false
        if var e = store.event(named: finish.name) {
            e.aimSeconds = seconds
            try? store.update(finish.name, to: e)
        }
        withAnimation { finish.aim = seconds }
        // A new fact: the story is written again.
        story = nil
        storyByAI = false
        Task { await writeStory() }
    }
}

/// A short burst of confetti falling from the top, once.
private struct Confetti: View {
    let colors: [Color]
    @State private var start = Date.now

    private struct Piece {
        var x, delay, speed, drift, spin, size: Double
        var color: Int
    }

    private let pieces: [Piece] = {
        // The same burst every time: a fixed list, spread with a simple formula.
        (0..<70).map { i in
            let a = Double((i * 37) % 100) / 100, b = Double((i * 53) % 100) / 100, c = Double((i * 71) % 100) / 100
            return Piece(x: a, delay: b * 0.6, speed: 260 + c * 260, drift: (b - 0.5) * 120,
                         spin: (a - 0.5) * 12, size: 6 + c * 6, color: i % 3)
        }
    }()

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < 4 else { return }
                for p in pieces {
                    let time = t - p.delay
                    guard time > 0 else { continue }
                    let y = -20 + p.speed * time
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + p.drift * sin(time * 2 + p.x * 6)
                    var piece = ctx
                    piece.opacity = max(0, min(1, (4 - t) / 0.8))
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(p.spin * time))
                    piece.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)),
                               with: .color(colors[p.color % colors.count]))
                }
            }
        }
    }
}
