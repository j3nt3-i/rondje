import CoreLocation
import SwiftUI

// The pieces of the finish story: the road there, the race against your aim, the line of the route
// you ran, confetti, and how things move. One look for all of them: black, the goal's colour, and
// a road with a dashed line down the middle.

// MARK: - The road there

/// The weeks of training as one line: how far you ran each week, from the first to the big day.
/// It builds up, peaks and eases off, like a hill you ran over. A dot runs along it and names the
/// week it is in, the distance counts along on top, and at the end stands the finish.
struct FinishRoad: View {
    let finish: GoalFinish
    var still: Bool
    @State private var start = Date.now
    @State private var arrived = false

    /// How long the dot is on its way: longer for more weeks.
    static func seconds(_ weeks: Int) -> Double { min(6, max(3, 1.5 + 0.3 * Double(weeks))) }

    private var color: Color { finish.style.color }
    private var weeks: [RoadWeek] { finish.road }
    /// False when Apple Health shows no runs: the line then shows what was planned.
    private var tracked: Bool { finish.done > 0 }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: arrived || still)) { context in
            let now = context.date.timeIntervalSince(start)
            let raw = still || arrived ? 1 : min(1, max(0, (now - 0.6) / Self.seconds(weeks.count)))
            // Eased: away gently, and slowing into the finish.
            let p = raw * raw * (3 - 2 * raw)
            VStack(alignment: .leading, spacing: 0) {
                header(p)
                RoadChart(values: weeks.map { tracked ? $0.km : Double($0.planned) },
                          text: { tracked ? DoneRun.kmText(weeks[$0].km) : "\(weeks[$0].planned)×" },
                          p: p, color: color, raceDay: finish.raceDay)
                    .frame(minHeight: 220, maxHeight: 420)
                    .padding(.top, 10)
                if tracked {
                    stats
                        .padding(.top, 26)
                        .opacity(arrived || still ? 1 : 0)
                        .offset(y: arrived || still ? 0 : 16)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.seconds(weeks.count) + 0.9))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { arrived = true }
        }
        .sensoryFeedback(.success, trigger: arrived)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private var summary: Text {
        tracked
            ? Text("\(finish.done) van \(finish.planned) trainingen · \(DoneRun.timeText(finish.minutes)) onderweg",
                   comment: "The road there, for VoiceOver: trainings done, trainings planned, total time")
            : Text("\(finish.weeks) weken training", comment: "Number of weeks")
    }

    @ViewBuilder
    private func header(_ p: Double) -> some View {
        if tracked {
            Text(verbatim: DoneRun.kmText(kmSoFar(p)))
                .font(.system(size: 76, weight: .black).monospacedDigit())
                .fontWidth(.condensed)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            // On the way: the week the dot is in, like the number over a chart you drag along.
            Group {
                if p > 0, p < 1, !weeks.isEmpty {
                    let week = min(weeks.count - 1, Int((p * Double(weeks.count - 1)).rounded()))
                    Text("Week \(week + 1)", comment: "A week on the road to the race, by its number")
                        + Text(verbatim: " · \(DoneRun.kmText(weeks[week].km))")
                } else {
                    Text("\(finish.weeks) weken training", comment: "Number of weeks")
                }
            }
            .font(.headline.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        } else {
            Text("\(finish.weeks) weken training", comment: "Number of weeks")
                .font(.system(size: 48, weight: .black))
                .fontWidth(.condensed)
                .textCase(.uppercase)
                .foregroundStyle(color)
            Text("\(finish.planned) trainingen in je schema. Koppel Apple Health, dan zie je hier wat je ervan deed.", comment: "Number of planned trainings")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The distance behind the dot: whole weeks, and part of the week it is in.
    private func kmSoFar(_ p: Double) -> Double {
        guard !weeks.isEmpty, p < 1 else { return finish.km }
        let at = p * Double(weeks.count)
        let whole = min(weeks.count - 1, Int(at))
        return weeks.prefix(whole).reduce(0) { $0 + $1.km } + weeks[whole].km * (at - Double(whole))
    }

    /// Three numbers under the line, like a workout summary.
    private var stats: some View {
        HStack(alignment: .top, spacing: 0) {
            stat(Text("Trainingen"), "\(finish.done)/\(finish.planned)")
            rule
            stat(Text("Onderweg"), DoneRun.timeText(finish.minutes))
            if let longest = finish.longestKm {
                rule
                stat(Text("Langste loop"), DoneRun.kmText(longest))
            }
        }
    }

    private var rule: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 40).padding(.horizontal, 12)
    }

    private func stat(_ label: Text, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(.white.opacity(0.5))
            Text(verbatim: value)
                .font(.system(size: 26, weight: .black).monospacedDigit())
                .fontWidth(.condensed)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where the line runs in its space: one point a week, joined in smooth curves.
private struct RoadLine {
    var anchors: [CGPoint] = []
    /// The curve as many short straight pieces, to draw and to walk along.
    var samples: [CGPoint] = []
    var bottom: CGFloat

    init(values: [Double], size: CGSize) {
        // Room on top for a label, at the bottom for the week numbers, on the right for the flag.
        let top: CGFloat = 70, left: CGFloat = 8, right = size.width - 22
        bottom = size.height - 26
        let most = max(values.max() ?? 1, 0.001)
        // One week is a flat line.
        let values = values.count == 1 ? [values[0], values[0]] : values
        guard values.count > 1 else { return }
        anchors = values.enumerated().map { i, v in
            CGPoint(x: left + (right - left) * CGFloat(i) / CGFloat(values.count - 1),
                    y: bottom - (bottom - top) * CGFloat(v / most))
        }
        // How steep the line is at each week: the mean of the slopes around it, flat on a top or a
        // dip, and never so steep that the curve would shoot past a week's own height.
        let rise = (0..<(anchors.count - 1)).map { anchors[$0 + 1].y - anchors[$0].y }
        let slope: [CGFloat] = anchors.indices.map { i in
            if i == 0 { return rise[0] }
            if i == anchors.count - 1 { return rise[i - 1] }
            let before = rise[i - 1], after = rise[i]
            guard before * after > 0 else { return 0 }
            let mean = (before + after) / 2, limit = 3 * min(abs(before), abs(after))
            return mean > 0 ? min(mean, limit) : max(mean, -limit)
        }
        for i in 0..<(anchors.count - 1) {
            let a = anchors[i], b = anchors[i + 1]
            for step in 0..<16 {
                let t = CGFloat(step) / 16, t2 = t * t, t3 = t2 * t
                let y = (2 * t3 - 3 * t2 + 1) * a.y + (t3 - 2 * t2 + t) * slope[i]
                    + (3 * t2 - 2 * t3) * b.y + (t3 - t2) * slope[i + 1]
                samples.append(CGPoint(x: a.x + (b.x - a.x) * t, y: y))
            }
        }
        samples.append(anchors[anchors.count - 1])
    }

    var path: Path {
        var path = Path()
        path.addLines(samples)
        return path
    }

    /// The line with everything under it, down to the ground.
    var area: Path {
        var path = path
        guard let first = samples.first, let last = samples.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: bottom))
        path.addLine(to: CGPoint(x: first.x, y: bottom))
        path.closeSubpath()
        return path
    }

    /// The point on the line, a part of the way from left to right.
    func point(_ p: Double) -> CGPoint {
        guard let first = samples.first, let last = samples.last else { return .zero }
        let x = first.x + (last.x - first.x) * CGFloat(p)
        guard let i = samples.firstIndex(where: { $0.x >= x }), i > 0 else { return p <= 0 ? first : last }
        let a = samples[i - 1], b = samples[i]
        let t = b.x > a.x ? (x - a.x) / (b.x - a.x) : 0
        return CGPoint(x: x, y: a.y + (b.y - a.y) * t)
    }
}

private struct RoadChart: View {
    let values: [Double]
    /// What a week reads like: "22,1 km".
    let text: (Int) -> String
    /// How far the dot is, from 0 to 1.
    let p: Double
    let color: Color
    let raceDay: String

    private var topWeek: Int? {
        guard let i = values.indices.max(by: { values[$0] < values[$1] }), values.count > 2, i < values.count - 2 else { return nil }
        return i
    }

    var body: some View {
        GeometryReader { g in
            let line = RoadLine(values: values, size: g.size)
            let head = line.point(p)
            let there = p >= 1
            ZStack(alignment: .topLeading) {
                // The road ahead, faint; behind the dot it is lit, with its glow under it.
                line.path.stroke(.white.opacity(0.12), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                ZStack {
                    line.area.fill(LinearGradient(colors: [color.opacity(0.42), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    line.path.stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        .shadow(color: color.opacity(0.7), radius: 10)
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: max(0, head.x + (there ? 40 : 0)))
                }

                Rectangle().fill(.white.opacity(0.15))
                    .frame(height: 1)
                    .offset(y: line.bottom)
                ForEach(values.indices, id: \.self) { i in
                    if i < line.anchors.count, values.count <= 12 || i % 2 == 0 {
                        Text(verbatim: "\(i + 1)")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white.opacity(Double(i) <= p * Double(values.count - 1) + 0.01 ? 0.6 : 0.25))
                            .fixedSize()
                            .position(x: line.anchors[i].x, y: line.bottom + 14)
                    }
                }

                if !there {
                    playhead(at: head, line: line)
                } else {
                    if let topWeek, topWeek < line.anchors.count {
                        mark(line.anchors[topWeek])
                        callout(Text("Topweek"), text(topWeek), over: line.anchors[topWeek], width: g.size.width)
                    }
                    if let end = line.anchors.last { finishMark(end, bottom: line.bottom) }
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: there)
        }
    }

    /// The dot on its way, with a thin line down to its week.
    @ViewBuilder
    private func playhead(at head: CGPoint, line: RoadLine) -> some View {
        Rectangle().fill(.white.opacity(0.25))
            .frame(width: 1, height: max(0, line.bottom - head.y))
            .position(x: head.x, y: (head.y + line.bottom) / 2)
        mark(head)
    }

    private func mark(_ point: CGPoint) -> some View {
        Circle().fill(.white)
            .frame(width: 14, height: 14)
            .overlay { Circle().stroke(color, lineWidth: 3) }
            .shadow(color: color.opacity(0.9), radius: 8)
            .position(point)
    }

    /// Two lines over a point on the road, kept inside the chart.
    private func callout(_ label: Text, _ value: String, over point: CGPoint, width: CGFloat) -> some View {
        VStack(spacing: 1) {
            label
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(.white.opacity(0.55))
            Text(verbatim: value)
                .font(.headline.monospacedDigit())
        }
        .fixedSize()
        .position(x: min(width - 50, max(50, point.x)), y: point.y - 36)
    }

    private func finishMark(_ point: CGPoint, bottom: CGFloat) -> some View {
        Group {
            Image(systemName: "flag.checkered")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 36, height: 36)
                .background(Theme.accent, in: Circle())
                .shadow(color: Theme.accent.opacity(0.8), radius: 12)
                .position(point)
            VStack(alignment: .trailing, spacing: 1) {
                Text("Finish")
                    .font(.caption2.weight(.heavy))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundStyle(Theme.accent)
                Text(Format.shortDay(raceDay))
                    .font(.headline)
            }
            .fixedSize()
            .frame(width: 140, alignment: .trailing)
            // Under the flag, where no line runs; over it when the flag stands on the ground.
            .position(x: point.x + 18 - 70, y: bottom - point.y > 70 ? point.y + 42 : point.y - 46)
        }
        .transition(.scale(scale: 0.5).combined(with: .opacity))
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
    /// True once the line reached the finish: the flag lands then.
    @State private var landed = false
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
                        .scaleEffect(landed ? 1 : 0.01)
                        .position(RouteShape.place(last, in: g.size))
                        .animation(.spring(response: 0.4, dampingFraction: 0.5), value: landed)
                }
            }
        }
        .onAppear {
            if reduceMotion {
                drawn = 1
                landed = true
            } else {
                withAnimation(.easeInOut(duration: 2.2).delay(0.3)) { drawn = 1 }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            landed = true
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
