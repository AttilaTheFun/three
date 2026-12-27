// Injected after the common scene and renderer setup in GalleryBench.
// Same asset, camera and light rig as FoxDemo. Use three.js's glTF loader,
// skeleton cloning, animation mixer, GPU skinning and PCF shadow filtering.
import { GLTFLoader } from './loaders/GLTFLoader.js';
import { clone } from './utils/SkeletonUtils.js';

renderer.shadowMap.enabled = shadows;
renderer.shadowMap.type = THREE.PCFShadowMap;
scene.background = new THREE.Color().setRGB(.72, .80, .86, THREE.SRGBColorSpace);
const aspect = innerWidth / innerHeight;
const camera = new THREE.PerspectiveCamera(40, aspect, .1, 120);
const positions = [[-1.23, 0, -.9], [1.23, 0, -.9], [0, 0, 1.2]];
const distance = Math.max(5.7, 7.15 / aspect);
camera.position.set(0, .52 + Math.sin(.5) * distance, Math.cos(.5) * distance);
camera.lookAt(0, .52, 0);

const key = new THREE.DirectionalLight(new THREE.Color(1, .94, .85), 2.6);
key.position.set(-4, 8, 3);
key.castShadow = true;
key.shadow.mapSize.set(1024, 1024);
key.shadow.camera.near = 2;
key.shadow.camera.far = 17;
key.shadow.camera.updateProjectionMatrix();
key.shadow.bias = -.00025;
key.shadow.normalBias = .012;
const rim = new THREE.DirectionalLight(new THREE.Color(.76, .91, 1), 1.7);
rim.position.set(2, 2, -6);
scene.add(key, rim, new THREE.AmbientLight(new THREE.Color(.97, .98, 1), 1.65));
const floor = new THREE.Mesh(new THREE.BoxGeometry(150, .1, 150),
    new THREE.MeshLambertMaterial({color: new THREE.Color(.36, .46, .5)}));
floor.receiveShadow = true;
floor.position.y = -.056;
scene.add(floor);

const asset = await new GLTFLoader().loadAsync('./Fox.glb');
let coat;
const mixers = positions.map((position, i) => {
    const model = clone(asset.scene);
    model.position.set(...position);
    model.rotation.y = -1.1;
    model.scale.setScalar(.014);
    model.traverse(mesh => {
        if (!mesh.isMesh) return;
        coat ??= new THREE.MeshLambertMaterial({map: mesh.material.map, flatShading: true});
        mesh.material = coat;
        mesh.castShadow = mesh.receiveShadow = true;
    });
    scene.add(model);
    const mixer = new THREE.AnimationMixer(model);
    mixer.clipAction(asset.animations[i]).play();
    return mixer;
});
let frame = 0;
renderer.setAnimationLoop(() => {
    for (const mixer of mixers) mixer.setTime(frame / 60);
    renderer.render(scene, camera);
    frame++;
});
