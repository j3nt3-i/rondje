import CoreLocation
import SwiftUI

// The pieces of the finish story: the road there, the race against your aim, the line of the route
// you ran, confetti, and how things move. One look for all of them: black, the goal's colour, and
// a road with a dashed line down the middle.

// MARK: - The road there

/// The weeks of training as a winding road, from the start at the bottom to the finish flag on top.
/// A runner follows it; each week shows up as the runner passes, and the distance counts along.
struct FinishRoad: View {
    let finish: GoalFinish
    var still: Bool
    @State private var start = Date.now
    @State private var arrived = false

    /// How long the runner is on the road.
    static let seconds = 4.6

    private var color: Color { finish.style.color }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: arrived || still)) { context in
            let raw = still ? 1 : min(1, max(0, (context.date.timeIntervalSince(start) - 0.6) / Self.seconds))
            // Eased: away gently, and slowing into the finish.
            let p = raw * raw * (3 - 2 * raw)
            VStack(alignment: .leading, spacing: 6) {
                header(p)
                RoadMap(finish: finish, p: p)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.seconds + 1.2))
            arrived = true
        }
    }

    @ViewBuilder
    private func header(_ p: Double) -> some View {
        if finish.done > 0 {
            Text(verbatim: DoneRun.kmText(kmSoFar(p)))
                .font(.system(size: 60, weight: .black).monospacedDigit())
                .fontWidth(.condensed)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(finish.done) van \(finish.planned) trainingen · \(DoneRun.timeText(finish.minutes)) onderweg",
                 comment: "Under the distance on the road: trainings done, trainings planned, total time")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.7))
        } else {
            Text("\(finish.weeks) weken training", comment: "Number of weeks")
                .font(.system(size: 48, weight: .black))
                .fontWidth(.condensed)
                .textCase(.uppercase)
                .foregroundStyle(color)
            Text("\(finish.planned) trainingen in je schema. Koppel Apple Health, dan zie je hier wat je ervan deed.", comment: "Number of planned trainings")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The distance behind the runner: whole weeks, and part of the week they are in.
    private func kmSoFar(_ p: Double) -> Double {
        let road = finish.road
        guard !road.isEmpty, p < 1 else { return finish.km }
        let at = p * Double(road.count)
        let whole = min(road.count - 1, Int(at))
        return road.prefix(whole).reduce(0) { $0 + $1.km } + road[whole].km * (at - Double(whole))
    }
}

/// Where the road runs in its space.
private struct RoadLine {
    var size: CGSize
    static let bends = 3.0

    private var bottom: CGFloat { size.height - 24 }
    private var top: CGFloat { 30 }
    private var swing: CGFloat { min(62, size.width * 0.16) }

    /// Right of the middle at this point, so a label fits on the left.
    static func isRight(_ t: Double) -> Bool { sin(t * .pi * bends) >= 0 }

    func point(_ t: Double) -> CGPoint {
        CGPoint(x: size.width / 2 + swing * CGFloat(sin(t * .pi * Self.bends)),
                y: bottom - CGFloat(t) * (bottom - top))
    }

    func path(to end: Double) -> Path {
        var path = Path()
        path.move(to: point(0))
        let steps = max(1, Int(end * 120))
        for i in 1...steps { path.addLine(to: point(end * Double(i) / Double(steps))) }
        return path
    }
}

private struct RoadMap: View {
    let finish: GoalFinish
    let p: Double

    private var color: Color { finish.style.color }
    private var weeks: [RoadWeek] { finish.road }

    /// Where a week stands along the road, leaving room for the start and the finish.
    private func place(_ i: Int) -> Double {
        (Double(i) + 0.8) / (Double(weeks.count) + 0.7)
    }

    private var longestWeek: Int? {
        guard finish.done > 0 else { return nil }
        return weeks.indices.max { (weeks[$0].longestKm ?? 0) < (weeks[$1].longestKm ?? 0) }
    }

    var body: some View {
        GeometryReader { g in
            let line = RoadLine(size: g.size)
            let most = max(1, weeks.map(\.km).max() ?? 1)
            ZStack {
                // The asphalt, its dashes, and what you ran of it.
                line.path(to: 1)
                    .stroke(Color(white: 0.15), style: StrokeStyle(lineWidth: 30, lineCap: .round, lineJoin: .round))
                line.path(to: 1)
                    .stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 2, dash: [7, 9]))
                line.path(to: p)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    .shadow(color: color.opacity(0.8), radius: 8)

                endLabel(Text("Start"), at: line.point(0), lit: true)
                Circle().fill(.white).frame(width: 12, height: 12).position(line.point(0))

                ForEach(weeks.indices, id: \.self) { i in
                    weekMark(i, line: line, most: most)
                }

                finishMark(line.point(1))
                if p < 0.995 {
                    Image(systemName: "figure.run")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 30, height: 30)
                        .background(color, in: Circle())
                        .shadow(color: color.opacity(0.9), radius: 10)
                        .position(line.point(p))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private var summary: Text {
        finish.done > 0
            ? Text("\(finish.done) van \(finish.planned) trainingen · \(DoneRun.timeText(finish.minutes)) onderweg")
            : Text("\(finish.weeks) weken training")
    }

    @ViewBuilder
    private func weekMark(_ i: Int, line: RoadLine, most: Double) -> some View {
        let t = place(i)
        let at = line.point(t)
        let passed = p >= t
        let right = RoadLine.isRight(t)
        let week = weeks[i]
        let size = 12 + 12 * CGFloat(week.km / most)
        let star = i == longestWeek
        Group {
            if star {
                Image(systemName: "star.fill")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 26)
                    .background(color, in: Circle())
            } else if week.done > 0 || finish.done == 0 {
                Circle().fill(finish.done == 0 ? Color(white: 0.5) : color)
                    .frame(width: size, height: size)
                    .overlay { Circle().stroke(.black.opacity(0.5), lineWidth: 2) }
            } else {
                Circle().stroke(Color(white: 0.5), lineWidth: 2)
                    .frame(width: 12, height: 12)
                    .background(Color(white: 0.15), in: Circle())
            }
        }
        .scaleEffect(passed ? 1 : 0.01)
        .position(at)
        .animation(.spring(response: 0.4, dampingFraction: 0.5), value: passed)

        // Every week when they fit, otherwise every other one and the one with your longest run.
        if weeks.count <= 20 || i % 2 == 0 || star {
            label(i, week: week, star: star, right: right)
                .frame(width: 150, alignment: right ? .trailing : .leading)
                .opacity(passed ? 1 : 0)
                .offset(x: passed ? 0 : (right ? 12 : -12))
                .position(x: at.x + (right ? -105 : 105), y: at.y)
                .animation(.easeOut(duration: 0.35), value: passed)
        }
    }

    @ViewBuilder
    private func label(_ i: Int, week: RoadWeek, star: Bool, right: Bool) -> some View {
        let value = finish.done == 0 ? "\(week.planned)×"
            : week.done > 0 ? "\(DoneRun.kmText(week.km)) · \(week.done)×" : DoneRun.kmText(0)
        if weeks.count > 12 {
            // Tight: one line a week.
            (Text(verbatim: "W\(i + 1) ").foregroundStyle(.white.opacity(0.5)) + Text(verbatim: value))
                .font(.caption.weight(.heavy))
                .foregroundStyle(star ? color : .white)
                .lineLimit(1)
        } else {
            VStack(alignment: right ? .trailing : .leading, spacing: 0) {
                Text("Week \(i + 1)", comment: "A week on the road to the race, by its number")
                    .font(.caption2.weight(.heavy))
                    .textCase(.uppercase)
                    .foregroundStyle(.white.opacity(0.5))
                Text(verbatim: value)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(week.done > 0 || finish.done == 0 ? .white : .white.opacity(0.5))
                if star, let longest = week.longestKm {
                    Text("Langste loop: \(DoneRun.kmText(longest))", comment: "On the road, at the week of your longest run: its distance")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(color)
                }
            }
            .lineLimit(1)
        }
    }

    private func endLabel(_ text: Text, at point: CGPoint, lit: Bool) -> some View {
        text
            .font(.caption.weight(.heavy))
            .textCase(.uppercase)
            .kerning(1)
            .foregroundStyle(.white.opacity(lit ? 0.6 : 0))
            .frame(width: 120, alignment: .leading)
            .position(x: point.x + 86, y: point.y)
    }

    @ViewBuilder
    private func finishMark(_ point: CGPoint) -> some View {
        let there = p >= 0.995
        Image(systemName: "flag.checkered")
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 40, height: 40)
            .background(there ? Theme.accent : Color(white: 0.4), in: Circle())
            .shadow(color: there ? Theme.accent.opacity(0.9) : .clear, radius: 14)
            .scaleEffect(there ? 1.15 : 0.8)
            .position(point)
            .animation(.spring(response: 0.4, dampingFraction: 0.45), value: there)
        VStack(alignment: .leading, spacing: 0) {
            Text("Finish")
                .font(.caption.weight(.heavy))
                .textCase(.uppercase)
                .kerning(1)
                .foregroundStyle(there ? Theme.accent : .white.opacity(0.6))
            Text(Format.shortDay(finish.raceDay))
                .font(.caption2.weight(.heavy))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(width: 120, alignment: .leading)
        .position(x: point.x + 92, y: point.y)
    }
}

// MARK: - The race against your aim

/// You against your aim, as two runners on two lanes. Whoever was faster stands on the finish line;
/// the other is behind by the time between them.
struct FinishRace: View {
    /// Your time and your aim, in seconds.
    let you: Int
    let aim: Int
    let color: Color

    var body: some View {
        let gap = you - aim
        // The time between you, drawn large enough to see: a tenth of the race is most of the lane.
        let behind = abs(gap) < 5 ? 0 : min(0.6, max(0.14, Double(abs(gap)) / Double(max(1, aim)) * 6))
        VStack(spacing: 18) {
            lane(Text("Jij"), seconds: you, reach: gap <= 0 ? 1 : 1 - behind, fill: color, icon: "figure.run")
            lane(Text("Je doel"), seconds: aim, reach: gap <= 0 ? 1 - behind : 1, fill: Color(white: 0.6), icon: "scope")
        }
    }

    private func lane(_ label: Text, seconds: Int, reach: Double, fill: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                label
                    .font(.caption.weight(.heavy))
                    .textCase(.uppercase)
                    .kerning(1)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text(FinishTime.text(seconds))
                    .font(.headline.monospacedDigit())
            }
            Grow(delay: 1.1, seconds: 1.8) { grown in
                GeometryReader { g in
                    let line = g.size.width - 30
                    ZStack {
                        Capsule().fill(Color(white: 0.15))
                        Path { p in
                            p.move(to: CGPoint(x: 20, y: g.size.height / 2))
                            p.addLine(to: CGPoint(x: line - 12, y: g.size.height / 2))
                        }
                        .stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 2, dash: [7, 9]))
                        Checkers()
                            .frame(width: 12, height: g.size.height)
                            .position(x: line + 6, y: g.size.height / 2)
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 30, height: 30)
                            .background(fill, in: Circle())
                            .shadow(color: fill.opacity(0.8), radius: 8)
                            .position(x: 20 + (line - 20 - 15) * reach * grown, y: g.size.height / 2)
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 40)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A finish line: two columns of black and white squares.
private struct Checkers: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 2
            for row in 0..<Int((size.height / s).rounded(.up)) {
                for col in 0..<2 {
                    ctx.fill(Path(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)),
                             with: .color((row + col) % 2 == 0 ? .white : .black))
                }
            }
        }
    }
}

// MARK: - The route you ran

/// The line of your race, drawn from start to finish.
struct FinishRoute: View {
    /// Points in a unit square, north up.
    let points: [CGPoint]
    let color: Color
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let shape = RouteShape(points: points)
            ZStack {
                shape.stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                shape.trim(from: 0, to: drawn)
                    .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .shadow(color: color.opacity(0.8), radius: 10)
                if let first = points.first {
                    Circle().fill(.white).frame(width: 12, height: 12)
                        .position(RouteShape.place(first, in: g.size))
                }
                if let last = points.last {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 26, height: 26)
                        .background(Theme.accent, in: Circle())
                        .scaleEffect(drawn >= 1 ? 1 : 0.01)
                        .position(RouteShape.place(last, in: g.size))
                        .animation(.spring(response: 0.4, dampingFraction: 0.5), value: drawn >= 1)
                }
            }
        }
        .onAppear {
            if reduceMotion {
                drawn = 1
            } else {
                withAnimation(.easeInOut(duration: 2.2).delay(0.3)) { drawn = 1 }
            }
        }
        .accessibilityHidden(true)
    }

    /// The route in a unit square, keeping its shape, with at most 300 points.
    static func unit(_ coordinates: [CLLocationCoordinate2D]) -> [CGPoint]? {
        guard coordinates.count >= 2 else { return nil }
        let step = max(1, coordinates.count / 300)
        let kept = stride(from: 0, to: coordinates.count, by: step).map { coordinates[$0] } + [coordinates[coordinates.count - 1]]
        let lats = kept.map(\.latitude), lons = kept.map(\.longitude)
        guard let south = lats.min(), let north = lats.max(), let west = lons.min(), let east = lons.max() else { return nil }
        // Degrees east get shorter away from the equator.
        let squeeze = cos((south + north) / 2 * .pi / 180)
        let wide = (east - west) * squeeze, tall = north - south
        let span = max(wide, tall)
        guard span > 0 else { return nil }
        return kept.map {
            CGPoint(x: (($0.longitude - west) * squeeze + (span - wide) / 2) / span,
                    y: ((north - $0.latitude) + (span - tall) / 2) / span)
        }
    }

    #if DEBUG
    /// A made-up loop, for the finish with made-up numbers.
    static let sample: [CGPoint] = (0...140).map { i in
        let a = Double(i) / 150 * 2 * .pi + 0.4
        let r = 0.34 + 0.09 * sin(3 * a) + 0.05 * cos(5 * a)
        return CGPoint(x: 0.5 + r * cos(a) * 1.15, y: 0.5 + r * sin(a) * 0.9)
    }
    #endif
}

private struct RouteShape: Shape {
    var points: [CGPoint]

    static func place(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let side = min(size.width, size.height)
        return CGPoint(x: (size.width - side) / 2 + point.x * side, y: (size.height - side) / 2 + point.y * side)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: Self.place(first, in: rect.size))
        for p in points.dropFirst() { path.addLine(to: Self.place(p, in: rect.size)) }
        return path
    }
}

// MARK: - Light

/// Black, with soft light in the goal's colours drifting over it.
struct FinishGlow: View {
    var colors: [Color]
    /// How bright, and where the light starts, so every card looks a little different.
    var strength = 0.5
    var phase = 0.0
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: still)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                Color.black
                ForEach(colors.indices, id: \.self) { i in
                    Circle()
                        .fill(colors[i])
                        .frame(width: 420, height: 420)
                        .offset(x: CGFloat(sin(t * 0.35 + phase + Double(i) * 2.6)) * 170,
                                y: CGFloat(cos(t * 0.27 + phase * 1.3 + Double(i) * 2.1)) * 320)
                        .blur(radius: 110)
                        .opacity(strength)
                }
            }
        }
    }
}

// MARK: - Motion

/// Comes up from below with a little bounce, after a delay. Only fades with Reduce Motion.
struct Pop: ViewModifier {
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
struct Stamp: ViewModifier {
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

/// Grows from 0 to 1, for something that fills or runs.
struct Grow<Content: View>: View {
    var delay: Double
    var seconds = 0.9
    @ViewBuilder var content: (CGFloat) -> Content
    @State private var grown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(grown)
            .onAppear {
                if reduceMotion {
                    grown = 1
                } else {
                    withAnimation(.easeOut(duration: seconds).delay(delay)) { grown = 1 }
                }
            }
    }
}

/// A slow zoom on the photo.
struct KenBurns<Content: View>: View {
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
struct CountUp: View {
    var to: Double
    var duration = 1.3
    var delay = 0.0
    var format: (Double) -> String
    @State private var start = Date.now
    @State private var there = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text(verbatim: format(to))
        } else {
            TimelineView(.animation(minimumInterval: nil, paused: there)) { context in
                let t = there ? 1 : min(1, max(0, (context.date.timeIntervalSince(start) - delay) / duration))
                Text(verbatim: format(to * (1 - pow(1 - t, 3))))
            }
            .task {
                try? await Task.sleep(for: .seconds(delay + duration + 0.1))
                there = true
            }
        }
    }
}

/// Text that appears word by word, keeping its place on screen. Numbers get the goal's colour.
struct Reveal: View {
    var text: String
    var color: Color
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
            if i >= shown {
                part.foregroundColor = .clear
            } else if w.contains(where: \.isNumber) {
                part.foregroundColor = color
            }
            all += part
        }
        return all
    }
}

// MARK: - Confetti

/// Confetti shot up from both bottom corners, tumbling down again.
struct ConfettiBurst: View {
    /// The goal's colour, with lime and white next to it.
    var colors: [Color]
    @State private var start = Date.now

    private struct Piece {
        var left: Bool
        var vx, vy, spin, flip, flutter, phase, size, delay: Double
        var shape: Int
    }

    /// The same burst every time: a fixed list, spread with a simple formula.
    private static let pieces: [Piece] = (0..<170).map { i in
        func r(_ n: Int) -> Double { Double((i * n + n / 3) % 97) / 96 }
        return Piece(left: i % 2 == 0, vx: 260 + r(37) * 620, vy: 1500 + r(53) * 650,
                     spin: (r(71) - 0.5) * 14, flip: 4 + r(29) * 8, flutter: 2 + r(41) * 3,
                     phase: r(17) * 6, size: 7 + r(61) * 7, delay: r(83) * 0.35, shape: i % 3)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let now = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard now < 5.5, !colors.isEmpty else { return }
                // Linear drag: up fast, slowing, then floating down at a gentle speed.
                let k = 1.5, g = 620.0
                for (i, p) in Self.pieces.enumerated() {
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
                    c.fill(path, with: .color(colors[i % colors.count]))
                }
            }
        }
    }
}
