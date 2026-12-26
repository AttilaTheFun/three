# Three

Three is a Swift 6 library for building 3D scenes with the [Three.js](https://threejs.org/) programming model. It draws through classic Metal on Apple devices and [Isomer](https://github.com/AttilaTheFun/isomer) on the web. The API is under development.

## Run the gallery

On a Mac with Xcode, open [Three.xcodeproj](Examples/Gallery/Three.xcodeproj) and run the ThreeGallery scheme on macOS or an iOS simulator. To run the Mac app from the command line, use `swift run --package-path Examples/Gallery Gallery`.

On Linux with clang and Bazelisk, run `bazel run //Examples/Gallery:web`. Open the printed URL in a WebGPU browser. To freeze the rotation, append `&ISO_THREE_TIME=1` to the URL or set the environment variable in the Xcode scheme.

The [cube example](Examples/Gallery/Sources/Gallery/CubeDemo.swift) uses the same scene, shaders and draws in both builds. The host supplies a monotonic clock and the frame's attachments. The colored corner marks make texture orientation visible.

Set `ISO_THREE_DEMO=instances` to run [dynamic instancing](Fixtures/Instances/README.md) or `ISO_THREE_DEMO=lighting` for the orthographic transparency test.

Set `ISO_THREE_DEMO=glb` to load an embedded 2 × 2 PNG on a quad. Use `let model = try await GLTFLoader().load(data)` on the main actor and render `model.scene`. The loader accepts GLB 2 files with a single embedded buffer, indexed triangles, float attributes, matrix or TRS transforms, and embedded PNG/JPEG color maps. It rejects required extensions and external resources. The caller supplies the bytes and can override image decoding.

## Draw a scene

```swift
import Three

@MainActor
final class CubeDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 60, aspect: 1, near: 0.1, far: 100)
    let cube: Mesh

    init(texture: Texture) {
        cube = Mesh(geometry: BoxGeometry(1, 1, 1), material: MeshBasicMaterial(map: texture))
        camera.position.z = 3
        scene.add(cube)
    }

    func draw(time: Double, target: RenderTarget, renderer: Renderer) throws {
        guard target.width > 0, target.height > 0 else { return }
        camera.aspect = Float(target.width) / Float(target.height)
        cube.rotation.y = Float(time) * 0.7
        try renderer.render(scene, camera: camera, into: target)
    }
}
```

Reuse a renderer on one device. Import `ThreeIsomer` to construct `try RenderTarget(frame: frame)` in a MetalView callback. With your own Metal pass, supply a queue and descriptor and optionally a drawable. `render` creates and commits a command buffer and returns false when all three slots are occupied. `encode` leaves presentation and commit to the caller.

| Capability | Current behavior |
| --- | --- |
| Transforms | Float vectors, radians for six Euler orders, parent-first world transforms, right-handed +Y up |
| Cameras | Perspective with vertical FOV in degrees, orthographic, automatic projection updates |
| Geometry | Indexed triangles, box or typed vertices, explicit 40-byte GPU layout |
| Materials | Textured basic and Lambert diffuse, alpha masking, object-level back-to-front blending |
| Lighting | Ambient and up to three directional lights, linear RGB |
| Instances | Indexed batches with per-instance color, transforms and picking |
| Picking | Raycaster from normalized screen coordinates, optional recursive traversal |
| Depth | Single sample, depth32Float, less-equal test, mirrored winding |
| Hosts | Apple SwiftPM, Wasm through Bazel and Isomer 0.78.1 |

Use `Texture.image(width:height:rgba:)` for a decoded top-left color image. This flips Y and treats the bytes as sRGB. Use `Texture(width:height:rgba:)` for raw data. Like Three.js DataTexture it leaves the rows in place and skips color conversion. Both paths use bilinear filtering.

Intersecting transparent objects can sort incorrectly because the renderer sorts by each object's center. See the [compatibility manifest](Compatibility/manifest.json) for differences from Three.js r188.

## Verify

- Run `swift test` on Linux for the portable tests or on macOS with Metal for both CPU and GPU checks.
- Run `bazel run //:ShaderChecks` on Linux to translate both sets of MSL entry points.
- Run `bazel build //Examples/Gallery:web` and then `swift Tools/WebCapture.swift bazel-bin/Examples/Gallery/web bazel-bin/Examples/Gallery/web_site /tmp/probe.png` in Nimbus CI. This checks the probe, tests overlapping transparency and lighting, and compares the cube at 0 and 1 second with the [WebGL fixtures](Compatibility/Reference/README.md).

## Rendering probe

With Swift 6.2 or later on a Metal-capable Mac, run the tests and open the gallery from this directory.

```sh
THREE_CAPTURE="$PWD/probe.png" swift test
ISO_THREE_DEMO=probe swift run --package-path Examples/Gallery Gallery
```

Two indexed triangle instances overlap on a blue background. In the offscreen RGBA8 test the left triangle samples an sRGB red value of 128 and writes 55 after conversion to linear space. It sits in front of the green triangle. The test checks the overlap, the green side, the clear color and the depth attachment after resize.

For an iOS simulator build on a Mac with Xcode, run

```sh
cd Examples/Gallery
xcodebuild -project Three.xcodeproj -scheme ThreeGallery -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Package layout

- `ThreeCore` holds portable math, scene objects, assets and frame preparation, independent of GPU frameworks.
- `Three` exposes the scene API and renders into Metal targets.
- `ThreeIsomer` adapts an Isomer view frame to a render target.

The Apple package targets macOS 13 and iOS 16. The gallery is a separate package. The public API is under development.

## License

Three is licensed under [Apache 2.0](LICENSE). The [Three.js license](ThirdParty/Three.js-LICENSE) applies to material adapted from Three.js. The [stb_image notices](ThirdParty/stb_image.md) cover PNG and JPEG decoding. Example assets retain their own licenses.
