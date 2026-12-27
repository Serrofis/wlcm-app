// The automation in motion, after the extension's panel: the ring, the line of steps, and the row that fills while wlcm works on it.
import SwiftUI

/// Everything moves with the clock only while it has to, and stands still with Reduce Motion.
private struct Ticking<Content: View>: View {
    let live: Bool
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        if live, !calm { TimelineView(.animation(minimumInterval: 1 / 40)) { content($0.date) } } else { TimelineView(.periodic(from: .now, by: 1)) { content($0.date) } }
    }
}

struct Ring: View {
    let plan: Plan
    let wait: String
    var size: CGFloat = 54
    @Environment(\.accessibilityReduceMotion) private var calm

    private var phase: String { plan.now?.phase ?? "" }
    private var working: Bool { phase == "work" || phase == "look" }

    var body: some View {
        let width = size / 11
        Ticking(live: phase == "soon" || working) { time in
            let dial = plan.dial(time, wait: wait)
            let color = dial.bad ? Color.warm : Color.mint2
            ZStack {
                Circle().fill(RadialGradient(colors: [color.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().stroke(.white.opacity(0.08), lineWidth: width)
                Circle().trim(from: 0, to: max(0.001, dial.part))
                    .stroke(AngularGradient(colors: dial.bad ? [.warm, Color(hex: 0xFF5A4F)] : [Color(hex: 0x2FBF71), .mint2], center: .center, startAngle: .zero, endAngle: .degrees(360 * max(0.05, dial.part))),
                            style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(0.55), radius: size / 9)
                    .animation(phase == "soon" ? nil : .spring(duration: 0.8, bounce: 0.15), value: dial.part)
                if working, !calm { // a light runs around while something is being done
                    Circle().trim(from: 0, to: 0.16).stroke(AngularGradient(colors: [.clear, .white.opacity(0.85)], center: .center, startAngle: .zero, endAngle: .degrees(58)), style: StrokeStyle(lineWidth: width * 0.55, lineCap: .round))
                        .rotationEffect(.degrees(time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360))
                }
                Group {
                    if phase == "done" { Image(systemName: dial.bad ? "exclamationmark" : "checkmark").font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(color).transition(.scale(scale: 0.3).combined(with: .opacity)) } else {
                        Text(dial.ring).font(.system(size: size * 0.29, weight: .bold, design: .rounded).monospacedDigit()).contentTransition(.numericText(countsDown: true)).lineLimit(1).minimumScaleFactor(0.6).padding(width * 1.6)
                            .animation(.snappy(duration: 0.3), value: dial.ring)
                    }
                }
            }
            .frame(width: size, height: size)
        }
        .animation(.spring(duration: 0.45, bounce: 0.35), value: phase)
        .sensoryFeedback(trigger: phase) { _, now in now == "done" ? (plan.now?.bad == true ? .warning : .success) : nil }
    }
}

/// EM, A/C off, BC, Group, A/C on: done, now and still to come
struct StepLine: View {
    let now: Plan.Now
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let names = now.names
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { one in
                let done = now.phase == "done" && !now.bad || now.phase != "soon" && one.offset < now.index, here = now.phase == "work" && one.offset == now.index
                let failed = now.phase == "done" && now.bad && one.offset == now.index
                VStack(spacing: 5) {
                    ZStack {
                        HStack(spacing: 0) {
                            half(one.offset > 0, done || here || failed)
                            half(one.offset < names.count - 1, done)
                        }
                        if here, !calm {
                            Circle().fill(Color.mint2.opacity(0.35)).frame(width: 13, height: 13)
                                .phaseAnimator([false, true]) { dot, big in dot.scaleEffect(big ? 2.1 : 1).opacity(big ? 0 : 0.9) } animation: { $0 ? .easeOut(duration: 1.3) : .linear(duration: 0.01) }
                        }
                        Circle().fill(failed ? Color.warm : done || here ? Color.mint2 : Color(hex: 0x1B2B26)).frame(width: 13, height: 13)
                            .overlay { Circle().stroke(done || here || failed ? .clear : .white.opacity(0.25), lineWidth: 1.5) }
                            .overlay { if done { Image(systemName: "checkmark").font(.system(size: 7.5, weight: .black)).foregroundStyle(.black).transition(.scale.combined(with: .opacity)) } }
                    }
                    .frame(height: 15)
                    Text(one.element).font(.system(size: 10.5, weight: here ? .bold : .medium)).foregroundStyle(failed ? Color.warm : here ? .white : done ? Color.mint2 : .soft).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: now.index)
        .animation(.spring(duration: 0.5, bounce: 0.2), value: now.phase)
    }
    private func half(_ shown: Bool, _ on: Bool) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.white.opacity(shown ? 0.12 : 0))
            Rectangle().fill(shown ? Color.mint2 : .clear).scaleEffect(x: on ? 1 : 0, anchor: .leading)
        }
        .frame(height: 2)
    }
}

/// Behind a transfer's row: green fills it step by step, with a light on its front edge
struct RowFill: View {
    let job: Plan.Job
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        let green = job.bad ? Color.warm : Color(hex: 0x2FBF71)
        GeometryReader { geo in
            Ticking(live: job.phase != "done") { time in
                let t = time.timeIntervalSinceReferenceDate, width = geo.size.width, front = width * job.part(time)
                ZStack(alignment: .leading) {
                    green.opacity(job.phase == "soon" && !calm ? 0.07 + 0.05 * (1 + sin(t * 3)) / 2 : 0.07)
                    ZStack(alignment: .trailing) {
                        LinearGradient(colors: [green.opacity(0.22), green.opacity(0.42)], startPoint: .leading, endPoint: .trailing)
                        if job.phase == "work", !calm { // a sheen passes over what is filled
                            LinearGradient(colors: [.clear, .white.opacity(0.16), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 110)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .offset(x: -110 + (front + 110) * t.truncatingRemainder(dividingBy: 2.2) / 2.2)
                        }
                        if job.phase != "done" { Capsule().fill(job.bad ? Color.warm : .mint2).frame(width: 2.5).shadow(color: .mint2, radius: 6).shadow(color: .mint2.opacity(0.7), radius: 12) }
                    }
                    .frame(width: max(0, front)).clipped()
                    .opacity(front > 1 ? 1 : 0)
                    .animation(.spring(duration: 0.9, bounce: 0.1), value: job.index)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// "BC in 0:03" on the row's lower edge
struct RowTab: View {
    let job: Plan.Job
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { time in
            HStack(spacing: 4) {
                if job.phase == "done" { Image(systemName: job.bad ? "exclamationmark" : "checkmark").font(.system(size: 8.5, weight: .black)) }
                Text(job.word(time.date)).contentTransition(.numericText(countsDown: true)).monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .bold)).lineLimit(1).fixedSize().foregroundStyle(.black)
            .padding(.horizontal, 10).padding(.top, 2.5).padding(.bottom, 1.5)
            .background(job.bad ? Color.warm : .mint2, in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
            .animation(.snappy, value: job.word(time.date))
        }
    }
}
