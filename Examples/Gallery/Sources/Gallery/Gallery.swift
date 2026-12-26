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
    private(set) var terrain: TerrainDemo?
    private var lighting: LightingDemo?
    private(set) var model: ModelDemo?
    private var loading = false
    private var proofStarted = false
    private var loadError: (any Error)?
    private var cube: CubeDemo?
    private var device: (any MTLDevice)?
    private let start = ProcessInfo.processInfo.systemUptime
    private let environment = ProcessInfo.processInfo.environment

    let demo: String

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
        demo == "tokyo" || demo == "glb"
    }

    func load(page: URL?, done: @escaping @MainActor () -> Void) {
        guard showModel, !loading else { return }
        #if os(WASI)
        guard page != nil else { return }
        #endif
        loading = true
        Task {
            do { model = try await ModelDemo(page: page, tokyo: demo == "tokyo") }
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

    func draw(_ frame: MetalViewFrame) throws {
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
                    if proof { self.proofStarted = true }
                    Task {
                        do {
                            _ = try result.get()
                            if let launch = self.environment["ISO_THREE_LAUNCH"].flatMap(Double.init) {
                                try AppleCapture.firstFrame(at: folder, launch: launch)
                            }
                            try await AppleCapture.capture(at: folder, queue: queue, demo: self.demo,
                                                           particleCount: self.attractors?.count)
                            if proof && self.demo == "tokyo" {
                                try await AppleCapture.capture(at: folder, queue: queue, demo: "cube")
                            }
                            if self.environment["ISO_THREE_BENCHMARK"] == "1" {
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
        else if let model, let renderer {
            try model.draw(time: time, target: target, renderer: renderer, interactive: interactive)
        }
        else if let instances, let renderer {
            try instances.draw(time: time, target: target, renderer: renderer)
        }
        else if let attractors {
            try attractors.draw(target)
        }
        else if let terrain, let renderer {
            terrain.prepare(target)
            try renderer.render(terrain.scene, camera: terrain.camera, into: target)
        }
        else if let lighting, let renderer {
            try renderer.render(lighting.scene, camera: lighting.camera, into: target)
        }
        else if let cube, let renderer {
            try cube.draw(time: time, target: target, renderer: renderer)
        }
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

struct GalleryView: View {
    @State private var page: URL?
    @State private var scene = GalleryScene()
    @State private var loaded = false
    @State private var paused = false
    @State private var failure: String?

    // The DOM host installs its device when the first MetalView mounts.
    private var canMountSurface: Bool {
        #if os(WASI)
        true
        #else
        MTLCreateSystemDefaultDevice() != nil
        #endif
    }

    private var surface: some View {
        MetalView() { frame in
            do { try scene.draw(frame) }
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
        spin = 2.75
        load(next)
    }

    private func orbitSurface(size: CGSize) -> some View {
        let orbit = DragGesture(minimumDistance: 0)
            .onChanged { value in
                let d = value.translation
                scene.model?.orbit(x: Float(d.width), y: Float(d.height), ended: false)
                scene.attractors?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.terrain?.orbit([Float(d.width), Float(d.height)], ended: false)
            }
            .onEnded { value in
                let d = value.translation
                scene.model?.orbit(x: Float(d.width), y: Float(d.height), ended: true)
                scene.attractors?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.terrain?.orbit([Float(d.width), Float(d.height)], ended: true)
                // The DOM host supplies translation only. A zero size selects
                // the center ray, as does releasing an orbit on Apple.
                if abs(d.width) < 3, abs(d.height) < 3, size.width > 0, size.height > 0 {
                    let x = Float(value.location.x / size.width)
                    let y = Float(value.location.y / size.height)
                    scene.terrain?.pick([2 * x - 1, 1 - 2 * y])
                } else {
                    scene.terrain?.pick(.zero)
                }
            }
        let zoom = MagnificationGesture()
            .onChanged {
                scene.model?.magnify(Float($0), ended: false)
                scene.attractors?.magnify(Float($0), ended: false)
                scene.terrain?.magnify(Float($0), ended: false)
            }
            .onEnded {
                scene.model?.magnify(Float($0), ended: true)
                scene.attractors?.magnify(Float($0), ended: true)
                scene.terrain?.magnify(Float($0), ended: true)
            }
        // Keep both gestures on one DOM element so pointer capture retains the drag.
        return surface.contentShape(Rectangle()).gesture(orbit.simultaneously(with: zoom))
    }

    @State private var spin: Float = 2.75

    private func changeSpin(_ delta: Float) {
        spin = min(10, max(0, spin + delta))
        scene.attractors?.spin = spin
    }

    private func control(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if symbol == "pause.fill" {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).frame(width: 4, height: 15)
                        RoundedRectangle(cornerRadius: 1).frame(width: 4, height: 15)
                    }
                } else {
                    Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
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
            control("minus", "Zoom out") { scene.model?.magnify(0.8, ended: true) }
            control("plus", "Zoom in") { scene.model?.magnify(1.25, ended: true) }
            control("arrow.counterclockwise", "Reset view") { scene.model?.reset() }
            control(paused ? "play.fill" : "pause.fill", paused ? "Play animation" : "Pause animation") {
                paused.toggle()
                scene.model?.paused = paused
            }
        }
        .foregroundColor(.white)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 16)
    }

    var body: some View {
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
            } else if scene.demo == "attractors" {
                orbitSurface(size: .zero)
                if scene.showsControls {
                    HStack(spacing: 4) {
                        control("arrow.counterclockwise", "Reset particles") { scene.attractors?.needsReset = true }
                        control("minus", "Decrease spin") { changeSpin(-0.25) }
                        Text("Spin " + String(spin)).font(.system(size: 14, weight: .semibold))
                        control("plus", "Increase spin") { changeSpin(0.25) }
                        control(paused ? "play.fill" : "pause.fill", paused ? "Play" : "Pause") {
                            paused.toggle()
                            scene.attractors?.paused = paused
                        }
                    }
                    .foregroundColor(.white)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
                    .padding(.bottom, 16)
                }
            } else if scene.demo == "terrain" {
                #if os(WASI)
                orbitSurface(size: .zero)
                #else
                GeometryReader { proxy in orbitSurface(size: proxy.size) }
                    .ignoresSafeArea()
                #endif
            } else if scene.interactive {
                orbitSurface(size: .zero)
                if scene.showsControls { controls }
            } else {
                surface
            }
        }
        .overlay(alignment: .topLeading) {
            if scene.showsPicker { ExamplePicker(current: scene.demo, choose: select) }
        }
        .onAppear { load(scene) }
        .onOpenURL { url in
            page = url
            load(scene)
        }
    }
}
