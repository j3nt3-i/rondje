import SwiftUI

// Your goal, wrapped, as a story: bright full-screen cards that move on by themselves. Tap right for
// the next one, left for the one before. Your time, your aim, the road there, a short story by
// Apple Intelligence, and what comes next. With confetti.

struct FinishView: View {
    @State var finish: GoalFinish
    /// Asks for a new goal, which starts once this screen closed.
    var onNewGoal: (() -> Void)?

    @Environment(ScheduleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var index = 0
    /// How far the current card's bar is filled.
    @State private var progress = 0.0
    /// Bumped to start a card's clock again.
    @State private var clock = 0
    /// Bumped for a burst of confetti.
    @State private var burst = 0
    @State private var width: CGFloat = 400
    @State private var story: String?
    @State private var storyByAI = false
    @State private var aimText = ""
    @State private var aimProblem: String?
    @State private var aimForm: CGRect = .zero
    @FocusState private var typingAim: Bool

    enum Card: Hashable { case intro, time, aim, road, story, next }

    private var cards: [Card] {
        finish.seconds != nil ? [.intro, .time, .aim, .road, .story, .next] : [.intro, .road, .story, .next]
    }

    private var card: Card { cards[min(index, cards.count - 1)] }

    var body: some View {
        ZStack {
            Glow(look: look(card), still: reduceMotion)
                .ignoresSafeArea()
                .id(card)
                .transition(.opacity)
            content(card)
                .id(card)
                .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 1.06)))
            if burst > 0, !reduceMotion {
                ConfettiBurst()
                    .id(burst)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(look(card).ink)
        .overlay(alignment: .top) { topBar }
        .coordinateSpace(.named("story"))
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .named("story")) { tap(at: $0) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .sensoryFeedback(.success, trigger: burst)
        .sensoryFeedback(.selection, trigger: index)
        .task { await writeStory() }
        .task(id: clock) { await runClock() }
    }

    // MARK: - Story mechanics

    /// Seconds a card stays, or nil when it waits for you.
    private func duration(_ card: Card) -> Double? {
        if voiceOver { return nil }
        switch card {
        case .intro: return 4.5
        case .time: return 5
        case .aim: return finish.aim == nil ? nil : 5.5
        case .road: return finish.done > 0 ? 7 : 5
        case .story:
            guard let story else { return nil }
            return max(6, Double(story.split(separator: " ").count) * 0.32 + 2.5)
        case .next: return nil
        }
    }

    private func runClock() async {
        progress = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            guard let d = duration(card), !typingAim else { continue }
            progress = min(1, progress + 0.05 / d)
            if progress >= 1 {
                go(to: index + 1)
                return
            }
        }
    }

    private func go(to i: Int) {
        guard cards.indices.contains(i) else { return }
        typingAim = false
        withAnimation(.easeInOut(duration: 0.35)) { index = i }
        clock += 1
    }

    /// Left: the card before. Right: the next one. Not on the field for your aim.
    private func tap(at point: CGPoint) {
        if aimForm.insetBy(dx: -10, dy: -20).contains(point) { return }
        if typingAim {
            typingAim = false
            return
        }
        if point.x < width * 0.3 {
            if index == 0 { clock += 1 } else { go(to: index - 1) }
        } else {
            go(to: index + 1)
        }
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(cards.indices, id: \.self) { i in
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.3))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white)
                                    .frame(width: g.size.width * (i < index ? 1 : i == index ? progress : 0))
                            }
                    }
                    .frame(height: 3)
                }
            }
            .animation(.linear(duration: 0.05), value: progress)
            .accessibilityHidden(true)
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.25), in: Circle())
                }
                .accessibilityLabel(Text("Sluit"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - Cards

    @ViewBuilder
    private func content(_ card: Card) -> some View {
        switch card {
        case .intro: intro
        case .time: time
        case .aim: aim
        case .road: road
        case .story: storyCard
        case .next: next
        }
    }

    private var intro: some View {
        ZStack(alignment: .bottomLeading) {
            KenBurns { GoalPhoto(style: finish.style) }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            // The goal's colour glowing up from below.
            LinearGradient(colors: [.clear, finish.style.color.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 4) {
                Text("Je hebt het")
                    .font(.system(size: 50, weight: .black))
                    .fontWidth(.condensed)
                    .modifier(Pop(delay: 0.2))
                Text("gedaan!")
                    .font(.system(size: 92, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(finish.style.color)
                    .shadow(color: finish.style.color.opacity(0.6), radius: 24)
                    .modifier(Stamp(delay: 0.45))
                Text(verbatim: "\(finish.name) · \(Format.shortDay(finish.raceDay))")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.16), in: Capsule())
                    .padding(.top, 10)
                    .modifier(Pop(delay: 0.9))
                if finish.run == nil {
                    Text("Rondje vond je race niet in Apple Health. Maar gefinisht is gefinisht.")
                        .font(.subheadline)
                        .opacity(0.8)
                        .padding(.top, 8)
                        .modifier(Pop(delay: 1.2))
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 70)
        }
        .onAppear { burst += 1 }
    }

    private var time: some View {
        let l = look(.time)
        return cardStack(Text("Je finishtijd")) {
            if let seconds = finish.seconds {
                CountUp(to: Double(seconds), duration: 1.8) { FinishTime.text(Int($0)) }
                    .font(.system(size: 96, weight: .black).monospacedDigit())
                    .fontWidth(.condensed)
                    .foregroundStyle(l.pop)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: l.pop.opacity(0.5), radius: 20)
                    .modifier(Pop(delay: 0.1))
            }
            HStack(spacing: 10) {
                if let km = finish.run?.km, km > 0.05 { pill(DoneRun.kmText(km), icon: "point.topleft.down.to.point.bottomright.curvepath") }
                if let pace = finish.run?.pace { pill(pace, icon: "speedometer") }
            }
            .padding(.top, 8)
            .modifier(Pop(delay: 1.7))
        }
    }

    private var aim: some View {
        cardStack(Text("Je doeltijd")) {
            if let aimSeconds = finish.aim, let seconds = finish.seconds, let gap = finish.gap {
                verdict(gap: gap, aim: aimSeconds)
                    .font(.system(size: 76, weight: .black))
                    .fontWidth(.condensed)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .modifier(Stamp(delay: 0.25))
                gapLine(gap)
                    .font(.system(size: 26, weight: .bold))
                    .modifier(Pop(delay: 0.9))
                VStack(spacing: 18) {
                    bar(Text("Je doel"), seconds: aimSeconds, longest: max(aimSeconds, seconds), fill: .black.opacity(0.25), delay: 1.2)
                    bar(Text("Gelopen"), seconds: seconds, longest: max(aimSeconds, seconds), fill: .black, delay: 1.5)
                }
                .padding(.top, 22)
            } else {
                Text("Had je een doeltijd?")
                    .font(.system(size: 60, weight: .black))
                    .fontWidth(.condensed)
                    .modifier(Pop(delay: 0.1))
                Text("Vul hem in, dan zie je hoe dicht je erbij zat.")
                    .font(.title3.bold())
                    .modifier(Pop(delay: 0.3))
                HStack(spacing: 10) {
                    TextField(text: $aimText, prompt: Text("bijv. 1:55:00").foregroundStyle(.black.opacity(0.45))) {
                        Text("Doeltijd")
                    }
                        .keyboardType(.numbersAndPunctuation)
                        .focused($typingAim)
                        .submitLabel(.done)
                        .onSubmit(saveAim)
                        .font(.title3.bold().monospacedDigit())
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .background(.black.opacity(0.12), in: Capsule())
                    Button(action: saveAim) {
                        Text("Bekijk")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 14)
                            .background(.black, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(aimText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("story")) } action: { aimForm = $0 }
                .padding(.top, 14)
                .modifier(Pop(delay: 0.5))
                if let aimProblem {
                    Text(aimProblem).font(.footnote.bold())
                }
            }
        }
        .onAppear {
            if let gap = finish.gap, gap <= 0 { burst += 1 }
        }
        .onDisappear { aimForm = .zero }
    }

    private var road: some View {
        let l = look(.road)
        return cardStack(Text("De weg ernaartoe")) {
            if finish.done > 0 {
                VStack(alignment: .leading, spacing: 16) {
                    stat(delay: 0.2, label: Text("trainingen gedaan")) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            CountUp(to: Double(finish.done), delay: 0.2) { "\(Int($0.rounded()))" }
                            Text(verbatim: "/\(finish.planned)").font(.system(size: 30, weight: .heavy)).opacity(0.7)
                        }
                    }
                    stat(delay: 0.9, label: Text("gelopen")) {
                        CountUp(to: finish.km, delay: 0.9) { DoneRun.kmText($0) }
                    }
                    stat(delay: 1.6, label: Text("onderweg")) {
                        CountUp(to: finish.minutes, delay: 1.6) { DoneRun.timeText($0) }
                    }
                    if let longest = finish.longestKm {
                        stat(delay: 2.3, label: Text("je langste loop")) {
                            CountUp(to: longest, delay: 2.3) { DoneRun.kmText($0) }
                        }
                    }
                }
                .foregroundStyle(l.ink)
                Text("in \(finish.weeks) weken", comment: "After the training numbers: in 10 weken")
                    .font(.title2.bold())
                    .foregroundStyle(l.pop)
                    .padding(.top, 6)
                    .modifier(Pop(delay: 3.0))
            } else {
                Text("\(finish.weeks) weken training", comment: "Number of weeks")
                    .font(.system(size: 64, weight: .black))
                    .fontWidth(.condensed)
                    .modifier(Pop(delay: 0.1))
                Text("\(finish.planned) trainingen in je schema. Koppel Apple Health, dan zie je hier wat je ervan deed.", comment: "Number of planned trainings")
                    .font(.title3.bold())
                    .opacity(0.85)
                    .modifier(Pop(delay: 0.4))
            }
        }
    }

    private var storyCard: some View {
        cardStack(Text("Jouw verhaal")) {
            if let story {
                Reveal(text: story, still: reduceMotion)
                    .font(.system(size: 30, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
                if storyByAI {
                    Label("Geschreven door Apple Intelligence, op je iPhone", systemImage: "sparkles")
                        .font(.footnote.bold())
                        .opacity(0.8)
                        .padding(.top, 10)
                        .modifier(Pop(delay: 1.5))
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Je verhaal wordt geschreven…")
                        .font(.title3.bold())
                }
            }
        }
    }

    private var next: some View {
        let l = look(.next)
        return cardStack(Text("Wat nu?")) {
            Text("Rust lekker uit.")
                .font(.system(size: 60, weight: .black))
                .fontWidth(.condensed)
                .modifier(Pop(delay: 0.1))
            Text("En daarna?")
                .font(.system(size: 60, weight: .black))
                .fontWidth(.condensed)
                .foregroundStyle(l.pop)
                .modifier(Pop(delay: 0.35))
            Text("Je trainingen blijven staan tot je een nieuw doel kiest.")
                .font(.headline)
                .opacity(0.75)
                .modifier(Pop(delay: 0.6))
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
                            .background(l.pop, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button { go(to: 0) } label: {
                    Label("Nog een keer", systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                Button("Nog even nagenieten") { dismiss() }
                    .font(.subheadline.bold())
                    .opacity(0.75)
            }
            .padding(.top, 26)
            .modifier(Pop(delay: 0.85))
        }
    }

    // MARK: - Parts

    private func cardStack<Content: View>(_ title: Text, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 90)
            title
                .font(.headline.weight(.heavy))
                .textCase(.uppercase)
                .kerning(1.5)
                .opacity(0.8)
                .modifier(Pop(delay: 0))
            content()
            Spacer(minLength: 60)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
    }

    private func stat<Value: View>(delay: Double, label: Text, @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            value()
                .font(.system(size: 54, weight: .black).monospacedDigit())
                .fontWidth(.condensed)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            label.font(.title3.bold()).opacity(0.8)
        }
        .accessibilityElement(children: .combine)
        .modifier(Pop(delay: delay))
    }

    private func pill(_ text: String, icon: String) -> some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: icon) }
            .font(.title3.bold())
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.white.opacity(0.18), in: Capsule())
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

    private func bar(_ label: Text, seconds: Int, longest: Int, fill: Color, delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                label.font(.headline)
                Spacer()
                Text(FinishTime.text(seconds)).font(.title3.bold().monospacedDigit())
            }
            Grow(delay: delay + 0.2) { grown in
                GeometryReader { g in
                    Capsule()
                        .fill(fill)
                        .frame(width: max(14, g.size.width * CGFloat(seconds) / CGFloat(max(1, longest)) * grown))
                }
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .combine)
        .modifier(Pop(delay: delay))
    }

    // MARK: - Colours

    /// Each card its own bright colours, like a wrapped.
    private func look(_ card: Card) -> Look {
        let goal = finish.style.color
        switch card {
        case .intro: return Look(base: .black, blobs: [goal, Vivid.pink], ink: .white, pop: goal)
        case .time: return Look(base: Vivid.purple, blobs: [Vivid.pink, Vivid.blue], ink: .white, pop: Vivid.yellow)
        case .aim:
            if let gap = finish.gap, gap <= 0 {
                return Look(base: Theme.accent, blobs: [Vivid.yellow, Vivid.cyan], ink: .black, pop: .black)
            }
            return Look(base: Vivid.orange, blobs: [Vivid.pink, Vivid.yellow], ink: .black, pop: .black)
        case .road: return Look(base: Vivid.blue, blobs: [Vivid.cyan, Vivid.purple], ink: .white, pop: Theme.accent)
        case .story: return Look(base: Vivid.pink, blobs: [Vivid.orange, Vivid.purple], ink: .white, pop: Vivid.yellow)
        case .next: return Look(base: .black, blobs: [goal, Vivid.purple], ink: .white, pop: Theme.accent)
        }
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
        // A new fact: the card shows how close you got, and the story is written again.
        withAnimation { finish.aim = seconds }
        clock += 1
        if let gap = finish.gap, gap <= 0 { burst += 1 }
        story = nil
        storyByAI = false
        Task { await writeStory() }
    }
}

// MARK: - Looks

private struct Look {
    var base: Color
    var blobs: [Color]
    var ink: Color
    var pop: Color
}

private enum Vivid {
    static let pink = Color(red: 1.0, green: 0.2, blue: 0.56)
    static let purple = Color(red: 0.47, green: 0.22, blue: 1.0)
    static let blue = Color(red: 0.12, green: 0.42, blue: 1.0)
    static let cyan = Color(red: 0.1, green: 0.85, blue: 1.0)
    static let orange = Color(red: 1.0, green: 0.48, blue: 0.1)
    static let yellow = Color(red: 1.0, green: 0.86, blue: 0.12)
}

/// The card's colour with two soft blobs of light drifting over it.
private struct Glow: View {
    let look: Look
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: still)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                look.base
                ForEach(look.blobs.indices, id: \.self) { i in
                    Circle()
                        .fill(look.blobs[i])
                        .frame(width: 440, height: 440)
                        .offset(x: CGFloat(sin(t * 0.4 + Double(i) * 2.4)) * 150,
                                y: CGFloat(cos(t * 0.3 + Double(i) * 1.9)) * 300)
                        .blur(radius: 90)
                        .opacity(0.9)
                }
            }
        }
    }
}

// MARK: - Motion

/// Comes up from below with a little bounce, after a delay. Only fades with Reduce Motion.
private struct Pop: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 36)
            .scaleEffect(shown || reduceMotion ? 1 : 0.9, anchor: .bottomLeading)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.68).delay(delay)) { shown = true }
            }
    }
}

/// Lands big and slightly turned, like a stamp.
private struct Stamp: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 2.4, anchor: .leading)
            .rotationEffect(.degrees(shown || reduceMotion ? -3 : -14), anchor: .leading)
            .onAppear {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.55).delay(delay)) { shown = true }
            }
    }
}

/// Grows from 0 to 1, for a bar.
private struct Grow<Content: View>: View {
    var delay: Double
    @ViewBuilder var content: (CGFloat) -> Content
    @State private var grown: CGFloat = 0

    var body: some View {
        content(grown)
            .onAppear { withAnimation(.easeOut(duration: 0.9).delay(delay)) { grown = 1 } }
    }
}

/// A slow zoom on the photo.
private struct KenBurns<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var zoom = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content()
            .scaleEffect(zoom)
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 7)) { zoom = 1.12 }
            }
    }
}

/// A number that counts up to its value.
private struct CountUp: View {
    var to: Double
    var duration = 1.3
    var delay = 0.0
    var format: (Double) -> String
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text(verbatim: format(to))
        } else {
            TimelineView(.animation) { context in
                let t = min(1, max(0, (context.date.timeIntervalSince(start) - delay) / duration))
                Text(verbatim: format(to * (1 - pow(1 - t, 3))))
            }
        }
    }
}

/// Text that appears word by word, keeping its place on screen.
private struct Reveal: View {
    var text: String
    var still: Bool
    @State private var start = Date.now

    var body: some View {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        TimelineView(.animation(minimumInterval: nil, paused: still)) { context in
            let shown = still ? words.count : Int(context.date.timeIntervalSince(start) * 9)
            Text(attributed(words, shown: shown))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }

    private func attributed(_ words: [String], shown: Int) -> AttributedString {
        var all = AttributedString()
        for (i, w) in words.enumerated() {
            var part = AttributedString(i == 0 ? w : " " + w)
            if i >= shown { part.foregroundColor = .clear }
            all += part
        }
        return all
    }
}

/// Confetti shot up from both bottom corners, tumbling down again.
private struct ConfettiBurst: View {
    @State private var start = Date.now

    private struct Piece {
        var left: Bool
        var vx, vy, spin, flip, flutter, phase, size, delay: Double
        var shape: Int
        var color: Int
    }

    private static let colors: [Color] = [Vivid.pink, Vivid.yellow, Vivid.cyan, Theme.accent, Vivid.orange, Vivid.purple, .white]

    /// The same burst every time: a fixed list, spread with a simple formula.
    private static let pieces: [Piece] = (0..<160).map { i in
        func r(_ n: Int) -> Double { Double((i * n + n / 3) % 97) / 96 }
        return Piece(left: i % 2 == 0, vx: 260 + r(37) * 620, vy: 1500 + r(53) * 650,
                     spin: (r(71) - 0.5) * 14, flip: 4 + r(29) * 8, flutter: 2 + r(41) * 3,
                     phase: r(17) * 6, size: 7 + r(61) * 7, delay: r(83) * 0.35,
                     shape: i % 3, color: i % colors.count)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let now = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard now < 5.5 else { return }
                // Linear drag: up fast, slowing, then floating down at a gentle speed.
                let k = 1.5, g = 620.0
                for p in Self.pieces {
                    let t = now - p.delay
                    guard t > 0 else { continue }
                    let e = 1 - exp(-k * t)
                    let dx = p.vx / k * e + sin(t * p.flutter + p.phase) * 14 * min(1, t)
                    let x = p.left ? -10 + dx : size.width + 10 - dx
                    let y = size.height + 10 - (p.vy / k * e) + g / k * t - g / (k * k) * e
                    guard y < size.height + 40 else { continue }
                    var c = ctx
                    c.opacity = max(0, min(1, (5.5 - now) / 1.2))
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(p.spin * t))
                    c.scaleBy(x: cos(t * p.flip), y: 1)
                    let s = p.size
                    let path: Path = switch p.shape {
                    case 0: Path(CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2))
                    case 1: Path(ellipseIn: CGRect(x: -s / 3, y: -s / 3, width: s * 0.66, height: s * 0.66))
                    default: Path(roundedRect: CGRect(x: -s * 0.7, y: -s / 8, width: s * 1.4, height: s / 4), cornerRadius: s / 8)
                    }
                    c.fill(path, with: .color(Self.colors[p.color]))
                }
            }
        }
    }
}
