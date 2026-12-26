# Dynamic instancing

Run the gallery with `ISO_THREE_DEMO=instances`. The default grid has 10,000 boxes. Set `ISO_THREE_COUNT=1000` for the smaller case. Each box has a moving transform and a color in the same 80-byte record. A single indexed draw reads the array.

For the browser bench, prefix the README's WebCapture command with `THREE_BENCHMARK=1`. The benchmark measures scene updates through command submission, excluding time waiting for the GPU. It skips the first 10 submitted frames and reports the median and nearest-rank p95 of the next 60. For Apple offscreen measurements, run the Mac gallery with `ISO_THREE_CAPTURE` set to a writable directory and `ISO_THREE_BENCHMARK=1`. The app writes benchmark.txt there and reports GPU timings when the command buffer supplies them.

Early measurements on a Nimbus local/ci:20 container with five CPUs and 18 GB, headless Chrome 157, SwiftShader WebGPU, 512 × 512, Swift 6.4.2, Bazel fastbuild and Isomer 0.78.1 follow. These are development measurements, sensitive to shared machine load. GPU timestamps were unavailable. The Wasm module was 40,481,139 bytes, 12,388,587 bytes compressed with gzip -6.

| Instances | CPU median | CPU p95 | Draws | Static uploads | Transient bytes | New Metal buffers after warmup |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 6.23 ms | 17.63 ms | 1 | 0 | 80,256 | 0 |
| 10,000 | 52.97 ms | 76.27 ms | 1 | 0 | 800,256 | 0 |

Transient bytes count the aligned uniform reservation and instance records. Static uploads count new geometry and texture bytes requested by Three. The counters exclude driver copies, runtime transport, CPU arrays and the host's drawable.
