import Foundation
import Isomer
import Metal
#if os(iOS) || os(macOS)
import ShireworksKit
#endif
import SwiftUI
import Three
import ThreeIsomer

extension TerrainDemo {
    func prepare(_ target: RenderTarget) {
        camera.aspect = Float(target.width) / Float(target.height)
        target.pass.colorAttachments[0].clearColor = MTLClearColorMake(191.0/255, 209.0/255, 229.0/255, 1)
    }
}

@MainActor
final class GalleryScene {
    private var probe: RenderProbe?
    private var renderer: Renderer?
    private var instances: InstancesDemo?
    private(set) var attractors: AttractorsDemo?
    // Keep the seed pose until the controls read the user's motion preference,
    // including when the Metal device becomes ready after the controls appear.
    var particlesPaused = true
    var particleSettings = AttractorsDemo.Settings() {
        didSet { attractors?.settings = particleSettings }
    }
    private(set) var terrain: TerrainDemo?
    private(set) var environmentDemo: EnvironmentDemo?
    private var lighting: LightingDemo?
    private(set) var fox: FoxDemo?
    private(set) var scatter: ScatterDemo?
    private(set) var marching: MarchingDemo?
    private(set) var bloom: BloomDemo?
    private var benchmarkFrame = 0
    private(set) var model: ModelDemo?
    private var loading = false
    private var proofStarted = false
    private var loadError: (any Error)?
    private var cube: CubeDemo?
    private var device: (any MTLDevice)?
    private let start = ProcessInfo.processInfo.systemUptime
    private let environment = ProcessInfo.processInfo.environment

    let demo: String
    var meter: FrameMeter?

    init(demo: String? = nil) {
        self.demo = demo ?? environment["ISO_THREE_DEMO"] ?? "tokyo"
    }

    var showsPicker: Bool {
        showsControls && environment["ISO_THREE_TIME"] == nil && environment["ISO_THREE_CAPTURE"] == nil &&
        environment["ISO_THREE_BENCHMARK"] != "1" && environment["ISO_THREE_PROOF"] != "1" && demo != "probe"
    }

    var interactive: Bool { demo == "tokyo" && environment["ISO_THREE_TIME"] == nil }
    var showsControls: Bool { environment["ISO_THREE_POSTER"] != "1" }
    var showModel: Bool {
        switch demo {
        case "tokyo", "glb", "fox", "environment", "bloom", "scatter", "marching": true
        default: false
        }
    }

    func load(page: URL?, done: @escaping @MainActor () -> Void) {
        guard showModel, !loading else { return }
        #if os(WASI)
        guard page != nil else { return }
        #endif
        loading = true
        Task {
            do {
                if demo == "marching" {
                    let demo = try await MarchingDemo(page: page)
                    demo.paused = showsPicker
                    marching = demo
                } else if demo == "scatter" {
                    let demo = try await ScatterDemo(page: page)
                    if let count = environment["ISO_THREE_COUNT"].flatMap(Int.init),
                       (0...ScatterDemo.capacity).contains(count) { demo.count = count }
                    demo.paused = showsPicker
                    scatter = demo
                } else if demo == "bloom" {
                    bloom = try await BloomDemo(page: page)
                } else if demo == "fox" {
                    fox = try await FoxDemo(page: page, shadows: environment["ISO_THREE_SHADOWS"] != "0")
                    fox?.paused = showsPicker
                } else if demo == "environment" {
                    environmentDemo = try await EnvironmentDemo(page: page)
                    environmentDemo?.paused = showsPicker
                } else {
                    // Website captures use the inline camera, without the gallery sky.
                    // ISO_THREE_POSTER alone just hides controls for benchmarks.
                    let matte = environment["ISO_THREE_MATTE"]
                    let inline = demo == "tokyo" && !showsControls && (matte == "white" || matte == "black")
                    let scene = try await ModelDemo(page: page, tokyo: demo == "tokyo", inline: inline)
                    if inline {
                        let level: Double = matte == "white" ? 1 : 0
                        scene.backdrop = MTLClearColorMake(level, level, level, 1)
                    }
                    model = scene
                }
            }
            catch { loadError = error }
            done()
        }
    }

    #if os(WASI)
    private var probeReady = false

    // WebGPU render-target data reaches the CPU via an asynchronous blit.
    // Use an odd row width so an unhandled copy pitch cannot go unnoticed.
    private func verifyReadback(queue: any MTLCommandQueue) async throws {
        let size = 65
        let target = try RenderTarget.offscreen(queue: queue, width: size, height: size)
        let test = try RenderProbe(device: queue.device, format: .rgba8Unorm)
        guard let texture = target.pass.colorAttachments[0].texture, let command = queue.makeCommandBuffer()
        else { throw RenderError.commandFailed("Readback command") }
        try test.encode(into: target, command: command)
        guard let blit = command.makeBlitCommandEncoder() else { throw RenderError.commandFailed("Readback blit") }
        blit.synchronize(resource: texture)
        blit.endEncoding()
        let success = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        guard success else { throw RenderError.commandFailed("GPU readback failed") }
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        rgba.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: 4 * size,
                             from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        func sample(_ x: Int, _ y: Int) -> [UInt8] {
            let offset = (size * y + x) * 4
            return Array(rgba[offset..<(offset + 4)])
        }
        guard sample(0, 0) == [0, 0, 255, 255], sample(32, 32) == [55, 0, 0, 255],
              sample(43, 32) == [0, 255, 0, 255] else {
            throw RenderError.commandFailed("Incorrect WebGPU readback")
        }
        print("Three WebGPU offscreen RGBA8 readback passed")
    }
    #endif

    func draw(_ frame: MetalViewFrame, compact: Bool = false) throws {
        if let loadError { throw loadError }
        if proofStarted { return }
        let target = try RenderTarget(frame: frame)
        let diagnostic = demo == "probe"
        if device !== frame.device {
            if diagnostic {
                probe = try RenderProbe(device: frame.device, format: frame.texture.pixelFormat)
                #if os(WASI)
                let queue = target.queue
                probeReady = false
                Task {
                    do {
                        try await verifyReadback(queue: queue)
                        if device === queue.device { probeReady = true }
                    } catch { loadError = error }
                }
                #endif
            } else if demo == "attractors" {
                let count = environment["ISO_THREE_COUNT"].flatMap(Int.init) ?? 262144
                guard (1...262144).contains(count) else {
                    throw RenderError.invalidTarget("Use 1 to 262144 particles")
                }
                attractors = try AttractorsDemo(device: frame.device, format: frame.texture.pixelFormat,
                                                count: count, packed: environment["ISO_THREE_BATCH"] != "1")
                attractors?.settings = particleSettings
            } else if showModel {
                renderer = try Renderer(device: frame.device)
            } else if demo == "instances" {
                renderer = try Renderer(device: frame.device)
                instances = try InstancesDemo(count: environment["ISO_THREE_COUNT"] == "1000" ? 1000 : 10000)
            } else if demo == "terrain" {
                renderer = try Renderer(device: frame.device)
                terrain = try TerrainDemo()
            } else if demo == "lighting" {
                renderer = try Renderer(device: frame.device)
                lighting = try LightingDemo()
            } else {
                renderer = try Renderer(device: frame.device)
                cube = try CubeDemo(texture: CubeDemo.crate())
            }
            #if canImport(ImageIO) && canImport(Darwin)
            if let folder = environment["ISO_THREE_CAPTURE"] {
                let queue = target.queue
                let complete: @MainActor @Sendable (Result<Double?, RenderError>) -> Void = { [weak self] result in
                    guard let self, self.renderer?.onFrameComplete != nil || self.attractors?.onFrameComplete != nil
                    else { return }
                    self.renderer?.onFrameComplete = nil
                    self.attractors?.onFrameComplete = nil
                    let proof = self.environment["ISO_THREE_PROOF"] == "1"
                    let benchmark = self.environment["ISO_THREE_BENCHMARK"]
                    if proof || benchmark == "scene" { self.proofStarted = true }
                    Task {
                        do {
                            _ = try result.get()
                            if let launch = self.environment["ISO_THREE_LAUNCH"].flatMap(Double.init) {
                                try AppleCapture.firstFrame(at: folder, launch: launch)
                            }
                            let settings = AppleCapture.Settings(
                                count: self.attractors?.count ?? self.instances?.mesh.count ?? self.scatter?.count,
                                packed: self.environment["ISO_THREE_BATCH"] != "1",
                                shadows: self.environment["ISO_THREE_SHADOWS"] != "0"
                            )
                            try await AppleCapture.capture(at: folder, queue: queue, demo: self.demo, settings: settings)
                            if proof && self.demo == "tokyo" {
                                try await AppleCapture.capture(at: folder, queue: queue, demo: "cube")
                            }
                            if benchmark == "scene" {
                                try await AppleCapture.benchmarkScene(
                                    at: folder, queue: queue, demo: self.demo, settings: settings
                                )
                            } else if benchmark == "1" {
                                try await AppleCapture.benchmark(at: folder, queue: queue)
                            }
                        }
                        catch { print("Three capture failed: \(error)") }
                    }
                }
                renderer?.onFrameComplete = complete
                attractors?.onFrameComplete = complete
            }
            #endif
            device = frame.device
        }
        let time = environment["ISO_THREE_PROOF"] == "1" ? 0 : environment["ISO_THREE_TIME"].flatMap(Double.init)
            ?? (ProcessInfo.processInfo.systemUptime - start)
        if let probe {
            #if os(WASI)
            guard probeReady else { return }
            #endif
            try probe.render(into: target)
        }
        else if let marching, let renderer {
            let timing = environment["ISO_THREE_BENCHMARK"] == "1"
            let fixed = timing || environment["ISO_THREE_TIME"] != nil
            guard try marching.render(time: timing ? Double(benchmarkFrame) / 60 : time,
                                      fixed: fixed, target: target, renderer: renderer) else { return }
            if timing { benchmarkFrame += 1 }
        }
        else if let scatter, let renderer {
            let timing = environment["ISO_THREE_BENCHMARK"] == "1"
            // A fixed pose needs every lifecycle step from the seed. Cap
            // URL seeks to avoid blocking the main actor on unbounded input.
            let sample = timing ? Double(benchmarkFrame) / 60 : (environment["ISO_THREE_TIME"] != nil ? min(time, 60) : time)
            let output = try scatter.prepare(time: sample,
                fixed: timing || environment["ISO_THREE_TIME"] != nil, target: target)
            guard try renderer.render(scatter.scene, camera: scatter.camera, into: output) else { return }
            if timing { benchmarkFrame += 1 }
        }
        else if let bloom, let renderer {
            guard try bloom.render(into: target, renderer: renderer, compact: compact,
                                   continuous: environment["ISO_THREE_BENCHMARK"] == "1") else { return }
        }
        else if let fox, let renderer {
            // For timing comparisons, sample the same poses on both engines
            // regardless of load time, display refresh rate or skipped frames.
            let fixed = environment["ISO_THREE_BENCHMARK"] == "1"
            try fox.update(time: fixed ? Double(benchmarkFrame) / 60 : time, target: target)
            guard try renderer.render(fox.scene, camera: fox.camera, into: target) else { return }
            if fixed { benchmarkFrame += 1 }
        }
        else if let demo = environmentDemo, let renderer {
            let fixed = environment["ISO_THREE_BENCHMARK"] == "1"
            try demo.update(time: fixed ? Double(benchmarkFrame) / 60 : time, target: target, renderer: renderer)
            guard try renderer.render(demo.scene, camera: demo.camera, into: target) else { return }
            if fixed { benchmarkFrame += 1 }
        }
        else if let model, let renderer {
            guard try model.draw(time: time, target: target, renderer: renderer, interactive: interactive) else { return }
        }
        else if let instances, let renderer {
            let fixed = environment["ISO_THREE_BENCHMARK"] == "1"
            let sample = fixed ? Double(benchmarkFrame) / 60 : time
            guard try instances.draw(time: sample, target: target, renderer: renderer) else { return }
            if fixed { benchmarkFrame += 1 }
        }
        else if let attractors {
            attractors.paused = showsPicker && particlesPaused
            try attractors.draw(target)
        }
        else if let terrain, let renderer {
            terrain.prepare(target)
            guard try renderer.render(terrain.scene, camera: terrain.camera, into: target) else { return }
        }
        else if let lighting, let renderer {
            guard try renderer.render(lighting.scene, camera: lighting.camera, into: target) else { return }
        }
        else if let cube, let renderer {
            guard try cube.draw(time: time, target: target, renderer: renderer) else { return }
        }
        else { return }
        // Particles draw once to a linear texture, then once to the display.
        meter?.submit(at: ProcessInfo.processInfo.systemUptime, draws: bloom?.draws ?? renderer?.drawCount ?? 2,
                      width: target.width, height: target.height)
    }
}

@main
struct Gallery: App {
    var body: some SwiftUI.Scene {
        WindowGroup("Three") {
            #if os(WASI)
            if ProcessInfo.processInfo.environment["ISOMER_BUNDLE_IDENTIFIER"] == "com.LoganShire.Three.Site" {
                ThreeWebsite()
            } else {
                GalleryView()
            }
            #else
            GalleryView().shireworks()
            #endif
        }
        #if os(macOS)
        .commands { ShakeKitCommands() }
        #endif
    }
}

#if os(WASI)
/// Guard both orientations before creating a MetalView. A landscape phone
/// can have a regular horizontal size class in a browser.
struct BloomPreview<Content: View>: View {
    let viewport: CGSize
    @ViewBuilder let content: () -> Content
    @State private var ready = false

    private var compact: Bool { min(viewport.width, viewport.height) < 500 }

    var body: some View {
        Group {
            if compact { notice }
            else if ready { content() }
            else { ProgressView() }
        }
        .task(id: compact) {
            ready = false
            guard !compact else { return }
            // Browser rotation can update width and height in different
            // frames, briefly reporting a square, desktop-sized viewport.
            do { try await Task.sleep(nanoseconds: 400_000_000) }
            catch { return }
            if !Task.isCancelled { ready = true }
        }
    }

    private var notice: some View {
        VStack(spacing: 12) {
            Text("Open Selective Bloom on a desktop")
                .font(.system(size: 18, weight: .semibold))
            Text("The lower-resolution version still needs testing on phones. Choose another example to keep exploring.")
                .font(.system(size: 15))
        }
        .multilineTextAlignment(.center)
        .foregroundColor(.white)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.10, green: 0.10, blue: 0.14))
    }
}
#endif

struct GalleryView: View {
    @State private var page: URL?
    @State private var scene = GalleryScene()
    @State private var loaded = false
    @State private var paused = false
    @State private var choosing = false
    @State private var failure: String?

    // The DOM host installs its device when the first MetalView mounts.
    private var canMountSurface: Bool {
        #if os(WASI)
        true
        #else
        MTLCreateSystemDefaultDevice() != nil
        #endif
    }

    #if os(macOS)
    private let compact = false
    #else
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical
    private var compact: Bool { horizontal == .compact || vertical == .compact }
    #endif

    private var surface: some View {
        MetalView() { frame in
            do { try scene.draw(frame, compact: compact) }
            catch is CancellationError where Task.isCancelled { return }
            catch { failure = String(describing: error) }
        }
        .ignoresSafeArea()
    }

    private func load(_ next: GalleryScene) {
        next.load(page: page) {
            if next === scene { loaded = true }
        }
    }

    private func select(_ id: String) {
        guard scene.demo != id || failure != nil else { return }
        let next = GalleryScene(demo: id)
        scene = next
        loaded = false
        paused = false
        failure = nil
        load(next)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Littlest Tokyo").font(.system(size: 16, weight: .bold))
                Link(destination: URL(string: "https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042")!) {
                    Text("Glen Fox · CC BY 4.0")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.85))
                }
                .tint(.white)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            galleryControl("minus", "Zoom out") { scene.model?.magnify(0.8, ended: true) }
            galleryControl("plus", "Zoom in") { scene.model?.magnify(1.25, ended: true) }
            galleryControl("arrow.counterclockwise", "Reset view") { scene.model?.reset() }
            galleryControl(paused ? "play.fill" : "pause.fill", paused ? "Play animation" : "Pause animation") {
                paused.toggle()
                scene.model?.paused = paused
            }
        }
        .foregroundColor(.white)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 16)
    }

    @ViewBuilder private var content: some View {
        #if os(WASI)
        if scene.demo == "bloom" {
            GeometryReader { proxy in
                BloomPreview(viewport: proxy.size) { gallery }
            }
        } else { gallery }
        #else
        gallery
        #endif
    }

    var body: some View {
        content
            .overlay(alignment: .topLeading) {
                if scene.showsPicker { ExamplePicker(current: scene.demo, choose: select, expanded: $choosing) }
            }
            .onAppear { load(scene) }
            .onOpenURL { url in
                page = url
                load(scene)
            }
    }

    private var gallery: some View {
        ZStack(alignment: .bottom) {
            if let failure {
                Text(failure).padding()
            } else if !canMountSurface {
                Text("Three requires a Metal device.")
            } else if scene.showModel && !loaded {
                ZStack {
                    Color(red: 0.88, green: 0.91, blue: 0.92).ignoresSafeArea()
                    ProgressView("Loading scene…")
                }
            } else if Example.usesInteractiveSurface(scene.demo) {
                InteractiveDemo(scene: scene, surface: surface)
            } else if scene.interactive {
                surface.cameraControls(for: scene)
                if scene.showsControls { controls }
            } else {
                surface
            }
        }
        .overlay(alignment: .topTrailing) {
            if scene.showsPicker { StatisticsPanel(scene: scene, obscured: choosing) }
        }
    }
}
