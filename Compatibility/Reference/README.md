# Reference captures

## Cube

These are test inputs. The gallery and library never load JavaScript from Three.js.
The two initial PNGs in `Fixtures/Cube` were captured with Chrome 157 on Linux arm64 using SwiftShader WebGL, at 512 × 512 CSS and physical pixels. The reference page builds its geometry, projection, materials and transforms with Three.js r188. The exact example parameters and deviations are in `Fixtures/Cube/scene.json`.

To inspect the reference, copy `index.html` to an empty temporary directory. Put the two modules from `build/` at [the pinned commit](https://github.com/mrdoob/three.js/tree/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/build) beside it and verify them with `sha256sum -c` using this directory’s `SHA256SUMS`. Serve the temporary directory over HTTP, then open `/?ISO_THREE_TIME=0` and `/?ISO_THREE_TIME=1` at scale 1. Compare proposed new images in a separate review. CI only reads the checked-in images.

The reference adapts the [MIT-licensed Three.js example](../../ThirdParty/Three.js-LICENSE). The crate pattern is original to Three.

## Littlest Tokyo

Run `swift Tools/PrepareTokyo.swift` at the repository root to fetch the pinned model, unpack its Draco geometry and prepare the bundled layout in a temporary directory. The tool verifies the original, unpacked and final hashes. It removes the unused tangents and stores each vertex attribute separately for better compression. It compares every retained accessor and embedded image byte for byte and checks the scene metadata, materials, animation, skin and credits. The tool uses Node 22, npx, glTF Transform CLI 4.5.1 and shasum. You can also pass the path to a local copy of LittlestTokyo.glb. See [Glen Fox’s model credit](../../ThirdParty/LittlestTokyo.md).

Use the same temporary server and two pinned modules. Copy the repository's prepared Tokyo.glb, tokyo.html and sky.html into its root. From the pinned Three.js examples/jsm tree place loaders/GLTFLoader.js, objects/Sky.js, utils/BufferGeometryUtils.js and utils/SkeletonUtils.js under their respective subdirectories. Check the hashes in Tokyo-SHA256SUMS. Open tokyo.html with the time parameters above.

The original example uses a static Sky filtered by PMREMGenerator. Open sky.html in Chrome with WebGL2 to export the six filtered cube levels as Daylight.png. The upper and lower halves hold the low and high bytes of each half-float RGB channel respectively. Open sky.html#background for Sky.png, a separate 3 × 2 cube atlas with 1024 pixels per edge and logarithmic radiance. The app samples the prepared illumination and sky in Metal. JavaScript reference pages and the upstream Three.js renderer are excluded from the app. The environment is derived from Three.js under its [MIT license](../../ThirdParty/Three.js-LICENSE).

For the Apple reference, serve the same directory on localhost and open tokyo.html with each fixed time in a 512 × 512 WKWebView on a Mac with Metal. Wait for the page to append its rendered canvas, then evaluate `document.querySelector("canvas").toDataURL("image/png")` and decode the returned bytes. A window screenshot includes display scaling and color management and is unsuitable for pixel comparison. Check a second independent capture for repeatability. Record the OS, WebKit host and GPU with the [comparison results](../../Fixtures/Tokyo/README.md). Keep any candidate reference changes separate from renderer changes.

## HDR environment mapping

Serve `sky.html` alongside the pinned WebGL modules and a copy of `examples/jsm/environments/{RoomEnvironment,DebugEnvironment}.js` under `environments/`. Verify the two additional modules with `sha256sum -c Environment-SHA256SUMS`.

Open `sky.html#studio` and save `Studio.png`, then open `sky.html#debug` in a fresh tab and save `DebugRoom.png`. The baker exports six levels of prefiltered radiance as two stacked byte planes. Both rooms are generated from the MIT-licensed three.js r188 scene descriptions. The Swift renderer also accepts the existing daylight sky in the same format.

For the default panorama, also copy `examples/jsm/loaders/HDRLoader.js` to `loaders/` and save Greg Zaal's [Venice Sunset, 1K HDR](https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/1k/venice_sunset_1k.hdr) beside `sky.html`. The same checksum manifest covers these files. Open `sky.html#venice` and save the result as `Venice.png`. The gallery uses this [CC0 panorama](https://polyhaven.com/a/venice_sunset) in place of the Pisa cube from the original example. The app does no runtime conversion or prefiltering.

## Swedish royal castle

The Marching Cubes example uses Emil Persson’s [Swedish royal castle](https://www.humus.name/index.php?page=Textures&start=120) under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). From the pinned three.js checkout copy the six JPEGs under `examples/textures/cube/SwedishRoyalCastle/` into `castle/` next to `sky.html`. The names are px, nx, py, ny, pz and nz with the .jpg extension.

Serve the same modules as for the daylight bake. Open `sky.html#castle` and save the prefiltered map as `Examples/Gallery/Sources/Gallery/Assets/Castle.png`. The exporter renders the original 512-pixel cube faces as the scene background. PMREMGenerator filters them at 256 pixels per face to match Three's existing atlas size. The exporter stores the high and low bytes of each half-float channel in separate planes. As with the other maps, different WebGL drivers can give slightly different values.
