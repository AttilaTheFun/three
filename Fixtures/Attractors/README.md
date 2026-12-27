# Attractor particles

Open the gallery with `?ISO_THREE_DEMO=attractors` or use the same environment variable on Apple. Drag to orbit, pinch to zoom, adjust spin with − and +, pause or reset. `ISO_THREE_COUNT` accepts 1 through 262144. The default is 262144.

Select **Spin** to expand the particle settings. The attractor and particle masses are powers of ten. The speed cap can stop movement and damping removes a fraction of velocity on each step. Volume controls the side length of the wrapping box, limited to at least 0.1 to keep wrapping defined. Size is in thousandths of one scene unit. Reset restores the fixed seed and original parameters without resuming a paused simulation.

The [Swift demo](../../Examples/Gallery/Sources/Gallery/AttractorsDemo.swift) uses Three's perspective camera and render target. Gallery owns the Metal pipelines. Two private buffers hold position with mass and velocity, 8 MiB total at full count. A kernel initializes them from fixed offsets using the [three.js hash](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/src/nodes/math/Hash.js). A second kernel applies gravity and spin from three attractors, caps speed, damps velocity and wraps positions. Each submitted simulation step advances 1/60 second, as in the [pinned TSL example](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgpu_tsl_compute_attractors_particles.html). Playback speed therefore depends on submission rate.

One indexed draw reads the buffers directly. Each instance covers up to 1024 camera-facing quads. Set `ISO_THREE_BATCH=1` to measure a single quad per instance. Both modes use identical kernels. Both engines add the particles in a linear, single-sample RGBA16F texture, then draw a full-screen triangle to convert the result to sRGB. This preserves the brightness of overlapping particles. The gallery leaves out the inspector, helper rings, individual attractor transforms and color pickers.

## Measure steady-state WebGPU performance

From the repo root, serve the local build with `bazel run //Examples/Gallery:web`. Use the printed address in place of the URL below. For an optimized build add `-c opt` to the Bazel command. The harness uses Node 22, curl, Playwright and Chromium. To keep npm files outside the checkout, install Playwright in a parent directory or copy the scripts into a temporary npm project and run it from the repo root.

```sh
bench=$(mktemp -d)
npm install --prefix "$bench" playwright@1.66.1
"$bench/node_modules/.bin/playwright" install chromium
cp Tools/Gallery*.mjs "$bench/"
url=http://127.0.0.1:8080/
node "$bench/GalleryBench.mjs" "$url" 8192 60 15
node "$bench/GalleryBench.mjs" "$url" terrain 60 15
node "$bench/GalleryBench.mjs" "$url" fox 60 15
```

Each run loads the example and modules at the commit in [upstream.json](../../Compatibility/upstream.json) from GitHub. Only local gallery files and the pinned reference run in Chromium. Both use WebGPU, 800 × 600 at DPR 1, no MSAA, a fixed camera and no UI. The terrain comparison uses the WebGPU renderer with the original plane and noise, a fixed noise slice and no canvas enlargement. It measures drawing the stationary view, excluding per-input picking. The particle comparison runs the original TSL kernels with the same seeds and count as Swift.

Arguments after the URL select particle count, terrain or fox, measured intervals and warmup submissions. The script records the submission after both the indexed draw and canvas texture acquisition. This includes the separate display pass in three.js. It checks the number of compute dispatches between measured draws and waits for the last submission to complete. It excludes loading, shader compilation during startup and warmup. The first and last timestamps define throughput, and percentiles use nearest rank. These are **submission intervals** including browser pacing and backpressure. They do not measure GPU execution time or guarantee presentation. Refresh rate can cap throughput.

- Set `JS_FIRST=1` to reverse run order. Repeat on an idle machine and record browser, adapter, build mode and viewport.
- Set `ENGINE=Swift`, `ENGINE=Swift-unpacked` (particles only) or `ENGINE=three.js` for an individual run. `CAPTURE=/tmp/check` saves an image per engine after the same number of steps.
- Set `SWIFTSHADER=1` to explicitly use software WebGPU, or `CHROME` to choose an installed Chromium executable. Check the active adapter on hardware. Full-count unbatched runs can exhaust the three-minute measurement timeout on software.
- Set `ROUNDS=4` for four runs per implementation, reversing the engine order each round. Keep background work, thermal state, browser version and build flags consistent.
- Set `CADENCE=1` on desktop or when creating the offline phone folder to record 60 idle animation intervals immediately before each run, after 10 warmup callbacks. The report counts submission intervals longer than 1.5 times that run's median idle period and lists the measured rates. Keep the page in the foreground. Inspect all runs for rate changes before comparing engines. The browser may pace callbacks below the display refresh rate. A long submission interval alone cannot establish a missed presentation.
- Set `PROFILE=1` in a separate run to collect timing and allocation diagnostics. The hooks can affect throughput. A missing measurement is `null`.

Each JSON line includes raw intervals and the count over 25 ms. `drawCalls` lists the distinct per-frame counts of direct and indexed draws, including output passes. `cpuCallback` measures elapsed wall time from entry into the submitting animation callback through the matching GPU queue submission. This includes browser work and any blocking during the callback. It excludes other callbacks, browser presentation and time spent waiting for the next frame.

On adapters offering timestamp queries, `gpuPasses` sums the compute and render pass durations for each frame. One readback occurs after the measured work. This excludes copies, gaps between passes, and presentation. Browsers may reduce timer precision. `memory` reports requested WebGPU buffer bytes less explicit destroys, the peak of that counter, WebAssembly linear memory size and the browser’s approximate JS heap reading. These numbers overlap and must not be added. They exclude textures and driver overhead. Garbage collection can reclaim buffers without an explicit destroy, and Chrome may round heap readings substantially.

### Summarize repeated runs

Keep one gallery build, device and workload per file. Record the Swift revision and build flags alongside it. The `commit` field identifies the upstream reference. Use the same runner for the unprofiled and profiled files.

For desktop runs, set `GALLERY_BUILD` to a label identifying the actual served build, including any runtime changes. The offline phone runner automatically fingerprints the gallery files with SHA-256 before adding the probes. Both store this identifier as `galleryBuild` on every record, including the paired three.js runs. The report rejects mismatched identifiers. Desktop results without a label can still be pooled, so verify their provenance manually.

```sh
export GALLERY_BUILD="$(git rev-parse HEAD)-opt"  # When serving this clean checkout's optimized build
CADENCE=1 ROUNDS=4 node "$bench/GalleryBench.mjs" "$url" 8192 180 60 > pacing.jsonl
ROUNDS=4 PROFILE=1 node "$bench/GalleryBench.mjs" "$url" 8192 96 36 > costs.jsonl
node Tools/GalleryReport.mjs pacing.jsonl costs.jsonl
```

The report also accepts the phone runner’s downloaded JSON lines. Each file produces a separate Markdown table. Times show median / p95 in milliseconds from pooled raw samples. Submissions per second divide total intervals by total elapsed time. Memory columns show peak observed WebGPU buffer and Wasm bytes. A dash denotes an unavailable or inapplicable measurement.

For older files the report uses the original 25 ms threshold. Set `REFRESH_HZ` on the report command to override the threshold with 1.5 periods at an independently measured browser rate. The raw intervals remain unchanged.

If the browser's refresh cadence is known and steady, use `REFRESH_HZ=120 node Tools/GalleryReport.mjs pacing.jsonl` to count submission gaps longer than 1.5 periods (12.5 ms at 120 Hz, 25 ms at 60 Hz). Check an unloaded animation loop on the same device with the same browser and power settings first. A 120 Hz panel can run the page at 60 Hz. A long gap is a signal to inspect a presentation trace, which can show what actually reached the screen.

Check the canvas format and particle batch size for each engine. Device, workload or profiling changes within one file cause an error. The report also rejects image comparisons, missing timing samples and mismatched per-frame Marching Cubes triangle counts. Run its unit tests with `node --test Tools/GalleryReport.test.mjs`.

### Check the same rendered frame

Run a short image check before timing. This example uses three.js as the first run and compares the final 800 × 600 canvas after 18 frames.

```sh
CHECK_IMAGE=1 JS_FIRST=1 CAPTURE=/tmp/particles node "$bench/GalleryBench.mjs" "$url" 8192 12 6
```

The first image is the reference for every later run in that invocation, including repeated rounds. Each JSON record adds an `image` field with the reference engine, mean absolute RGB error on a 0–255 scale, maximum channel error, number of changed pixels and counts above 3, 10 and 32 levels in any channel. `nonblack` counts pixels with any color channel above 10. Examine the images as well as the numbers. A blank canvas or a missing draw can make a benchmark look fast. Small outline and subpixel differences are common between renderers.

The copy happens after the last recorded submission. Run with `CHECK_IMAGE` unset for performance measurements. With `BUNDLE`, use the same flag to add PNG download links and comparison data to the offline page. The offline page does not send images to the server.

### Run on a phone

Build the optimized gallery and export a fresh, self-contained test folder. This mode needs only Node 22 and curl on the build machine.

```sh
bazel build -c opt //Examples/Gallery:web
ROUNDS=2 BUNDLE=/tmp/gallery-test node Tools/GalleryBench.mjs \
  bazel-bin/Examples/Gallery/web_site 262144 180 60
```

Serve the folder on a secure origin or the phone’s own localhost. Keep the page in the foreground. Each run uses a fresh 800 × 600 iframe at device scale 1. The outer page records the device’s native scale. Tap **Save results** to download the JSON lines. The test uses only local resources once bundled. Allow time for the phone to cool before repeating a session.

## Nimbus cache

The main, PR and release workflows already import `nimbus job bazel-config --no-apple-on-linux` through the ignored `.bazelrc.user`. They request cache write access through the job. On a Nimbus Linux container lease, enable its cache at creation (the default). Bazel reads the lease's home configuration and uses read-only cache access. Keep the same dependency pins, platform and build options. Avoid disabling the home rc or copying credentials into the checkout.

To check actual hits on a fresh lease, use an empty output base and inspect the action log locally. Keep the log private as it can include environment data. This check only prints the runner, cache status, mnemonic and label for the relevant actions.

```sh
work=$(mktemp -d)
bazel --output_base="$work/out" build --jobs=4 \
  --execution_log_json_file="$work/actions.json" //Examples/Gallery:web
awk '/^  "(cacheHit|targetLabel|runner|mnemonic)"/ {s=s $0}
     /^}/ {if (s~/SwiftCompile/ && s~/SwiftSyntax.rspm.__impl"|Gallery:Gallery"|SwiftUICore.rspm.__impl"/) print s; s=""}' "$work/actions.json"
bazel --output_base="$work/out" shutdown
```

On a fresh `local/ci:20` lease with four CPUs and 10 GB, the initial build took 79.7 seconds. A second checkout and new Bazel output base on that lease took 39.7 seconds with shared downloads already warm. Both reported 690 remote cache hits. The second action log confirmed `remote cache hit` for the SwiftSyntax and IsomerSwiftUICore compilations and a local worker for the changed Gallery target. These timings include dependency resolution. Use the normal output base for iterative builds.

## Development measurements

One Linux arm64 run with Chromium 161.0.8219.4, SwiftShader, Bazel fastbuild, Swift 6.4.2 and Isomer 0.80.1. Each row covers 60 intervals after 15 warmup submissions. Runs were sequential, with Swift first. These figures reflect software rasterization and shared machine load.

| Scene | Implementation | Submissions/s | Median ms | p95 ms |
| --- | --- | ---: | ---: | ---: |
| 8,192 particles | Swift, 1,024 quads per instance | 60.04 | 16.7 | 18.1 |
| 8,192 particles | Swift, 1 quad per instance | 3.96 | 249.0 | 330.1 |
| 8,192 particles | three.js, 1 quad per instance | 4.08 | 228.1 | 345.4 |
| 262,144 particles | Swift, 1,024 quads per instance | 5.93 | 177.8 | 235.4 |
| Terrain | Swift | 25.60 | 37.3 | 65.0 |
| Terrain | three.js | 24.76 | 39.3 | 59.2 |

Batching accounted for most of the measured particle throughput difference on SwiftShader. With a single quad per instance the two engines were close. Run again on the target GPU before drawing hardware performance conclusions.

At step 75 the 8,192-particle Swift renders with and without batching were pixel-identical. Both Swift and three.js lit 2,605 pixels. Eight pixel locations differed in whether they were lit. Mean absolute red, green and blue differences for the terrain view were 0.131, 0.079 and 0.059 on a 0–255 scale.

A separate short full-count check used four warmup submissions and eight measured intervals, three.js first. The median was 7,087.5 ms for three.js and 105.0 ms for batched Swift. Queueing produced several very short intervals. Prefer the longer runs above for performance comparisons and repeat on hardware.

## Linear blending check

At 800 × 600, compare the 262,144-particle images with four warmup submissions and eight measured intervals. This short run checks pixels at step 12. Use longer runs for performance.

With Chromium 161 and SwiftShader the previous single-pass Swift implementation converted each sprite to sRGB before blending. Its mean absolute RGB difference from the pinned three.js frame was 0.710 on a 0–255 scale. With the linear intermediate texture this fell to 0.009. The number of pixels where any channel differed by more than 10 fell from 11,608 to 34. Both engines now issue two draws. The timing table above predates this extra pass.

## Measure an Apple Metal scene

Launch the optimized macOS or iOS gallery with these environment variables. The capture folder must be writable. Use `Documents` on iOS. The existing `ISO_THREE_BENCHMARK=1` proof suite is unchanged.

```sh
ISO_THREE_DEMO=attractors
ISO_THREE_COUNT=262144
ISO_THREE_BENCHMARK=scene
ISO_THREE_CAPTURE=Documents
```

The app stops the live loop after the first completed frame. It saves two 512 × 512 PNGs, then runs a fresh 800 × 600 RGBA8 offscreen scene through 60 warmup and 180 measured submissions. The file `<demo>-benchmark.json` contains raw samples and nearest-rank summaries. The simulation clock runs at a fixed 60 steps per second of scene time.

| `ISO_THREE_DEMO` | Workload and options |
| --- | --- |
| `attractors` | Set `ISO_THREE_COUNT` from 1 to 262144. Set `ISO_THREE_BATCH=1` for one quad per instance. |
| `terrain` | Draw the terrain and marker. The second PNG shows a new pick. Timing excludes input. |
| `fox` | Play three animation clips. Set `ISO_THREE_SHADOWS=0` to disable the directional shadow map. |
| `environment` | Rotate the torus knot under the default HDR sky. |
| `bloom` | Render every frame, even when the camera is stationary. Only the second PNG toggles the center selection. |
| `scatter` | Set `ISO_THREE_COUNT` from 0 to 2000 to vary the number of flowers. |
| `instances` | Set `ISO_THREE_COUNT=1000` for the smaller field. The default is 10000. |
| `tokyo`, `cube` | Animate Littlest Tokyo or the textured cube. |
| `glb`, `lighting` | Render a static test scene. Its two PNGs should match. |

The runner waits for each GPU completion. Serialized frames/s includes that wait and callback scheduling, so compare it only against the same native runner. The browser pacing series can overlap work. CPU time measures elapsed time through submission. GPU time uses Metal command buffer timestamps and is omitted when unavailable. The Metal allocated byte count is a device allocation snapshot for this app, including the paused live scene. Draw and dispatch counts come from the scene renderer or the particle encoder's fixed one-step simulation and two graphics passes.
