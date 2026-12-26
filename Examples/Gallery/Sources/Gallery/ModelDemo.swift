import Foundation
import Three

enum GalleryAssets {
    static func load(_ name: String, page: URL?) async throws -> Data {
        #if os(WASI)
        guard let page, let url = URL(string: "assets/" + name, relativeTo: page)?.absoluteURL else {
            throw GLTFError.malformed("Missing page URL")
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
        #else
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: name, withExtension: nil, subdirectory: "Assets") else {
            throw GLTFError.malformed("Missing bundled asset " + name)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
        #endif
    }
}

@MainActor
final class ModelDemo {
    let model: GLTF
    let camera = OrthographicCamera()

    init(page: URL?) async throws {
        let data = try await GalleryAssets.load("Swatches.glb", page: page)
        model = try await GLTFLoader().load(data)
    }

    func draw(time: Double, target: RenderTarget, renderer: Renderer) throws {
        try renderer.render(model.scene, camera: camera, into: target)
    }
}
