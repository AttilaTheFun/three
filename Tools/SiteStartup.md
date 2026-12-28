# Measuring the Three homepage

Use the exact packaged site, including the split modules, published paths and
poster. The release ZIP contains this tree at its root. An optimized Gallery
build alone does not contain it.

## Baseline by file

The published [0.3.1 ZIP](https://github.com/AttilaTheFun/three/releases/tag/v0.3.1)
has SHA-256 `b79b5ef0872e3d76365e1eb1798493955fe1a81a3b1669e9013ef390a48af81d`.
These are response body bytes from separate GETs with `Accept-Encoding: gzip`
on GitHub Pages. Use the exact version queries in the HTML. PNGs were served
as-is. Each file is counted once.

| File | Body bytes |
| --- | ---: |
| HTML | 7,401 |
| Icon | 55,620 |
| Tokyo poster | 792,401 |
| 18 JS module preloads combined | 197,289 |
| app.wasm | 2,052,163 |
| app.1.wasm | 279,910 |
| app.2.wasm | 2,564,697 |
| app.3.wasm | 883,248 |
| Tokyo.glb | 4,800,572 |
| Daylight.png | 923,262 |
| Subtotal | 12,556,563 |

The subtotal excludes HTTP headers, dynamic imports and duplicate requests.
It is a file inventory. The browser trace below establishes which requests
actually ran, their overlap, cache reuse and when the site was usable.

## Capture

On an otherwise idle Linux CI container, serve the two complete trees under
separate paths on the same loopback server. Use the same server settings for
both. Check that HTML, JS, GLB and Wasm are gzip encoded, Wasm has the
`application/wasm` MIME type and every cacheable file has a 600 second
lifetime. Isomer's development server sends `no-store`, which defeats warm
cache measurements. Record the two commits and ZIP hashes alongside the
traces. From the checkout root run

```sh
ROUNDS=4 swift Tools/WebCapture.swift --startup /tmp/site \
    http://127.0.0.1:8081/released/ http://127.0.0.1:8081/candidate/
```

One URL is enough for a baseline. Each round alternates the order of builds.
Each build gets a fresh Chrome process and profile, then a second navigation
through a blank page in that same session. Files are named
`PREFIX-round-build-cold.json` and `PREFIX-round-build-warm.json` (zero-based
command-line indices). Keep all runs, including slow ones. Compare per-build
medians and the individual paired differences, stratified by cache state.
Measure server and machine usage before and after. Do not draw speed
conclusions during competing CI work.

ChromeDriver uses the same SwiftShader configuration as the web checks,
1440 × 1000 CSS pixels, DPR 1, 40 ms latency and 10 Mbit/s each way. This
exercises downloads, CPU work and scheduling. The geolocation permission
starts at `prompt`. Measure hardware GPU time on devices separately.
Nothing in the probe ships in the page.

## Interpret the trace

Times are milliseconds since navigation start. Keep these milestones distinct.

- `paints` comes from Paint Timing. `marks.prebuilt` and `marks.live` sample
  the prebuilt and live heading on animation frames. A fast load can skip
  the first sample. Compare `before` and `after`, plus `poster` and `scene`,
  in CSS pixels. Each rectangle contains x, y, width and height. Each
  `contentPaints` row records a largest contentful paint candidate's start
  time, area, image URL and element tag. Observation ends at first input.
- `marks.posterReady` samples the first animation callback with a loaded,
  laid-out Tokyo image. It may be absent when the scene wins the race.
  `marks.posterPaint` comes only from a Tokyo largest contentful paint
  candidate with a browser-reported render time. A missing entry leaves
  the actual paint time unknown. Use the poster's `resources` entry for
  download completion. Keep these three measurements separate.
- `resources` includes the document. Each entry includes start, first byte,
  response end, HTTP status and size fields. `transferred` uses browser
  transferSize, which estimates headers and can be zero on cache hits.
  Encoded body sizes for cache hits are not new downloads.
  `partURLs` resolves each entry beside the initial `app/app.wasm` preload
  with its exact version query, including any deployment subdirectory.
  `wasmTransferred` sums all completed, nonempty responses for the declared
  modules, including duplicates. `wasmReused` lists the distinct module paths
  with zero transfer size. The driver requires at least one compressed
  Wasm response on a cold visit and one cache hit on a warm visit. Inspect
  partial misses and any `failedRequests`, including cancellations, separately.
- `wasm` records compile and instantiate spans including synchronous child
  module joins. Streaming overlaps download. `sync` records each blocking
  XHR's URL, send start, send end and caller stack. The interval excludes
  stack formatting, byte conversion and subsequent compilation. Keep the
  exact Wasm files for any run that reached a synchronous call site.
  `wasmCapacity` measures linear memory capacity in bytes, not resident memory.
- `marks.sceneSubmit` is the first indexed submission with a connected canvas.
  `queueDone` is a completion notification for work submitted through that
  point. `nextAnimationFrame` is the next animation callback. None measures
  actual screen presentation or GPU execution duration.
- `controls` marks the visible Pause button. The driver presses it after the
  first queue completion. `pauseLatency` measures trusted pointer-down to the
  first animation callback observing Play. This includes mouse-up dispatch.
  It is separate from the time spent waiting to discover the button.
- `shifts` records individual layout changes with the recent-input flag.
  `longTasks` records start and duration. `settled` is the last observed
  response, Wasm operation, long task, largest contentful paint candidate,
  non-input layout shift, controls or queue
  completion, whichever comes last. The harness waits for all declared
  Wasm parts to download and instantiate, the input response and one more
  quiet second. ChromeDriver also checks the network log for outstanding
  HTTP requests before accepting a trace. `observedUntil` gives the cutoff. Inspect late long
  tasks and the waterfall as well. A future lazy loader that intentionally
  leaves parts unloaded needs a separate navigation test for those parts.

## Safari release check

Before publishing each release, run this manually on the packaged web ZIP
in a disposable Mac VM with Safari automation enabled. CI runs the Chromium
touch checks and verifies the static import. Chromium alone cannot detect
WebKit resolving an inline dynamic import against a nested page URL.

Serve the unzipped site under a path like the published one. In a separate
terminal run `safaridriver -p 4444`. With an iPhone simulator booted, run
the following from the repository root, setting `WEB_ZIP` to the ZIP path
and `UDID` to the simulator identifier.

```bash
set -eu
root=$(mktemp -d)
unzip -q "$WEB_ZIP" -d "$root/three"
python3 -m http.server 8181 --bind 127.0.0.1 --directory "$root" >"$root/http.log" 2>&1 &
server=$!
driver=http://127.0.0.1:4444/session
cleanup() {
    if [ -n "${session:-}" ]; then curl -s -X DELETE "$driver/$session" >/dev/null || true; fi
    kill "$server" || true
}
session=
trap cleanup EXIT
session=$(curl -fsS -H 'Content-Type: application/json' \
    -d '{"capabilities":{"alwaysMatch":{"browserName":"Safari","platformName":"iOS","safari:useSimulator":true,"safari:deviceUDID":"'"$UDID"'"}}}' \
    "$driver" | python3 -c 'import json,sys; print(json.load(sys.stdin)["value"]["sessionId"])')
swift Tools/WebCapture.swift --safari "$session" http://127.0.0.1:8181/three/
if grep ' 404 ' "$root/http.log"; then exit 1; fi
```

Expect four live pages and no failed requests. Stop safaridriver when done.
On the Duo, also open Documentation in Safari, select Instancing in Open Wide,
rotate to Open Tall and use Browse to select AnimationMixer. Check a guide
and an example on a slow connection before the runtime starts.
