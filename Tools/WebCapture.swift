// Run in a disposable CI container against the locally served gallery.
import Foundation

enum CaptureError: Error {
    case process(String), invalidResponse(String), timedOut
}

func run(_ executable: String, _ arguments: [String]) throws -> Data {
    let task = Process(), output = Pipe()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    task.standardOutput = output
    try task.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw CaptureError.process(executable) }
    return data
}

func request(_ path: String, _ body: [String: Any]? = nil, delete: Bool = false) throws -> Any {
    let port = CommandLine.arguments.dropFirst().first == "--safari" ? 4444 : 9515
    var args = ["-s", "--max-time", "60", "http://127.0.0.1:\(port)/" + path]
    if let body {
        let json = try JSONSerialization.data(withJSONObject: body)
        args += ["-H", "Content-Type: application/json", "--data", String(decoding: json, as: UTF8.self)]
    }
    if delete { args += ["-X", "DELETE"] }
    let data = try run("/usr/bin/curl", args)
    let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    guard let value = object?["value"] else { throw CaptureError.invalidResponse(path) }
    if let failure = value as? [String: Any], failure["error"] != nil, let message = failure["message"] as? String {
        throw CaptureError.invalidResponse(message)
    }
    return value
}

struct Fixture: Decodable {
    let captureTimes: [Int]
    let centerRGB: [[UInt8]]
    let nativeCenterRGB: [[UInt8]]?
}

func matches(_ actual: Data, baseline: String) throws -> Bool {
    let expected = try run("/usr/bin/convert", [baseline, "-alpha", "off", "-depth", "8", "rgb:-"])
    guard expected.count == actual.count else { throw CaptureError.invalidResponse("Reference dimensions") }
    let tokyo = baseline.contains("/Tokyo/")
    var beyond = 0, large = 0
    var sums = [0, 0, 0]
    for offset in stride(from: 0, to: actual.count, by: 3) {
        var delta = 0
        for channel in 0..<3 {
            let i = offset + channel
            let difference = abs(Int(expected[i]) - Int(actual[i]))
            sums[channel] += difference
            delta = max(delta, difference)
        }
        if delta > 3 { beyond += 1 }
        if delta > 32 { large += 1 }
    }
    let count = Double(actual.count / 3)
    let means = sums.map { Double($0) / count }
    print("\(baseline) — \(beyond) pixels outside 3/255, \(large) outside 32/255, mean errors \(means)")
    let native = baseline.contains("/WebKit/")
    let fraction = tokyo ? (native ? 0.025 : 0.006) : 0.005
    let meanLimit = native ? 0.59 : 0.19
    let failed = Double(beyond) > count * fraction ||
        (tokyo && (Double(large) > count * 0.0003 || means.contains { $0 > meanLimit }))
    return !failed
}

func compare(_ actual: Data, output: String, baseline: String) throws {
    if try !matches(actual, baseline: baseline) {
        try saveDifference(output: output, baseline: baseline)
        throw CaptureError.invalidResponse("Pixel comparison failed: " + baseline)
    }
}

func saveDifference(output: String, baseline: String) throws {
    _ = try run("/usr/bin/convert", [baseline, output, "-compose", "difference", "-composite", output + ".diff.png"])
    _ = try run("/usr/bin/convert", [baseline, output + ".expected.png"])
}

func checkTram(_ first: String, _ second: String) throws {
    func crop(_ file: String) throws -> Data {
        try run("/usr/bin/convert", [file, "-crop", "60x105+450+265", "+repage", "-alpha", "off", "-depth", "8", "rgb:-"])
    }
    let a = try crop(first), b = try crop(second)
    guard a.count == 60 * 105 * 3, b.count == a.count else { throw CaptureError.invalidResponse("Tram crop size") }
    var changed = 0
    for i in stride(from: 0, to: a.count, by: 3) {
        if (i..<(i+3)).contains(where: { abs(Int(a[$0]) - Int(b[$0])) > 32 }) { changed += 1 }
    }
    print("Tram pixels in motion: \(changed)")
    guard changed >= 3900 else { throw CaptureError.invalidResponse("Tram motion") }
}

// FramePool reuses the most recently retired slot. Even many animation
// callbacks can leave a slot cold. Delay delivery of WebGPU completions
// until all three slots are in use, then check two more full rotations.
func checkPausedBuffers(root: String) throws {
    let result = try request(root + "/execute/async", ["script": """
        const done = arguments[arguments.length - 1];
        const create = GPUDevice.prototype.createBuffer;
        const submit = GPUQueue.prototype.submit;
        const wait = GPUQueue.prototype.onSubmittedWorkDone;
        const slots = 3;
        let batch = Promise.withResolvers();
        let frames = 0, buffers = 0;
        function finish(result) {
            clearTimeout(timer);
            GPUDevice.prototype.createBuffer = create;
            GPUQueue.prototype.submit = submit;
            GPUQueue.prototype.onSubmittedWorkDone = wait;
            batch.resolve();
            done(result);
        }
        const timer = setTimeout(() => finish("stalled after " + frames + " submissions"), 20000);
        GPUDevice.prototype.createBuffer = function(...args) {
            if (frames >= slots) buffers++;
            return create.apply(this, args);
        };
        GPUQueue.prototype.onSubmittedWorkDone = function() {
            const completion = wait.call(this);
            // The last submission in a batch already has both peers in flight.
            if (frames % slots === 0) return completion;
            const gate = batch.promise;
            return completion.then(() => gate);
        };
        GPUQueue.prototype.submit = function(...args) {
            submit.apply(this, args);
            if (++frames % slots !== 0) return;
            if (frames === 3 * slots) return finish(buffers);
            batch.resolve();
            batch = Promise.withResolvers();
        };
        """, "args": []])
    guard let count = result as? Int else {
        throw CaptureError.invalidResponse("Paused Tokyo buffer check: \(result)")
    }
    guard count == 0 else {
        throw CaptureError.invalidResponse("Paused Tokyo created GPU buffers: \(count)")
    }
    print("Paused Tokyo reused its buffers")
}

func interact(root: String, output: String) throws {
    func snapshot(_ name: String, width: Int, height: Int) throws -> Data {
        Thread.sleep(forTimeInterval: 1.5)
        guard let image = try request(root + "/screenshot") as? String,
              let data = Data(base64Encoded: image) else { throw CaptureError.invalidResponse(name) }
        let path = output + "." + name + ".png"
        try data.write(to: URL(fileURLWithPath: path))
        let pixels = try run("/usr/bin/convert", [path, "-alpha", "off", "-depth", "8", "rgb:-"])
        guard pixels.count == width * height * 3 else { throw CaptureError.invalidResponse("Resize") }
        return pixels
    }
    func resize(_ width: Int, _ height: Int) throws {
        _ = try request(root + "/goog/cdp/execute", [
            "cmd": "Emulation.setDeviceMetricsOverride",
            "params": ["width": width, "height": height, "deviceScaleFactor": 1, "mobile": false] as [String: Any],
        ])
    }
    func pointer(_ type: String, _ x: Int, _ y: Int) throws {
        _ = try request(root + "/goog/cdp/execute", [
            "cmd": "Input.dispatchMouseEvent",
            "params": ["type": type, "x": x, "y": y, "button": "left", "buttons": type == "mouseReleased" ? 0 : 1,
                       "clickCount": 1] as [String: Any],
        ])
    }
    let dom = try request(root + "/execute/sync", ["script": "return document.body.innerText", "args": []])
    print("Gallery", dom)
    guard let labels = dom as? String, labels.contains("Glen Fox") else {
        throw CaptureError.invalidResponse("Missing artist credit")
    }
    try pointer("mousePressed", 385, 466)
    try pointer("mouseReleased", 385, 466)
    let a = try snapshot("paused", width: 512, height: 512)
    let b = try snapshot("still", width: 512, height: 512)
    try checkPausedBuffers(root: root)
    try pointer("mousePressed", 140, 240)
    for x in stride(from: 150, through: 300, by: 30) { try pointer("mouseMoved", x, 210) }
    try pointer("mouseReleased", 300, 210)
    let rotated = try snapshot("orbit", width: 512, height: 512)
    try resize(390, 844)
    let portrait = try snapshot("portrait", width: 390, height: 844)
    try resize(960, 540)
    let landscape = try snapshot("landscape", width: 960, height: 540)
    func varied(_ frame: Data) -> Bool {
        let center = frame.count / 2
        return Set(frame[(center - 3000)..<(center + 3000)]).count > 100
    }
    print("Paused", a == b, "rotated", rotated != b, "portrait", varied(portrait), "landscape", varied(landscape))
    guard a == b, rotated != b, varied(portrait), varied(landscape) else {
        throw CaptureError.invalidResponse("Orbit controls or resize")
    }

    // Drive the same application instance through both new render paths.
    // Locate the controls by accessibility label so row order is immaterial.
    func click(_ label: String) throws {
        let script = """
        const element = Array.from(document.querySelectorAll('[aria-label]'))
            .find(e => e.getAttribute('aria-label') === arguments[0]);
        if (!element) return false;
        element.click();
        return true;
        """
        for _ in 0..<50 {
            let clicked = try request(root + "/execute/sync", ["script": script, "args": [label]])
            if clicked as? Bool == true { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw CaptureError.invalidResponse("Missing control " + label)
    }

    try click("Choose example")
    try click("Terrain raycasting")
    let terrain = try snapshot("terrain", width: 960, height: 540)
    let marker = (250..<290).contains { y in
        (460..<500).contains { x in
            let i = (960 * y + x) * 3
            return terrain[i] < 120 && terrain[i + 1] > 190 && terrain[i + 2] > 200
        }
    }
    guard marker, varied(terrain) else { throw CaptureError.invalidResponse("Terrain and hit marker") }

    _ = try request(root + "/goog/cdp/execute", [
        "cmd": "Emulation.setEmulatedMedia",
        "params": ["features": [["name": "prefers-reduced-motion", "value": "reduce"]]],
    ])
    try click("Choose example")
    try click("Attractor particles")
    let seed = try snapshot("particle-seed", width: 960, height: 540)
    let still = try snapshot("particle-still", width: 960, height: 540)
    guard seed == still else { throw CaptureError.invalidResponse("Particles moved with Reduce Motion") }
    try click("Play")
    let first = try snapshot("particles", width: 960, height: 540)
    let second = try snapshot("particles-next", width: 960, height: 540)
    // Exclude both toolbars. The particles occupy a small fraction of the black canvas.
    let region = (960 * 80 * 3)..<(960 * 440 * 3)
    let lit = stride(from: region.lowerBound, to: region.upperBound, by: 3).filter { i in
        first[i] != 0 || first[i + 1] != 0 || first[i + 2] != 0
    }.count
    guard (200..<20000).contains(lit), first[region] != second[region] else {
        throw CaptureError.invalidResponse("Attractor simulation")
    }

    try click("Choose example")
    try click("Multiple animations")
    let poses = try snapshot("fox", width: 960, height: 540)
    let held = try snapshot("fox-paused", width: 960, height: 540)
    guard poses == held else { throw CaptureError.invalidResponse("Fox moved with Reduce Motion") }
    try click("Synchronize Run")
    let sharedPose = try snapshot("fox-run", width: 960, height: 540)
    guard sharedPose[region] != held[region] else {
        throw CaptureError.invalidResponse("Synchronized fox poses")
    }
    try click("Show statistics")
    // Three shadow casters, three foxes and the floor. Wait for a complete
    // statistics interval, independent of how fast the browser draws.
    let script = "return document.body.innerText.includes('7 draws') && document.body.innerText.includes('P95')"
    for _ in 0..<50 {
        if try request(root + "/execute/sync", ["script": script, "args": []]) as? Bool == true {
            try click("Hide statistics")
            return
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw CaptureError.invalidResponse("Fox statistics")
}

// Check what Chrome exposes to assistive technology before and after
// Swift takes over, with the sidebar expanded and in its compact layout.
func checkAccessibility(root: String, url: String) throws {
    typealias Object = [String: Any]
    func command(_ name: String, _ parameters: Object = [:]) throws -> Object {
        try request(root + "/goog/cdp/execute", ["cmd": name, "params": parameters]) as? Object ?? [:]
    }
    func value(_ node: Object, _ key: String) -> String {
        (node[key] as? Object)?["value"] as? String ?? ""
    }
    func property(_ node: Object, _ key: String) -> Any? {
        let record = (node["properties"] as? [Object])?.first { $0["name"] as? String == key }
        return (record?["value"] as? Object)?["value"]
    }
    func verifyTab(_ target: String) throws {
        for _ in 0..<24 {
            for type in ["keyDown", "keyUp"] {
                _ = try command("Input.dispatchKeyEvent", [
                    "type": type, "code": "Tab", "key": "Tab", "windowsVirtualKeyCode": 9,
                ])
            }
            let focused = try request(root + "/execute/sync", ["script": """
                const el = document.activeElement;
                return el.matches('button,[role=button],a[href]') ? el.innerText : '';
                """, "args": []]) as? String
            if focused?.contains(target) == true { return }
        }
        throw CaptureError.invalidResponse("Tab did not reach " + target)
    }

    _ = try command("Accessibility.enable")
    defer {
        _ = try? command("Emulation.setScriptExecutionDisabled", ["value": false])
        _ = try? command("Accessibility.disable")
    }
    for prebuilt in [true, false] {
        _ = try command("Emulation.setScriptExecutionDisabled", ["value": prebuilt])
        let widths = prebuilt ? [320, 390, 700, 886, 887, 1300, 1512] : [1300, 390]
        for width in widths {
            let compact = width < 700
            _ = try command("Emulation.setDeviceMetricsOverride", [
                "width": width, "height": compact ? 844 : 960, "deviceScaleFactor": 1, "mobile": compact,
            ])
            for path in ["", "quick-start/", "documentation/", "examples/"] {
                _ = try request(root + "/url", ["url": url + path])
                let state = "\(path) \(width) \(prebuilt ? "prerendered" : "live")"
                let scene = path.isEmpty || path == "examples/"
                if prebuilt {
                    // An accessible link may still be beyond the edge of the prerendered page.
                    let issue = try request(root + "/execute/sync", ["script": """
                        const visible = [...document.querySelectorAll('div[data-iso-prebuilt]')]
                            .filter(el => el.getBoundingClientRect().width > 0 && el.getBoundingClientRect().height > 0);
                        if (visible.length !== 1) return "Expected one visible layout, found " + visible.length;
                        const root = visible[0];
                        if (innerWidth !== arguments[0]) return "Unexpected viewport";
                        const links = [...root.querySelectorAll('a')].filter(el => el.getBoundingClientRect().width > 0);
                        for (const name of ["Quick Start", "Documentation", "Examples", "GitHub"]) {
                            const tab = links.find(el => el.innerText.trim() === name);
                            if (!tab) return "Missing " + name;
                            const r = tab.getBoundingClientRect();
                            if (r.height <= 0 || r.left < 0 || r.right > innerWidth || r.top < 0 || r.bottom > innerHeight)
                                return name + " outside viewport " + JSON.stringify(r);
                        }
                        return "";
                        """, "args": [width]]) as? String
                    guard issue == "" else {
                        throw CaptureError.invalidResponse((issue ?? "Missing tab measurements") + " at " + state)
                    }
                } else {
                    var loaded = false
                    for _ in 0..<100 {
                        let ready = try request(root + "/execute/sync", ["script": """
                            return !document.querySelector('[data-iso-prebuilt]') && !!document.querySelector('h1')
                                && (!arguments[0] || document.body.innerText.split('\\n').includes('Reset'));
                            """, "args": [scene]])
                        if ready as? Bool == true { loaded = true; break }
                        Thread.sleep(forTimeInterval: 0.2)
                    }
                    guard loaded else { throw CaptureError.invalidResponse("Page did not become live at " + state) }
                }
                let nodes = (try command("Accessibility.getFullAXTree")["nodes"] as? [Object] ?? [])
                    .filter { $0["ignored"] as? Bool != true }
                func names(_ role: String) -> [String] {
                    nodes.filter { value($0, "role") == role }.map { value($0, "name") }
                }
                let headings = nodes.filter { value($0, "role") == "heading" && property($0, "level") as? Int == 1 }
                let links = names("link")
                guard headings.count == 1, !value(headings[0], "name").isEmpty,
                      ["Quick Start", "Documentation", "Examples", "GitHub"].allSatisfy(links.contains)
                else { throw CaptureError.invalidResponse("Navigation and heading at " + state) }
                if path == "quick-start/" || path == "documentation/" {
                    let label = path == "quick-start/" ? "Swift example, textured cube" : "Swift example, Scenes and cameras"
                    let unnamed = nodes.contains {
                        property($0, "focusable") as? Bool == true && value($0, "role") != "RootWebArea"
                            && value($0, "name").isEmpty
                    }
                    guard !unnamed, names("group").contains(label) else {
                        throw CaptureError.invalidResponse("Missing code scroll label at " + state)
                    }
                }
                if !prebuilt {
                    let buttons = names("button")
                    if scene {
                        guard buttons.contains("Reset"), buttons.contains("Play") || buttons.contains("Pause")
                        else { throw CaptureError.invalidResponse("Playback buttons at " + state) }
                    }
                    if path.isEmpty { try verifyTab("Reset") }
                    if path == "documentation/" || path == "examples/" {
                        let target = compact ? "Browse +" : (path == "documentation/" ? "Instancing" : "Textured cube")
                        guard links.contains(where: { $0.contains(target) }) else {
                            throw CaptureError.invalidResponse("Missing sidebar link at " + state)
                        }
                        try verifyTab(target)
                    }
                }
                print("Accessibility passed", state)
            }
        }
    }
}

// The published tree has a Swift site one level above its standalone gallery.
// Visit the actual paths, including direct loads that bypass the home page.
func checkSite(root: String, url: String, output: String) throws {
    func command(_ name: String, _ parameters: [String: Any]) throws {
        _ = try request(root + "/goog/cdp/execute", ["cmd": name, "params": parameters])
    }
    func visit(_ path: String, expecting labels: [String]) throws {
        _ = try request(root + "/url", ["url": url + path])
        try expect(labels, at: path)
        let navigation = try request(root + "/execute/sync", ["script": """
            const links = Array.from(document.links);
            const targets = ["quick-start/", "documentation/", "examples/", "https://github.com/AttilaTheFun/three"];
            return document.querySelectorAll("h1").length === 1 && targets.every(path =>
                links.some(a => a.href === new URL(path, document.baseURI).href &&
                                a.tabIndex >= 0 && a.innerText.trim() && a.getBoundingClientRect().width > 0));
            """, "args": []])
        guard navigation as? Bool == true else {
            throw CaptureError.invalidResponse("Heading or navigation at " + url + path)
        }
    }
    func expect(_ labels: [String], at path: String) throws {
        for _ in 0..<100 {
            Thread.sleep(forTimeInterval: 0.2)
            // The prebuilt DOM has the same labels before the controls work.
            let result = try request(root + "/execute/sync", [
                "script": "return document.querySelector('[data-iso-prebuilt]') ? '' : document.body.innerText",
                "args": [],
            ])
            if let text = result as? String, labels.allSatisfy({ text.contains($0) }) { return }
        }
        throw CaptureError.invalidResponse("Missing website content at " + url + path)
    }
    func screenshot(_ name: String) throws -> Data {
        guard let image = try request(root + "/screenshot") as? String, let data = Data(base64Encoded: image)
        else { throw CaptureError.invalidResponse(name) }
        let file = output + ".site-" + name + ".png"
        try data.write(to: URL(fileURLWithPath: file))
        return try run("/usr/bin/convert", [file, "-alpha", "off", "-depth", "8", "rgb:-"])
    }

    try checkAccessibility(root: root, url: url)
    // Compare the prerendered scene with the first pose at a desktop width.
    // Reduce Motion keeps the live tram at time zero.
    try command("Emulation.setDeviceMetricsOverride", [
        "width": 1280, "height": 960, "deviceScaleFactor": 1, "mobile": false,
    ])
    for scheme in ["light", "dark"] {
        try command("Emulation.setEmulatedMedia", ["features": [
            ["name": "prefers-color-scheme", "value": scheme],
            ["name": "prefers-reduced-motion", "value": "reduce"],
        ]])
        try command("Emulation.setScriptExecutionDisabled", ["value": true])
        _ = try request(root + "/url", ["url": url])
        let still = try screenshot("poster-" + scheme)
        try command("Emulation.setScriptExecutionDisabled", ["value": false])
        try visit("", expecting: ["Play\n", "Reset"])
        let rect = try request(root + "/execute/sync", ["script": """
            const box = [...document.querySelectorAll('canvas')].find(c =>
                c.id !== 'canvas' && c.getBoundingClientRect().width > 600)?.getBoundingClientRect();
            return box ? [box.left, box.top, box.right, box.bottom].map(Math.round) : [];
            """, "args": []])
        let live = try screenshot("initial-" + scheme)
        guard let box = rect as? [Int], box.count == 4, box[0] >= 0, box[1] >= 0,
              box[2] <= 1280, box[3] <= 960, box[2] - box[0] > 600, box[3] - box[1] > 600,
              still.count == 1280 * 960 * 3, live.count == still.count else {
            throw CaptureError.invalidResponse("Initial Tokyo geometry in " + scheme)
        }
        var difference = 0
        for y in box[1]..<box[3] {
            for i in (1280 * y + box[0]) * 3..<(1280 * y + box[2]) * 3 {
                difference += abs(Int(still[i]) - Int(live[i]))
            }
        }
        // The browser downsamples a PNG while the live renderer uses MSAA.
        let mean = Double(difference) / Double((box[2] - box[0]) * (box[3] - box[1]) * 3)
        print("Tokyo poster vs initial frame", scheme, "mean absolute channel difference", mean)
        guard mean < 10 else { throw CaptureError.invalidResponse("Initial Tokyo pose in " + scheme) }
    }
    for (name, width, height) in [("desktop", 1300, 960), ("phone", 390, 844)] {
        try command("Emulation.setDeviceMetricsOverride", [
            "width": width, "height": height, "deviceScaleFactor": 1, "mobile": name == "phone",
        ])
        for scheme in ["light", "dark"] {
            try command("Emulation.setEmulatedMedia", [
                "features": [["name": "prefers-color-scheme", "value": scheme]],
            ])
            let id = name + "-" + scheme
            try visit("", expecting: ["Quick Start", "Documentation", "Examples", "GitHub", "Pause", "Glen Fox"])
            Thread.sleep(forTimeInterval: 0.5)
            // Restrict motion to the visible MetalView. A changing label or a
            // blinking caret elsewhere on the page must not pass a frozen scene.
            let bounds = try request(root + "/execute/sync", ["script": """
                const rect = [...document.querySelectorAll("canvas")]
                    .find(c => c.id !== "canvas" && c.getBoundingClientRect().width > 180)
                    ?.getBoundingClientRect();
                return rect ? [Math.ceil(rect.left), Math.ceil(rect.top),
                               Math.floor(rect.right), Math.floor(rect.bottom)] : [];
                """, "args": []])
            guard let box = bounds as? [Int], box.count == 4 else {
                throw CaptureError.invalidResponse("Missing scene canvas on " + id)
            }
            let left = max(0, box[0]), right = min(width, box[2])
            let top = max(0, box[1]), bottom = min(height, box[3])
            guard right > left, bottom > top else { throw CaptureError.invalidResponse("Offscreen scene on " + id) }
            let first = try screenshot(id)
            // A short sample can miss the tram's motion on a phone layout.
            // Keep the original proof frame and allow one more interval.
            var changed = 0
            for _ in 0..<2 {
                Thread.sleep(forTimeInterval: 1.15)
                let next = try screenshot(id + "-next")
                guard first.count == width * height * 3, next.count == first.count else {
                    throw CaptureError.invalidResponse("Website dimensions " + id)
                }
                changed = 0
                for y in top..<bottom {
                    for x in left..<right {
                        let i = 3 * (y * width + x)
                        if (i..<i + 3).contains(where: { abs(Int(first[$0]) - Int(next[$0])) > 32 }) {
                            changed += 1
                        }
                    }
                }
                if changed > 100 { break }
            }
            guard changed > 100 else { throw CaptureError.invalidResponse("No scene motion on \(id) (\(changed) pixels)") }
            print("Live website", id, changed, "pixels changed")
        }
    }
    // Verify what the DOM displays. A plain Text has all the same source
    // words, but it loses the distinct colors of keywords and type names.
    func checkHighlighting(type: String) throws {
        let script = """
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        const colors = {};
        while (walker.nextNode()) {
            const node = walker.currentNode, token = node.data.trim();
            if ((token === "let" || token === arguments[0]) && node.parentElement.getBoundingClientRect().width &&
                getComputedStyle(node.parentElement).fontFamily.toLowerCase().includes("mono")) {
                colors[token] = getComputedStyle(node.parentElement).color;
            }
        }
        return colors.let && colors[arguments[0]] && colors.let !== colors[arguments[0]];
        """
        let highlighted = try request(root + "/execute/sync", ["script": script, "args": [type]])
        guard highlighted as? Bool == true else { throw CaptureError.invalidResponse("Plain Swift code for " + type) }
    }
    func choose(_ label: String, touch: Bool = false) throws {
        let script = """
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            const node = walker.currentNode;
            if (node.data.trim() !== arguments[0]) continue;
            if (!node.parentElement.getClientRects().length) continue;
            node.parentElement.scrollIntoView({ block: "nearest" });
            const rect = node.parentElement.getBoundingClientRect();
            return [rect.x + rect.width / 2, rect.y + rect.height / 2];
        }
        return [];
        """
        guard let p = try request(root + "/execute/sync", ["script": script, "args": [label]]) as? [Double],
              p.count == 2 else { throw CaptureError.invalidResponse("Missing button " + label) }
        if touch {
            try command("Input.dispatchTouchEvent", ["type": "touchStart", "touchPoints": [["x": p[0], "y": p[1]]]])
            try command("Input.dispatchTouchEvent", ["type": "touchEnd", "touchPoints": [[String: Double]]()])
            return
        }
        for action in ["mousePressed", "mouseReleased"] {
            try command("Input.dispatchMouseEvent", [
                "type": action, "x": p[0], "y": p[1], "button": "left", "clickCount": 1,
            ])
        }
    }
    // A fast Wasm startup can mask missing examples in the initial HTML.
    try command("Network.enable", [:])
    try command("Network.setBlockedURLs", ["urls": ["*boot.js*", "*app.wasm*"]])
    for (path, snippet, type) in [("quick-start/", "final class CubeDemo", "CubeDemo"),
                                  ("documentation/", "let scene = Scene()", "PerspectiveCamera")] {
        _ = try request(root + "/url", ["url": url + path])
        let content = try request(root + "/execute/sync", ["script": """
            return !!document.querySelector("[data-iso-prebuilt]") && document.body.innerText.includes(arguments[0])
                && !document.body.innerText.includes("Loading Swift");
            """, "args": [snippet]])
        guard content as? Bool == true else {
            throw CaptureError.invalidResponse("Missing prerendered Swift at " + path)
        }
        try checkHighlighting(type: type)
    }
    // Reproduce both inner-screen layouts with the runtime unavailable.
    // Check the destination, not just the presence of the sidebar label.
    try command("Emulation.setTouchEmulationEnabled", ["enabled": true])
    func reached(_ suffix: String, text: String) throws {
        for _ in 0..<50 {
            let ok = try request(root + "/execute/sync", ["script": """
                return location.pathname.endsWith(arguments[0]) &&
                    !!document.querySelector('[data-iso-prebuilt]') &&
                    document.body.innerText.includes(arguments[1]);
                """, "args": [suffix, text]])
            if ok as? Bool == true { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw CaptureError.invalidResponse("Touch navigation did not reach " + suffix)
    }
    for width in [669, 951] {
        try command("Emulation.setDeviceMetricsOverride", [
            "width": width, "height": width == 669 ? 860 : 568, "mobile": true, "deviceScaleFactor": 3,
        ])
        for (section, label, destination, snippet) in [
            ("documentation/", "Instancing", "instancing/", "mesh = try InstancedMesh"),
            ("examples/", "Textured cube", "cube/", "procedural wood texture"),
        ] {
            _ = try request(root + "/url", ["url": url + section])
            if width == 669 {
                try choose("Browse +", touch: true)
                try reached(section + "browse/", text: label)
            }
            try choose(label, touch: true)
            try reached(section + destination, text: snippet)
            print("Prerendered touch navigation passed", section, width)
        }
    }
    try command("Emulation.setTouchEmulationEnabled", ["enabled": false])
    try command("Emulation.setDeviceMetricsOverride", [
        "width": 390, "height": 844, "deviceScaleFactor": 1, "mobile": true,
    ])
    try command("Network.setBlockedURLs", ["urls": [String]()])
    try visit("quick-start/index.html", expecting: ["Draw a textured cube", "final class CubeDemo"])
    try checkHighlighting(type: "CubeDemo")
    try command("Emulation.setEmulatedMedia", [
        "features": [["name": "prefers-reduced-motion", "value": "reduce"]],
    ])
    try visit("", expecting: ["Play\n", "Reset", "Glen Fox"])
    try checkPausedBuffers(root: root)
    try choose("Play")
    try expect(["Pause"], at: "play with reduced motion")
    try choose("Pause")
    try expect(["Play\n"], at: "pause again")
    try checkPausedBuffers(root: root)
    // Chromium intersects the touch actions of the hit element and its
    // ancestors. The center owns the orbit gesture, the sides allow page pans.
    let scrollMargins = try request(root + "/execute/sync", ["script": """
        const canvas = [...document.querySelectorAll('canvas')]
            .find(c => c.getBoundingClientRect().width > 180 && c.id !== 'canvas');
        if (!canvas) return false;
        const {left, right, top, height} = canvas.getBoundingClientRect();
        function canScroll(x) {
            let e = document.elementFromPoint(x, top + height / 2);
            if (!e) return false;
            for (; e; e = e.parentElement) {
                const action = getComputedStyle(e).touchAction;
                if (!/auto|manipulation|pan-y/.test(action)) return false;
            }
            return true;
        }
        return canScroll(left + 20) && !canScroll((left + right) / 2) && canScroll(right - 20);
        """, "args": []])
    guard scrollMargins as? Bool == true else { throw CaptureError.invalidResponse("Phone orbit and scroll regions") }
    try command("Emulation.setEmulatedMedia", ["features": []])
    try visit("documentation/index.html", expecting: ["Scenes and cameras", "Browse +", "PerspectiveCamera"])
    try choose("Browse +")
    try expect(["Instancing", "RenderTarget"], at: "phone menu")
    try choose("Instancing")
    try expect(["mesh = try InstancedMesh"], at: "instancing")
    try checkHighlighting(type: "InstancedMesh")
    try command("Emulation.setDeviceMetricsOverride", [
        "width": 1300, "height": 960, "deviceScaleFactor": 1, "mobile": false,
    ])
    try visit("documentation/index.html#RenderTarget", expecting: ["init(frame: MetalViewFrame)", "import ThreeIsomer"])
    _ = try screenshot("reference")
    _ = try request(root + "/execute/sync", ["script": "document.querySelector('input').focus()", "args": []])
    // Check the name Chrome exposes to screen readers, including native controls.
    let tree = try request(root + "/goog/cdp/execute", [
        "cmd": "Accessibility.getFullAXTree", "params": [:] as [String: Any],
    ]) as? [String: Any]
    let nodes = tree?["nodes"] as? [[String: Any]] ?? []
    guard let field = nodes.first(where: { node in
        let role = (node["role"] as? [String: Any])?["value"] as? String
        let name = (node["name"] as? [String: Any])?["value"] as? String
        return role == "textbox" && (name == "Find a type or member" || name == "Search Three types and members")
    }) else { throw CaptureError.invalidResponse("Reference search accessibility") }
    let sources = (field["name"] as? [String: Any])?["sources"] as? [[String: Any]] ?? []
    print("Reference search AX name", (field["name"] as? [String: Any])?["value"] as? String ?? "",
          "sources", sources.compactMap { $0["attribute"] as? String })
    _ = try screenshot("search-focus")
    try command("Input.insertText", ["text": "setMatrixAt"])
    try expect(["InstancedMesh", "setMatrixAt"], at: "member search")
    try choose("setMatrixAt")
    try expect(["← InstancedMesh", "func setMatrixAt", "preserve orientation"], at: "member")
    try visit("examples/index.html", expecting: ["Littlest Tokyo", "Textured cube", "10,000 instances",
                                                "Lighting and blending", "Embedded GLB", "Pause"])
    try choose("Terrain raycasting")
    try expect(["nearest face at the center"], at: "terrain example")
    try choose("Attractor particles")
    try expect(["262,144 particles", "Spin 2.75"], at: "particle example")
    try choose("Textured cube")
    try expect(["procedural wood texture"], at: "cube example")

    // In a browser without WebGPU, SwiftUI should still render the site.
    try command("Page.addScriptToEvaluateOnNewDocument", [
        "source": "Object.defineProperty(navigator, 'gpu', {value: undefined})",
    ])
    try visit("", expecting: ["Live view unavailable", "Glen Fox", "Quick Start"])
    let fallback = try request(root + "/execute/sync", ["script": """
        const poster = [...document.images].find(image => image.src.endsWith('/tokyo.webp'));
        return !navigator.gpu && poster?.naturalWidth > 0 && poster.getBoundingClientRect().width > 0
            && !!document.querySelector('h1') && !document.body.innerText.includes('Loading scene');
        """, "args": []])
    _ = try screenshot("no-webgpu")
    guard fallback as? Bool == true else { throw CaptureError.invalidResponse("No WebGPU fallback") }
    try visit("examples/#cube", expecting: ["Waiting for WebGPU", "Textured cube", "View Swift"])
    try visit("documentation/", expecting: ["Scenes and cameras", "PerspectiveCamera"])
    try visit("quick-start/", expecting: ["Draw a textured cube", "final class CubeDemo"])
    try checkHighlighting(type: "CubeDemo")
    print("No-WebGPU fallback, reference and Quick Start passed")
}

// Keep HTTP and compilation caches between visits, never between builds.
// The click is a real browser input so it also tests the Swift event path.
func measureStartup(root: String, url: String, output: String) throws {
    func command(_ name: String, _ parameters: [String: Any] = [:]) throws {
        _ = try request(root + "/goog/cdp/execute", ["cmd": name, "params": parameters])
    }
    func read(_ expression: String) throws -> Any {
        try request(root + "/execute/sync", ["script": "return " + expression, "args": []])
    }
    let source = try String(contentsOfFile: "Tools/SiteStartup.js", encoding: .utf8)
    try command("Page.addScriptToEvaluateOnNewDocument", ["source": source])
    try command("Emulation.setDeviceMetricsOverride", [
        "width": 1440, "height": 1000, "deviceScaleFactor": 1, "mobile": false,
    ])
    try command("Network.enable")
    try command("Network.clearBrowserCache")
    try command("Browser.setPermission", ["permission": ["name": "geolocation"], "setting": "prompt"])
    let network: [String: Any] = [
        "offline": false, "latency": 40, "downloadThroughput": 1_250_000, "uploadThroughput": 1_250_000,
    ]
    try command("Network.emulateNetworkConditions", network)
    for visit in ["cold", "warm"] {
        _ = try request(root + "/url", ["url": "about:blank"])
        _ = try request(root + "/log", ["type": "performance"])
        _ = try request(root + "/url", ["url": url])
        let deadline = ProcessInfo.processInfo.systemUptime + 60
        var clicked = false, measured = false, sawNetwork = false
        var pending = [String: String](), failed = [String]()
        while ProcessInfo.processInfo.systemUptime < deadline {
            if !clicked {
                if let point = try read("window.threeStartup.click()") as? [Double], point.count == 2 {
                    for action in ["mousePressed", "mouseReleased"] {
                        try command("Input.dispatchMouseEvent", [
                            "type": action, "x": point[0], "y": point[1], "button": "left", "clickCount": 1,
                        ])
                    }
                    clicked = true
                }
            } else if var row = try read("window.threeStartup.result()") as? [String: Any] {
                // Resource Timing only includes finished responses. Keep
                // observing if another download is still in flight.
                guard let events = try request(root + "/log", ["type": "performance"]) as? [[String: Any]]
                else { throw CaptureError.invalidResponse("Network log") }
                var activity = false
                for event in events {
                    guard let text = event["message"] as? String,
                          let entry = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                          let message = entry["message"] as? [String: Any],
                          let method = message["method"] as? String,
                          let params = message["params"] as? [String: Any],
                          let id = params["requestId"] as? String else { continue }
                    switch method {
                    case "Network.requestWillBeSent":
                        if let request = params["request"] as? [String: Any],
                           let address = request["url"] as? String, address.hasPrefix("http") {
                            pending[id] = address
                            sawNetwork = true
                            activity = true
                        }
                    case "Network.loadingFailed":
                        if let address = pending.removeValue(forKey: id) {
                            failed.append(address)
                            activity = true
                        }
                    case "Network.loadingFinished":
                        if pending.removeValue(forKey: id) != nil { activity = true }
                    default: break
                    }
                }
                guard sawNetwork else { throw CaptureError.invalidResponse("No network events at " + url) }
                // A newly finished request may have completed between the
                // document snapshot and this log read. Sample again.
                if activity || !pending.isEmpty {
                    Thread.sleep(forTimeInterval: 0.1)
                    continue
                }
                row["failedRequests"] = failed
                row["visit"] = visit
                row["network"] = network
                let path = output + "-" + visit + ".json"
                try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
                    .write(to: URL(fileURLWithPath: path), options: .atomic)
                guard let address = row["url"] as? String, address == url,
                      let resources = row["resources"] as? [[String: Any]],
                      !resources.contains(where: { ($0["status"] as? Int ?? 0) >= 400 }),
                      let marks = row["marks"] as? [String: Any], marks["scene"] != nil,
                      let times = row["paints"] as? [String: Any], times["first-contentful-paint"] != nil
                else { throw CaptureError.invalidResponse("Incomplete startup at " + url) }
                if visit == "cold" {
                    guard row["compressed"] as? Bool == true, (row["wasmTransferred"] as? Int ?? 0) > 0
                    else { throw CaptureError.invalidResponse("Expected compressed Wasm transfer in " + path) }
                } else {
                    guard let reused = row["wasmReused"] as? [String], !reused.isEmpty
                    else { throw CaptureError.invalidResponse("No warm Wasm cache hits in " + path) }
                }
                print("Measured", visit, url, "in", path)
                measured = true
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard measured else {
            throw CaptureError.invalidResponse("Timeout on \(visit) \(url), clicked=\(clicked), pending=\(pending.values)")
        }
    }
}

// The WebGPU canvas is opaque. Recover the coverage of the same fixed
// pose over black and white so glass and edges work on either page color.
func capturePoster(url: String, output: String) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    func pixels(_ matte: String) throws -> [UInt8] {
        let path = folder.appendingPathComponent(matte + ".png").path
        try capture(url: url + "?ISO_THREE_PROOF=1&ISO_THREE_POSTER=1&ISO_THREE_MATTE=" + matte, output: path)
        return try Array(run("/usr/bin/convert", [path, "-alpha", "off", "-depth", "8", "rgb:-"]))
    }
    let black = try pixels("black"), white = try pixels("white")
    var rgba = [UInt8]()
    rgba.reserveCapacity(1200 * 1200 * 4)
    for i in stride(from: 0, to: black.count, by: 3) {
        // The backdrop's contribution is (1 - alpha) in every channel.
        let delta = Int(white[i]) - Int(black[i])
        guard (0...255).contains(delta),
              abs(Int(white[i + 1]) - Int(black[i + 1]) - delta) <= 2,
              abs(Int(white[i + 2]) - Int(black[i + 2]) - delta) <= 2
        else { throw CaptureError.invalidResponse("Poster poses differ at pixel \(i / 3)") }
        let alpha = 255 - delta
        for c in i..<(i + 3) {
            rgba.append(UInt8(clamping: (Int(black[c]) * 255 + alpha / 2) / max(1, alpha)))
        }
        rgba.append(UInt8(alpha))
    }
    let raw = folder.appendingPathComponent("poster.rgba")
    try Data(rgba).write(to: raw)
    _ = try run("/usr/bin/convert", ["-size", "1200x1200", "-depth", "8", "rgba:" + raw.path, "-strip", output])
}

func capture(url: String, output: String, reference: String? = nil, center: [UInt8] = [],
             site: Bool = false, startup: Bool = false) throws {
    let poster = url.contains("ISO_THREE_POSTER")
    let size = poster ? 1200 : 512
    let driver = Process()
    driver.executableURL = URL(fileURLWithPath: "/opt/chromedriver/chromedriver")
    driver.arguments = ["--port=9515"]
    try driver.run()
    defer {
        _ = try? request("shutdown")
        if driver.isRunning { driver.terminate() }
        driver.waitUntilExit()
    }
    for _ in 0..<100 {
        if (try? request("status")) != nil { break }
        Thread.sleep(forTimeInterval: 0.1)
    }
    let options: [String: Any] = [
        "binary": "/opt/chrome/chrome",
        "args": ["--headless=new", "--no-sandbox", "--disable-dev-shm-usage",
                 "--enable-unsafe-webgpu", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
                 "--enable-features=Vulkan", "--use-vulkan=swiftshader", "--ignore-gpu-blocklist"],
    ]
    let capabilities: [String: Any] = [
        "goog:chromeOptions": options,
        "goog:loggingPrefs": startup ? ["browser": "ALL", "performance": "ALL"] : ["browser": "ALL"],
    ]
    let session = try request("session", ["capabilities": ["alwaysMatch": capabilities]]) as? [String: Any]
    guard let id = session?["sessionId"] as? String else { throw CaptureError.invalidResponse("session") }
    let root = "session/" + id
    defer { _ = try? request(root, delete: true) }
    if startup { return try measureStartup(root: root, url: url, output: output) }
    if site { return try checkSite(root: root, url: url, output: output) }
    _ = try request(root + "/goog/cdp/execute", [
        "cmd": "Emulation.setDeviceMetricsOverride",
        "params": ["width": size, "height": size, "deviceScaleFactor": 1, "mobile": false] as [String: Any],
    ])
    let tokyoProof = url.hasSuffix("?ISO_THREE_PROOF=1")
    if tokyoProof {
        // Hold asset responses until all three requests arrive. A serial loader
        // cannot draw the proof frame, even on a fast local connection.
        _ = try request(root + "/goog/cdp/execute", [
            "cmd": "Page.addScriptToEvaluateOnNewDocument",
            "params": ["source": """
                const pending = new Set(["Tokyo.glb", "Daylight.png", "Sky.png"]);
                const ready = Promise.withResolvers();
                window.tokyoRequests = ready.promise;
                const original = window.fetch;
                window.fetch = async function(input, ...options) {
                    const response = original.call(this, input, ...options);
                    const asset = new URL(input.url ?? input, location.href).pathname.split("/").pop();
                    if (pending.delete(asset)) {
                        if (!pending.size) ready.resolve();
                        await ready.promise;
                    }
                    return response;
                };
                """],
        ])
    }
    _ = try request(root + "/url", ["url": url])
    if tokyoProof {
        _ = try request(root + "/execute/async", [
            "script": "window.tokyoRequests.then(arguments[0])", "args": [],
        ])
    }
    let benchmark = url.contains("=instances") && url.contains("ISO_THREE_COUNT=")
    var benchmarkFinished = false
    for _ in 0..<(benchmark ? 120 : 30) {
        Thread.sleep(forTimeInterval: 1)
        if let entries = try request(root + "/log", ["type": "browser"]) as? [[String: Any]] {
            for entry in entries {
                let message = entry["message"] as? String ?? ""
                print(message)
                if message.contains("cpuP95Ms=") { benchmarkFinished = true }
            }
        }
        guard let image = try request(root + "/screenshot") as? String,
              let data = Data(base64Encoded: image) else { throw CaptureError.invalidResponse("screenshot") }
        try data.write(to: URL(fileURLWithPath: output))
        let samples = try run("/usr/bin/convert", [output, "-alpha", "off", "-depth", "8", "rgb:-"])
        guard samples.count == size * size * 3 else { throw CaptureError.invalidResponse("size") }
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let start = (size * y + x) * 3
            return Array(samples[start..<(start + 3)])
        }
        let clear = pixel(0, 0), near = pixel(256, 256), far = pixel(341, 256)
        print("Clear \(clear), near \(near), far \(far)")
        if poster {
            let middle = pixel(size / 2, size / 2)
            let matte: UInt8 = url.hasSuffix("=white") ? 255 : 0
            if clear == [matte, matte, matte] && middle != clear && middle[0] < 160 { return }
        } else if tokyoProof {
            let dom = try request(root + "/execute/sync", ["script": "return document.body.innerText", "args": []])
            if let labels = dom as? String, labels.contains("Glen Fox"),
               clear[0] > 180 && clear[0] < 250 && near != clear && near[0] < 160 { return }
        } else if url.hasSuffix("=interactive") {
            if clear[0] > 180 && clear[0] < 250 && near != clear && near[0] < 160 {
                try interact(root: root, output: output)
                return
            }
        } else if url.contains("=tokyo") {
            if near == center, let reference {
                try compare(samples, output: output, baseline: reference)
                return
            }
        } else if url.hasSuffix("=glb") {
            if near == [188, 188, 188], pixel(96, 96) == [255, 0, 0], pixel(416, 96) == [0, 255, 0],
               pixel(96, 416) == [0, 0, 255], pixel(416, 416) == [255, 255, 255] { return }
        } else if url.contains("=instances") {
            if benchmarkFinished { return }
            if !benchmark && near == [0, 61, 61] && far == [0, 241, 241] { return }
        } else if url.hasSuffix("=lighting") {
            if pixel(256, 64) == [0, 255, 0] {
                print("Left \(pixel(128, 256)), right \(pixel(384, 256))")
                guard near == [128, 63, 64],
                      pixel(128, 256) == [0, 127, 128],
                      pixel(384, 256) == [128, 127, 0]
                else { throw CaptureError.invalidResponse("Unexpected blend samples") }
                return
            }
        } else if let reference {
            if near == center {
                try compare(samples, output: output, baseline: reference)
                return
            }
        } else if clear == [0, 0, 255], near == [55, 0, 0], far == [0, 255, 0] { return }
    }
    if let reference { try saveDifference(output: output, baseline: reference) }
    throw CaptureError.timedOut
}

// The reference comes from the published Mac proof, never from this run.
// Keep its original comparison with upstream WebKit independent of Juicebox.
func checkMetalReferences() throws {
    let path = "Fixtures/Tokyo/"
    _ = try run("/usr/bin/sha256sum", ["--check", "--strict", path + "Metal/SHA256SUMS"])
    for time in 0...1 {
        let file = path + "Metal/\(time).png"
        let pixels = try run("/usr/bin/convert", [file, "-alpha", "off", "-depth", "8", "rgb:-"])
        guard try matches(pixels, baseline: path + "WebKit/\(time).png") else {
            throw CaptureError.invalidResponse("Mac reference differs from WebKit: " + file)
        }
    }
    try checkTram(path + "Metal/0.png", path + "Metal/1.png")
}

// Both controls must fail the same numerical gate as the actual pictures.
// A decode error or wrong dimensions must fail this test, too.
func checkTokyoControls(_ first: String) throws {
    let path = "Fixtures/Tokyo/Metal/"
    let frozen = try run("/usr/bin/convert", [first, "-alpha", "off", "-depth", "8", "rgb:-"])
    let shifted = try run("/usr/bin/convert", [first, "-roll", "+1+0", "-alpha", "off", "-depth", "8", "rgb:-"])
    guard try !matches(frozen, baseline: path + "1.png") else {
        throw CaptureError.invalidResponse("Pixel check accepted frozen Tokyo")
    }
    guard try !matches(shifted, baseline: path + "0.png") else {
        throw CaptureError.invalidResponse("Pixel check accepted a one-pixel displacement")
    }
    print("Rejected frozen and displaced Tokyo controls")
}

func checkNative(_ folder: String) throws {
    try checkMetalReferences()
    for platform in ["Mac", "iPhone"] {
        print("Checking", platform)
        let base = folder + "/" + platform + "/"
        for scene in ["Cube", "Tokyo"] {
            let path = "Fixtures/" + scene + "/"
            let json = try Data(contentsOf: URL(fileURLWithPath: path + "scene.json"))
            let metadata = try JSONDecoder().decode(Fixture.self, from: json)
            for (i, time) in metadata.captureTimes.enumerated() {
                let file = base + scene.lowercased() + "-\(time).png"
                let pixels = try run("/usr/bin/convert", [file, "-alpha", "off", "-depth", "8", "rgb:-"])
                let ref = path + (scene == "Tokyo" ? "Metal/" : "") + "\(time).png"
                try compare(pixels, output: file, baseline: ref)
                let offset = (512 * 256 + 256) * 3
                let center = Array(pixels[offset..<(offset + 3)])
                print("Center", center)
                guard center == (metadata.nativeCenterRGB ?? metadata.centerRGB)[i] else {
                    try saveDifference(output: file, baseline: ref)
                    throw CaptureError.invalidResponse("Unexpected center: " + file)
                }
            }
        }
        try checkTram(base + "tokyo-0.png", base + "tokyo-1.png")
        try checkTokyoControls(base + "tokyo-0.png")
    }
}

// Start safaridriver -p 4444 and use a desktop or simulator session.
// swift Tools/WebCapture.swift --safari SESSION_ID http://127.0.0.1:8181/three/
// Run on a fresh session so cached preloads cannot hide the resolved URL.
func checkSafari(session: String, url: String) throws {
    let root = "session/" + session
    for path in ["documentation/", "documentation/instancing/", "examples/cube/", "quick-start/"] {
        _ = try request(root + "/url", ["url": url + path])
        let script = """
        const error = document.querySelector('[role="alert"]');
        if (error) return error.innerText;
        const expected = new URL('app/runtime/boot.js', arguments[0]).href;
        const boots = performance.getEntriesByType('resource')
            .map(r => r.name.split('?')[0]).filter(name => name.endsWith('/runtime/boot.js'));
        const wrong = boots.find(name => name !== expected);
        if (wrong) return 'Wrong boot URL: ' + wrong;
        if (!boots.includes(expected) || document.querySelector('[data-iso-prebuilt]') ||
            !document.querySelector('h1')) return 'waiting';
        return 'live';
        """
        var status = "waiting"
        for _ in 0..<100 {
            status = try request(root + "/execute/sync", ["script": script, "args": [url]]) as? String ?? "unknown"
            if status != "waiting" { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard status == "live" else { throw CaptureError.invalidResponse("Safari " + path + ": " + status) }
        print("Safari started", path)
    }
}

func checkGallery() throws {
    if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--safari" {
        try checkSafari(session: CommandLine.arguments[2], url: CommandLine.arguments[3])
        return
    }
    if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--startup" {
        let output = CommandLine.arguments[2]
        let urls = Array(CommandLine.arguments.dropFirst(3))
        guard let rounds = Int(ProcessInfo.processInfo.environment["ROUNDS"] ?? "1"), rounds > 0,
              urls.allSatisfy({ url in
                  guard let address = URL(string: url), let host = address.host, let scheme = address.scheme else { return false }
                  return ["http", "https"].contains(scheme) && ["localhost", "127.0.0.1"].contains(host)
                      && url.hasSuffix("/")
              }) else { throw CaptureError.invalidResponse("Expected local homepage URLs ending in / and positive ROUNDS") }
        for round in 0..<rounds {
            let order = round.isMultiple(of: 2) ? Array(urls.indices) : Array(urls.indices.reversed())
            for index in order {
                try capture(url: urls[index], output: "\(output)-\(round)-\(index)", startup: true)
            }
        }
        return
    }
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--native" {
        try checkNative(CommandLine.arguments[2])
        return
    }
    guard CommandLine.arguments.count == 4 else {
        print("Usage: swift Tools/WebCapture.swift <Isomer server> <site directory> <output.png>")
        exit(2)
    }
    let server = Process()
    server.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
    server.arguments = [CommandLine.arguments[2], "8081", "renderer=dom", "--no-open"]
    try server.run()
    defer {
        if server.isRunning { server.terminate() }
        server.waitUntilExit()
    }
    let url = "http://127.0.0.1:8081/" + (ProcessInfo.processInfo.environment["THREE_WEB_PATH"] ?? "")
    for _ in 0..<50 {
        if !server.isRunning { throw CaptureError.process("Gallery server") }
        if (try? run("/usr/bin/curl", ["-fsI", url + "index.html"])) != nil {
            if ProcessInfo.processInfo.environment["THREE_POSTER"] != nil {
                try capturePoster(url: url, output: CommandLine.arguments[3])
                return
            }
            if ProcessInfo.processInfo.environment["THREE_INTERACT"] != nil {
                try capture(url: url + "?ISO_THREE_COUNT=8192&test=interactive", output: CommandLine.arguments[3])
                return
            }
            if ProcessInfo.processInfo.environment["THREE_BENCHMARK"] != nil {
                for count in [1000, 10000] {
                    try capture(url: url + "?ISO_THREE_DEMO=instances&ISO_THREE_COUNT=\(count)",
                                output: CommandLine.arguments[3] + ".\(count).png")
                }
                return
            }
            let path = CommandLine.arguments[3]
            if url.hasSuffix("/app/") {
                try capture(url: String(url.dropLast("app/".count)), output: path, site: true)
            }
            let tokyo = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: "Fixtures/Tokyo/scene.json")))
            for (i, time) in tokyo.captureTimes.enumerated() {
                try capture(url: url + "?ISO_THREE_DEMO=tokyo&ISO_THREE_TIME=\(time)",
                            output: path + ".tokyo-\(time).png",
                            reference: "Fixtures/Tokyo/\(time).png", center: tokyo.centerRGB[i])
            }
            try checkTram(path + ".tokyo-0.png", path + ".tokyo-1.png")
            if ProcessInfo.processInfo.environment["THREE_TOKYO"] != nil { return }
            // Keep the review screenshot at time zero. Exercise playback and controls separately.
            try capture(url: url + "?ISO_THREE_PROOF=1", output: path + ".gallery.png")
            try capture(url: url + "?ISO_THREE_COUNT=8192&test=interactive", output: path + ".interactive.png")
            try capture(url: url + "?ISO_THREE_DEMO=glb", output: CommandLine.arguments[3] + ".glb.png")
            try capture(url: url + "?ISO_THREE_DEMO=instances&ISO_THREE_TIME=0",
                        output: CommandLine.arguments[3] + ".instances.png")
            try capture(url: url + "?ISO_THREE_DEMO=probe", output: CommandLine.arguments[3])
            try capture(url: url + "?ISO_THREE_DEMO=lighting", output: CommandLine.arguments[3] + ".lighting.png")
            let metadata = try Data(contentsOf: URL(fileURLWithPath: "Fixtures/Cube/scene.json"))
            let cube = try JSONDecoder().decode(Fixture.self, from: metadata)
            for (i, time) in cube.captureTimes.enumerated() {
                try capture(url: url + "?ISO_THREE_DEMO=cube&ISO_THREE_TIME=\(time)",
                            output: CommandLine.arguments[3] + ".cube-\(time).png",
                            reference: "Fixtures/Cube/\(time).png", center: cube.centerRGB[i])
            }
            return
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw CaptureError.timedOut
}

do {
    try checkGallery()
} catch {
    print("Capture failed: \(error)")
    exit(1)
}
