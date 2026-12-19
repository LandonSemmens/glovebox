import SwiftUI

/// The small animated picture at the top of each onboarding step. Each one plays once when
/// its step appears (the motion step loops gently); Reduce Motion shows the end state.
struct OnboardingArtView: View {
    let art: OnboardingStep.Art

    var body: some View {
        switch art {
        case .welcome: WelcomeArt()
        case .swipe: SwipeDemoArt()
        case .location: LocationArt()
        case .motion: MotionArt()
        case .notifications: NotificationArt()
        case .later: LaterArt()
        case .healthy: HealthyArt()
        }
    }
}

// MARK: - Welcome: a drive card whose route draws in while the miles roll up

private struct WelcomeArt: View {
    @State private var progress: CGFloat = 0
    @State private var miles = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                StreetGrid()
                DemoRoute()
                    .trim(from: 0, to: progress)
                    .stroke(Color(hex: 0x0A0C0D), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                DemoRoute()
                    .trim(from: 0, to: progress)
                    .stroke(GB.paper, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                GeometryReader { geo in
                    let s = DemoRoute.points.first!, e = DemoRoute.points.last!
                    Circle().fill(GB.asphalt).overlay(Circle().stroke(GB.greenInk, lineWidth: 3))
                        .frame(width: 15, height: 15)
                        .position(x: s.x * geo.size.width, y: s.y * geo.size.height)
                    Circle().fill(GB.yellow).overlay(Circle().stroke(GB.asphalt, lineWidth: 2.5))
                        .frame(width: 16, height: 16)
                        .scaleEffect(progress >= 1 ? 1 : 0.01)
                        .position(x: e.x * geo.size.width, y: e.y * geo.size.height)
                }
            }
            .frame(height: 150)
            .background(GB.mapLand)
            HStack(alignment: .firstTextBaseline) {
                Text("Tue 15").gbLabel(11)
                Spacer()
                Text("\(Fmt.miles(miles)) mi")
                    .font(GBType.figure(20))
                    .foregroundStyle(GB.paper)
                    .contentTransition(.numericText(value: miles))
                Text(Fmt.money(miles * 0.76))
                    .font(GBType.figure(15))
                    .foregroundStyle(GB.greenInk)
                    .contentTransition(.numericText(value: miles))
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
        }
        .background(GB.card)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .frame(maxWidth: 320)
        .rotationEffect(.degrees(-2))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .accessibilityElement()
        .accessibilityLabel("A drive card: 14.6 miles, worth $11.10")
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else { progress = 1; miles = 14.6; return }
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.6).delay(0.25)) { progress = 1 }
        withAnimation(.easeOut(duration: 1.5).delay(0.25)) { miles = 14.6 }
    }
}

/// A made-up route across the street grid, in unit coordinates.
private struct DemoRoute: Shape {
    static let points: [CGPoint] = [
        CGPoint(x: 0.1, y: 0.78), CGPoint(x: 0.3, y: 0.78), CGPoint(x: 0.36, y: 0.56),
        CGPoint(x: 0.58, y: 0.5), CGPoint(x: 0.64, y: 0.3), CGPoint(x: 0.9, y: 0.24),
    ]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines(Self.points.map { CGPoint(x: $0.x * rect.width, y: $0.y * rect.height) })
        return p
    }
}

/// Faint streets behind the demo route.
private struct StreetGrid: View {
    var body: some View {
        Canvas { ctx, size in
            var streets = Path()
            for x in [0.18, 0.42, 0.7, 0.86] {
                streets.move(to: CGPoint(x: x * size.width, y: 0))
                streets.addLine(to: CGPoint(x: x * size.width + 14, y: size.height))
            }
            for y in [0.22, 0.48, 0.8] {
                streets.move(to: CGPoint(x: 0, y: y * size.height))
                streets.addLine(to: CGPoint(x: size.width, y: y * size.height - 8))
            }
            ctx.stroke(streets, with: .color(GB.line), lineWidth: 5)
            var river = Path()
            river.move(to: CGPoint(x: size.width * 0.75, y: size.height))
            river.addCurve(to: CGPoint(x: size.width, y: size.height * 0.45),
                           control1: CGPoint(x: size.width * 0.82, y: size.height * 0.7),
                           control2: CGPoint(x: size.width * 0.9, y: size.height * 0.5))
            ctx.stroke(river, with: .color(Color(hex: 0x1B2A33)), lineWidth: 14)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Swipe: a real swipe-to-sort card to try

private struct SwipeDemoArt: View {
    @State private var kind: Classification = .unsorted
    @State private var tries = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            SwipeToSort(fliesOff: false, onBusiness: { set(.business) }, onPersonal: { set(.personal) }) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(GB.mapLand)
                        DemoRoute().stroke(GB.paper, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .padding(8)
                    }
                    .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Moffett Rd → Airport Blvd")
                            .font(GBType.text(.subheadline, .semibold))
                            .foregroundStyle(GB.paper)
                            .lineLimit(1)
                        Text("14.6 mi").font(GBType.figure(16)).foregroundStyle(GB.fog)
                    }
                    Spacer(minLength: 4)
                    KindTag(kind: kind, compact: true)
                        .id(kind)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                .padding(14)
                .background(GB.card, in: RoundedRectangle(cornerRadius: 20))
            }
            .frame(maxWidth: 340)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Practice drive, \(kind.label)")
            .accessibilityActions {
                Button("Business") { set(.business) }
                Button("Personal") { set(.personal) }
            }

            Group {
                if kind == .unsorted {
                    SwipeHint()
                } else {
                    Label(kind == .business ? "Sorted as Business" : "Sorted as Personal",
                          systemImage: "checkmark.circle.fill")
                        .font(GBType.text(.subheadline, .semibold))
                        .foregroundStyle(kind == .business ? GB.greenInk : GB.yellow)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .frame(height: 30)
        }
        .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: kind)
    }

    private func set(_ k: Classification) {
        kind = k
        tries += 1
    }
}

/// "← personal · business →" with a finger sliding right, until the first swipe.
private struct SwipeHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Text("← personal").font(GBType.text(.caption, .medium)).foregroundStyle(GB.yellow)
            if reduceMotion {
                Image(systemName: "hand.point.up.left.fill").foregroundStyle(GB.fog)
            } else {
                Image(systemName: "hand.point.up.left.fill")
                    .foregroundStyle(GB.fog)
                    .phaseAnimator([0.0, 26.0, 0.0]) { view, x in
                        view.offset(x: x)
                    } animation: { x in
                        x == 26 ? .easeInOut(duration: 0.7) : .easeInOut(duration: 0.5).delay(0.5)
                    }
            }
            Text("business →").font(GBType.text(.caption, .medium)).foregroundStyle(GB.greenInk)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Location: a pin with rings rippling out

private struct LocationArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(GB.greenInk.opacity(0.5), lineWidth: 2)
                        .frame(width: 90, height: 90)
                        .phaseAnimator([0.0, 1.0]) { view, t in
                            view.scaleEffect(1 + t * 1.3).opacity(1 - t)
                        } animation: { t in
                            t == 1 ? .easeOut(duration: 2.4).delay(Double(i) * 0.8) : .linear(duration: 0)
                        }
                }
            }
            Circle().fill(GB.green).frame(width: 90, height: 90)
            Image(systemName: "location.fill")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(GB.paper)
                .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: - Motion: walking turns into driving and back

private struct MotionArt: View {
    @State private var driving = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 30).fill(GB.card).frame(width: 128, height: 128)
                Image(systemName: driving ? "car.fill" : "figure.walk")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(driving ? GB.greenInk : GB.fog)
                    .contentTransition(.symbolEffect(.replace.downUp))
            }
            Text(driving ? "Driving: drive started" : "Walking: no drive")
                .font(GBType.figure(14, bold: false))
                .foregroundStyle(driving ? GB.greenInk : GB.mute)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(GBMotion.move, value: driving)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { driving = true; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.8))
                driving.toggle()
            }
        }
    }
}

// MARK: - Notifications: a banner slides in, the bell rings

private struct NotificationArt: View {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 26) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(GB.green)
                    .frame(width: 38, height: 38)
                    .overlay(Image(systemName: "car.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(GB.paper))
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Glovebox").font(GBType.text(.subheadline, .semibold)).foregroundStyle(GB.paper)
                        Spacer()
                        Text("now").font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                    Text("Drive logged: 14.6 mi")
                        .font(GBType.text(.subheadline))
                        .foregroundStyle(GB.paper)
                    Text("$11.10 if business. Swipe to sort.")
                        .font(GBType.text(.subheadline))
                        .foregroundStyle(GB.fog)
                }
            }
            .padding(14)
            .frame(maxWidth: 330)
            .background(GB.raised, in: RoundedRectangle(cornerRadius: 22))
            .offset(y: shown ? 0 : -70)
            .opacity(shown ? 1 : 0)

            Image(systemName: "bell.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(GB.yellow)
                .symbolEffect(.wiggle, value: shown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(GBMotion.arrive.delay(0.35)) { shown = true } }
        }
    }
}

// MARK: - Asked later: three tiles drop in one after another

private struct LaterArt: View {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["calendar", "camera.fill", "person.crop.circle"]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { i, s in
                RoundedRectangle(cornerRadius: 22)
                    .fill(GB.card)
                    .frame(width: 84, height: 84)
                    .overlay(Image(systemName: s).font(.system(size: 30, weight: .semibold)).foregroundStyle(GB.fog))
                    .scaleEffect(shown ? 1 : 0.6)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 20)
                    .animation(reduceMotion ? nil : GBMotion.arrive.delay(0.15 + Double(i) * 0.1), value: shown)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
        .onAppear { shown = true }
    }
}

// MARK: - Healthy: two habits get checked off in turn

private struct HealthyArt: View {
    @State private var checked = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let rows = [("arrow.clockwise", "Refresh every 7 days"), ("externaldrive.fill", "Back up now and then")]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 14) {
                    Image(systemName: row.0)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(GB.fog)
                        .frame(width: 44, height: 44)
                        .background(GB.raised, in: RoundedRectangle(cornerRadius: 12))
                    Text(row.1).font(GBType.text(.body, .semibold)).foregroundStyle(GB.paper)
                    Spacer()
                    Image(systemName: checked > i ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24))
                        .foregroundStyle(checked > i ? GB.greenInk : GB.line)
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(14)
                .background(GB.card, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.success, trigger: checked)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { checked = rows.count; return }
            for n in 1...rows.count {
                try? await Task.sleep(for: .milliseconds(n == 1 ? 600 : 500))
                withAnimation(GBMotion.tap) { checked = n }
            }
        }
    }
}
