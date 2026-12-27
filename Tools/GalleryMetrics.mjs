// Call outside the workload, with no gallery running. A page may be capped
// below the panel refresh rate. Keep every timestamp delta for review.
export async function idleCadence() {
    const frame = () => new Promise(resolve => requestAnimationFrame(resolve));
    for (let i = 0; i < 10; i++) await frame();
    let previous = await frame();
    const intervals = [];
    while (intervals.length < 60) {
        const now = await frame();
        if (document.hidden || now <= previous) throw Error('Invalid idle animation clock');
        intervals.push(now - previous);
        previous = now;
    }
    return intervals;
}

// Installed before either app initializes WebGPU. Keep this function
// self-contained so Playwright and the offline phone runner use identical probes.
export function installMetrics({demo, shadows, count, samples, warm, profile, checkImage}) {
    const triangles = demo === 'terrain' || demo === 'environment', fox = demo === 'fox';
    const fail = message => { window.benchError ??= String(message); };
    if (!window.GPUQueue) return fail('WebGPU unavailable');
    addEventListener('error', e => fail(e.message));
    addEventListener('unhandledrejection', e => fail(e.reason));

    let device, adapterInfo, canvas, format, memory;
    const configure = GPUCanvasContext.prototype.configure;
    GPUCanvasContext.prototype.configure = function(options) {
        const result = configure.call(this, options);
        canvas = this.canvas;
        format = options.format;
        return result;
    };

    // The upstream renderer submits the scene to a linear texture first
    // and only then acquires the canvas for a separate display conversion.
    // Include both submissions in each interval and callback measurement.
    let acquired = false;
    const acquire = GPUCanvasContext.prototype.getCurrentTexture;
    GPUCanvasContext.prototype.getCurrentTexture = function() {
        const texture = acquire.call(this);
        if (this.canvas === canvas) acquired = true;
        return texture;
    };

    // Profiling is opt-in. Request timestamps only if advertised and collect
    // them in one readback after the run. Never wait for the GPU between frames.
    const request = GPUAdapter.prototype.requestDevice;
    GPUAdapter.prototype.requestDevice = async function(options = {}) {
        const features = new Set(options.requiredFeatures);
        if (profile && this.features.has('timestamp-query')) features.add('timestamp-query');
        device = await request.call(this, {...options, requiredFeatures: [...features]});
        const info = this.info ?? {};
        adapterInfo = Object.fromEntries(['vendor', 'architecture', 'device', 'description', 'isFallbackAdapter']
            .map(key => [key, info[key] ?? null]));
        device.lost.then(info => fail('GPU device lost: ' + info.message));
        device.addEventListener('uncapturederror', e => fail(e.error.message));
        return device;
    };

    let bufferBytes = 0, peakBufferBytes = 0;
    let created = 0, allocated = 0, written = 0;
    if (profile) {
        const sizes = new WeakMap();
        const create = GPUDevice.prototype.createBuffer, destroy = GPUBuffer.prototype.destroy;
        GPUDevice.prototype.createBuffer = function(options) {
            const buffer = create.call(this, options);
            sizes.set(buffer, buffer.size);
            bufferBytes += buffer.size;
            created++;
            allocated += buffer.size;
            peakBufferBytes = Math.max(peakBufferBytes, bufferBytes);
            return buffer;
        };
        GPUBuffer.prototype.destroy = function() {
            bufferBytes -= sizes.get(this) ?? 0;
            sizes.delete(this);
            return destroy.call(this);
        };
        const write = GPUQueue.prototype.writeBuffer;
        GPUQueue.prototype.writeBuffer = function(...args) {
            const [, , data, offset = 0, size] = args;
            const stride = data.BYTES_PER_ELEMENT ?? 1;
            written += size === undefined ? data.byteLength - offset * stride : size * stride;
            return write.apply(this, args);
        };
        for (const name of ['instantiate', 'instantiateStreaming']) {
            const instantiate = WebAssembly[name];
            WebAssembly[name] = async (...args) => {
                const result = await instantiate(...args);
                memory = (result.instance ?? result).exports.memory ?? memory;
                return result;
            };
        }
    }

    let queries, invalidQueries = false;
    const passes = [], queryCapacity = Math.min(4096, samples * 8);
    if (profile) {
        for (const name of ['beginComputePass', 'beginRenderPass']) {
            const begin = GPUCommandEncoder.prototype[name];
            GPUCommandEncoder.prototype[name] = function(options = {}) {
                if (queries && frames >= warm && frames < warm + samples && !invalidQueries) {
                    const index = passes.length * 2;
                    if (index + 2 > queryCapacity || options.timestampWrites) {
                        invalidQueries = true;
                    } else {
                        passes.push({frame: frames - warm, compute: name === 'beginComputePass'});
                        options = {...options, timestampWrites: {querySet: queries,
                            beginningOfPassWriteIndex: index, endOfPassWriteIndex: index + 1}};
                    }
                }
                return begin.call(this, options);
            };
        }
    }
    async function readTimings() {
        if (!queries || invalidQueries || !passes.length) return null;
        const size = passes.length * 16;
        const resolved = device.createBuffer({size, usage: GPUBufferUsage.QUERY_RESOLVE | GPUBufferUsage.COPY_SRC});
        const staging = device.createBuffer({size, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST});
        const encoder = device.createCommandEncoder();
        encoder.resolveQuerySet(queries, 0, passes.length * 2, resolved, 0);
        encoder.copyBufferToBuffer(resolved, 0, staging, 0, size);
        submit.call(device.queue, [encoder.finish()]);
        await staging.mapAsync(GPUMapMode.READ);
        const ticks = new BigUint64Array(staging.getMappedRange());
        const compute = Array(samples).fill(0), render = Array(samples).fill(0);
        for (const [i, pass] of passes.entries()) {
            const delta = ticks[2*i+1] - ticks[2*i];
            if (delta < 0n) invalidQueries = true;
            (pass.compute ? compute : render)[pass.frame] += Number(delta) / 1e6;
        }
        staging.unmap();
        staging.destroy();
        resolved.destroy();
        queries.destroy();
        const total = render.map((value, i) => value + compute[i]);
        return invalidQueries || !total.some(t => t > 0) ? null : {compute, render, total};
    }

    // Submissions are the frame boundary. RAF can run with no drawable, and
    // three.js may submit the compute and graphics passes separately.
    let pending = false, frames = 0, steps = 0, calls = 0, batch, callbackStart;
    const times = [], cpu = [], draws = [];
    const raf = requestAnimationFrame.bind(window);
    window.requestAnimationFrame = callback => raf(t => {
        if (frames >= warm + samples) return;
        if (profile) callbackStart = performance.now();
        try { callback(t); }
        finally { callbackStart = undefined; }
    });
    const compute = GPUComputePassEncoder.prototype, render = GPURenderPassEncoder.prototype;
    const dispatch = compute.dispatchWorkgroups, indexed = render.drawIndexed, direct = render.draw;
    compute.dispatchWorkgroups = function(...args) {
        steps++;
        return dispatch.apply(this, args);
    };
    let poses = 0, flowerParts = 0, surfaceTriangles = 0;
    const trianglesPerFrame = [];
    function observe(args, isIndexed) {
        calls++;
        // The original glTF uses 576 unindexed triangles. Three materializes
        // a sequential index buffer. Require every pose and, when enabled,
        // every shadow caster before accepting a submission.
        if (fox) {
            if (args[0] === 1728) poses += args[1] ?? 1;
            if (poses === count * (shadows ? 2 : 1)) {
                batch = null;
                pending = true;
            }
        } else if (demo === 'marching') {
            // Both extractors share edge vertices. Exclude the cube-map
            // prefilter and display passes and record the changing draw range.
            if (isIndexed && args[0] >= 3000 && args[0] % 3 === 0) {
                surfaceTriangles = args[0] / 3;
                pending = true;
                batch = null;
            }
        } else if (demo === 'scatter') {
            // Include all three meshes, independent of their draw order.
            if (args[0] === 9600 && (args[1] ?? 1) === 1) flowerParts |= 1;
            if (args[0] === 126 && args[1] === count) flowerParts |= 2;
            if (args[0] === 114 && args[1] === count) flowerParts |= 4;
            if (flowerParts === 7) {
                batch = null;
                pending = true;
            }
        } else if (demo === 'instances') {
            if (isIndexed && args[0] === 36 && args[1] === count) {
                batch = null;
                pending = true;
            }
        } else if (isIndexed) {
            const quads = args[0] / 6 * (args[1] ?? 1);
            if (triangles ? args[0] === 3 * count : quads === count || quads === Math.ceil(count / 1024) * 1024) {
                pending = true;
                batch = triangles ? null : args[0] / 6;
            }
        }
    }
    render.draw = function(...args) {
        observe(args, false);
        return direct.apply(this, args);
    };
    render.drawIndexed = function(...args) {
        observe(args, true);
        return indexed.apply(this, args);
    };
    const submit = GPUQueue.prototype.submit;
    GPUQueue.prototype.submit = function(...args) {
        const result = submit.apply(this, args);
        if (!pending || !acquired) return result;
        pending = acquired = false;
        frames++;
        if (frames >= warm && frames <= warm + samples) {
            const now = performance.now();
            times.push(now);
            if (frames === warm) {
                created = allocated = written = 0;
                if (profile && device.features.has('timestamp-query')) {
                    queries = device.createQuerySet({type: 'timestamp', count: queryCapacity});
                }
            } else {
                if (steps !== (demo === 'attractors' ? 1 : 0)) fail('Compute dispatches per frame: ' + steps);
                draws.push(calls);
                if (demo === 'marching') trianglesPerFrame.push(surfaceTriangles);
                if (callbackStart !== undefined) cpu.push(now - callbackStart);
            }
            if (frames === warm + samples) {
                const stats = {times, batch, draws, adapterInfo,
                    trianglesPerFrame: demo === 'marching' ? trianglesPerFrame : undefined,
                    format, width: canvas.width, height: canvas.height,
                    dpr: devicePixelRatio, userAgent: navigator.userAgent,
                    cpu: cpu.length === samples ? cpu : null,
                    memory: profile ? {bufferBytes, peakBufferBytes,
                        measuredBuffersCreated: created, measuredBufferBytesCreated: allocated,
                        measuredQueueWriteBytes: written, wasmLinearBytes: memory?.buffer.byteLength ?? null,
                        jsHeapBytes: performance.memory?.usedJSHeapSize ?? null} : null};
                // The canvas texture expires on return to the browser. Copy
                // once, after the last timing and allocation samples.
                if (checkImage) {
                    const image = document.createElement('canvas');
                    image.width = canvas.width;
                    image.height = canvas.height;
                    image.getContext('2d').drawImage(canvas, 0, 0);
                    window.benchImage = image;
                }
                this.onSubmittedWorkDone().then(readTimings).then(gpu => {
                    window.benchResult = {...stats, gpu};
                }).catch(fail);
            }
        }
        calls = steps = poses = flowerParts = 0;
        return result;
    };
}

// Keep raw arrays in the JSON so runs can be pooled without averaging percentiles.
export function summarize(stats, {engine, demo, shadows, count, warm, samples, profile, commit, galleryBuild}) {
    const {times, width, height, batch, draws, cpu, gpu, ...rest} = stats;
    const expectedBatch = demo !== 'attractors' ? null : engine === 'Swift' ? Math.min(count, 1024) : 1;
    if (width !== 800 || height !== 600 || batch !== expectedBatch || times.length !== samples + 1)
        throw Error('Unexpected measurement: ' + JSON.stringify({width, height, batch, count, samples}));
    const intervals = times.slice(1).map((t, i) => t - times[i]);
    const describe = values => {
        const sorted = [...values].sort((a,b) => a-b);
        const percentile = p => sorted[Math.ceil(p * values.length) - 1];
        return {medianMs: percentile(.5), p95Ms: percentile(.95)};
    };
    return {engine, demo, shadows, count, batch, warm, samples, profile, commit, galleryBuild,
        width, height, ...rest, fps: 1000 * samples / (times.at(-1) - times[0]), ...describe(intervals),
        over25ms: intervals.filter(t => t > 25).length, drawCalls: [...new Set(draws)],
        cpuCallback: cpu && describe(cpu), gpuPasses: gpu && describe(gpu.total),
        intervals, cpu, gpu};
}

// Called inside the browser after the final submission. Pass only a PNG
// between pages. Each engine gets its own fresh WebGPU and app state.
export async function compareFrame({engine, reference}, image = window.benchImage) {
    if (!image || image.width !== 800 || image.height !== 600) throw Error('Missing 800 × 600 benchmark image');
    const {width, height} = image;
    const pixels = image.getContext('2d').getImageData(0, 0, width, height).data;
    let baseline = pixels;
    if (reference) {
        const saved = new Image();
        saved.src = reference.png;
        await saved.decode();
        if (saved.naturalWidth !== width || saved.naturalHeight !== height) throw Error('Image dimensions differ');
        const copy = document.createElement('canvas');
        copy.width = width;
        copy.height = height;
        const context = copy.getContext('2d');
        context.drawImage(saved, 0, 0);
        baseline = context.getImageData(0, 0, width, height).data;
    }
    let total = 0, maximum = 0, changed = 0, over3 = 0, over10 = 0, over32 = 0, nonblack = 0;
    for (let i = 0; i < pixels.length; i += 4) {
        const dr = Math.abs(pixels[i] - baseline[i]);
        const dg = Math.abs(pixels[i+1] - baseline[i+1]);
        const db = Math.abs(pixels[i+2] - baseline[i+2]);
        const delta = Math.max(dr, dg, db);
        total += dr + dg + db;
        maximum = Math.max(maximum, delta);
        if (delta) changed++;
        if (delta > 3) over3++;
        if (delta > 10) over10++;
        if (delta > 32) over32++;
        if (Math.max(pixels[i], pixels[i+1], pixels[i+2]) > 10) nonblack++;
    }
    if (!nonblack) throw Error('Empty benchmark image');
    return {
        png: image.toDataURL(),
        metrics: {reference: reference?.engine ?? engine, nonblack, changed, over3, over10, over32,
            maximum, meanAbsoluteRGB: total / (width * height * 3)}
    };
}
