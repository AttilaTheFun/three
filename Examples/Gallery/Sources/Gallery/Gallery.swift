import Foundation
import Isomer
import Metal
import SwiftUI
import Three
import ThreeIsomer

@MainActor
final class GalleryScene {
    private var probe: RenderProbe?
    private var renderer: Renderer?
    private var instances: InstancesDemo?
    private var lighting: LightingDemo?
    private(set) var model: ModelDemo?
    private var loading = false
    private var loadError: (any Error)?
    private var cube: CubeDemo?
    private var device: (any MTLDevice)?
    private let start = ProcessInfo.processInfo.systemUptime
    private let environment = ProcessInfo.processInfo.environment

    var demo: String { environment["ISO_THREE_DEMO"] ?? "tokyo" }
    var interactive: Bool { demo == "tokyo" && environment["ISO_THREE_TIME"] == nil }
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

    func draw(_ frame: MetalViewFrame) throws {
        if let loadError { throw loadError }
        let target = try RenderTarget(frame: frame)
        let diagnostic = environment["ISO_THREE_DEMO"] == "probe"
        if device !== frame.device {
            if diagnostic {
                probe = try RenderProbe(device: frame.device, format: frame.texture.pixelFormat)
            } else if showModel {
                renderer = try Renderer(device: frame.device)
            } else if environment["ISO_THREE_DEMO"] == "instances" {
                renderer = try Renderer(device: frame.device)
                instances = try InstancesDemo(count: environment["ISO_THREE_COUNT"] == "1000" ? 1000 : 10000)
            } else if environment["ISO_THREE_DEMO"] == "lighting" {
                renderer = try Renderer(device: frame.device)
                lighting = try LightingDemo()
            } else {
                renderer = try Renderer(device: frame.device)
                cube = try CubeDemo(texture: CubeDemo.crate())
            }
            #if canImport(ImageIO) && canImport(Darwin)
            if let folder = environment["ISO_THREE_CAPTURE"] {
                let queue = target.queue
                Task {
                    do {
                        try await AppleCapture.capture(at: folder, queue: queue, tokyo: demo == "tokyo")
                        if environment["ISO_THREE_BENCHMARK"] == "1" {
                            try await AppleCapture.benchmark(at: folder, queue: queue)
                        }
                    }
                    catch { print("Three capture failed: \(error)") }
                }
            }
            #endif
            device = frame.device
        }
        let time = environment["ISO_THREE_TIME"].flatMap(Double.init)
            ?? (ProcessInfo.processInfo.systemUptime - start)
        if let probe { try probe.render(into: target) }
        else if let model, let renderer {
            try model.draw(time: time, target: target, renderer: renderer, interactive: interactive)
        }
        else if let instances, let renderer {
            try instances.draw(time: time, target: target, renderer: renderer)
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

    var body: some SwiftUI.Scene {
        WindowGroup("Three") {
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
                } else if scene.interactive {
                    surface
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2)
                            .onChanged { v in scene.model?.orbit(x: Float(v.translation.width), y: Float(v.translation.height), ended: false) }
                            .onEnded { v in scene.model?.orbit(x: Float(v.translation.width), y: Float(v.translation.height), ended: true) })
                        .simultaneousGesture(MagnificationGesture()
                            .onChanged { scene.model?.magnify(Float($0), ended: false) }
                            .onEnded { scene.model?.magnify(Float($0), ended: true) })
                    controls
                } else {
                    surface
                }
            }
            .onAppear { scene.load(page: nil) { loaded = true } }
            .onOpenURL { scene.load(page: $0) { loaded = true } }
        }
    }
}
