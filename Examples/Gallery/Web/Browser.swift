import Foundation
import Isomer
import SwiftUI
import Three

private struct Example {
    let id, title, detail, source: String
}

private let examples = [
    Example(id: "tokyo", title: "Littlest Tokyo",
            detail: "Orbit Glen Fox’s animated model and pause the tram as it passes.", source: "ModelDemo"),
    Example(id: "cube", title: "Textured cube",
            detail: "Follow a procedural wood texture as the cube rotates.", source: "CubeDemo"),
    Example(id: "instances", title: "10,000 instances",
            detail: "One mesh draws a field of colored boxes in a single draw call.", source: "InstancesDemo"),
    Example(id: "lighting", title: "Lighting and blending",
            detail: "Compare the single layers at the edges with the blended center over a lit green surface.", source: "LightingDemo"),
    Example(id: "glb", title: "Embedded GLB",
            detail: "Inspect a four-color PNG embedded in a binary glTF file.", source: "ModelDemo"),
]

private struct Guide {
    let id, title, text: String
    let symbols: [String]
    let example: String
}

private let guides = [
    Guide(id: "scenes", title: "Scenes and cameras",
          text: "A Scene is the root of your object hierarchy. Add meshes, groups and lights to it. A PerspectiveCamera uses a vertical field of view in degrees. With an OrthographicCamera, moving the camera farther away keeps objects the same size.",
          symbols: ["Scene", "Object3D", "PerspectiveCamera", "OrthographicCamera"], example: "cube"),
    Guide(id: "materials", title: "Geometry and materials",
          text: "Geometry supplies vertices and indices. MeshBasicMaterial shows a color or texture without lighting. MeshLambertMaterial responds to ambient and directional lights.",
          symbols: ["Geometry", "BoxGeometry", "Mesh", "MeshBasicMaterial", "MeshLambertMaterial"], example: "lighting"),
    Guide(id: "instancing", title: "Instancing",
          text: "Share geometry and a material across thousands of copies. This excerpt creates the mesh and positions its lights. Use setMatrixAt and setColorAt to update individual boxes.",
          symbols: ["InstancedMesh", "Matrix4", "DirectionalLight"], example: "instances"),
    Guide(id: "models", title: "Models and animation",
          text: "Load a binary glTF model with embedded textures, then sample a linear animation clip with AnimationMixer. Littlest Tokyo uses a prefiltered environment for lighting.",
          symbols: ["GLTFLoader", "GLTF", "AnimationMixer", "AnimationClip"], example: "tokyo"),
    Guide(id: "rendering", title: "Rendering with Metal",
          text: "Create one Renderer for your Metal device. Pass a RenderTarget for each frame. With ThreeIsomer, initialize the target from the MetalView frame. For an image without a window, use an offscreen target.",
          symbols: ["Renderer", "RenderTarget", "RenderError"], example: "cube"),
]

struct BrowserPage: View {
    let site: Address
    let width: CGFloat
    let ink, accent: Color
    @Environment(\.colorScheme) private var scheme
    @State private var reference: [Reference] = []
    @State private var failed = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var choice: String?
    @State private var expanded = false

    private var docs: Bool { site.page == .documentation }
    private var compact: Bool { width < 750 }
    private var selection: String {
        choice ?? (site.selection.isEmpty ? (docs ? guides[0].id : examples[0].id) : site.selection)
    }

    private var typeName: String { String(selection.prefix { $0 != "." }) }
    private var filter: String { query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    private func select(_ value: String) {
        choice = value
        expanded = false
    }

    private func title(_ label: String) -> some View {
        let size: CGFloat = compact ? 28 : 38
        return Text(label).font(.system(size: size, weight: .bold)).tracking(-size * 0.035)
            .accessibilityHeading(.h1)
    }

    private func caption(_ label: String) -> some View {
        Text(label.uppercased()).font(.system(size: 12, weight: .bold)).tracking(1.2)
            .foregroundColor(ink.opacity(0.7)).padding(.vertical, 8)
    }

    private func row(_ label: String, id: String) -> some View {
        let active = selection == id
        return Button { select(id) } label: {
            Text(label).font(.system(size: 15, weight: active ? .semibold : .regular))
                .foregroundColor(active ? accent : ink)
                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: compact ? 44 : 37, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(accent.opacity(active ? 0.11 : 0)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var matches: [Reference] {
        if filter.isEmpty { return reference }
        return reference.filter { item in
            item.name.lowercased().contains(filter) ||
                item.members.contains { (item.name + "." + $0.name).lowercased().contains(filter) }
        }
    }

    private func symbolRows(_ type: Reference) -> some View {
        let members = type.members.filter {
            filter.isEmpty ? typeName == type.name : (type.name + "." + $0.name).lowercased().contains(filter)
        }
        return VStack(alignment: .leading, spacing: 1) {
            row(type.name, id: type.name)
            ForEach(Array(Set(members.map(\.baseName))).sorted(), id: \.self) { name in
                row(name, id: type.name + "." + name).padding(.leading, 16)
            }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if docs {
                    TextField("Find a type or member", text: $query)
                        .focused($searchFocused)
                        .accessibilityLabel("Search Three types and members")
                        .textFieldStyle(.roundedBorder)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .stroke(searchFocused ? accent : Color.clear, lineWidth: 2))
                        .padding(.bottom, 8)
                    if filter.isEmpty {
                        caption("Guides").padding(.leading, 10)
                        ForEach(guides, id: \.id) { row($0.title, id: $0.id) }
                        caption("API reference").padding(.top, 16).padding(.leading, 10)
                    }
                    if reference.isEmpty {
                        Text(failed ? "Couldn’t load the reference." : "Loading symbols…")
                    } else if matches.isEmpty {
                        Text("No matching symbols")
                    } else {
                        ForEach(matches, id: \.name) { symbolRows($0) }
                    }
                } else {
                    caption("Examples").padding(.leading, 10)
                    ForEach(examples, id: \.id) { row($0.title, id: $0.id) }
                }
            }
            .font(.system(size: 15)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 20)
        }
    }

    private func link(_ label: String, _ path: String) -> some View {
        Link(destination: site.url(path)) {
            Text(label).font(.system(size: 15, weight: .semibold)).foregroundColor(accent)
        }.buttonStyle(.plain)
    }

    private func guide(_ section: Guide) -> some View {
        VStack(alignment: .leading, spacing: 19) {
            title(section.title)
            Text(section.text)
            Source(url: site.url(section.id + ".txt")).id(section.id)
            if section.id == "rendering" {
                Text("This site uses Isomer’s DOM renderer for text and controls. Each live scene draws inside a MetalView. Isomer translates the Metal calls and shaders for WebGPU.")
                link("Explore Isomer ↗", "https://attilathefun.github.io/isomer/")
            }
            if section.id == "scenes" { link("Get started with Three →", "quick-start/") }
            if let example = examples.first(where: { $0.id == section.example }) {
                link("Example · " + example.title + " →", "examples/#" + example.id)
            }
            caption("Related symbols").padding(.top, 8)
            ForEach(section.symbols, id: \.self) { name in
                Button { select(name) } label: {
                    Text(name + " →").font(.system(size: 16, weight: .medium, design: .monospaced))
                }.buttonStyle(.plain)
            }
            link("Supported features and limits ↗", repository + "#draw-a-scene").padding(.top, 12)
        }
    }

    private func declaration(_ symbol: Reference.Declaration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if symbol.module == "ThreeIsomer" { Text("import ThreeIsomer").font(.system(size: 14, design: .monospaced)) }
            SwiftHighlighter.text(symbol.signature, dark: scheme == .dark)
                .font(.system(size: 14, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(15).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.13)))
            if let comment = symbol.documentation { Text(comment).textSelection(.enabled) }
        }
    }

    private func member(_ item: Reference) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Button("← " + item.name) { select(item.name) }.buttonStyle(.plain).foregroundColor(accent)
            let entries = item.members.filter { item.name + "." + $0.baseName == selection }
            if let first = entries.first {
                title(first.baseName)
                caption(first.kind)
                ForEach(entries, id: \.signature) { declaration($0) }
            }
        }
    }

    private func symbol(_ item: Reference) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title(item.name)
            caption(item.definition.module + " · " + item.definition.kind)
            declaration(item.definition)
            if let parent = item.parent {
                if reference.contains(where: { $0.name == parent }) {
                    Button("Inherits from " + parent + " →") { select(parent) }.buttonStyle(.plain).foregroundColor(accent)
                } else { Text("Inherits from " + parent) }
            }
            ForEach(Array(Set(item.members.map(\.kind))).sorted(), id: \.self) { kind in
                caption(kind).padding(.top, 10)
                ForEach(item.members.filter { $0.kind == kind }, id: \.signature) { declaration($0) }
            }
        }
    }

    private func example(_ example: Example, side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            title(example.title)
            Text(example.detail)
            HStack(spacing: 24) {
                link("Full screen ↗", "app/?ISO_THREE_DEMO=" + example.id)
                link("View Swift ↗", repository + "/blob/main/Examples/Gallery/Sources/Gallery/" + example.source + ".swift")
            }
            if example.id == "tokyo" {
                TokyoPreview(site: site, side: side, visible: true, ink: ink, dark: scheme == .dark)
            } else {
                ExampleSurface(id: example.id, page: site.url("app/"))
                    .frame(width: side, height: side).cornerRadius(18)
            }
        }
    }

    private func article(_ width: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if docs, let section = guides.first(where: { $0.id == selection }) {
                    guide(section)
                } else if docs, let item = reference.first(where: { $0.name == typeName }) {
                    if item.name == selection { symbol(item) }
                    else if item.members.contains(where: { item.name + "." + $0.baseName == selection }) {
                        member(item)
                    } else { Text("Unknown member of " + item.name) }
                } else if !docs, let entry = examples.first(where: { $0.id == selection }) {
                    example(entry, side: min(570, width - 20))
                } else if docs && reference.isEmpty {
                    Text(failed ? "Couldn’t load the API reference." : "Loading symbols…")
                } else {
                    Text("Page unavailable. Choose another entry from the menu.")
                }
                link("Permalink ↗", site.page.rawValue + "/#" + selection)
            }
            .font(.system(size: 17)).lineSpacing(5)
            .frame(width: width - 20, alignment: .leading)
            .padding(.top, compact ? 15 : 30).padding(.bottom, 45)
            // Leave space for a desktop scrollbar on either side of the centered content.
            .padding(.horizontal, 5)
        }.id(selection)
    }

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 0) {
                    Button { expanded.toggle() } label: {
                        HStack {
                            Text(docs ? "Guides & symbols" : "Examples")
                            Spacer()
                            Text(expanded ? "Close −" : "Browse +")
                        }.foregroundColor(accent).font(.system(size: 15, weight: .semibold))
                            .frame(height: 46).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if expanded { sidebar } else { article(width) }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 234).padding(.trailing, 20)
                    Rectangle().fill(ink.opacity(0.16)).frame(width: 1)
                    article(width - 289).padding(.leading, 34)
                }
            }
        }.onChange(of: site.selection) { _, _ in
            choice = nil
            expanded = false
        }.task {
            guard docs, reference.isEmpty else { return }
            do {
                let data = try await GalleryAssets.load("reference.json", page: site.url("app/"))
                reference = try JSONDecoder().decode([Reference].self, from: data)
            } catch { failed = true }
        }
    }
}

private struct ExampleSurface: View {
    let id: String
    let page: URL
    @Environment(\.scenePhase) private var phase
    @State private var scene: GalleryScene?
    @State private var failure: String?
    @State private var drewFrame = false
    @State private var waiting = false

    var body: some View {
        ZStack {
            if let failure { Text(failure) }
            else if let scene, scene.demo == id, phase == .active {
                MetalView(maximumDisplayScale: 2) { frame in
                    do {
                        try scene.draw(frame)
                        if !drewFrame { drewFrame = true }
                    } catch { failure = "Couldn’t draw this example." }
                }.task {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    if !Task.isCancelled && !drewFrame { waiting = true }
                }
                if waiting && !drewFrame { Text("Waiting for WebGPU. You can still view the Swift source.") }
            } else { ProgressView() }
        }.task(id: id) {
            let next = GalleryScene(demo: id)
            failure = nil
            waiting = false
            drewFrame = false
            if next.showModel {
                next.load(page: page) { scene = next }
            } else { scene = next }
        }
    }
}
