// Run from the repo root with a served Gallery URL. See Fixtures/Attractors.
import { chromium } from 'playwright';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const [url, size = '8192', frames = '60', warmup = '15'] = process.argv.slice(2);
const terrain = size === 'terrain';
const count = terrain ? 130050 : Number(size), samples = Number(frames), warm = Number(warmup);
if (!url || ![count, samples, warm].every(n => Number.isSafeInteger(n) && n > 0) || count > 262144)
    throw Error('Usage: node Tools/GalleryBench.mjs URL [terrain or particles 1..262144] [samples] [warmup]');
const { commit } = JSON.parse(readFileSync('Compatibility/upstream.json'));
function upstream(path) {
    return execFileSync('curl', ['-fsSL', '--retry', '2',
        'https://raw.githubusercontent.com/mrdoob/three.js/' + commit + '/' + path],
        {encoding: 'utf8', maxBuffer: 8 << 20});
}

// Keep the actual TSL init, compute and draw. Remove debug helpers, inspector
// and camera input from the timed reference. Use the same fixed camera and seeds.
const source = upstream(terrain ? 'examples/webgl_geometry_terrain_raycast.html'
                                : 'examples/webgpu_tsl_compute_attractors_particles.html');
function section(start, end) {
    const a = source.indexOf(start), b = source.indexOf(end, a);
    if (a < 0 || b < 0) throw Error('Check upstream section ' + start);
    return source.slice(a, b);
}
function particleScene() {
    const seeds = [124153, 2159041, 4903747, 7197041, 9324733, 13548139];
    const particles = section('const material = new THREE.SpriteNodeMaterial', '// debug')
        .replaceAll('Math.random() * 0xffffff', () => String(seeds.shift()));
    if (seeds.length || particles.includes('undefined')) throw Error('Check upstream seed offsets');
    return `${section('import { float', 'import { Inspector')}
const camera = new THREE.PerspectiveCamera(25, innerWidth / innerHeight, 0.1, 100);
camera.position.set(3,5,8);
camera.lookAt(0,0,0);
${section('const attractorsPositions', 'const attractors =')}
let updateCompute;
const count = ${count};
${particles}
renderer.setAnimationLoop(() => { renderer.compute(updateCompute); renderer.render(scene, camera); });
`;
}

// Use WebGPU for both sides. Retain the upstream grid, lighting and raycast,
// omitting its randomized canvas enlargement and debug overlays.
function terrainScene() {
    return `
import { ImprovedNoise } from './ImprovedNoise.js';
const camera = new THREE.PerspectiveCamera(60, innerWidth / innerHeight, 10, 20000);
scene.background = new THREE.Color(0xbfd1e5);
const worldWidth = 256, worldDepth = 256;
let mesh, texture;
${section('function generateHeight', '// Scaled 4x').replace('Math.random() * 100','12.34')}
    return canvas;
}
const data = generateHeight(256,256);
const focus = data[32896] + 500;
camera.position.set(2000, focus + 2000, 0);
camera.lookAt(0,focus,0);
camera.updateMatrixWorld();
${section('const geometry = new THREE.PlaneGeometry', 'const geometryHelper')}
texture.generateMipmaps = false;
texture.minFilter = THREE.LinearFilter;
const ray = new THREE.Raycaster();
ray.setFromCamera(new THREE.Vector2(), camera);
const hit = ray.intersectObject(mesh)[0];
const cone = new THREE.ConeGeometry(20,100,3).translate(0,50,0);
const marker = new THREE.Mesh(cone,new THREE.MeshBasicMaterial({color:0x26f1ff}));
marker.position.copy(hit.point);
marker.quaternion.setFromUnitVectors(new THREE.Vector3(0,1,0), hit.face.normal);
scene.add(marker);
renderer.setAnimationLoop(() => renderer.render(scene,camera));`;
}

const html = `<style>body{margin:0}</style><script type="importmap">
{"imports":{"three":"./three.webgpu.js","three/webgpu":"./three.webgpu.js","three/tsl":"./three.tsl.js"}}</script>
<script type="module">
import * as THREE from 'three/webgpu';
const scene = new THREE.Scene();
const renderer = new THREE.WebGPURenderer({antialias:false});
renderer.setSize(innerWidth, innerHeight);
renderer.setClearColor('#000000');
document.body.appendChild(renderer.domElement);
await renderer.init();
if (!renderer.backend.isWebGPUBackend) throw Error('Expected WebGPU');
${terrain ? terrainScene() : particleScene()}
</script>`;
const modules = new Map();
if (terrain) modules.set('ImprovedNoise.js', upstream('examples/jsm/math/ImprovedNoise.js'));
for (const name of ['three.core.js','three.nodes.js','three.webgpu.js','three.tsl.js'])
    modules.set(name, upstream('build/' + name));

const software = process.env.SWIFTSHADER === '1';
const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined,
    args: software ? ['--enable-unsafe-webgpu', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
        '--enable-features=Vulkan', '--use-vulkan=swiftshader', '--ignore-gpu-blocklist'] : []
});

async function run(engine) {
    const page = await browser.newPage({viewport: {width: 800, height: 600}, deviceScaleFactor: 1});
    const errors = [];
    try {
        page.on('pageerror', e => errors.push(e.message));
        page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
        await page.addInitScript(({terrain, count, samples, warm}) => {
            // Count only a submission containing the particle draw. RAF also
            // fires on skipped drawables, and three.js submits compute separately.
            if (!window.GPUQueue) {
                window.benchError = 'WebGPU unavailable';
                return;
            }
            const render = GPURenderPassEncoder.prototype;
            const draw = render.drawIndexed, submit = GPUQueue.prototype.submit;
            const dispatch = GPUComputePassEncoder.prototype.dispatchWorkgroups;
            const times = [];
            let pending = false, steps = 0, draws = 0;
            // Stop the two animation loops at the same simulation step for captures.
            const raf = window.requestAnimationFrame.bind(window);
            window.requestAnimationFrame = callback => raf(t => {
                if (draws < warm + samples) callback(t);
            });
            GPUComputePassEncoder.prototype.dispatchWorkgroups = function(...args) {
                steps++;
                return dispatch.apply(this, args);
            };
            render.drawIndexed = function(...args) {
                const quads = args[0] / 6 * (args[1] ?? 1);
                if (terrain ? args[0] === 3 * count : quads === count || quads === Math.ceil(count / 1024) * 1024) {
                    pending = true;
                    window.batchSize = terrain ? null : args[0] / 6;
                }
                return draw.apply(this, args);
            };
            GPUQueue.prototype.submit = function(...args) {
                const result = submit.apply(this, args);
                if (!pending) return result;
                pending = false;
                draws++;
                if (draws >= warm && draws <= warm + samples) {
                    if (steps !== (terrain ? 0 : 1) && draws > warm) window.benchError = 'Compute passes per frame: ' + steps;
                    times.push(performance.now());
                    if (times.length === samples + 1)
                        this.onSubmittedWorkDone().then(() => { window.benchTimes = times; });
                }
                steps = 0;
                return result;
            };
        }, {terrain, count, samples, warm});
        const target = new URL(url);
        if (engine === 'three.js') {
            await page.route('http://localhost:18765/**', route => {
                const name = new URL(route.request().url()).pathname.slice(1);
                if (!name) return route.fulfill({contentType: 'text/html', body: html});
                if (!modules.has(name)) return route.abort();
                return route.fulfill({contentType: 'text/javascript', body: modules.get(name)});
            });
            await page.goto('http://localhost:18765/');
        } else {
            target.searchParams.set('ISO_THREE_DEMO', terrain ? 'terrain' : 'attractors');
            target.searchParams.set('ISO_THREE_POSTER', '1');
            target.searchParams.set('ISO_THREE_COUNT', size);
            target.searchParams.set('ISO_THREE_BATCH', engine === 'Swift' ? '1024' : '1');
            await page.goto(target.href);
        }
        await page.waitForFunction(() => window.benchTimes || window.benchError, null,
            {timeout: 180000, polling: 200});
        const {times, error, canvas, batch} = await page.evaluate(() => ({
            times: window.benchTimes, batch: window.batchSize, error: window.benchError,
            canvas: [...document.querySelectorAll('canvas')].some(c => c.width === 800 && c.height === 600)
        }));
        const expectedBatch = terrain ? null : engine === 'Swift' ? Math.min(count, 1024) : 1;
        if (!canvas || error || errors.length || batch !== expectedBatch)
            throw Error([error, 'canvas=' + canvas, 'batch=' + batch].join(' '));
        const intervals = times.slice(1).map((t, i) => t - times[i]);
        const sorted = [...intervals].sort((a,b) => a-b);
        const percentile = p => sorted[Math.ceil(p * samples) - 1];
        const fps = 1000 * samples / (times.at(-1) - times[0]);
        console.log(JSON.stringify({engine, demo: terrain ? 'terrain' : 'attractors', count, batch, warm, samples, software, chrome: browser.version(), commit,
            fps, medianMs: percentile(.5), p95Ms: percentile(.95), intervals}));
        if (process.env.CAPTURE) await page.screenshot({path: process.env.CAPTURE + '-' + engine + '.png'});
    } catch (e) {
        throw Error(engine + ': ' + e.message + ' ' + errors.join(' '), {cause:e});
    } finally { await page.close(); }
}

try {
    const engines = terrain ? ['Swift','three.js'] : ['Swift','Swift-unpacked','three.js'];
    if (process.env.JS_FIRST) engines.reverse();
    const only = process.env.ENGINE;
    if (only && !engines.includes(only)) throw Error('Expected ENGINE from ' + engines.join(', '));
    for (const engine of only ? [only] : engines) await run(engine);
} finally { await browser.close(); }
