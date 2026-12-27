# HDR environments

Open **HDR environments** or use `?ISO_THREE_DEMO=environment`. This [Swift example](../../Examples/Gallery/Sources/Gallery/EnvironmentDemo.swift) adapts [webgl_materials_envmaps_hdr](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_materials_envmaps_hdr.html) with the same torus knot, Venice panorama and ACES filmic tone mapping.

Tap the environment name to cycle through Venice, Studio, Daylight and Test room. Drag to orbit or pinch to zoom. Pause the knot and open the sliders to compare the same pose under different lighting.

- Increasing roughness broadens the reflections.
- Lowering metalness lets diffuse illumination show through.
- Exposure scales the linear lighting before tone mapping.

The gallery uses [prefiltered environments](../../Compatibility/Reference/README.md) to share the lighting data across native Metal and the browser. See the [asset credits](../../Examples/Gallery/Sources/Gallery/Assets/Credits.md#hdr-environments) for licensing and provenance.

## Measure steady-state performance

Use the [gallery benchmark setup](../Attractors/README.md#measure-steady-state-webgpu-performance) from the repository root. Serve an optimized build.

```sh
ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" environment 180 60
PROFILE=1 node "$bench/GalleryBench.mjs" "$url" environment 100 30
```

The [reference scene](../../Tools/GalleryEnvironment.mjs) uses the pinned three.js WebGPU renderer and verifies the downloaded panorama against its recorded SHA-256 digest. Both engines draw the same 6,000-triangle knot and background at 800 × 600. The camera is fixed, metalness is 1, roughness is 0.1 and rotation advances 0.005 radians per submitted frame. Panorama preparation, asset loading and warmup finish before timing begins.
