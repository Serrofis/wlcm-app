// The globe: a camera that comes closer, so the round edge always stays at the same place.
// The ball itself (night photo, dots or plain land) is drawn by the graphics chip; coasts, cities and names lie on top of it.
import MetalKit
import SwiftUI

enum GlobeLook: String, CaseIterable, Identifiable {
    case night, dots, dark
    var id: String { rawValue }
    var name: String { self == .night ? "Earth at night" : self == .dots ? "Dotted" : "Simple" }
}
enum TroubleLook: String, CaseIterable, Identifiable {
    case area, pulse, cols
    var id: String { rawValue }
    var name: String { self == .area ? "Red area" : self == .pulse ? "Pulsing dot" : "Columns" }
}

struct GlobeSpot: Identifiable {
    enum Level: Int { case none, ok, no, amber, red }
    var id = "", name = ""
    var lat = 0.0, lon = 0.0
    var level = Level.none
    var rides = 0
    var heavy = 0.0 // 0 to 1: how many transfers its trouble touches
    static let colors: [Level: Color] = [.red: Color(hex: 0xFF6B6B), .amber: Color(hex: 0xFFD27A), .ok: Color(hex: 0x00CF95), .no: Color(hex: 0xB9A3FF), .none: Color(hex: 0x66737B)]
}

/// Where the camera is, and how it moves. Stepped once for each picture.
@MainActor final class GlobeCamera: ObservableObject {
    @Published private(set) var awake = true // false: nothing moves, nothing is drawn again
    var lon = 15.0, lat = 30.0, zoom = 1.0, zoomTo = 1.0
    var goal: (lon: Double, lat: Double)?
    var spin = true, held = false, calm = false, pulses = false
    var hits: [(x: Double, y: Double, r: Double, id: String)] = [] // where the cities were drawn last
    private var last: Date?

    func wake() { if !awake { last = nil; awake = true } }
    func step(_ now: Date) {
        let dt = last.map { min(60, max(0, now.timeIntervalSince($0) * 1000)) } ?? 16
        last = now
        if let to = goal {
            let d = (to.lon - lon + 540).truncatingRemainder(dividingBy: 360) - 180, e = to.lat - lat, k = calm ? 1 : 1 - exp(-dt / 160)
            lon += d * k; lat += e * k
            if abs(d) + abs(e) < 0.2 { goal = nil }
        } else if spin, !held, !calm { lon += dt * 0.004 / zoom }
        if zoomTo != zoom {
            zoom *= pow(zoomTo / zoom, calm ? 1 : 1 - exp(-dt / 90))
            if abs(zoomTo / zoom - 1) < 0.003 { zoom = zoomTo }
        }
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        if goal == nil, zoomTo == zoom, !held, calm || (!spin && !pulses), awake {
            Task { @MainActor in if self.goal == nil, self.zoomTo == self.zoom, !self.held { self.awake = false } }
        }
    }
    func closer(_ k: Double) { zoomTo = max(1, min(9, zoomTo * k)); wake() }
    func drag(_ x: Double, _ y: Double, radius: Double) {
        let k = 57 / (radius * zoom)
        spin = false; goal = nil
        lon -= x * k / max(0.4, cos(lat * .pi / 180))
        lat = max(-85, min(85, lat + y * k))
        wake()
    }
    func show(_ lat: Double, _ lon: Double) { spin = false; goal = (lon, max(-60, min(60, lat))); if zoomTo < 2 { zoomTo = 2 }; wake() }
    func whole() { zoomTo = 1; spin = true; wake() }
    func hit(_ x: Double, _ y: Double) -> String? {
        var best = 24.0, found: String?
        for one in hits.reversed() { let d = hypot(one.x - x, one.y - y) - one.r / 2; if d < best - 0.01 { best = d; found = one.id } }
        return found
    }
}

/// From a place on earth to a point on the screen
struct GlobeView2D {
    let m: Double, r: Double, zoom: Double, lim: Double, zp: Double, zm: Double
    let sl: Double, cl: Double, so: Double, co: Double

    @MainActor init(_ cam: GlobeCamera, size: Double, radius: Double) {
        m = size / 2; r = radius; zoom = cam.zoom
        zp = zoom * zoom + 1; zm = zoom * zoom - 1; lim = zm / zp
        sl = sin(cam.lat * .pi / 180); cl = cos(cam.lat * .pi / 180); so = sin(cam.lon * .pi / 180); co = cos(cam.lon * .pi / 180)
    }
    static func ball(_ lon: Double, _ lat: Double) -> SIMD3<Double> {
        let a = lon * .pi / 180, b = lat * .pi / 180
        return SIMD3(cos(b) * sin(a), sin(b), cos(b) * cos(a))
    }
    /// over: how far it is in front of the edge (below 0: behind the earth); near: 1 in the middle
    func point(_ p: SIMD3<Double>, lift: Double = 1) -> (at: CGPoint, over: Double, near: Double) {
        let x = p.x * co - p.z * so, k = p.x * so + p.z * co, c = sl * p.y + cl * k
        let f = r * lift * 2 * zoom / (zp - zm * lift * c)
        return (CGPoint(x: m + f * x, y: m - f * (cl * p.y - sl * k)), c - lim, c)
    }
}

/// Coasts and borders, from Natural Earth
final class GlobeLand {
    static let shared = GlobeLand()
    let coasts: [[SIMD3<Double>]], borders: [[SIMD3<Double>]]
    private let rings: [[Double]]

    private init() {
        let data = Bundle.main.url(forResource: "land", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data("{}".utf8)
        let all = (try? JSONDecoder().decode([String: [[Double]]].self, from: data)) ?? [:]
        func balls(_ lines: [[Double]]) -> [[SIMD3<Double>]] { lines.map { a in stride(from: 0, to: a.count - 1, by: 2).map { GlobeView2D.ball(a[$0] / 10, a[$0 + 1] / 10) } } }
        rings = all["land"] ?? []
        coasts = balls(rings); borders = balls(all["borders"] ?? [])
    }

    /// A flat map, white where there is land: 4096 x 2048
    func mask() -> [UInt8] {
        let w = 4096, h = 2048
        var bytes = [UInt8](repeating: 0, count: w * h)
        bytes.withUnsafeMutableBytes { raw in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            c.setFillColor(gray: 1, alpha: 1)
            let k = Double(w) / 3600
            for a in rings where a.count > 5 {
                // a ring over the date line goes on past the edge of the map, so it is drawn three times, one map apart
                var ring: [(x: Double, y: Double)] = []
                for i in stride(from: 0, to: a.count - 1, by: 2) {
                    var x = a[i]
                    if let last = ring.last { x += ((last.x - x) / 3600).rounded() * 3600 }
                    ring.append((x, a[i + 1]))
                }
                if let first = ring.first, let last = ring.last, abs(last.x - first.x) > 1800 { ring += [(last.x, -900), (first.x, -900)] } // Antarctica goes all the way round
                for shift in [-3600.0, 0, 3600] {
                    c.beginPath()
                    for (i, one) in ring.enumerated() {
                        let p = CGPoint(x: (one.x + shift + 1800) * k, y: (one.y + 900) * k) // its first row in memory is the north
                        if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
                    }
                    c.fillPath()
                }
            }
        }
        return bytes
    }
}

// MARK: the ball

private let ballSource = """
#include <metal_stdlib>
using namespace metal;
struct Camera { float zoom, lon, sl, cl, pixels, step, dot; int look; };
struct Corner { float4 at [[position]]; float2 v; };
vertex Corner corner(uint i [[vertex_id]]) {
    float2 p = float2(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0);
    return { float4(p, 0, 1), p };
}
static float2 place(float lon, float lat, constant Camera &u) {
    float a = lon - u.lon, c = u.sl * sin(lat) + u.cl * cos(lat) * cos(a);
    float f = 2 * u.zoom / ((u.zoom * u.zoom + 1) - (u.zoom * u.zoom - 1) * c);
    return f * float2(cos(lat) * sin(a), u.cl * sin(lat) - u.sl * cos(lat) * cos(a));
}
fragment float4 ball(Corner in [[stage_in]], constant Camera &u [[buffer(0)]], texture2d<float> map [[texture(0)]]) {
    constexpr sampler s(filter::linear, s_address::repeat, t_address::clamp_to_edge);
    float p = length(in.v);
    if (p > 1) return float4(0);
    float z = u.zoom, A = p * (z * z - 1), B = 2 * z, D = p * (z * z + 1);
    float c = atan2(B, A) - acos(min(1.0, D / sqrt(A * A + B * B)));
    float2 d = p > 0 ? in.v / p : float2(0);
    float3 k = float3(sin(c) * d, cos(c));
    float y = clamp(k.y * u.cl + k.z * u.sl, -1.0, 1.0), w = k.z * u.cl - k.y * u.sl;
    float lon = atan2(k.x, w) + u.lon, lat = asin(y), pi = M_PI_F;
    float2 uv = float2(fract(lon / (2 * pi) + 0.5), 0.5 - lat / pi);
    float soft = clamp((1 - p) * u.pixels / 2, 0.0, 1.0);
    float3 o;
    if (u.look == 0) {
        o = map.sample(s, uv, level(0)).rgb * 1.5 * (0.45 + 0.55 * sqrt(max(0.0, 1 - p * p))) + float3(0.02, 0.05, 0.1) * pow(p, 6.0);
    } else {
        float3 middle = u.look == 1 ? float3(22, 36, 43) / 255 : float3(27, 42, 44) / 255;
        o = mix(middle, float3(15, 22, 24) / 255, clamp((distance(in.v, float2(-0.35, 0.4)) - 0.1) / 0.9, 0.0, 1.0));
        if (u.look == 2) {
            o = mix(o, float3(43, 58, 59) / 255, smoothstep(0.35, 0.65, map.sample(s, uv, level(0)).r));
        } else {
            // points in rows, as far apart everywhere on earth: the nearest one, if it is on land
            float row = round(lat / u.step) * u.step;
            float gap = 2 * pi / max(1.0, round(2 * pi * cos(row) / u.step));
            float col = round((lon + pi) / gap) * gap - pi;
            float land = map.sample(s, float2(fract(col / (2 * pi) + 0.5), 0.5 - row / pi), level(0)).r;
            float far = distance(place(col, row, u), in.v) * u.pixels / 2;
            float lim = (z * z - 1) / (z * z + 1), light = 0.22 + 0.5 * (cos(c) - lim) / (1 - lim);
            if (land > 0.35 && row > -1.02) o = mix(o, float3(143, 255, 213) / 255, light * clamp(u.dot - far + 0.5, 0.0, 1.0));
        }
        o *= 1 - 0.4 * clamp((p - 0.7) / 0.3, 0.0, 1.0);
    }
    return float4(min(o, 1.0) * soft, soft);
}
"""

/// Draws the ball. Only the chosen look's picture is loaded.
@MainActor final class BallPainter {
    private struct Camera { var zoom: Float, lon: Float, sl: Float, cl: Float, pixels: Float, step: Float, dot: Float; var look: Int32 }
    static let shared = BallPainter()
    let device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipe: MTLRenderPipelineState?
    private var maps: [Bool: MTLTexture] = [:] // true: the night photo, false: the land
    private var loading = Set<Bool>()
    var ready: (() -> Void)?
    private(set) var broken = false

    private init() {
        device = MTLCreateSystemDefaultDevice()
        guard let device else { broken = true; return }
        queue = device.makeCommandQueue()
        do {
            let code = try device.makeLibrary(source: ballSource, options: nil), plan = MTLRenderPipelineDescriptor()
            plan.vertexFunction = code.makeFunction(name: "corner")
            plan.fragmentFunction = code.makeFunction(name: "ball")
            plan.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipe = try device.makeRenderPipelineState(descriptor: plan)
        } catch { broken = true; print("globe: \(error)") }
    }

    private func load(_ photo: Bool) {
        guard let device, maps[photo] == nil, !loading.contains(photo) else { return }
        loading.insert(photo)
        Task.detached(priority: .userInitiated) {
            var made: MTLTexture?
            if photo {
                if let url = Bundle.main.url(forResource: "night", withExtension: "jpg") { made = try? await MTKTextureLoader(device: device).newTexture(URL: url, options: [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft]) }
            } else {
                let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 4096, height: 2048, mipmapped: false)
                made = device.makeTexture(descriptor: shape)
                GlobeLand.shared.mask().withUnsafeBytes { made?.replace(region: MTLRegionMake2D(0, 0, 4096, 2048), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 4096) }
            }
            let done = made
            await MainActor.run {
                self.loading.remove(photo)
                self.maps = done.map { [photo: $0] } ?? self.maps // one at a time in memory
                if done == nil { self.broken = true }
                self.ready?()
            }
        }
    }

    func draw(_ view: MTKView, _ cam: GlobeCamera, _ look: GlobeLook) {
        load(look == .night)
        guard let pipe, let map = maps[look == .night], let pass = view.currentRenderPassDescriptor, let target = view.currentDrawable, let work = queue?.makeCommandBuffer(), let pen = work.makeRenderCommandEncoder(descriptor: pass) else { return }
        let apart = cam.zoom < 1.4 ? 2.0 : cam.zoom < 2.8 ? 1 : cam.zoom < 5.6 ? 0.5 : 0.25
        let pixels = view.drawableSize.width
        var u = Camera(zoom: Float(cam.zoom), lon: Float(cam.lon * .pi / 180), sl: Float(sin(cam.lat * .pi / 180)), cl: Float(cos(cam.lat * .pi / 180)), pixels: Float(pixels), step: Float(apart * .pi / 180),
                       dot: Float(max(1.5, pixels / 540)), look: look == .night ? 0 : look == .dots ? 1 : 2)
        pen.setRenderPipelineState(pipe)
        pen.setFragmentBytes(&u, length: MemoryLayout<Camera>.stride, index: 0)
        pen.setFragmentTexture(map, index: 0)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        pen.endEncoding()
        work.present(target)
        work.commit()
    }
}

private struct Ball: UIViewRepresentable {
    let cam: GlobeCamera
    let look: GlobeLook
    let at: Date // a new one draws again

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: BallPainter.shared.device)
        view.isPaused = true; view.enableSetNeedsDisplay = false
        view.isOpaque = false; view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.colorPixelFormat = .bgra8Unorm
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.cam = cam; context.coordinator.look = look
        if view.bounds.width > 1 { view.draw() }
    }
    func makeCoordinator() -> Painter { Painter() }
    @MainActor final class Painter: NSObject, MTKViewDelegate {
        var cam: GlobeCamera?, look = GlobeLook.night
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { cam?.wake() }
        func draw(in view: MTKView) { if let cam { BallPainter.shared.draw(view, cam, look) } }
    }
}

// MARK: fingers

/// Turning, pinching and pressing. UIKit's own gestures, so that the page does not scroll while the globe turns.
private struct Fingers: UIViewRepresentable {
    let cam: GlobeCamera
    let radius: Double
    let pick: (String?) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView(), me = context.coordinator
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: me, action: #selector(Hand.pan)), pinch = UIPinchGestureRecognizer(target: me, action: #selector(Hand.pinch))
        let tap = UITapGestureRecognizer(target: me, action: #selector(Hand.tap)), twice = UITapGestureRecognizer(target: me, action: #selector(Hand.twice))
        twice.numberOfTapsRequired = 2
        tap.require(toFail: twice)
        for one in [pan, pinch, tap, twice] { one.delegate = me; view.addGestureRecognizer(one) }
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.now = self }
    func makeCoordinator() -> Hand { Hand(self) }

    @MainActor final class Hand: NSObject, UIGestureRecognizerDelegate {
        var now: Fingers
        private var from = 1.0
        init(_ now: Fingers) { self.now = now }
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { one.view === other.view && !(one is UITapGestureRecognizer) && !(other is UITapGestureRecognizer) }
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { one is UIPanGestureRecognizer && other.view is UIScrollView }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            now.cam.held = g.state == .began || g.state == .changed
            let d = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            now.cam.drag(d.x, d.y, radius: now.radius)
        }
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { from = now.cam.zoom }
            now.cam.zoomTo = max(1, min(9, from * g.scale)); now.cam.zoom = now.cam.zoomTo
            now.cam.wake()
        }
        @objc func tap(_ g: UITapGestureRecognizer) { let p = g.location(in: g.view); now.pick(now.cam.hit(p.x, p.y)) }
        @objc func twice(_ g: UITapGestureRecognizer) { now.cam.closer(1.8) }
    }
}

// MARK: the whole

struct GlobePicture: View {
    @ObservedObject var cam: GlobeCamera
    let spots: [GlobeSpot]
    let look: GlobeLook
    let trouble: TroubleLook
    let chosen: String?
    let pick: (String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var loaded = 0
    @State private var hidden = false // scrolled away

    var body: some View {
        GeometryReader { geo in
            let size = Double(min(geo.size.width, geo.size.height)), radius = size * (trouble == .cols ? 0.42 : 0.465)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !cam.awake || hidden)) { time in
                let _ = cam.step(time.date)
                ZStack {
                    Ball(cam: cam, look: look, at: time.date).frame(width: radius * 2, height: radius * 2)
                    Canvas { pen, _ in paint(&pen, size, radius, time.date) }
                }
                .frame(width: size, height: size)
            }
            .overlay { Fingers(cam: cam, radius: radius, pick: pick) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onScrollVisibilityChange(threshold: 0.02) { hidden = !$0 }
        .onAppear {
            cam.calm = calm; cam.pulses = trouble == .pulse
            BallPainter.shared.ready = { loaded += 1; cam.wake() }
            cam.wake()
        }
        .onChange(of: trouble) { cam.pulses = trouble == .pulse; cam.wake() }
        .onChange(of: look) { cam.wake() }
        .onChange(of: chosen) { cam.wake() }
        .onChange(of: spots.count) { cam.wake() }
        .accessibilityElement().accessibilityLabel("A globe with \(spots.count) cities, \(spots.filter { $0.level == .red }.count) in trouble. The list says the same in words.")
    }

    private func paint(_ pen: inout GraphicsContext, _ size: Double, _ r: Double, _ now: Date) {
        let v = GlobeView2D(cam, size: size, radius: r), m = size / 2, middle = CGPoint(x: m, y: m), zoom = cam.zoom, night = look == .night
        let disc = Path(ellipseIn: CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r))

        // the glow around it
        var ring = Path(CGRect(x: 0, y: 0, width: size, height: size)); ring.addPath(disc)
        let glow = night ? Color(hex: 0x6FA8FF).opacity(0.44) : Color(hex: 0x8FFFD5).opacity(0.25)
        pen.fill(ring, with: .radialGradient(Gradient(colors: [glow, glow.opacity(0)]), center: middle, startRadius: r * 0.97, endRadius: m), style: FillStyle(eoFill: true))
        pen.stroke(disc, with: .color(night ? Color(hex: 0x8FBCFF).opacity(0.5) : Color(hex: 0x8FFFD5).opacity(0.31)), lineWidth: 1)

        var ground = pen
        ground.clip(to: disc)
        if BallPainter.shared.broken { // no graphics chip to ask: a plain ball under the coasts
            pen.fill(disc, with: .radialGradient(Gradient(colors: [Color(hex: 0x1B2A2C), Color(hex: 0x0F1618)]), center: CGPoint(x: m - r * 0.35, y: m - r * 0.4), startRadius: r * 0.1, endRadius: r))
        }
        if look != .dots || zoom > 1.8 {
            ground.stroke(lines(GlobeLand.shared.coasts, v), with: .color(night ? Color(hex: 0x9CC4FF).opacity(0.4) : look == .dots ? Color(hex: 0x8FFFD5).opacity(0.27) : Color(hex: 0x4D6461)), lineWidth: 0.8)
            ground.stroke(lines(GlobeLand.shared.borders, v), with: .color(.white.opacity(night ? 0.22 : 0.12)), lineWidth: 0.7)
        }

        let z = min(1.6, size / 520) * sqrt(min(zoom, 3.5))
        var seen: [Seen] = []
        for one in spots {
            let ball = GlobeView2D.ball(one.lon, one.lat), p = v.point(ball)
            if p.over > 0.03 / zoom { seen.append(Seen(spot: one, ball: ball, at: p.at, near: p.near)) }
        }
        seen.sort { $0.spot.level.rawValue < $1.spot.level.rawValue }
        if trouble == .area {
            let red = Color(red: 1, green: 60 / 255, blue: 60 / 255)
            for one in seen where one.spot.level == .red {
                let s = (15 + 20 * one.spot.heavy) * z
                ground.fill(circle(one.at, s), with: .radialGradient(Gradient(stops: [.init(color: red.opacity(0.72), location: 0), .init(color: red.opacity(0.36), location: 0.5), .init(color: red.opacity(0), location: 1)]), center: one.at, startRadius: 0, endRadius: s))
            }
        }

        var hits: [(x: Double, y: Double, r: Double, id: String)] = []
        var names: [(spot: GlobeSpot, at: CGPoint, s: Double)] = []
        for one in seen {
            let c = one.spot, color = GlobeSpot.colors[c.level] ?? .gray
            var at = one.at, s: Double
            switch c.level {
            case .red: s = (trouble == .area ? 3.6 : trouble == .pulse ? 4.6 : 3.25) * z
            case .amber: s = 3.8 * z
            default: s = (2 + min(1.6, sqrt(Double(c.rides)) / 8)) * z
            }
            if c.level == .red, trouble == .pulse {
                let w = calm ? 0.5 : (now.timeIntervalSinceReferenceDate / 1.6 + c.lat + 90).truncatingRemainder(dividingBy: 1)
                pen.fill(circle(at, s + 15 * w * z), with: .color(color.opacity(0.34 * (1 - w))))
            }
            if c.level == .red, trouble == .cols {
                let h = 0.15 + 0.85 * c.heavy, w = 2.6 * z
                hits.append((at.x, at.y, w, c.id))
                let top = v.point(one.ball, lift: 1 + 0.15 * h * min(1, 2 / max(1e-9, zoom * zoom - 1))).at
                var line = Path(); line.move(to: at)
                at = CGPoint(x: top.x, y: max(14, top.y - 30 * h * z * one.near))
                line.addLine(to: at)
                pen.stroke(line, with: .color(Color(hex: 0xA82F35)), style: StrokeStyle(lineWidth: w * 2, lineCap: .round))
                pen.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
            hits.append((at.x, at.y, s, c.id))
            pen.fill(circle(at, s), with: .color(color.opacity(c.level == .ok ? 0.85 : c.level == .none ? 0.7 : 1)))
            if c.id == chosen { pen.stroke(circle(at, s + 3.5), with: .color(.white), lineWidth: 2) }
            if c.level == .red || c.id == chosen || c.level == .amber && zoom > 1.8 { names.append((c, at, s)) }
        }
        cam.hits = hits

        // names, where there is room: the chosen city first, then the heaviest trouble
        var taken: [CGRect] = []
        func rank(_ c: GlobeSpot) -> Double { c.id == chosen ? 9 : Double(c.level.rawValue) + c.heavy }
        names.sort { rank($0.spot) > rank($1.spot) }
        for one in names {
            let words = pen.resolve(Text(one.spot.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
            let w = Double(words.measure(in: CGSize(width: 300, height: 30)).width), right = Double(one.at.x) + one.s + 5
            let box = CGRect(x: right + w > size ? Double(one.at.x) - one.s - 5 - w : right, y: Double(one.at.y) - 8, width: w, height: 16)
            if one.spot.id != chosen, taken.contains(where: { $0.intersects(box) }) { continue }
            taken.append(box)
            var shade = pen
            for _ in 0..<2 { shade.addFilter(.shadow(color: Color(hex: 0x0F1618), radius: 1.6)) }
            shade.draw(words, at: CGPoint(x: box.minX, y: one.at.y), anchor: .leading)
        }
    }

    private struct Seen { let spot: GlobeSpot, ball: SIMD3<Double>, at: CGPoint, near: Double }
    private func circle(_ p: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
    private func lines(_ all: [[SIMD3<Double>]], _ v: GlobeView2D) -> Path {
        var path = Path()
        for line in all {
            var on = false
            for one in line {
                let p = v.point(one)
                if p.over > 0 { if on { path.addLine(to: p.at) } else { path.move(to: p.at) }; on = true } else { on = false }
            }
        }
        return path
    }
}
