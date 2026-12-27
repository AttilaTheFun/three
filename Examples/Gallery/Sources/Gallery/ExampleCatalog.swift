import SwiftUI

/// Stable IDs double as ISO_THREE_DEMO values and website URL fragments.
struct Example: Identifiable, Sendable {
    let id, title, detail, source, symbol: String

    static func usesInteractiveSurface(_ id: String) -> Bool {
        switch id {
        case "terrain", "attractors", "fox", "environment", "bloom", "scatter", "marching": true
        default: false
        }
    }
}

let examples = [
    Example(id: "tokyo", title: "Littlest Tokyo",
            detail: "Orbit Glen Fox’s animated model and pause the tram as it passes.",
            source: "ModelDemo", symbol: "building.2"),
    Example(id: "attractors", title: "Attractor particles",
            detail: "Three spinning attractors pull 262,144 particles through a wrapping volume. The GPU updates and draws them from the same buffers.",
            source: "AttractorsDemo", symbol: "sparkles"),
    Example(id: "terrain", title: "Terrain raycasting",
            detail: "Drag to orbit the ridges. Release to mark the nearest face at the center of the view, or pinch to zoom.",
            source: "TerrainDemo", symbol: "triangle"),
    Example(id: "fox", title: "Multiple animations",
            detail: "Three independently animated foxes. Pick a motion to share one skeleton, or choose All to compare the three clips.",
            source: "FoxDemo", symbol: "play.fill"),
    Example(id: "environment", title: "HDR environments",
            detail: "Turn a polished torus knot under four environments. Adjust metalness, roughness and exposure to see how they change its reflections.",
            source: "EnvironmentDemo", symbol: "sun.max"),
    Example(id: "bloom", title: "Selective bloom",
            detail: "Choose which of 50 spheres glow. Control the threshold, brightness and spread of the light.",
            source: "BloomDemo", symbol: "sparkles"),
    Example(id: "scatter", title: "Flower scatter",
            detail: "Grow 2,000 flowers on a torus knot. Compare even coverage with UV-weighted sampling and scatter the flowers again.",
            source: "ScatterDemo", symbol: "leaf"),
    Example(id: "marching", title: "Marching cubes",
            detail: "Watch metal blobs merge and split. Change the grid resolution and surface threshold, or add walls to the volume.",
            source: "MarchingDemo", symbol: "drop.fill"),
    Example(id: "instances", title: "10,000 instances",
            detail: "One mesh draws a field of colored boxes in a single draw call.",
            source: "InstancesDemo", symbol: "square.stack.3d.up"),
    Example(id: "cube", title: "Textured cube",
            detail: "Follow a procedural wood texture as the cube rotates.",
            source: "CubeDemo", symbol: "shippingbox"),
    Example(id: "lighting", title: "Lighting and blending",
            detail: "Compare the single layers at the edges with the blended center over a lit green surface.",
            source: "LightingDemo", symbol: "sun.max"),
    Example(id: "glb", title: "Embedded GLB",
            detail: "Inspect a four-color PNG embedded in a binary glTF file.",
            source: "ModelDemo", symbol: "photo"),
]

struct ExamplePicker: View {
    let current: String
    let choose: (String) -> Void
    @Binding var expanded: Bool
    private let panel = Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.95)
    private let accent = Color(red: 0.50, green: 0.87, blue: 1)

    private var toggle: some View {
        Button(action: { expanded.toggle() }) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                Text(expanded ? "Examples" : (examples.first { $0.id == current }?.title ?? "Examples"))
                    .font(.system(size: 14, weight: .semibold))
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .bold))
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 22).fill(panel))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(expanded ? "Close examples" : "Choose example"))
    }

    private func row(_ item: Example) -> some View {
        let selected = current == item.id
        return Button(action: {
            expanded = false
            choose(item.id)
        }) {
            HStack(spacing: 12) {
                Image(systemName: item.symbol).frame(width: 20)
                Text(item.title).font(.system(size: 15, weight: .medium))
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark") }
            }
            .foregroundColor(selected ? accent : .white)
            .padding(.horizontal, 12)
            .frame(width: 252, height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(accent.opacity(selected ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(item.title))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            toggle
            if expanded {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(examples) { item in row(item) }
                    }
                }
                .frame(width: 252)
                .frame(maxHeight: CGFloat(examples.count) * 44)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 18).fill(panel))
            }
        }
        .foregroundColor(.white)
        .padding(12)
    }
}
