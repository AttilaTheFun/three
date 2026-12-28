# Three

Three is a Swift 6 library for building 3D scenes with the [Three.js](https://threejs.org/) programming model. It draws through classic Metal on Apple devices and [Isomer](https://github.com/AttilaTheFun/isomer) on the web. The API is under development.

## Try the gallery

The [Three homepage](https://attilathefun.github.io/three/) runs Littlest Tokyo inline. Drag to orbit, pinch to zoom or pause the animation. [Open the full gallery](https://attilathefun.github.io/three/app/) for a larger view. Browsers without WebGPU show a still image on the homepage. [Quick Start](https://attilathefun.github.io/three/quick-start/), [Documentation](https://attilathefun.github.io/three/documentation/) and [Examples](https://attilathefun.github.io/three/examples/) work without a GPU.

On Mac and iPhone, open Shireworks and choose **Applications → Three**. You can also download the native builds from [GitHub Releases](https://github.com/AttilaTheFun/three/releases). The minimum versions for the gallery are macOS 14, iOS 17 and iPadOS 17. To install on your own iPhone or iPad, re-sign the IPA with your Apple ID or [build the gallery with Bazel](#run-from-source) and sign it with your development team.

The Apple gallery uses [Shireworks Kit](https://github.com/AttilaTheFun/shireworks_kit) to report its installed build, handle updates on Mac and support bug reports. When signed in through Shireworks, the app can automatically file crash reports as [public GitHub issues](https://github.com/AttilaTheFun/three/issues) on the next launch. The release job adds the shared settings and entitlements at signing. The Three libraries and the WebGPU gallery have no dependency on the kit.

## Run from source

The gallery opens on [Littlest Tokyo](Examples/Gallery/Sources/Gallery/ModelDemo.swift), a Swift port of the Three.js keyframe animation example. Drag to orbit, pinch to zoom, or pause to inspect the tram. The [model by Glen Fox](ThirdParty/LittlestTokyo.md) is licensed under CC BY 4.0.

On a Mac with Xcode and Bazel, run `bazel run //Examples/Gallery:macos` from the repository root. The gallery requires macOS 14 or iOS 17. The Swift package is also available with `swift run --package-path Examples/Gallery Gallery`.

On Linux with clang and Bazelisk, run `bazel run //Examples/Gallery:web`. Open the printed URL in a WebGPU browser. To capture the scene at one second, use `?ISO_THREE_TIME=1` in the browser or set the `ISO_THREE_TIME=1` environment variable for the native app.

Choose a scene from the menu in the upper left. For a direct launch, set `ISO_THREE_DEMO=cube` in the environment or browser query. The [cube example](Examples/Gallery/Sources/Gallery/CubeDemo.swift) uses the same scene, shaders and draws in both builds. The host supplies a monotonic clock and the frame's attachments. The colored corner marks make texture orientation visible.

Compare [HDR environments](Fixtures/Environment/README.md) with `ISO_THREE_DEMO=environment`. Change the material and exposure to see how the knot reflects its surroundings.

Switch to [Selective bloom](Fixtures/Bloom/README.md) with `ISO_THREE_DEMO=bloom` to try the glow and exposure controls on desktop browsers or native builds. Small browser windows show a compatibility notice.

Choose [Flower scatter](Fixtures/Scatter/README.md) to compare area and UV-weighted placement of 2,000 flowers on a torus knot.

Explore [Marching cubes](Fixtures/MarchingCubes/README.md) to watch ten reflective blobs merge. Adjust the grid, threshold and walls while the surface animates.

Set `ISO_THREE_DEMO=instances` to run [dynamic instancing](Fixtures/Instances/README.md) or `ISO_THREE_DEMO=lighting` for the orthographic transparency test.

Set `ISO_THREE_DEMO=fox` for [Multiple animations](Fixtures/Fox/README.md). Watch three independently animated foxes or choose a clip to synchronize them.

Choose **FPS** in the gallery or an embedded example to see submissions per second, median and p95 frame intervals, draw calls and render resolution. The panel samples successful submissions and updates once a second. It excludes loading and resets after resizes or long pauses. Use the benchmark tools for GPU timings.

Set `ISO_THREE_DEMO=attractors` for [262,144 GPU-simulated particles](Fixtures/Attractors/README.md). The same guide covers steady-state WebGPU comparisons with three.js for both particles and terrain.

Set `ISO_THREE_DEMO=terrain` to explore [terrain raycasting](Examples/Gallery/Sources/Gallery/TerrainDemo.swift). Drag to orbit and release to place the cyan cone on the nearest face at the center of the view. Pinch to zoom. On Apple devices you can also tap or click a point on the terrain. A miss hides the cone.

The [Three.js r188 example](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_geometry_terrain_raycast.html) uses a random noise slice. This port fixes it at 12.34 for repeatable comparisons, samples the baked 256 × 256 map directly without the canvas grain pass, and uses a solid marker. Run `swift test --package-path Examples/Gallery` on macOS to check the 130,050-triangle grid and reference hits.

Set `ISO_THREE_DEMO=glb` to load an embedded 2 × 2 PNG on a quad. Use `let model = try await GLTFLoader().load(data)` on the main actor and render `model.scene`. The loader accepts GLB 2 files with a single embedded buffer, indexed or non-indexed triangles, float attributes, matrix or TRS transforms, and embedded PNG/JPEG color maps. The loader generates flat face normals when the file omits them, splitting shared vertices where faces meet at an angle. Skinned faces without normals use separate corners so folding a joint preserves sharp edges. For the Tokyo subset use `GLTFLoader(shading: .metallicRoughness)`, set a prefiltered environment and play one clip with `AnimationMixer`. The loader rejects required extensions and external resources. The caller supplies the bytes and can override image decoding.

## Run the website

The [site](Examples/Gallery/Sources/Gallery/Website.swift) uses SwiftUI and Isomer’s DOM renderer. Isomer splits one optimized Wasm build into parts shared by all four pages and the standalone gallery. Each part uses the same versioned URL throughout the site, so opening a scene in full screen can reuse the browser cache. Each page has its own URL and a small HTML loader. Bazel [extracts examples](Examples/Gallery/Web/Excerpts/main.swift) from the same Swift sources it compiles for the Gallery. [Website.swift](Tools/Website.swift) runs Isomer’s prerenderer to generate layouts that follow the browser width, including the highlighted code in Quick Start and the first guide. Visitors and crawlers can read the initial HTML before Wasm loads. The homepage and the Littlest Tokyo example draw the scene in an embedded MetalView once WebGPU is ready. The homepage shows a transparent WebP of the opening pose until the first Metal frame completes. With Reduce Motion enabled, choose **Play** to start the tram.

The Documentation sidebar reads a compact index generated by [a Swift tool](Examples/Gallery/Web/Index/main.swift) from the public symbol graphs of ThreeCore, Three and ThreeIsomer. Bazel uses the same Swift extraction aspect as `docc_archive` on the gallery’s WASI platform. The tool follows public aliases, includes cross-module extensions and strips compiler metadata. Isomer renders the index on demand. The build does not run DocC Convert.

Open `documentation/instancing/` for the guide or `examples/instances/` for the live example. On narrow screens, choose **Browse +** to open the menu. You can follow guide and example links while Swift loads. Once the app starts, search for types or members and share links such as `documentation/#Renderer.render`.

After building the Wasm gallery, run these commands from the repository root in a Nimbus CI container. Replace the version with a published version for working download links.

```sh
gallery=bazel-bin/Examples/Gallery
THREE_POSTER=1 swift Tools/WebCapture.swift "$gallery/web" "$gallery/web_site" /tmp/tokyo.png
swift Tools/Website.swift 0.4.1 "$gallery/web_site" /tmp/tokyo.png /tmp/site
THREE_WEB_PATH=app/ swift Tools/WebCapture.swift "$gallery/web" /tmp/site /tmp/gallery.png
"$gallery/web" /tmp/site 8081 renderer=dom --no-open
```

Open `http://127.0.0.1:8081/` in a WebGPU browser. The packaged-site check verifies headings, named code samples and keyboard navigation. It checks that the tabs fit at seven widths before Swift starts, compares the poster and the first rendered frame in both color schemes, tests animation at desktop and phone widths in light and dark mode, loads each guide directly, then checks the standalone gallery.

## Add Three to a Swift package

For an Apple app, add the package to the dependencies in `Package.swift`.

```swift
.package(url: "https://github.com/AttilaTheFun/three.git", exact: "0.4.1")
```

Add `.product(name: "Three", package: "three")` to the target’s dependencies. If you use Isomer’s `MetalView`, also add `.product(name: "ThreeIsomer", package: "three")` for `RenderTarget(frame:)`.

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
| Lighting | Ambient light plus up to three directional or point lights in total, in linear RGB. Lambert and standard materials share this limit |
| Standard materials | Prefiltered environment, scalar roughness and metalness, emissive and occlusion maps, optional ACES filmic tone mapping. Direct lighting uses a GGX specular lobe. Normal maps are unsupported |
| Animation | One glTF clip at a time, linear translation and scale, spherical quaternion interpolation, CPU skinning with four weights per vertex |
| Instances | Indexed batches with per-instance color, transforms and picking |
| Picking | Raycaster from normalized screen coordinates, optional recursive traversal |
| Depth | depth32Float, less-equal test, mirrored winding. Single sample or a 4× multisample color target with a matching resolve texture |
| Hosts | Apple SwiftPM, Wasm through Bazel and Isomer 0.85.1 |

Directional shadows support one shadow-casting light per scene, opaque casters and Lambert receivers. A second active shadow light throws `SceneError.invalidShadow`. A masked or blended mesh with `castShadow` enabled throws `RenderError.unsupported` when the shadow pass includes it. Three.js can draw those casters. Double-sided Lambert materials now light back faces from their visible side, which can change existing scenes even with shadows disabled.

Use `Texture.image(width:height:rgba:)` for a decoded top-left color image. This flips Y and treats the bytes as sRGB. Use `Texture(width:height:rgba:)` for raw data. Like Three.js DataTexture it leaves the rows in place and skips color conversion. Both default to bilinear filtering. Set `sampling` to control wrap, minification, magnification and mip filtering. Imported GLB textures use their glTF samplers.

Intersecting transparent objects can sort incorrectly because the renderer sorts by each object's center. See the [compatibility manifest](Compatibility/manifest.json) for differences from Three.js r188 and [Tokyo measurements](Fixtures/Tokyo/README.md) for test results on each host.

## Verify

- Run `swift test` on Linux for the portable tests or on macOS with Metal for both CPU and GPU checks.
- Run `(cd Tests/BazelConsumer && bazel --batch build @three//:ThreeCore)` to build the checkout as a dependency of a separate Bazel module.
- Run `bazel run //:ShaderChecks` on Linux to translate both sets of MSL entry points.
- Run `bazel build //Examples/Gallery:web` and then `swift Tools/WebCapture.swift bazel-bin/Examples/Gallery/web bazel-bin/Examples/Gallery/web_site /tmp/probe.png` in Nimbus CI. This checks the probe, lighting, transparency, picking, instancing, GLB, playback, orbit and resize. It compares the cube and Tokyo at 0 and 1 second with the [WebGL fixtures](Compatibility/Reference/README.md).
- For native fixed-time images, set `ISO_THREE_CAPTURE` to an absolute directory on macOS or `Documents` on the iOS simulator. Use `ISO_THREE_BENCHMARK=1` with the macOS capture to measure instancing.

## Rendering probe

With Swift 6.2 or later on a Metal-capable Mac, run the tests and open the gallery from this directory.

```sh
THREE_CAPTURE="$PWD/probe.png" swift test
ISO_THREE_DEMO=probe swift run --package-path Examples/Gallery Gallery
```

Two indexed triangle instances overlap on a blue background. In the offscreen RGBA8 test the left triangle samples an sRGB red value of 128 and writes 55 after conversion to linear space. It sits in front of the green triangle. The test checks the overlap, the green side, the clear color and the depth attachment after resize.

Build the iOS simulator app on an Apple silicon Mac with Xcode and Bazel.

```sh
bazel build --ios_multi_cpus=sim_arm64 //Examples/Gallery:ios
```

The release builder uses the same targets on Linux with Isomer’s Apple cross-toolchain. It needs a Bazel downloader configured for the Apple SDK and the ported tools. The device archive is an intermediate artifact. The release job supplies the signing identities, profiles and Shireworks settings.

```sh
bazel build -c opt --config=apple_on_linux --macos_cpus=arm64 //Examples/Gallery:macos
bazel build -c opt --config=apple_on_linux --config=ci_device //Examples/Gallery:ios
```

## Package layout

- `ThreeCore` holds portable math, scene objects, assets and frame preparation, independent of GPU frameworks.
- `Three` exposes the scene API and renders into Metal targets.
- `ThreeIsomer` adapts an Isomer view frame to a render target.

The Three library supports macOS 13 and iOS 16 or later. The gallery is a separate package. The public API is under development.

## License

Three is licensed under [Apache 2.0](LICENSE). The [Three.js license](ThirdParty/Three.js-LICENSE) applies to material adapted from Three.js. The [stb_image notices](ThirdParty/stb_image.md) cover PNG and JPEG decoding. Example assets retain their own licenses. The Apple gallery bundles [Isomer’s notices](Examples/Gallery/Sources/Gallery/IsomerThirdPartyNotices.txt) from the [same Isomer release](https://github.com/AttilaTheFun/isomer/blob/v0.82.1/shared/notices/IsomerThirdPartyNotices.txt) as the web build.
