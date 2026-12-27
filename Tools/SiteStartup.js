// ChromeDriver installs this only in benchmark documents, before the loader.
// Keep the app, its Wasm split and the browser HTTP cache unmodified.
(() => {
    if (self !== top || !/^https?:$/.test(location.protocol)) return;
    const now = () => performance.now();
    const marks = {}, wasm = [], sync = [], shifts = [], longTasks = [], errors = [];
    const fail = message => errors.push(String(message));
    addEventListener('error', event => fail(event.message));
    addEventListener('unhandledrejection', event => fail(event.reason));
    performance.setResourceTimingBufferSize(1000);
    performance.addEventListener('resourcetimingbufferfull', () => fail('Resource timing overflow'));
    const contentPaints = [];
    const posterPath = /\/tokyo\.(png|webp|avif)(?:\?|$)/;
    if (PerformanceObserver.supportedEntryTypes.includes('largest-contentful-paint')) {
        new PerformanceObserver(list => {
            for (const e of list.getEntries()) {
                contentPaints.push([e.startTime, e.size, e.url, e.element?.tagName]);
                // A candidate's startTime may only be its response time.
                // Keep this optional if the browser omits renderTime.
                if (posterPath.test(e.url) && e.renderTime > 0) marks.posterPaint ??= e.renderTime;
            }
        }).observe({type: 'largest-contentful-paint', buffered: true});
    }
    for (const [type, rows] of [['longtask', longTasks], ['layout-shift', shifts]]) {
        if (!PerformanceObserver.supportedEntryTypes.includes(type)) continue;
        new PerformanceObserver(list => {
            for (const e of list.getEntries()) rows.push(type === 'longtask'
                ? [e.startTime, e.duration] : [e.startTime, e.value, e.hadRecentInput]);
        }).observe({type, buffered: true});
    }

    // Account for synchronous joins as well as streaming compilation. A
    // streaming interval includes download time, so never sum these spans.
    const expected = new Set(['app.wasm']);
    let instances = 0, memory;
    function record(op, start, value) {
        wasm.push([op, start, now()]);
        const instance = value.instance ?? value;
        if (instance instanceof WebAssembly.Instance) {
            instances++;
            memory ??= instance.exports.memory;
        }
        const module = value.module ?? value;
        if (module instanceof WebAssembly.Module) {
            const [section] = WebAssembly.Module.customSections(module, 'isomer.parts');
            if (section) {
                const spec = JSON.parse(new TextDecoder().decode(section));
                for (const part of spec.parts ?? []) expected.add(part.file);
            }
        }
    }
    for (const op of ['compileStreaming', 'compile', 'instantiateStreaming', 'instantiate']) {
        const native = WebAssembly[op];
        WebAssembly[op] = function (...args) {
            const start = now(), promise = native.apply(this, args);
            promise.then(value => record(op, start, value), () => {});
            return promise;
        };
    }
    for (const op of ['Module', 'Instance']) {
        WebAssembly[op] = new Proxy(WebAssembly[op], {
            construct(target, args) {
                const start = now(), value = Reflect.construct(target, args);
                record(op, start, value);
                return value;
            }
        });
    }
    const open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
    const blocking = new WeakMap();
    XMLHttpRequest.prototype.open = function (...args) {
        if (args[2] === false) blocking.set(this, String(args[1]));
        else blocking.delete(this);
        return open.apply(this, args);
    };
    XMLHttpRequest.prototype.send = function (...args) {
        const start = now();
        try { return send.apply(this, args); }
        finally {
            if (blocking.has(this)) {
                // Preserve the Wasm call site for the split profile. Stop the
                // blocking timer before asking V8 to format the stack.
                const end = now(), limit = Error.stackTraceLimit;
                try {
                    Error.stackTraceLimit = 48;
                    sync.push([blocking.get(this), start, end, new Error().stack]);
                } finally {
                    Error.stackTraceLimit = limit;
                }
            }
        }
    };

    // No readback or fence in the render loop. Watch the first queue
    // submission with an indexed scene draw and a visible canvas texture.
    if (!self.GPUQueue) fail('WebGPU unavailable');
    else {
        let canvas, indexed = false;
        const acquire = GPUCanvasContext.prototype.getCurrentTexture;
        const draw = GPURenderPassEncoder.prototype.drawIndexed;
        const submit = GPUQueue.prototype.submit;
        GPUCanvasContext.prototype.getCurrentTexture = function () {
            const texture = acquire.call(this);
            if (this.canvas.isConnected) canvas = this.canvas;
            return texture;
        };
        GPURenderPassEncoder.prototype.drawIndexed = function (...args) {
            if (args[0] > 3) indexed = true;
            return draw.apply(this, args);
        };
        GPUQueue.prototype.submit = function (...args) {
            const result = submit.apply(this, args);
            if (indexed && canvas) {
                marks.sceneSubmit = now();
                marks.backing = [canvas.width, canvas.height];
                this.onSubmittedWorkDone().then(() => { marks.queueDone = now(); }, fail);
                requestAnimationFrame(() => { marks.nextAnimationFrame = now(); });
                GPUCanvasContext.prototype.getCurrentTexture = acquire;
                GPURenderPassEncoder.prototype.drawIndexed = draw;
                GPUQueue.prototype.submit = submit;
            }
            indexed = false;
            canvas = null;
            return result;
        };
    }

    // Take geometry only at the handoff. Reading it each frame forces layout.
    const box = node => {
        const r = node?.getBoundingClientRect();
        return r && [r.x, r.y, r.width, r.height];
    };
    const button = label => [...document.querySelectorAll('button,[role=button]')]
        .find(node => node.textContent.trim() === label);
    const visible = list => [...list].find(node => node.getClientRects().length);
    addEventListener('pointerdown', e => {
        if (e.isTrusted) marks.input = e.timeStamp;
    }, {capture: true});
    let poster;
    function watch() {
        const pre = document.querySelectorAll('[data-iso-prebuilt]');
        if (pre.length && !marks.prebuilt) {
            const page = visible(pre);
            if (page && page.querySelector('h1')) {
                marks.prebuilt = now();
                marks.before = box(page.querySelector('h1'));
                poster = [...page.querySelectorAll('img')].find(image => posterPath.test(image.src));
                marks.poster = box(poster);
            }
        }
        if (!pre.length && !marks.live && document.querySelector('h1')) {
            marks.live = now();
            marks.after = box(document.querySelector('h1'));
            poster = undefined;
        }
        if (!marks.posterReady) {
            if (!poster?.isConnected && marks.live) poster = [...document.images].find(image => posterPath.test(image.src));
            if (poster?.isConnected && poster.complete && poster.naturalWidth && poster.getClientRects().length) {
                marks.posterReady = now();
            }
        }
        if (marks.live && !marks.controls && button('Pause')) {
            marks.controls = now();
            marks.scene = box(visible(document.querySelectorAll('canvas:not(#canvas)')));
        }
        if (marks.input && button('Play')) {
            marks.response = now();
            return;
        }
        requestAnimationFrame(watch);
    }
    requestAnimationFrame(watch);
    window.threeStartup = {
        click() {
            if (errors.length) throw Error(errors.join(', '));
            if (!marks.controls || !marks.queueDone) return null;
            const [x,y,w,h] = box(button('Pause'));
            return [x + w / 2, y + h / 2];
        },
        result() {
            if (errors.length) throw Error(errors.join(', '));
            const entries = [...performance.getEntriesByType('navigation'), ...performance.getEntriesByType('resource')]
                .filter(r => /^https?:/.test(r.name));
            // Packaged pages share the Gallery's runtime under app/. Resolve
            // siblings like Isomer's loader, including the first part's stamp.
            const root = new URL('app/app.wasm', document.baseURI);
            const preload = [...document.querySelectorAll('link[rel=preload]')].map(link => new URL(link.href))
                .find(url => url.origin === root.origin && url.pathname === root.pathname);
            if (!preload?.searchParams.has('v')) throw Error('Missing stamped Gallery Wasm preload');
            const partURLs = [...expected].map(file => {
                const url = new URL(file, preload);
                url.search = preload.search;
                return url.href;
            });
            const parts = entries.filter(e => e.decodedBodySize > 0 && partURLs.includes(e.name));
            const downloaded = new Set(parts.map(e => e.name));
            const missing = partURLs.filter(file => !downloaded.has(file));
            const lastNetwork = Math.max(...entries.map(e => e.responseEnd));
            const lastWasm = Math.max(...wasm.map(row => row[2]));
            const lastShift = Math.max(0, ...shifts.filter(row => !row[2]).map(row => row[0]));
            const lastLongTask = Math.max(0, ...longTasks.map(([start, duration]) => start + duration));
            const lastPaint = Math.max(0, ...contentPaints.map(row => row[0]));
            const settled = Math.max(lastNetwork, lastWasm, lastShift, lastLongTask, lastPaint, marks.controls, marks.queueDone);
            if (!marks.response || missing.length || instances < expected.size || now() - settled < 1000 ||
                now() - marks.response < 1000) return null;
            const resources = entries.map(e => ({
                url: e.name, type: e.initiatorType, start: e.startTime, firstByte: e.responseStart,
                end: e.responseEnd, transferred: e.transferSize, encoded: e.encodedBodySize,
                decoded: e.decodedBodySize, status: e.responseStatus, protocol: e.nextHopProtocol
            }));
            return {url: location.href, agent: navigator.userAgent, isolated: crossOriginIsolated,
                viewport: [innerWidth, innerHeight, devicePixelRatio], marks, wasm, sync, instances,
                parts: [...expected], partURLs, shifts, longTasks, resources, contentPaints, lastNetwork, lastWasm, lastLongTask,
                settled, observedUntil: now(),
                wasmTransferred: parts.reduce((total, e) => total + e.transferSize, 0),
                wasmReused: [...new Set(parts.filter(e => !e.transferSize).map(e => new URL(e.name).pathname))],
                compressed: parts.some(e => e.encodedBodySize > 0 && e.encodedBodySize < e.decodedBodySize),
                paints: Object.fromEntries(performance.getEntriesByType('paint').map(e => [e.name, e.startTime])),
                wasmCapacity: memory?.buffer.byteLength ?? null, pauseLatency: marks.response - marks.input,
                transferred: resources.reduce((total, e) => total + e.transferred, 0)};
        }
    };
})();
