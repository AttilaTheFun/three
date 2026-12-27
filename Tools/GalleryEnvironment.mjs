// Generate the same prefiltered panorama once in the reference renderer.
// The Swift gallery ships its bake. Neither conversion is part of timing.
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

export function addPanorama(modules, upstream) {
    const name = 'venice_sunset_1k.hdr';
    const file = execFileSync('curl', ['-fsSL', '--retry', '2',
        'https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/1k/' + name], {maxBuffer: 4 << 20});
    const hash = createHash('sha256').update(file).digest('hex');
    const checks = readFileSync('Compatibility/Reference/Environment-SHA256SUMS', 'utf8').split('\n');
    if (!checks.includes(hash + '  ' + name)) throw Error('Unexpected panorama data');
    modules.set(name, file);
    modules.set('HDRLoader.js', upstream('examples/jsm/loaders/HDRLoader.js'));
}

export function environmentScene() {
    return `
import { HDRLoader } from './HDRLoader.js';
const panorama = await new HDRLoader().loadAsync('./venice_sunset_1k.hdr');
const generator = new THREE.PMREMGenerator(renderer);
const filtered = generator.fromEquirectangular(panorama);
scene.environment = scene.background = filtered.texture;
generator.dispose();
panorama.dispose();
renderer.toneMapping = THREE.ACESFilmicToneMapping;
const camera = new THREE.PerspectiveCamera(40, innerWidth / innerHeight, 1, 1000);
camera.position.z = 120;
const knot = new THREE.Mesh(new THREE.TorusKnotGeometry(18, 8, 150, 20),
    new THREE.MeshStandardMaterial({metalness: 1, roughness: 0.1}));
scene.add(knot);
let frame = 0;
renderer.setAnimationLoop(() => {
    knot.rotation.y = frame++ * 0.3 / 60;
    renderer.render(scene, camera);
});`;
}
