# Littlest Tokyo

[Model and license](../../ThirdParty/LittlestTokyo.md) · [Swift scene](../../Examples/Gallery/Sources/Gallery/ModelDemo.swift) · [Reference preparation](../../Compatibility/Reference/README.md)

The gallery imports 214 nodes, 71 primitives, one skin and the ten-second “Take 001” clip. The 96 channels animate translation, rotation and scale. Eight primitives use CPU skinning, covering 817 vertices. The gallery samples the static, filtered daylight environment and a separate sky atlas with ACES filmic tone mapping. The Apple and WebGPU builds use the same Swift scene and MSL. Draco decompression and sky generation happen before packaging.

## Image checks

The test camera and the two 512 × 512 single-sample capture times are in [scene.json](scene.json). The original Three.js r188 page runs with the prepared GLB. The same code renders both reference sets. Chrome 157 with SwiftShader WebGL supplied the browser references. WKWebView on macOS 27.0.1 (26A434), Safari 27.0.1 and the Apple Paravirtual device supplied [the Apple references](WebKit). Two independent WebKit runs produced identical PNGs. Near-coplanar markings on the lower and right edges of the road differ between the two upstream rasterizers. Recheck upstream output before considering any change to tolerances after a runtime update.

| Output | Pixels over 3/255 at 0 s and 1 s | Pixels over 32/255 | Largest mean channel error in byte values | Center RGB | Moving pixels |
| --- | ---: | ---: | ---: | --- | ---: |
| Apple Metal, Mac and iPhone Simulator | 6,300 / 6,215 | 73 / 73 | 0.559 | 53, 61, 75 | 4,115 |
| Isomer WebGPU, Chrome SwiftShader | 1,427 / 1,428 | 62 / 62 | 0.161 | 54, 61, 75 | 4,114 |

For this scene the measured limits are 2.5% beyond 3/255 on Apple and 0.60% in the browser. Neither can exceed 0.03% beyond 32/255. The maximum mean absolute channel errors are 0.59 and 0.19 respectively. Each check requires the stated center exactly and at least 3,900 changing pixels above 32/255 in the 60 × 105 tram region at (450, 265). The Mac and simulator frames were byte-identical. The simpler cube retains its independent 0.5% limit against the common baseline.

## Release measurements

Measured on the exact source tree of `bdab6edce8850c349ebf683e3a4404ecd9fb809b`. Xcode 27.2, Swift 6.4.2, Release (-O), single-sample RGBA8 at 512 × 512, 10 warmup and 60 measured submissions with completion between frames. Timings below are median / p95 in milliseconds. CPU measures update through submission. GPU uses command-buffer timestamps. Simulator timing does not estimate phone hardware performance.

| Device | Workload | CPU | GPU | Draws |
| --- | --- | ---: | ---: | ---: |
| macOS 27.0.1, Apple Paravirtual | Tokyo | 0.970 / 1.220 | 1.463 / 2.236 | 72 |
| | 1,000 instances | 0.151 / 0.197 | 0.555 / 1.006 | 1 |
| | 10,000 instances | 0.764 / 0.850 | 0.705 / 1.370 | 1 |
| iPhone Duo, iOS 27.2 Simulator | Tokyo | 2.042 / 2.492 | 0.070 / 0.120 | 72 |
| | 1,000 instances | 0.144 / 0.207 | 0.029 / 0.048 | 1 |
| | 10,000 instances | 0.722 / 0.969 | 0.036 / 0.054 | 1 |

A separate refresh of the current skin pose took 0.069 / 0.086 ms on Mac and 0.062 / 0.071 ms in the simulator, about 7% and 3% of median CPU time. Tokyo uploaded 41,776 bytes of changed mesh data per frame and used 36,864 transient bytes. Instance batches uploaded no static data and used 80,512 or 800,512 transient bytes. No new transient buffers were required after warmup. These counts exclude driver and host allocations.

Launch request through first GPU completion took 0.942 s on Mac and 2.404 s on the simulator in one run. Physical footprints at that point were 457,346,112 and 142,940,800 bytes. The difference includes runtime and device costs and needs further profiling.

The optimized browser build on Linux arm64, five CPUs and 18 GB, Chrome 157 with SwiftShader, Isomer 0.78.1 and Bazel opt used 21,046,819 Wasm bytes (6,248,948 gzip -6). In the same instance workload, CPU time was 0.475 / 1.725 ms at 1,000 and 2.180 / 6.900 ms at 10,000. GPU timestamps were unavailable. These figures measure submission time on a shared VM.

To reproduce, run `THREE_BENCHMARK=1 swift Tools/NativeProof.swift` in a fresh checkout on a disposable Mac with Xcode, a logged-in desktop and an iPhone simulator. It launches the two apps and writes captures under .ci/captures. In the Linux CI image, run `swift Tools/WebCapture.swift --native .ci/captures` for image comparisons. See the [instancing benchmark](../Instances/README.md) for the browser command.
