# Flower scatter

Choose **Flower scatter** or open `?ISO_THREE_DEMO=scatter`. The [shared Swift scene](../../Examples/Gallery/Sources/Gallery/ScatterDemo.swift) ports [webgl_instancing_scatter](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_instancing_scatter.html) with [Kenney’s CC0 flower](../../ThirdParty/Flower.md).

Drag to orbit and pinch to zoom. The slider changes the number of flowers drawn without reallocating the two meshes. The displayed count rounds the slider value to the nearest whole flower. Set `ISO_THREE_COUNT` at launch for any initial count from 0 through 2000.

- **Uniform** chooses triangles in proportion to area. Tap it to weight each area by the sum of the three corners’ U coordinates.
- **Shuffle** generates a fresh set of sample points and ages. Each flower faces the interpolated surface normal.
- **Pause** holds the pose while you move the camera. The scene starts paused with Reduce Motion enabled.

Each frame draws the torus knot once and uses a pair of instanced draws for the stems and blossoms. With zero flowers only the knot remains. The scene shares the upstream growth and respawn rule at 60 steps per second. For a reproducible capture at step 180, use `?ISO_THREE_DEMO=scatter&ISO_THREE_POSTER=1&ISO_THREE_TIME=3`. Static seeks are limited to the first minute because reproducing a pose requires replaying earlier steps.

## Compare WebGPU performance

Follow the [benchmark setup](../Attractors/README.md#measure-steady-state-webgpu-performance) and serve an optimized gallery. Run from the repository root.

```sh
ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" scatter 180 60
PROFILE=1 node "$bench/GalleryBench.mjs" "$url" scatter 100 30
```

The reference uses the pinned example’s sampler, growth loop and model with the three.js WebGPU renderer. Both engines use a seed of 2026, 2,000 flowers, a fixed 1/60 second step and 4× multisampling on an 800 × 600 target. The harness requires the knot and both complete sets of instances before counting a submission. The three.js renderer uses an extra draw for display conversion. Asset loading and initial sampling finish before warmup.
