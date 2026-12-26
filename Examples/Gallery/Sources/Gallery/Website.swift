#if os(WASI)
import Foundation
import Isomer
import Metal
import Three
import ThreeIsomer
import SwiftUI

private let repository = "https://github.com/AttilaTheFun/three"

private enum Page: String {
    case home = "", quickStart = "quick-start", documentation, examples
}

private struct Address {
    let page: Page
    let root: URL
    let version = ProcessInfo.processInfo.environment["ISOMER_BUNDLE_SHORT_VERSION"] ?? ""

    init(_ location: URL) {
        let directory = URL(string: "./", relativeTo: location)!.absoluteURL
        page = Page(rawValue: directory.lastPathComponent) ?? .home
        root = page == .home ? directory : URL(string: "../", relativeTo: directory)!.absoluteURL
    }

    func url(_ path: String) -> URL { URL(string: path, relativeTo: root)!.absoluteURL }
    func download(_ name: String) -> String {
        repository + "/releases/download/v\(version)/Three-\(version)-\(name)"
    }
}

struct ThreeWebsite: View {
    @State private var address: Address?

    var body: some View {
        ZStack {
            if let address { SitePage(site: address) }
        }
        .onOpenURL { address = Address($0) }
    }
}

private struct SitePage: View {
    let site: Address
    @Environment(\.colorScheme) private var scheme
    @State private var visible = true

    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? .white : Color(red: 0.10, green: 0.10, blue: 0.15) }
    private var accent: Color { dark ? Color(red: 1, green: 0.55, blue: 0.42) : Color(red: 0.73, green: 0.20, blue: 0.10) }
    private var paper: Color {
        dark ? Color(red: 0.09, green: 0.095, blue: 0.13) : Color(red: 0.89, green: 0.87, blue: 0.88)
    }

    private var line: some View { Rectangle().fill(ink.opacity(0.17)).frame(height: 1) }

    private func link(_ title: String, _ path: String, size: CGFloat = 14, active: Bool = false) -> some View {
        Link(destination: site.url(path)) {
            Text(title).font(.system(size: size, weight: .semibold))
                .foregroundColor(active ? accent : ink)
                .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
    }

    private var brand: some View {
        Link(destination: site.root) {
            HStack(spacing: 11) {
                AsyncImage(url: site.url("icon.png")) { $0.resizable() } placeholder: { Color.clear }
                    .frame(width: 38, height: 38).cornerRadius(10)
                Text("Three").font(.system(size: 25, weight: .bold)).tracking(-1).foregroundColor(ink)
            }
        }.buttonStyle(.plain)
    }

    private func tabs(_ compact: Bool, narrow: Bool = false) -> some View {
        let size: CGFloat = narrow ? 12 : (compact ? 13 : 15)
        return HStack(spacing: compact ? 0 : 28) {
            link("Quick Start", "quick-start/", size: size, active: site.page == .quickStart)
            if compact { Spacer(minLength: 2) }
            link("Documentation", "documentation/", size: size, active: site.page == .documentation)
            if compact { Spacer(minLength: 2) }
            link("Examples", "examples/", size: size, active: site.page == .examples)
            if compact { Spacer(minLength: 2) }
            link("GitHub", repository, size: size)
        }
    }

    private func header(_ width: CGFloat) -> some View {
        VStack(spacing: 0) {
            if width < 600 {
                brand.padding(.top, 10)
                tabs(true, narrow: width < 320).padding(.vertical, 6)
            } else {
                HStack { brand; Spacer(); tabs(false) }.frame(height: 86)
            }
            line
        }
    }

    private func introduction(_ width: CGFloat, compact: Bool) -> some View {
        let size = min(105, width * (compact ? 0.108 : 0.207))
        let middle = compact ? " " : "\n"
        return VStack(alignment: compact ? .center : .leading, spacing: 0) {
            (Text("Three.js" + middle + "for Swift") + Text(".").foregroundColor(accent))
                .font(.system(size: size, weight: .bold)).tracking(-size * 0.055)
                .accessibilityAddTraits(.isHeader)
            Text("Build 3D scenes in Swift. Render them with Metal on iPhone, iPad and Mac, or with Isomer and WebGPU in the browser.")
                .font(.system(size: compact ? 17 : min(21, max(17, width * 0.045))))
                .foregroundColor(ink.opacity(0.87)).lineSpacing(5)
                .padding(.vertical, compact ? 18 : 26)
            Link(destination: site.url("app/")) {
                Text("Explore Littlest Tokyo    ↗")
                    .font(.system(size: 16, weight: .semibold)).foregroundColor(paper)
                    .padding(.horizontal, 22).padding(.vertical, 17)
                    .background(RoundedRectangle(cornerRadius: 14).fill(ink))
            }.buttonStyle(.plain)
            HStack(spacing: 10) {
                link("iPhone & iPad", site.download("ios.ipa"))
                Text("·")
                link("Mac download", site.download("macos.dmg"))
            }.padding(.top, 9)
            Text("iOS 17, iPadOS 17 or macOS 14 and later.\nFor your own iPhone, re-sign the IPA with your Apple ID.")
                .font(.system(size: 13)).foregroundColor(ink.opacity(0.72)).lineSpacing(3)
        }
        .multilineTextAlignment(compact ? .center : .leading)
        .frame(width: width, alignment: compact ? .center : .leading)
    }

    private func footer(_ compact: Bool) -> some View {
        VStack(spacing: 9) {
            line
            HStack(spacing: compact ? 10 : 19) {
                link("Apache 2.0", repository + "/blob/main/LICENSE", size: 13)
                if !compact { Spacer() }
                link("Gallery source", repository + "/tree/main/Examples/Gallery", size: 13)
                link("Isomer", "https://github.com/AttilaTheFun/isomer", size: 13)
                link("Three.js", "https://threejs.org/", size: 13)
            }
            Text("Three is an independent Swift port with no affiliation to the Three.js project.")
                .multilineTextAlignment(.center).font(.system(size: 13)).foregroundColor(ink.opacity(0.7))
        }.padding(.bottom, 21)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(1200, proxy.size.width * (proxy.size.width < 650 ? 0.91 : 0.88))
            let compact = width < 780
            let side = compact ? min(width, 470) : width * 0.575
            ZStack {
                paper
                ScrollView {
                    VStack(spacing: 0) {
                        header(width)
                        if site.page == .home {
                            if compact {
                                TokyoPreview(site: site, side: side, visible: visible, ink: ink, dark: dark)
                                introduction(width, compact: true).padding(.vertical, 26)
                            } else {
                                HStack(spacing: 0) {
                                    introduction(width - side, compact: false)
                                    TokyoPreview(site: site, side: side, visible: visible, ink: ink, dark: dark)
                                }.padding(.vertical, 15)
                            }
                        } else {
                            guide(width: min(width, 830)).padding(.vertical, 36)
                        }
                        footer(width < 525)
                    }.frame(width: width)
                    .frame(maxWidth: .infinity)
                }
                .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.y < side + 100 }) { _, showing in
                    visible = showing
                }
            }
        }.foregroundColor(ink)
    }

    private func heading(_ text: String, size: CGFloat = 23) -> some View {
        Text(text).font(.system(size: size, weight: .bold)).tracking(-size * 0.03)
            .accessibilityAddTraits(.isHeader)
    }

    private func example(_ title: String, _ detail: String, _ demo: String, _ file: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading(title)
            Text(detail)
            HStack(spacing: 25) {
                link("Run example →", "app/?ISO_THREE_DEMO=" + demo)
                link("View Swift", repository + "/blob/main/Examples/Gallery/Sources/Gallery/" + file + ".swift")
            }
            line
        }
    }

    private func guide(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if site.page == .quickStart {
                heading("Quick Start", size: 40)
                Text("Add Three to your app in Xcode with File → Add Package Dependencies. Use the repository URL below and select the Three library.")
                Code(text: "https://github.com/AttilaTheFun/three.git")
                heading("Draw a textured cube")
                Text("Create the scene once. Place the camera two units in front of the cube, then update its aspect ratio and the cube’s rotation each frame.")
                Source(url: site.url("CubeDemo.txt"))
                Text("Pass a texture to CubeDemo and call draw from your render loop. With Isomer’s MetalView, add the ThreeIsomer library and use try RenderTarget(frame: frame) for each frame.")
                link("Open the cube →", "app/?ISO_THREE_DEMO=cube", size: 16)
                link("Read the full Swift source ↗", repository + "/blob/main/Examples/Gallery/Sources/Gallery/CubeDemo.swift")
            } else if site.page == .documentation {
                heading("Documentation", size: width < 400 ? 34 : 40)
                heading("Scenes and cameras")
                Text("Add meshes, lights and groups to a Scene. A PerspectiveCamera uses a vertical field of view in degrees. Use an OrthographicCamera for a view where distance doesn’t change the size of an object.")
                link("Scene and camera example →", "quick-start/")
                heading("Geometry and materials")
                Text("Geometry supplies the vertices and indices. MeshBasicMaterial displays a texture without lighting. MeshLambertMaterial responds to ambient and directional lights.")
                heading("Instancing")
                Text("Share one geometry and material across thousands of copies. This excerpt from the instancing example creates one mesh and positions its lights.")
                Source(url: site.url("InstancesDemo.txt"))
                link("See 10,000 instances →", "app/?ISO_THREE_DEMO=instances")
                heading("Models and animation")
                Text("The gallery loads a binary glTF model with embedded textures. AnimationMixer plays its linear animation clip. Littlest Tokyo uses a prefiltered environment for lighting and a separate sky texture.")
                link("Read the Tokyo loader ↗", repository + "/blob/main/Examples/Gallery/Sources/Gallery/ModelDemo.swift")
                link("Supported features and limits ↗", repository + "#draw-a-scene")
            } else {
                heading("Examples", size: 40)
                Text("Run each example in a WebGPU browser or follow the link to its Swift source.")
                example("Littlest Tokyo", "Orbit Glen Fox’s animated model and pause the passing tram.", "tokyo", "ModelDemo")
                example("Textured cube", "Follow a procedural wood texture as the cube rotates.", "cube", "CubeDemo")
                example("10,000 instances", "Watch one mesh animate across a grid of colored boxes.", "instances", "InstancesDemo")
                example("Lighting and blending", "Compare transparent layers over a lit green surface.", "lighting", "LightingDemo")
                example("Embedded GLB", "Inspect a four-color PNG loaded from a binary glTF file.", "glb", "ModelDemo")
            }
        }
        .font(.system(size: 17)).lineSpacing(5)
        .frame(width: width, alignment: .leading)
    }
}

private struct Code: View {
    let text: String
    var body: some View {
        ScrollView(.horizontal) {
            Text(text).font(.system(size: 14, design: .monospaced))
                .textSelection(.enabled).fixedSize().padding(18)
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.gray.opacity(0.13)))
    }
}

private struct Source: View {
    let url: URL
    @State private var contents = "Loading Swift…"

    var body: some View {
        Code(text: contents).task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                contents = String(decoding: data, as: UTF8.self)
            } catch { contents = "Couldn’t load the Swift example." }
        }
    }
}

private struct TokyoPreview: View {
    let site: Address
    let side: CGFloat
    let visible: Bool
    let ink: Color
    let dark: Bool

    @Environment(\.scenePhase) private var phase
    @State private var model: ModelDemo?
    @State private var renderer: Renderer?
    @State private var color: (any MTLTexture)?
    @State private var drewFrame = false
    @State private var paused = false
    @State private var failure: String?

    private var active: Bool { visible && phase == .active }

    // Retina canvases already draw at their device pixel ratio. At lower
    // densities, resolve four samples per pixel into this frame’s drawable.
    private func target(_ frame: MetalViewFrame) throws -> RenderTarget {
        let output = frame.texture
        // A window can move to a different display without a layout change.
        // Use this frame's rounded backing width, not the launch scale.
        guard output.width < Int((side * 2).rounded()), frame.device.supportsTextureSampleCount(4) else {
            if color != nil { color = nil }
            return try RenderTarget(frame: frame)
        }
        if color?.width != output.width || color?.height != output.height ||
           color?.pixelFormat != output.pixelFormat || color?.device !== frame.device {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: output.pixelFormat, width: output.width, height: output.height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = 4
            descriptor.storageMode = .private
            descriptor.usage = .renderTarget
            color = frame.device.makeTexture(descriptor: descriptor)
        }
        guard let color else { return try RenderTarget(frame: frame) }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        return try RenderTarget(queue: frame.commandQueue, pass: pass, drawable: frame.currentDrawable)
    }

    private var surface: some View {
        MetalView { frame in
            do {
                guard let model else { return }
                if renderer == nil { renderer = try Renderer(device: frame.device) }
                guard let renderer else { return }
                model.backdrop = dark ? MTLClearColorMake(0.09, 0.095, 0.13, 1) : MTLClearColorMake(0.89, 0.87, 0.88, 1)
                try model.draw(time: ProcessInfo.processInfo.systemUptime, target: target(frame),
                               renderer: renderer, interactive: true)
                if !drewFrame { drewFrame = true }
            } catch { failure = "Couldn’t render Littlest Tokyo." }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { model?.orbit(x: Float($0.translation.width), y: Float($0.translation.height), ended: false) }
            .onEnded { model?.orbit(x: Float($0.translation.width), y: Float($0.translation.height), ended: true) })
        .simultaneousGesture(MagnificationGesture()
            .onChanged { model?.magnify(Float($0), ended: false) }
            .onEnded { model?.magnify(Float($0), ended: true) })
        .accessibilityLabel("Littlest Tokyo. Drag to orbit and pinch to zoom.")
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled && !drewFrame && active {
                failure = "Live view unavailable. This browser needs WebGPU."
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if model != nil && active && failure == nil { surface.onAppear { model?.resume() } }
                if !drewFrame || !active || failure != nil {
                    AsyncImage(url: site.url("tokyo.png")) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(width: side, height: side)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: side, height: side)
            .cornerRadius(28)
            if let failure {
                Text(failure).font(.system(size: 14, weight: .medium)).padding(.top, 8)
            }
            HStack(spacing: side < 320 ? 6 : 10) {
                if drewFrame && failure == nil {
                    Button(paused ? "Play" : "Pause") {
                        paused.toggle()
                        model?.paused = paused
                    }
                    Text("·")
                    Button("Reset") { model?.reset() }
                    Text("·")
                } else if failure == nil {
                    Text("Loading scene…")
                }
                Link("By Glen Fox", destination: site.url("https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042"))
                Link("CC BY 4.0", destination: site.url("https://creativecommons.org/licenses/by/4.0/"))
            }
            .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
            .foregroundColor(ink).frame(height: 44)
        }
        .task {
            do { model = try await ModelDemo(page: site.url("app/"), tokyo: true, inline: true) }
            catch { failure = "Couldn’t load the 3D model." }
        }
    }
}
#endif
