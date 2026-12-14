import SwiftUI

// Your goal, wrapped, as a story: full-screen cards that move on by themselves. Tap right for the
// next one, left for the one before. In the app's own look: black, the goal's colour and lime.
// You did it, the road there, your time, your aim, a short story by Apple Intelligence, and what
// comes next. The pieces are in FinishParts.

struct FinishView: View {
    @State var finish: GoalFinish
    /// Asks for a new goal, which starts once this screen closed.
    var onNewGoal: (() -> Void)?

    @Environment(HealthLog.self) private var health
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
    /// The line of your race, when Apple Health has it.
    @State private var route: [CGPoint]?

    enum Card: Hashable { case intro, road, time, aim, story, next }

    /// Your time only when Apple Health has your race, your aim only when you set one.
    private var cards: [Card] {
        var cards: [Card] = [.intro, .road]
        if finish.seconds != nil { cards.append(.time) }
        if finish.gap != nil { cards.append(.aim) }
        return cards + [.story, .next]
    }

    private var card: Card { cards[min(index, cards.count - 1)] }
    private var color: Color { finish.style.color }

    var body: some View {
        ZStack {
            glow(card)
                .ignoresSafeArea()
                .id(card)
                .transition(.opacity)
            content(card)
                .id(card)
                .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 1.06)))
            if burst > 0, !reduceMotion {
                ConfettiBurst(colors: [color, Theme.accent, .white, color.opacity(0.6)])
                    .id(burst)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white)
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
        .task { await loadRoute() }
        .task(id: clock) { await runClock() }
    }

    // MARK: - Story mechanics

    /// Seconds a card stays, or nil when it waits for you.
    private func duration(_ card: Card) -> Double? {
        if voiceOver { return nil }
        switch card {
        case .intro: return 4.5
        case .road: return FinishRoad.seconds(finish.road.count) + 4.5
        case .time: return 6
        case .aim: return 6.5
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
            guard let d = duration(card) else { continue }
            progress = min(1, progress + 0.05 / d)
            if progress >= 1 {
                go(to: index + 1)
                return
            }
        }
    }

    private func go(to i: Int) {
        guard cards.indices.contains(i) else { return }
        withAnimation(.easeInOut(duration: 0.35)) { index = i }
        clock += 1
    }

    /// Left: the card before. Right: the next one.
    private func tap(at point: CGPoint) {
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
                        Capsule().fill(.white.opacity(0.25))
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
                        .background(.white.opacity(0.14), in: Circle())
                }
                .accessibilityLabel(Text("Sluit"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    /// Black with the goal's colour as soft light, a little different on every card.
    @ViewBuilder
    private func glow(_ card: Card) -> some View {
        switch card {
        case .intro: Color.black
        case .road: FinishGlow(colors: [color], strength: 0.22, phase: 1, still: reduceMotion)
        case .time: FinishGlow(colors: [color, color], strength: 0.5, phase: 2, still: reduceMotion)
        case .aim: FinishGlow(colors: [color, Theme.accent], strength: 0.4, phase: 3, still: reduceMotion)
        case .story: FinishGlow(colors: [color, color], strength: 0.42, phase: 4, still: reduceMotion)
        case .next: FinishGlow(colors: [color, Theme.accent], strength: 0.35, phase: 5, still: reduceMotion)
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private func content(_ card: Card) -> some View {
        switch card {
        case .intro: intro
        case .road: road
        case .time: time
        case .aim: aim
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
            LinearGradient(colors: [.clear, color.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                Text("Je hebt het")
                    .font(.system(size: 48, weight: .black))
                    .fontWidth(.condensed)
                    .textCase(.uppercase)
                    .modifier(Pop(delay: 0.2))
                Text("gedaan!")
                    .font(.system(size: 98, weight: .black))
                    .fontWidth(.condensed)
                    .textCase(.uppercase)
                    .foregroundStyle(color)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .modifier(Stamp(delay: 0.45))
                Label {
                    Text(verbatim: "\(finish.name) · \(Format.shortDay(finish.raceDay))")
                } icon: {
                    Image(systemName: "flag.checkered")
                }
                .font(.subheadline.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(.top, 14)
                .modifier(Pop(delay: 0.9))
                if finish.run == nil {
                    Text("Rondje vond je race niet in Apple Health. Maar gefinisht is gefinisht.")
                        .font(.subheadline)
                        .opacity(0.85)
                        .padding(.top, 10)
                        .modifier(Pop(delay: 1.2))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 70)
        }
        .onAppear { burst += 1 }
    }

    private var road: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(Text("De weg ernaartoe"))
            FinishRoad(finish: finish, still: reduceMotion)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 76)
        .padding(.bottom, 40)
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(Text("Je finishtijd"))
            if let route {
                FinishRoute(points: route, color: color)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: 300)
                    .padding(.vertical, 12)
                    .modifier(Pop(delay: 0.1))
            } else {
                Spacer(minLength: 0)
            }
            if let seconds = finish.seconds {
                CountUp(to: Double(seconds), duration: 2.0, delay: 0.3) { FinishTime.text(Int($0)) }
                    .font(.system(size: 104, weight: .black).monospacedDigit())
                    .fontWidth(.condensed)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: color.opacity(0.45), radius: 22)
                    .modifier(Pop(delay: 0.2))
            }
            HStack(spacing: 8) {
                if let km = finish.run?.km, km > 0.05 { chip(DoneRun.kmText(km), icon: "point.topleft.down.to.point.bottomright.curvepath") }
                if let pace = finish.run?.pace { chip(pace, icon: "speedometer") }
                if let heart = finish.run?.heartRate { chip("\(Int(heart.rounded()))", icon: "heart.fill") }
            }
            .modifier(Pop(delay: 2.2))
            Spacer(minLength: 0)
            if route == nil { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 64)
        .padding(.bottom, 50)
    }

    private var aim: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 64)
            title(Text("Je doeltijd"))
            if let aimSeconds = finish.aim, let seconds = finish.seconds, let gap = finish.gap {
                verdict(gap: gap, aim: aimSeconds)
                    .font(.system(size: 72, weight: .black))
                    .fontWidth(.condensed)
                    .textCase(.uppercase)
                    .foregroundStyle(gap <= 0 ? color : .white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .modifier(Stamp(delay: 0.25))
                gapLine(gap)
                    .font(.title3.bold())
                    .foregroundStyle(.white.opacity(0.75))
                    .modifier(Pop(delay: 0.8))
                FinishRace(you: seconds, aim: aimSeconds, color: color)
                    .padding(.top, 26)
                    .modifier(Pop(delay: 1.0))
            }
            Spacer(minLength: 60)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .onAppear {
            if let gap = finish.gap, gap <= 0 { burst += 1 }
        }
    }

    private var storyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 64)
            title(Text("Jouw verhaal"))
            if let story {
                Image(systemName: "quote.opening")
                    .font(.system(size: 34, weight: .black))
                    .foregroundStyle(color)
                    .modifier(Pop(delay: 0))
                    .accessibilityHidden(true)
                Reveal(text: story, color: color, still: reduceMotion)
                    .font(.system(size: 28, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
                if storyByAI {
                    Label("Geschreven door Apple Intelligence, op je iPhone", systemImage: "sparkles")
                        .font(.footnote.bold())
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.top, 6)
                        .modifier(Pop(delay: 1.5))
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Je verhaal wordt geschreven…")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            Spacer(minLength: 60)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    private var next: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 64)
            title(Text("Wat nu?"))
            Text("Rust lekker uit.")
                .font(.system(size: 58, weight: .black))
                .fontWidth(.condensed)
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .modifier(Pop(delay: 0.1))
            Text("En daarna?")
                .font(.system(size: 58, weight: .black))
                .fontWidth(.condensed)
                .textCase(.uppercase)
                .foregroundStyle(color)
                .modifier(Pop(delay: 0.35))
            Text("Je trainingen blijven staan tot je een nieuw doel kiest.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 6)
                .modifier(Pop(delay: 0.6))
            VStack(spacing: 12) {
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
                Button { go(to: 0) } label: {
                    Label("Nog een keer", systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.pill, in: Capsule())
                }
                .buttonStyle(.plain)
                Button("Nog even nagenieten") { dismiss() }
                    .font(.subheadline.bold())
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 4)
            }
            .padding(.top, 28)
            .modifier(Pop(delay: 0.85))
            Spacer(minLength: 60)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    // MARK: - Parts

    /// The small line on top of a card, in the goal's colour.
    private func title(_ text: Text) -> some View {
        text
            .font(.subheadline.weight(.heavy))
            .textCase(.uppercase)
            .kerning(1.5)
            .foregroundStyle(color)
            .modifier(Pop(delay: 0))
            .accessibilityAddTraits(.isHeader)
    }

    private func chip(_ text: String, icon: String) -> some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: icon).foregroundStyle(color) }
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.white.opacity(0.12), in: Capsule())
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
            ? Text("\(FinishTime.gap(gap)) sneller dan je doel", comment: "Time gap, like 2:14 min sneller dan je doel")
            : Text("\(FinishTime.gap(gap)) boven je doel", comment: "Time gap, like 48 sec boven je doel")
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

    /// The line of your race, read from Apple Health when it has one. Shown only, never stored.
    private func loadRoute() async {
        guard let run = finish.run else { return }
        if let track = await health.ranTrack(run) {
            route = FinishRoute.unit(track.points.map(\.coordinate))
            return
        }
        #if DEBUG
        // Made-up numbers get a made-up route.
        if run.workoutID == nil { route = FinishRoute.sample }
        #endif
    }
}
