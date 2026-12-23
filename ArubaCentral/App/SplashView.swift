import SwiftUI

// MARK: - Artwork

/// One circuit trace running out from the logo and ending in a node.
struct CircuitTrace: Equatable {
    let points: [CGPoint]
    let isAccent: Bool
    /// Seconds before this trace starts drawing.
    let delay: Double

    var end: CGPoint { points[points.count - 1] }

    var path: Path {
        Path { path in path.addLines(points) }
    }

    /// Traces for a screen, starting behind a logo of `logo` size at its center. Fixed rather than
    /// random, so every launch looks the same.
    static func all(in size: CGSize, logo: CGSize) -> [CircuitTrace] {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let roomX = max(0, (size.width - logo.width) / 2)
        let roomY = max(0, (size.height - logo.height) / 2)
        var traces: [CircuitTrace] = []

        for (side, direction) in [CGFloat(-1), 1].enumerated() {
            for index in 0..<11 {
                let offset = (CGFloat(index) / 10 - 0.5) * logo.width * 0.84
                // Inner traces run further than outer ones, so none has to cross another to bend away.
                let inwardness = 1 - abs(CGFloat(index) / 10 - 0.5) * 2
                let reach = inwardness * 0.88 + spread(index, side) * 0.12
                let length = logo.height / 2 + roomY * (0.32 + reach * 0.38)
                let limit = roomY * 0.18
                let jog = min(max(offset * 0.45, -limit), limit)
                let bendY = center.y + direction * length
                let endY = bendY + direction * abs(jog)
                var points = [
                    CGPoint(x: center.x + offset, y: center.y),
                    CGPoint(x: center.x + offset, y: bendY),
                    CGPoint(x: center.x + offset + jog, y: endY),
                ]
                if index % 2 == 1 {
                    points.append(CGPoint(x: center.x + offset + jog, y: endY + direction * roomY * 0.08))
                }
                traces.append(CircuitTrace(points: points, isAccent: index % 4 == 1,
                                           delay: Double(spread(index, side + 2)) * 0.3))
            }
            for index in 0..<7 {
                let offset = (CGFloat(index) / 6 - 0.5) * logo.height * 0.76
                let length = logo.width / 2 + roomX * (0.4 + spread(index, side + 4) * 0.28)
                let limit = roomX * 0.15
                let jog = min(max(offset * 0.22, -limit), limit)
                let bendX = center.x + direction * length
                traces.append(CircuitTrace(
                    points: [
                        CGPoint(x: center.x, y: center.y + offset),
                        CGPoint(x: bendX, y: center.y + offset),
                        CGPoint(x: bendX + direction * abs(jog), y: center.y + offset + jog),
                    ],
                    isAccent: index % 4 == 2,
                    delay: Double(spread(index, side + 6)) * 0.3
                ))
            }
        }
        return traces
    }

    /// An even-looking 0..<1 value for each trace.
    private static func spread(_ index: Int, _ salt: Int) -> CGFloat {
        let value = CGFloat(index) * 0.618 + CGFloat(salt) * 0.273
        return value - value.rounded(.down)
    }
}

// MARK: - Splash

/// Continues from the system launch screen: same background, same logo, same place. The circuit then
/// draws itself outward and the app fades in. The app is already loading underneath.
struct SplashView: View {
    /// Shows the finished picture and stays, as the backdrop of the lock screen.
    var isStill = false
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    private var isMoving: Bool { !isStill && !reduceMotion }

    private static let drawTime = 0.65
    private static let totalTime = 1.9
    private static let logoSize = CGSize(width: 220, height: 180)

    private static let base   = Color(red: 0.012, green: 0.133, blue: 0.373)  // matches LaunchBackground
    private static let center = Color(red: 0.031, green: 0.259, blue: 0.698)
    private static let edge   = Color(red: 0.004, green: 0.047, blue: 0.196)
    private static let blue   = Color(red: 0.376, green: 0.690, blue: 1.000)
    private static let red    = Color(red: 1.000, green: 0.290, blue: 0.361)

    var body: some View {
        GeometryReader { geometry in
            let traces = CircuitTrace.all(in: geometry.size, logo: Self.logoSize)
            ZStack {
                Self.base
                TimelineView(.animation(paused: !isMoving)) { timeline in
                    // Reduce Motion shows the finished picture, with nothing moving.
                    let time = isMoving ? timeline.date.timeIntervalSince(start) : Self.totalTime
                    Canvas { context, size in
                        draw(traces, at: time, pulses: isMoving, in: &context, size: size)
                    }
                }
                Image("LaunchLogo")
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { if !isStill { onFinished() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Brand.current.organization), loading")
        .task {
            guard !isStill else { return }
            start = Date()
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.7 : Self.totalTime))
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }

    private func draw(_ traces: [CircuitTrace], at time: Double, pulses: Bool,
                      in context: inout GraphicsContext, size: CGSize) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        var background = context
        background.opacity = min(1, max(0, time / 0.4))
        background.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(Gradient(colors: [Self.center, Self.edge]), center: middle,
                                  startRadius: 0, endRadius: max(size.width, size.height) * 0.62)
        )

        // The same drawing twice: blurred for the glow, then sharp on top.
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: 9))
            strokes(traces, at: time, pulses: pulses, width: 6, in: &glow)
        }
        strokes(traces, at: time, pulses: pulses, width: 2.5, in: &context)
    }

    private func strokes(_ traces: [CircuitTrace], at time: Double, pulses: Bool, width: CGFloat,
                         in context: inout GraphicsContext) {
        for trace in traces {
            let color = trace.isAccent ? Self.red : Self.blue
            let linear = min(1, max(0, (time - 0.15 - trace.delay) / Self.drawTime))
            let progress = 1 - pow(1 - linear, 3)
            guard progress > 0 else { continue }

            context.stroke(trace.path.trimmedPath(from: 0, to: progress), with: .color(color),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))

            let lit = min(1, max(0, (linear - 0.75) / 0.25))
            if lit > 0 {
                context.fill(circle(at: trace.end, radius: 6 * lit), with: .color(color))
                context.fill(circle(at: trace.end, radius: 2.6 * lit), with: .color(.white))
            }

            // A pulse of traffic follows once the trace is drawn.
            let pulse = (time - 0.15 - trace.delay - Self.drawTime) / 0.6
            if pulses, pulse > 0, pulse < 1 {
                let head = trace.path.trimmedPath(from: max(0, pulse - 0.12), to: pulse)
                context.stroke(head, with: .color(.white),
                               style: StrokeStyle(lineWidth: width + 1, lineCap: .round))
            }
        }
    }

    private func circle(at point: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
    }
}

/// Shows the splash once per launch, over content that is already loading.
struct SplashGate<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var isShowingSplash = true

    var body: some View {
        ZStack {
            content()
            if isShowingSplash {
                SplashView {
                    // First, so that nothing shows between the picture and the lock.
                    AppLock.shared.splashFinished()
                    withAnimation(.easeOut(duration: 0.35)) { isShowingSplash = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
    }
}

#Preview {
    SplashView(onFinished: {})
}
