#if os(WASI)
import Foundation
import Isomer
import Metal
import Three
import ThreeIsomer
import SwiftUI

let repository = "https://github.com/AttilaTheFun/three"

enum Page: String {
    case home = "", quickStart = "quick-start", documentation, examples
}

struct Address {
    let page: Page
    let root: URL
    let selection: String
    let menu: Bool
    let version = ProcessInfo.processInfo.environment["ISOMER_BUNDLE_SHORT_VERSION"] ?? ""

    init(_ location: URL) {
        // Keep old fragment permalinks working alongside prerendered guide
        // and example URLs, both at a domain root and under /three/.
        let directory = URL(string: "./", relativeTo: location)!.absoluteURL
        let parent = URL(string: "../", relativeTo: directory)!.absoluteURL
        if let section = Page(rawValue: parent.lastPathComponent), section == .documentation || section == .examples {
            page = section
            root = URL(string: "../", relativeTo: parent)!.absoluteURL
            menu = directory.lastPathComponent == "browse" && location.fragment == nil
            selection = location.fragment ?? (menu ? "" : directory.lastPathComponent)
        } else {
            page = Page(rawValue: directory.lastPathComponent) ?? .home
            root = page == .home ? directory : parent
            menu = false
            selection = location.fragment ?? ""
        }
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
    private var accent: Color { dark ? Color(red: 1, green: 0.55, blue: 0.42) : Color(red: 0.62, green: 0.16, blue: 0.08) }
    private var paper: Color { Color.sitePaper(dark: dark) }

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
                    .accessibilityHidden(true)
                Text("Three").font(.system(size: 25, weight: .bold)).tracking(-1).foregroundColor(ink)
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func tabs(_ width: CGFloat) -> some View {
        let compact = width < 600
        let size: CGFloat = width < 340 && width >= 320 ? 12 : (compact ? 13 : 15)
        let start = link("Quick Start", "quick-start/", size: size, active: site.page == .quickStart)
        let docs = link("Documentation", "documentation/", size: size, active: site.page == .documentation)
        let examples = link("Examples", "examples/", size: size, active: site.page == .examples)
        let github = link("GitHub", repository, size: size)
        if width < 320 {
            // Wide fallback fonts can wrap a single tab on a narrow phone.
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    start.frame(width: width / 2)
                    docs.frame(width: width / 2)
                }
                HStack(spacing: 0) {
                    examples.frame(width: width / 2)
                    github.frame(width: width / 2)
                }
            }
        } else {
            HStack(spacing: compact ? 0 : 28) {
                start
                if compact { Spacer(minLength: 6) }
                docs
                if compact { Spacer(minLength: 6) }
                examples
                if compact { Spacer(minLength: 6) }
                github
            }
        }
    }

    private func header(_ width: CGFloat) -> some View {
        VStack(spacing: 0) {
            if width < 600 {
                brand.padding(.top, 10)
                tabs(width).padding(.vertical, 6)
            } else {
                HStack { brand; Spacer(); tabs(width) }.frame(height: 86)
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
                .accessibilityHeading(.h1)
            Text("Build 3D scenes in Swift. Three uses Apple Metal on iPhone, iPad and Mac. In the browser, Isomer’s Metal API renders the same scenes with WebGPU.")
                .font(.system(size: compact ? 17 : min(21, max(17, width * 0.045))))
                .foregroundColor(ink.opacity(0.87)).lineSpacing(5)
                .padding(.vertical, compact ? 18 : 26)
            HStack(spacing: 10) {
                link("iPhone & iPad", site.download("ios.ipa"))
                Text("·")
                link("Mac download", site.download("macos.dmg"))
            }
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
                link("Three.js", "https://threejs.org/", size: 13)
            }
            HStack(spacing: 12) {
                link("Write Swift in Playground ↗", "https://attilathefun.github.io/playground/", size: 13)
                link("About Isomer ↗", "https://attilathefun.github.io/isomer/", size: 13)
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
                if site.page == .documentation || site.page == .examples {
                    VStack(spacing: 0) {
                        header(width)
                        BrowserPage(site: site, width: width, viewport: proxy.size, ink: ink, accent: accent)
                    }.frame(width: width)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            header(width)
                            if site.page == .home {
                                if compact {
                                    TokyoPreview(site: site, side: side, visible: visible, ink: ink, dark: dark, compact: true)
                                        .padding(.top, 15)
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
            }
        }.foregroundColor(ink)
    }

    private func heading(_ text: String, size: CGFloat = 23, level: AccessibilityHeadingLevel = .h2) -> some View {
        Text(text).font(.system(size: size, weight: .bold)).tracking(-size * 0.03)
            .accessibilityHeading(level)
    }

    private func guide(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Quick Start", size: 40, level: .h1)
            Text("Add Three to your app in Xcode with File → Add Package Dependencies. Use the repository URL below and select the Three library.")
            Code(label: "Package URL", text: Text(verbatim: repository + ".git"), size: width < 400 ? 12 : 14)
            heading("Draw a textured cube")
            Text("Create the scene once. Place the camera two units in front of the cube, then update its aspect ratio and the cube’s rotation each frame.")
            Code(label: "Swift example, textured cube", text: SwiftHighlighter.text(Excerpts.cube, dark: dark))
            Text("Pass a texture to CubeDemo and call draw from your render loop. With Isomer’s MetalView, add the ThreeIsomer library and use try RenderTarget(frame: frame) for each frame.")
            link("Explore Isomer’s SwiftUI and Metal APIs ↗", "https://attilathefun.github.io/isomer/")
            link("Open the cube →", "app/?ISO_THREE_DEMO=cube", size: 16)
            link("Read the full Swift source ↗", repository + "/blob/main/Examples/Gallery/Sources/Gallery/CubeDemo.swift")
        }
        .font(.system(size: 17)).lineSpacing(5)
        .frame(width: width, alignment: .leading)
    }
}

struct Code: View {
    let label: String
    let text: Text
    var size: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    // The Storybook highlighter's comment colors need more contrast than
    // a gray overlay on the page provides, especially in dark mode.
    static func panelColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : Color(red: 0.975, green: 0.97, blue: 0.98)
    }

    var body: some View {
        ScrollView(.horizontal) {
            text.font(.system(size: size, design: .monospaced))
                .textSelection(.enabled).fixedSize().padding(18)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .background(RoundedRectangle(cornerRadius: 14).fill(Self.panelColor(scheme)))
    }
}

private extension Color {
    static func sitePaper(dark: Bool) -> Color {
        let rgb = siteBackground(dark: dark)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

private func siteBackground(dark: Bool) -> MTLClearColor {
    dark ? MTLClearColorMake(0.09, 0.095, 0.13, 1) : MTLClearColorMake(0.89, 0.87, 0.88, 1)
}

struct TokyoPreview: View {
    let site: Address
    let side: CGFloat
    let visible: Bool
    let ink: Color
    let dark: Bool
    var compact = false

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: ModelDemo?
    @State private var renderer: Renderer?
    @State private var color: (any MTLTexture)?
    @State private var drewFrame = false
    @State private var firstFramePending = false
    @State private var waitingForGPU = false
    @State private var pauseOverride: Bool?
    @State private var failure: String?

    private var active: Bool { visible && phase == .active }
    private var paused: Bool { pauseOverride ?? reduceMotion }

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
        MetalView(maximumDisplayScale: 2) { frame in
            do {
                guard let model, !firstFramePending else { return }
                if renderer == nil { renderer = try Renderer(device: frame.device) }
                guard let renderer else { return }
                model.backdrop = siteBackground(dark: dark)
                // Keep the poster over the canvas until the time-zero pose
                // completes. Exclude pipeline creation and upload from playback.
                if !drewFrame {
                    model.resume()
                    renderer.onFrameComplete = { result in
                        firstFramePending = false
                        switch result {
                        case .success:
                            model.resume()
                            drewFrame = true
                        case .failure:
                            failure = "Couldn’t render Littlest Tokyo."
                        }
                    }
                }
                defer { if !drewFrame { renderer.onFrameComplete = nil } }
                let submitted = try model.draw(time: ProcessInfo.processInfo.systemUptime, target: target(frame),
                                               renderer: renderer, interactive: true)
                if !drewFrame && submitted { firstFramePending = true }
            } catch { failure = "Couldn’t render Littlest Tokyo." }
        }
        .overlay {
            // Let swipes near either edge scroll the page without shrinking the scene.
            let orbit = DragGesture(minimumDistance: 2)
                .onChanged { model?.orbit(x: Float($0.translation.width), y: Float($0.translation.height), ended: false) }
                .onEnded { model?.orbit(x: Float($0.translation.width), y: Float($0.translation.height), ended: true) }
            let zoom = MagnificationGesture()
                .onChanged { model?.magnify(Float($0), ended: false) }
                .onEnded { model?.magnify(Float($0), ended: true) }
            Color.clear.contentShape(Rectangle()).gesture(orbit.simultaneously(with: zoom))
                .padding(.horizontal, compact ? 44 : 0)
        }
        .accessibilityLabel("Littlest Tokyo. Drag the center to orbit and pinch to zoom.")
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            // A slow adapter can still produce its first frame. Keep the view mounted.
            if !Task.isCancelled && !drewFrame && active { waitingForGPU = true }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if model != nil && active && failure == nil { surface.onAppear { model?.resume() } }
                if !drewFrame || !active || failure != nil {
                    AsyncImage(url: site.url("tokyo.webp")) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(width: side, height: side)
                        .background(Color.sitePaper(dark: dark))
                        .accessibilityLabel("Littlest Tokyo, a miniature city with a tram passing the shops.")
                        .allowsHitTesting(false)
                }
            }
            .frame(width: side, height: side)
            .cornerRadius(28)
            if let failure {
                Text(failure).font(.system(size: 14, weight: .medium)).padding(.top, 8)
            } else if waitingForGPU && !drewFrame {
                Text("Live view unavailable. This scene needs WebGPU.")
                    .font(.system(size: 14, weight: .medium)).padding(.top, 8)
            }
            HStack(spacing: side < 320 ? 6 : 10) {
                if drewFrame && failure == nil {
                    Button(paused ? "Play" : "Pause") {
                        pauseOverride = !paused
                    }
                    Text("·")
                    Button("Reset") { model?.reset() }
                    Text("·")
                } else if failure == nil && !waitingForGPU {
                    Text("Loading scene…")
                }
                Link("By Glen Fox", destination: site.url("https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042"))
                Link("CC BY 4.0", destination: site.url("https://creativecommons.org/licenses/by/4.0/"))
            }
            .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
            .foregroundColor(ink).frame(height: 44)
        }
        .onChange(of: paused) { _, value in model?.paused = value }
        .task {
            do {
                let tokyo = try await ModelDemo(page: site.url("app/"), tokyo: true, inline: true)
                tokyo.paused = paused
                model = tokyo
            } catch { failure = "Couldn’t load the 3D model." }
        }
    }
}
#endif
