import Foundation
import SwiftUI

// Keep orbit and pinch on a single element. A nested DOM gesture can steal
// pointer capture before the drag receives its first update.
extension View {
    func cameraControls(for scene: GalleryScene, size: CGSize = .zero) -> some View {
        let orbit = DragGesture(minimumDistance: 0)
            .onChanged { value in
                let d = value.translation
                scene.model?.orbit(x: Float(d.width), y: Float(d.height), ended: false)
                scene.attractors?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.terrain?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.scatter?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.fox?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.environmentDemo?.orbit([Float(d.width), Float(d.height)], ended: false)
                scene.bloom?.orbit([Float(d.width), Float(d.height)], ended: false)
            }
            .onEnded { value in
                let d = value.translation
                scene.model?.orbit(x: Float(d.width), y: Float(d.height), ended: true)
                scene.attractors?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.terrain?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.scatter?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.fox?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.environmentDemo?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.bloom?.orbit([Float(d.width), Float(d.height)], ended: true)
                // The DOM host supplies translation only. A zero size selects
                // the center ray, as does releasing an orbit on Apple.
                if abs(d.width) < 3, abs(d.height) < 3, size.width > 0, size.height > 0 {
                    let x = Float(value.location.x / size.width)
                    let y = Float(value.location.y / size.height)
                    let point = SIMD2(2 * x - 1, 1 - 2 * y)
                    scene.terrain?.pick(point)
                    scene.bloom?.toggle(point)
                } else {
                    scene.terrain?.pick(.zero)
                }
            }
        let zoom = MagnificationGesture()
            .onChanged {
                scene.model?.magnify(Float($0), ended: false)
                scene.attractors?.magnify(Float($0), ended: false)
                scene.terrain?.magnify(Float($0), ended: false)
                scene.scatter?.magnify(Float($0), ended: false)
                scene.fox?.magnify(Float($0), ended: false)
                scene.environmentDemo?.magnify(Float($0), ended: false)
                scene.bloom?.magnify(Float($0), ended: false)
            }
            .onEnded {
                scene.model?.magnify(Float($0), ended: true)
                scene.attractors?.magnify(Float($0), ended: true)
                scene.terrain?.magnify(Float($0), ended: true)
                scene.scatter?.magnify(Float($0), ended: true)
                scene.fox?.magnify(Float($0), ended: true)
                scene.environmentDemo?.magnify(Float($0), ended: true)
                scene.bloom?.magnify(Float($0), ended: true)
            }
        return contentShape(Rectangle()).gesture(orbit.simultaneously(with: zoom))
    }
}

@MainActor
func galleryControl(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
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

/// The site supplies a square, scale-limited MetalView. The app supplies its
/// window-filling surface. Both hosts share the controls and camera behavior.
struct InteractiveDemo<Surface: View>: View {
    let scene: GalleryScene
    let surface: Surface
    var inline = false

    var body: some View {
        ZStack(alignment: .bottom) {
            #if os(WASI)
            if inline {
                // Keep a touch target for vertical page scrolling on either
                // side of the orbit gesture, without cropping the scene.
                surface.overlay {
                    Color.clear.cameraControls(for: scene).padding(.horizontal, 44)
                }
            } else {
                surface.cameraControls(for: scene)
            }
            #else
            GeometryReader { proxy in
                surface.cameraControls(for: scene, size: proxy.size)
            }
            .ignoresSafeArea()
            #endif
            if scene.showsPicker {
                if scene.demo == "attractors" {
                    ParticleControls(scene: scene)
                } else if let fox = scene.fox {
                    FoxControls(demo: fox)
                } else if let demo = scene.environmentDemo {
                    EnvironmentControls(demo: demo)
                } else if let demo = scene.scatter {
                    GeometryReader { proxy in
                        let wide = proxy.size.width >= 720
                        ScatterControls(demo: demo)
                            .padding(.horizontal, wide ? 16 : 0)
                            .frame(maxWidth: .infinity, alignment: wide ? .trailing : .center)
                    }
                    .frame(height: 108)
                } else if let demo = scene.bloom {
                    BloomControls(demo: demo)
                } else {
                    TerrainControls(scene: scene)
                }
            }
        }
    }
}

/// Follow changes to the accessibility preference until the visitor
/// explicitly starts or pauses the animation.
struct PlaybackButton: View {
    let setPaused: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pauseOverride: Bool?
    private var paused: Bool { pauseOverride ?? reduceMotion }

    var body: some View {
        galleryControl(paused ? "play.fill" : "pause.fill", paused ? "Play" : "Pause") {
            pauseOverride = !paused
        }
        .onAppear { setPaused(paused) }
        .onChange(of: paused) { _, value in setPaused(value) }
    }
}

private struct ParticleControls: View {
    let scene: GalleryScene
    @State private var spin: Float = 2.75

    private func changeSpin(_ delta: Float) {
        spin = min(10, max(0, spin + delta))
        scene.attractors?.spin = spin
    }

    var body: some View {
        HStack(spacing: 4) {
            galleryControl("arrow.counterclockwise", "Reset particles") { scene.attractors?.needsReset = true }
            galleryControl("minus", "Decrease spin") { changeSpin(-0.25) }
            Text("Spin " + String(spin)).font(.system(size: 14, weight: .semibold))
            galleryControl("plus", "Increase spin") { changeSpin(0.25) }
            PlaybackButton { scene.particlesPaused = $0 }
        }
        .foregroundColor(.white)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 16)
    }
}

private struct TerrainControls: View {
    let scene: GalleryScene

    var body: some View {
        HStack(spacing: 4) {
            galleryControl("minus", "Zoom out") { scene.terrain?.magnify(0.8, ended: true) }
            galleryControl("plus", "Zoom in") { scene.terrain?.magnify(1.25, ended: true) }
            galleryControl("arrow.counterclockwise", "Reset view") { scene.terrain?.reset() }
        }
        .foregroundColor(.white)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 16)
    }
}

private struct FoxControls: View {
    let demo: FoxDemo
    @State private var selected: Int?

    private func mode(_ title: String, _ index: Int?) -> some View {
        Button(action: {
            selected = index
            demo.synchronize(on: index)
        }) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(selected == index ? .black : .white)
                .frame(width: index == 0 ? 64 : 46, height: 44)
                .background(RoundedRectangle(cornerRadius: 14)
                    .fill(Color(red: 1, green: 0.78, blue: 0.48).opacity(selected == index ? 1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(index == nil ? "Independent animations" : "Synchronize " + title))
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                mode("All", nil)
                ForEach(demo.clips.indices, id: \.self) { index in
                    mode(demo.clips[index], index)
                }
                PlaybackButton { demo.paused = $0 }
                galleryControl("arrow.counterclockwise", "Reset view") { demo.reset() }
            }
            Link("Fox · PixelMannen & tomkranis · Credits ↗",
                 destination: URL(string: "https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Fox")!)
                .font(.system(size: 11, weight: .medium))
                .tint(.white)
                .padding(.bottom, 5)
        }
        .foregroundColor(.white)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 12)
    }
}

private struct ScatterControls: View {
    let demo: ScatterDemo
    @State private var selection: Double?
    private var count: Double { selection ?? Double(demo.count) }
    @State private var weighted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Flowers")
                Slider(value: Binding(get: { count }, set: {
                    selection = $0.rounded()
                    demo.count = Int($0.rounded())
                }), in: 0...Double(ScatterDemo.capacity))
                .accessibilityLabel(Text("Flower count"))
                .frame(width: 138, height: 36)
                Text(String(Int(count)))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 36, alignment: .trailing)
            }
            HStack(spacing: 0) {
                Button(action: {
                    weighted.toggle()
                    demo.resample(weighted: weighted)
                }) {
                    Text(weighted ? "UV weighted" : "Uniform")
                        .frame(width: 102, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Change distribution"))
                galleryControl("shuffle", "Resample") { demo.resample(weighted: weighted) }
                PlaybackButton { demo.paused = $0 }
                galleryControl("arrow.counterclockwise", "Reset view") { demo.reset() }
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(.white)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 16)
    }
}
