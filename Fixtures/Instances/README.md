# Dynamic instancing

Run the gallery with `ISO_THREE_DEMO=instances`. The default grid has 10,000 boxes. Set `ISO_THREE_COUNT=1000` for the smaller case. Each box has a moving transform and a color in the same 80-byte record. A single indexed draw reads the array.

## Compare WebGPU renderers

Follow the [gallery benchmark setup](../Attractors/README.md#measure-steady-state-webgpu-performance) to prepare an optimized local gallery, Node and Playwright. Run from the repository root.

```sh
ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" instances 180 60
PROFILE=1 node "$bench/GalleryBench.mjs" "$url" instances 100 30
CHECK_IMAGE=1 JS_FIRST=1 node "$bench/GalleryBench.mjs" "$url" instances 24 210
```

The [reference](../../Tools/GalleryInstances.mjs) reproduces the gallery’s grid with three.js r188 WebGPU. Both sides update every transform and color on every frame. The same seed drives the initial colors and movement. Both cameras and the palette advance by 1/60 second per submitted frame, independent of refresh rate. A 210-frame warmup puts the image comparison inside the first palette transition. The scripts recognize a completed grid by its indexed draw of 36 indices and 10,000 instances. The reference adds one draw for display conversion.

## Swift-only measurements

For the browser bench, prefix the README's WebCapture command with `THREE_BENCHMARK=1`. The benchmark measures scene updates through command submission, excluding time waiting for the GPU. It skips the first 10 submitted frames and reports the median and nearest-rank p95 of the next 60. For Apple offscreen measurements, run the Mac gallery with `ISO_THREE_CAPTURE` set to a writable directory and `ISO_THREE_BENCHMARK=1`. The app writes benchmark.txt there and reports GPU timings when the command buffer supplies them.

Early measurements on a Nimbus local/ci:20 container with five CPUs and 18 GB, headless Chrome 157, SwiftShader WebGPU, 512 × 512, Swift 6.4.2, Bazel fastbuild and Isomer 0.78.1 follow. These are development measurements, sensitive to shared machine load. GPU timestamps were unavailable. The Wasm module was 40,481,139 bytes, 12,388,587 bytes compressed with gzip -6.

| Instances | CPU median | CPU p95 | Draws | Static uploads | Transient bytes | New Metal buffers after warmup |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 6.23 ms | 17.63 ms | 1 | 0 | 80,256 | 0 |
| 10,000 | 52.97 ms | 76.27 ms | 1 | 0 | 800,256 | 0 |

Transient bytes count the aligned uniform reservation and instance records. Static uploads count new geometry and texture bytes requested by Three. The counters exclude driver copies, runtime transport, CPU arrays and the host's drawable.

## Apple Metal development run

At commit `84ab6014aafc28c0ece0a629d6fb41e1005657fd`, the same scene ran in a Nimbus macOS 27 VM on the Apple Paravirtual device. Xcode 27.2, Swift 6.4.2, Debug (-Onone), RGBA8 512 × 512. The benchmark waited for completion between submissions and read Metal command-buffer GPU timestamps. These timings include unoptimized scene updates. They are unsuitable for estimating Release frame rates.

| Instances | CPU median | CPU p95 | GPU median | GPU p95 | Draws | Transient bytes |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 4.40 ms | 4.72 ms | 1.00 ms | 1.17 ms | 1 | 80,256 |
| 10,000 | 38.52 ms | 41.07 ms | 1.23 ms | 1.37 ms | 1 | 800,256 |

Both sizes reported zero new Metal buffers and zero static uploads after warmup. A subsequent change added 256 bytes per draw for environment lighting.
