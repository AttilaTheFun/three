// Recreate the gallery's dynamic grid using r188 classes. Both renderers
// advance the camera, transforms and palette by one 60 Hz step per frame.
export function instancesScene(count) {
    return `
const count = ${count};
const pixels = new Uint8Array(32 * 32 * 4);
for (let y = 0; y < 32; y++) {
    for (let x = 0; x < 32; x++) {
        const gray = Math.min(x, y, 31 - x, 31 - y) === 0 ? 150 : 255;
        pixels.set([gray, gray, gray, 255], 4 * (x + y * 32));
    }
}
const map = new THREE.DataTexture(pixels, 32, 32);
map.colorSpace = THREE.SRGBColorSpace;
map.magFilter = map.minFilter = THREE.LinearFilter;
map.needsUpdate = true;
const mesh = new THREE.InstancedMesh(new THREE.BoxGeometry(), new THREE.MeshLambertMaterial({map}), count);
const camera = new THREE.PerspectiveCamera(60, innerWidth / innerHeight, 0.1, 100);
const sun = new THREE.DirectionalLight(0xffffff, 2.5);
sun.position.set(-1, 3, 2);
scene.add(mesh, sun, new THREE.AmbientLight(0xffffff, 0.9));
scene.background = new THREE.Color(0xadd8e6);
let seed = 123;
const random = () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) >>> 8) / 16777216;
const width = Math.ceil(Math.sqrt(count)), offset = (width - 1) / 2;
const matrix = new THREE.Matrix4().makeScale(1, 2, 1);
const colors = [], seeds = [];
const palette = [0x00ffff, 0xffff00, 0xff00ff].map(value => new THREE.Color(value));
for (let i = 0; i < count; ++i) {
    matrix.setPosition(offset - Math.floor(i / width), 0, offset - i % width);
    mesh.setMatrixAt(i, matrix);
    const s = 0.5 + random() * 0.5, l = 0.5 + random() * 0.5;
    const spread = (1 - l) * s;
    colors.push(new THREE.Color(l + spread, l - spread, l - spread));
    seeds.push(random());
    mesh.setColorAt(i, colors[i]);
}
mesh.instanceColor.setUsage(THREE.DynamicDrawUsage);
mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
const color = new THREE.Color();
let frame = 0;
renderer.setAnimationLoop(() => {
    const t = frame++ / 60;
    camera.position.set(Math.sin(t / 4) * 10, 8 + Math.cos(t / 2) * 2, Math.cos(t / 4) * 10);
    camera.up.set(Math.sin(t / 400), 1, 0);
    camera.lookAt(-Math.sin(t / 4) * 8, 0, -Math.cos(t / 2) * 8);
    const step = Math.floor(t / 3);
    const fraction = step === 0 ? 0 : 1 - Math.cos(Math.min(2, t - 3 * step) * Math.PI / 4);
    const current = palette[Math.max(step - 1, 0) % 3], next = palette[step % 3];
    for (let i = 0; i < count; ++i) {
        mesh.getMatrixAt(i, matrix);
        const p = matrix.elements;
        p[13] = Math.abs(Math.sin(t * 2 + 3 * seeds[i]));
        mesh.setMatrixAt(i, matrix);
        const inside = p[12] ** 2 + p[13] ** 2 + p[14] ** 2 <= (75 * fraction) ** 2;
        mesh.setColorAt(i, color.copy(colors[i]).multiply(inside ? next : current));
    }
    mesh.instanceColor.needsUpdate = mesh.instanceMatrix.needsUpdate = true;
    renderer.render(scene, camera);
});`;
}
