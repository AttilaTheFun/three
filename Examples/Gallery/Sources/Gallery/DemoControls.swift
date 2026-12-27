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
                scene.marching?.orbit([Float(d.width), Float(d.height)], ended: false)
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
                scene.marching?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.fox?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.environmentDemo?.orbit([Float(d.width), Float(d.height)], ended: true)
                scene.bloom?.orbit([Float(d.width), Float(d.height)], ended: true)
                // A tap needs the whole surface size to map into clip space.
                // Without that size, use the center ray as for an orbit.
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
                scene.marching?.magnify(Float($0), ended: false)
                scene.fox?.magnify(Float($0), ended: false)
                scene.environmentDemo?.magnify(Float($0), ended: false)
                scene.bloom?.magnify(Float($0), ended: false)
            }
            .onEnded {
                scene.model?.magnify(Float($0), ended: true)
                scene.attractors?.magnify(Float($0), ended: true)
                scene.terrain?.magnify(Float($0), ended: true)
                scene.scatter?.magnify(Float($0), ended: true)
                scene.marching?.magnify(Float($0), ended: true)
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
            if !inline && scene.showsPicker {
                DemoControls(scene: scene)
            }
        }
    }
}

/// The inline phone layout places these below the square, leaving the
/// whole scene visible even with the material controls open.
struct DemoControls: View {
    let scene: GalleryScene
    var narrow = false

    @ViewBuilder var body: some View {
        if scene.demo == "attractors" {
            ParticleControls(scene: scene)
        } else if let fox = scene.fox {
            FoxControls(demo: fox, narrow: narrow)
        } else if let demo = scene.environmentDemo {
            EnvironmentControls(demo: demo)
        } else if let demo = scene.marching {
            MarchingControls(demo: demo)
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

@MainActor
private func parameter(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                       step: Double, power: Bool = false) -> some View {
    HStack(spacing: 6) {
        Text(name).frame(width: 80, alignment: .leading)
        Slider(value: Binding(get: { value.wrappedValue }, set: {
            value.wrappedValue = min(range.upperBound, max(range.lowerBound, ($0 / step).rounded() * step))
        }), in: range)
        .frame(width: 106, height: 32)
        .accessibilityLabel(Text(name))
        Text(power ? "1e" + String(Int(value.wrappedValue)) : String(Float(value.wrappedValue)))
            .font(.system(size: 12, design: .monospaced))
            .frame(width: 48, alignment: .trailing)
    }
}

private struct ParticleControls: View {
    let scene: GalleryScene
    @State private var settings = AttractorsDemo.Settings()
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            if expanded {
                parameter("Attractor", $settings.attractorMassExponent, 1...10, step: 1, power: true)
                parameter("Particle", $settings.particleMassExponent, 1...10, step: 1, power: true)
                parameter("Speed cap", $settings.maxSpeed, 0...10, step: 0.01)
                parameter("Damping", $settings.damping, 0...0.1, step: 0.001)
                parameter("Volume", $settings.extent, 0.1...20, step: 0.01)
                parameter("Size", $settings.size, 0...100, step: 1)
            }
            HStack(spacing: 0) {
                galleryControl("arrow.counterclockwise", "Reset particles") {
                    settings = AttractorsDemo.Settings()
                    scene.attractors?.needsReset = true
                }
                galleryControl("minus", "Decrease spin") { settings.spin = max(0, settings.spin - 0.25) }
                Button(action: { expanded.toggle() }) {
                    HStack(spacing: 3) {
                        Text("Spin " + String(settings.spin)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Image(systemName: expanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .frame(width: 80, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(expanded ? "Hide particle settings" : "Edit particle settings"))
                galleryControl("plus", "Increase spin") { settings.spin = min(10, settings.spin + 0.25) }
                PlaybackButton { scene.particlesPaused = $0 }
            }
        }
        .onChange(of: settings) { _, value in scene.particleSettings = value }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(.white)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 12)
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
    let narrow: Bool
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
                if !narrow { galleryControl("arrow.counterclockwise", "Reset view") { demo.reset() } }
            }
            HStack(spacing: 6) {
                Link(narrow ? "Fox · PixelMannen & tomkranis ↗" : "Fox · PixelMannen & tomkranis · Credits ↗",
                     destination: URL(string: "https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Fox")!)
                    .font(.system(size: 11, weight: .medium))
                    .tint(.white)
                    .padding(.bottom, narrow ? 0 : 5)
                if narrow { galleryControl("arrow.counterclockwise", "Reset view") { demo.reset() } }
            }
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

private struct MarchingControls: View {
    let demo: MarchingDemo
    @State private var settings = MarchingDemo.Settings()
    @State private var finish = MarchingDemo.Finish.shiny
    @State private var expanded = false

    private func wall(_ title: String, _ selected: Binding<Bool>) -> some View {
        Button(action: { selected.wrappedValue.toggle() }) {
            Text(title)
                .foregroundColor(selected.wrappedValue ? .black : .white)
                .frame(width: 78, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(
                    Color(red: 1, green: 0.78, blue: 0.48).opacity(selected.wrappedValue ? 1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text((selected.wrappedValue ? "Hide " : "Show ") + title))
    }

    var body: some View {
        VStack(spacing: 2) {
            if expanded {
                parameter("Speed", $settings.speed, 0.1...8, step: 0.05)
                parameter("Blobs", $settings.balls, 1...50, step: 1)
                parameter("Grid", $settings.resolution, 14...100, step: 1)
                parameter("Threshold", $settings.isolation, 10...300, step: 1)
                HStack(spacing: 4) {
                    wall("Floor", $settings.floor)
                    wall("Wall X", $settings.wallX)
                    wall("Wall Z", $settings.wallZ)
                }
            }
            HStack(spacing: 0) {
                Button(action: { finish = finish.next }) {
                    Text(finish.rawValue).frame(width: 88, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Change finish"))
                galleryControl("slider.horizontal.3", expanded ? "Hide surface settings" : "Edit surface settings") {
                    expanded.toggle()
                }
                PlaybackButton { demo.paused = $0 }
                galleryControl("arrow.counterclockwise", "Reset surface") {
                    settings = MarchingDemo.Settings()
                    finish = .shiny
                    demo.reset()
                }
            }
        }
        .onChange(of: settings) { _, value in demo.settings = value }
        .onChange(of: finish) { _, value in demo.finish = value }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(.white)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 12)
    }
}
