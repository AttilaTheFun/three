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
    private var model: ModelDemo?
    private var loading = false
    private var loadError: (any Error)?
    private var cube: CubeDemo?
    private var device: (any MTLDevice)?
    private let start = ProcessInfo.processInfo.systemUptime
    private let environment = ProcessInfo.processInfo.environment

    func load(page: URL?) {
        guard environment["ISO_THREE_DEMO"] == "glb", !loading else { return }
        #if os(WASI)
        guard page != nil else { return }
        #endif
        loading = true
        Task {
            do { model = try await ModelDemo(page: page) }
            catch { loadError = error }
        }
    }

    func draw(_ frame: MetalViewFrame) throws {
        if let loadError { throw loadError }
        let target = try RenderTarget(frame: frame)
        let diagnostic = environment["ISO_THREE_DEMO"] == "probe"
        if device !== frame.device {
            if diagnostic {
                probe = try RenderProbe(device: frame.device, format: frame.texture.pixelFormat)
            } else if environment["ISO_THREE_DEMO"] == "glb" {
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
                #if canImport(ImageIO) && canImport(Darwin)
                if let folder = environment["ISO_THREE_CAPTURE"] {
                    let queue = target.queue
                    Task {
                        do {
                            try await AppleCapture.cube(at: folder, queue: queue)
                            if environment["ISO_THREE_BENCHMARK"] == "1" {
                                try await AppleCapture.benchmark(at: folder, queue: queue)
                            }
                        }
                        catch { print("Three capture failed: \(error)") }
                    }
                }
                #endif
            }
            device = frame.device
        }
        let time = environment["ISO_THREE_TIME"].flatMap(Double.init)
            ?? (ProcessInfo.processInfo.systemUptime - start)
        if let probe { try probe.render(into: target) }
        else if let model, let renderer {
            try model.draw(time: time, target: target, renderer: renderer)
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
    @State private var failure: String?

    // The DOM host installs its device when the first MetalView mounts.
    private var canMountSurface: Bool {
        #if os(WASI)
        true
        #else
        MTLCreateSystemDefaultDevice() != nil
        #endif
    }

    var body: some SwiftUI.Scene {
        WindowGroup("Three") {
            if let failure {
                Text(failure)
            } else if canMountSurface {
                MetalView() { frame in
                    do { try scene.draw(frame) }
                    catch { failure = String(describing: error) }
                }
                .ignoresSafeArea()
                .onAppear { scene.load(page: nil) }
                .onOpenURL { scene.load(page: $0) }
            } else {
                Text("Three requires a Metal device.")
            }
        }
    }
}
