// Run from the repo root with a served Gallery URL. See Fixtures/Attractors.
import { addPanorama, environmentScene } from './GalleryEnvironment.mjs';
import { instancesScene } from './GalleryInstances.mjs';
import { compareFrame, idleCadence, installMetrics, summarize } from './GalleryMetrics.mjs';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const [url, size = '8192', frames = '60', warmup = '15'] = process.argv.slice(2);
const terrain = size === 'terrain', fox = size === 'fox', environment = size === 'environment';
const scatter = size === 'scatter', marching = size === 'marching';
const instances = size === 'instances';
const demo = instances || terrain || fox || environment || scatter || marching ? size : 'attractors';
const shadows = fox && process.env.SHADOWS !== '0';
const count = instances ? 10000 : terrain ? 130050 : fox ? 3 : environment ? 6000 : scatter ? 2000 : marching ? 10 : Number(size);
const samples = Number(frames), warm = Number(warmup);
if (!url || ![count, samples, warm].every(n => Number.isSafeInteger(n) && n > 0) || count > 262144)
    throw Error('Usage: node Tools/GalleryBench.mjs URL [instances, terrain, fox, environment, scatter, marching or particles 1..262144] [samples] [warmup]');
const { commit } = JSON.parse(readFileSync('Compatibility/upstream.json'));
function upstream(path, encoding = 'utf8') {
    return execFileSync('curl', ['-fsSL', '--retry', '2',
        'https://raw.githubusercontent.com/mrdoob/three.js/' + commit + '/' + path],
        {encoding, maxBuffer: 8 << 20});
}

// Keep the actual TSL init, compute and draw. Remove debug helpers, inspector
// and camera input from the timed reference. Use the same fixed camera and seeds.
const source = instances || fox || environment ? null : upstream(marching ? 'examples/webgl_marchingcubes.html'
                                : scatter ? 'examples/webgl_instancing_scatter.html'
                                : terrain ? 'examples/webgl_geometry_terrain_raycast.html'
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

// Use the original scalar field and material on a deterministic 60 Hz clock.
// The camera looks at the origin as it does after OrbitControls initializes.
function marchingScene() {
    return `
import { MarchingCubes } from './MarchingCubes.js';
let camera, light, pointLight, ambientLight;
${section('camera = new THREE.PerspectiveCamera', '// MATERIALS').replace('scene = new THREE.Scene();', '')}
camera.lookAt(0,0,0);
const current_material = 'shiny';
const faces = ['px','nx','py','ny','pz','nz'].map(side => 'castle/' + side + '.jpg');
const reflectionCube = await new THREE.CubeTextureLoader().loadAsync(faces);
const material = new THREE.MeshStandardMaterial({color: 0x9c0000, envMap: reflectionCube, roughness: 0.1, metalness: 1});
const effect = new MarchingCubes(48, material, false, false, 100000);
effect.scale.setScalar(700);
scene.add(effect);
${section('const rainbow', 'function animate')}
let frame = 0;
renderer.setAnimationLoop(() => {
    updateCubes(effect, frame++ / 120, ${count}, true, false, false);
    renderer.render(scene, camera);
});`;
}

// Preserve the original sample, lifecycle and transform updates. Replace the
// wall clock with the frame counter and share the seeded sequence with Swift.
function scatterScene() {
    const code = `import { MeshSurfaceSampler } from './math/MeshSurfaceSampler.js';
import { GLTFLoader } from './loaders/GLTFLoader.js';
THREE.MathUtils.seededRandom(2026);
${section('const api =', 'const loader =')}
const gltf = await new GLTFLoader().loadAsync('./Flower.glb');
${section('const _stemMesh =', 'init();')}
const ${section('camera = new THREE.', 'scene = new THREE.Scene()')}
${section('scene.background =', 'const gui =')}
${section('function resample()', 'function onWindowResize()')}
let frame = 0;
${section('function render()', '</script>')}
renderer.setAnimationLoop(render);`;
    if (!code.includes('Date.now() * 0.001') || !code.includes('.setWeightAttribute('))
        throw Error('Check upstream scatter timing and sampler');
    return code.replaceAll('Math.random()', 'THREE.MathUtils.seededRandom()')
        .replace('.setWeightAttribute(', '.setRandomGenerator(THREE.MathUtils.seededRandom).setWeightAttribute(')
        .replace('Date.now() * 0.001', 'frame++ / 60');
}

function foxScene() {
    return 'const shadows = ' + shadows + ';\n' + readFileSync(new URL('./GalleryFox.mjs', import.meta.url), 'utf8');
}

const html = `<style>body{margin:0}</style><script type="importmap">
{"imports":{"three":"./three.webgpu.js","three/webgpu":"./three.webgpu.js","three/tsl":"./three.tsl.js"}}</script>
<script type="module">
import * as THREE from 'three/webgpu';
const scene = new THREE.Scene();
const renderer = new THREE.WebGPURenderer({antialias:${scatter}});
renderer.setSize(innerWidth, innerHeight);
renderer.setClearColor('#000000');
document.body.appendChild(renderer.domElement);
await renderer.init();
if (!renderer.backend.isWebGPUBackend) throw Error('Expected WebGPU');
${instances ? instancesScene(count) : terrain ? terrainScene() : fox ? foxScene() : environment ? environmentScene() : scatter ? scatterScene() : marching ? marchingScene() : particleScene()}
</script>`;
const modules = new Map();
if (marching) {
    modules.set('MarchingCubes.js', upstream('examples/jsm/objects/MarchingCubes.js'));
    for (const side of ['px','nx','py','ny','pz','nz']) {
        const name = side + '.jpg';
        modules.set('castle/' + name, upstream('examples/textures/cube/SwedishRoyalCastle/' + name, 'buffer'));
    }
}
if (scatter) modules.set('math/MeshSurfaceSampler.js', upstream('examples/jsm/math/MeshSurfaceSampler.js'));
if (fox || scatter) {
    const name = fox ? 'Fox.glb' : 'Flower.glb';
    modules.set(name, readFileSync('Examples/Gallery/Sources/Gallery/Assets/' + name));
    for (const file of ['loaders/GLTFLoader.js', 'utils/SkeletonUtils.js', 'utils/BufferGeometryUtils.js'])
        modules.set(file, upstream('examples/jsm/' + file));
}
if (environment) addPanorama(modules, upstream);
if (terrain) modules.set('ImprovedNoise.js', upstream('examples/jsm/math/ImprovedNoise.js'));
for (const name of ['three.core.js','three.nodes.js','three.webgpu.js','three.tsl.js'])
    modules.set(name, upstream('build/' + name));

const profile = process.env.PROFILE === '1';
const checkImage = process.env.CHECK_IMAGE === '1';
const config = {demo, shadows, count, warm, samples, commit, profile, checkImage, cadence: process.env.CADENCE === '1'};
const engines = demo !== 'attractors' ? ['Swift','three.js'] : ['Swift','Swift-unpacked','three.js'];
if (process.env.JS_FIRST) engines.reverse();
const only = process.env.ENGINE;
if (only && !engines.includes(only)) throw Error('Expected ENGINE from ' + engines.join(', '));
const selected = only ? [only] : engines;
const rounds = Number(process.env.ROUNDS ?? 1);
if (!Number.isSafeInteger(rounds) || rounds < 1) throw Error('Expected positive integer ROUNDS');
const schedule = Array.from({length: rounds}, (_, i) => i % 2 ? selected.toReversed() : selected).flat();

if (process.env.BUNDLE) {
    const { writeBundle } = await import('./GalleryPhone.mjs');
    writeBundle(process.env.BUNDLE, url, {config, schedule, html, modules, installMetrics, summarize, compareFrame, idleCadence});
} else {
    await runDesktop();
}

async function runDesktop() {
    // The served app can come from a different checkout than this runner.
    const galleryBuild = process.env.GALLERY_BUILD;
    const { chromium } = await import('playwright');
    const software = process.env.SWIFTSHADER === '1';
    const browser = await chromium.launch({
        executablePath: process.env.CHROME || undefined,
        args: software ? ['--enable-unsafe-webgpu', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
            '--enable-features=Vulkan', '--use-vulkan=swiftshader', '--ignore-gpu-blocklist'] : []
    });

    let reference;
    async function run(engine) {
        const page = await browser.newPage({viewport: {width: 800, height: 600}, deviceScaleFactor: 1});
        const errors = [];
        try {
            const idle = config.cadence ? await page.evaluate(idleCadence) : undefined;
            page.on('pageerror', e => errors.push(e.message));
            page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
            await page.addInitScript(installMetrics, config);
            const target = new URL(url);
            if (engine === 'three.js') {
                await page.route('http://localhost:18765/**', route => {
                    const name = new URL(route.request().url()).pathname.slice(1);
                    if (!name) return route.fulfill({contentType: 'text/html', body: html});
                    if (!modules.has(name)) return route.abort();
                    const contentType = name.endsWith('.glb') ? 'model/gltf-binary'
                        : name.endsWith('.jpg') ? 'image/jpeg'
                        : name.endsWith('.hdr') ? 'application/octet-stream' : 'text/javascript';
                    return route.fulfill({contentType, body: modules.get(name)});
                });
                await page.goto('http://localhost:18765/');
            } else {
                target.searchParams.set('ISO_THREE_DEMO', demo);
                target.searchParams.set('ISO_THREE_BENCHMARK', '1');
                target.searchParams.set('ISO_THREE_SHADOWS', shadows ? '1' : '0');
                target.searchParams.set('ISO_THREE_POSTER', '1');
                target.searchParams.set('ISO_THREE_COUNT', String(count));
                target.searchParams.set('ISO_THREE_BATCH', engine === 'Swift' ? '1024' : '1');
                await page.goto(target.href);
            }
            await page.waitForFunction(() => window.benchResult || window.benchError, null,
                {timeout: 180000, polling: 200});
            const {stats, error} = await page.evaluate(() => ({stats: window.benchResult, error: window.benchError}));
            if (error || errors.length) throw Error(error ?? errors[0]);
            const result = summarize(stats, {...config, engine, galleryBuild});
            if (checkImage) {
                const {png, metrics} = await page.evaluate(compareFrame, {engine, reference});
                reference ??= {engine, png};
                result.image = metrics;
            }
            console.log(JSON.stringify({...result, idle, software, chrome: browser.version()}));
            if (process.env.CAPTURE) await page.screenshot({path: process.env.CAPTURE + '-' + engine + '.png'});
        } catch (e) {
            throw Error(engine + ': ' + e.message + ' ' + errors.join(' '), {cause:e});
        } finally { await page.close(); }
    }

    try {
        for (const engine of schedule) await run(engine);
    } finally { await browser.close(); }
}
