# Multiple animations

Open the gallery's **Multiple animations** entry or use `?ISO_THREE_DEMO=fox`. The [shared Swift scene](../../Examples/Gallery/Sources/Gallery/FoxDemo.swift) adapts the [three.js multiple animations example](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_animation_multiple.html) with the [Khronos Fox](../../ThirdParty/Fox.md). Picking **All** runs Survey, Walk and Run on separate skeletons. Pick one clip to share its deformed geometry across three draws. Drag to orbit, pinch to zoom, or pause to inspect the current poses.

## Directional shadows

The foxes cast and receive shadows. The floor only receives them. To try this in another scene, set `castShadow` on a directional light and the opaque meshes, and `receiveShadow` on meshes with Lambert materials. Fit the light’s orthographic camera to the casters, including any that move outside the viewer’s frustum.

- Enable one shadow-casting light per scene. A second active light with shadows enabled throws `SceneError.invalidShadow`. Account for this new case if you switch exhaustively on `SceneError`.
- Three.js supports non-opaque casters. Here a masked or blended mesh with `castShadow` enabled throws `RenderError.unsupported` if the shadow pass includes it.
- Double-sided Lambert materials now flip the back-face normal for lighting. This affects existing scenes even when shadows are off.

## Comparing the same scene

Follow the [benchmark setup](../Attractors/README.md#measure-steady-state-webgpu-performance) from the repository root. Use an optimized build for performance measurements.

```sh
ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" fox 180 60
PROFILE=1 node "$bench/GalleryBench.mjs" "$url" fox 100 30
PROFILE=1 SHADOWS=0 node "$bench/GalleryBench.mjs" "$url" fox 100 30
```

The [JavaScript reference](../../Tools/GalleryFox.mjs) builds the same 800×600 scene with the pinned three.js WebGPU renderer, GLTFLoader, SkeletonUtils and AnimationMixer. Both sides sample the independent clips at 60 poses per second of simulated time. Each submission advances one pose. Neither the CPU nor GPU timing includes model loading. The Swift renderer deforms the vertices on the CPU. The JavaScript renderer skins on the GPU. Both use a 1024² directional shadow map with different PCF kernels. Swift uses four linearly filtered comparisons. Set `SHADOWS=0` to omit this pass on both sides.

With shadows on, expect three depth draws, three opaque fox draws and one floor draw. The three.js renderer submits an additional display conversion. With shadows off, expect four draws in Swift and five in three.js. Set `CAPTURE=/tmp/fox` for screenshots after the final measured submission.

The profiling counters `measuredBuffersCreated`, `measuredBufferBytesCreated` and `measuredQueueWriteBytes` cover the measured submissions only. Divide by the sample count for per-submission values. The first two record new WebGPU buffer objects and requested capacity. The third counts explicit `queue.writeBuffer` data, including writes to reused buffers. It excludes mapped initialization, texture uploads and GPU copies. These are traffic indicators and do not measure physical GPU residency.
