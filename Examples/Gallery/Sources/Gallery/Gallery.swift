import Isomer
import Metal
import SwiftUI
import Three
import ThreeIsomer

@MainActor
final class GalleryScene {
    private var probe: RenderProbe?
    private var device: (any MTLDevice)?

    func draw(_ frame: MetalViewFrame) throws {
        let target = try RenderTarget(frame: frame)
        if device !== frame.device {
            probe = try RenderProbe(device: frame.device, format: frame.texture.pixelFormat)
            device = frame.device
        }
        try probe?.render(into: target)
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
            } else {
                Text("Three requires a Metal device.")
            }
        }
    }
}
