# Marching cubes

Select **Marching cubes** or set `ISO_THREE_DEMO=marching`. The [Swift example](../../Examples/Gallery/Sources/Gallery/MarchingDemo.swift) follows [webgl_marchingcubes at three.js r188](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_marchingcubes.html).

Drag to orbit and pinch to zoom. The settings button opens sliders for speed, blob count, grid resolution and surface threshold. Try pausing, adding both walls, then lowering the threshold to see the surface merge with them. The grid has three dimensions, so doubling its resolution requires eight times as many field samples. Reset restores the initial surface, material and camera.

The default finish matches the shiny red metal in the original. Tap the finish to try silver or Lambert shading. The demo omits the original’s refraction, texture, vertex color and stylized shader presets. Portrait views pull back to keep the outer blobs visible. See the [castle map credits and bake procedure](../../Compatibility/Reference/README.md#swedish-royal-castle).

## Geometry

[MarchingCubes](../../Sources/ThreeCore/MarchingCubes.swift) samples a scalar field over a cubic lattice. An edge shared by two cells contributes a single vertex. Two slices of edge indices suffice for the full volume. Central differences estimate surface normals. A field with no crossing yields no mesh.

```swift
var field = try MarchingCubes(resolution: 48)
field.addBall([0.5, 0.5, 0.5], strength: 1.2, subtract: 12)
field.addPlane(.y, strength: 2, subtract: 12)
if let data = try field.surface(isolation: 80) {
    let mesh = Mesh(geometry: Geometry(data), material: MeshLambertMaterial())
    scene.add(mesh)
}
```

## Steady-state benchmark

Follow the [browser setup](../Attractors/README.md#measure-steady-state-webgpu-performance) and serve an optimized gallery. From the repository root run

```sh
ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" marching 180 60
PROFILE=1 node "$bench/GalleryBench.mjs" "$url" marching 100 30
```

Both sides use WebGPU at 800 × 600 with a fixed camera, ten blobs, the floor enabled, a 48³ grid and the default threshold of 80. The reference loads the pinned MarchingCubes addon, the six licensed JPEG faces and the original field update routine. Three uses a prefiltered 256-pixel-per-face environment. The reference filters the original 512-pixel faces. Conversion and warmup are outside the reported intervals. Each submitted frame includes the CPU field update, geometry extraction, upload and rendering. The field clock advances 1/120 second for each 1/60-second animation step.

The JSON field `trianglesPerFrame` records each measured surface size. Compare the arrays for the two engines before comparing timings. The counts change with the pose. Three.js also issues a display conversion draw.
