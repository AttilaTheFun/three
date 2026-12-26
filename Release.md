Three brings the Three.js scene model to Swift 6. The first release includes the **Littlest Tokyo** gallery for **Mac, iPhone, iPad and the web**. Drag to orbit, zoom in on the shops, or pause as the tram passes. The same Swift scene and Metal shaders run on Apple Metal and on Isomer’s WebGPU backend.

## Try the gallery

- **Web** — [Open Littlest Tokyo](https://attilathefun.github.io/three/app/) in a WebGPU browser.
- **Mac** — Choose **Applications → Three** in Shireworks or download the notarized disk image. Requires macOS 14 or later.
- **iPhone and iPad** — Install Three through Shireworks on a device listed in the development profile. Requires iOS 17 or iPadOS 17 or later. For other devices, [build the gallery in Xcode](https://github.com/AttilaTheFun/three#run-from-source).

Launch Three once after installation. Shireworks Kit records the installed version so it appears in Applications on Mac and iPhone. To report a bug, shake the device or choose Help → Report a Bug on Mac. With a shared GitHub sign-in, the gallery can automatically file crash reports as public issues on its next launch.

## Build with Three

The Swift package supports macOS 13 and iOS 16 or later. It includes perspective and orthographic cameras, indexed meshes, basic and Lambert materials, environment lighting, instancing, picking and an embedded GLB loader. Shireworks Kit is a dependency of the Apple gallery alone.

See [how to add the package](https://github.com/AttilaTheFun/three#add-three-to-a-swift-package) and the [Swift example and capability table](https://github.com/AttilaTheFun/three#draw-a-scene) for supported features and limitations. This is an independent port of a subset of Three.js r188. Animation support covers one linear glTF clip with four skin weights per vertex.

[Littlest Tokyo](https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042) by Glen Fox is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The gallery uses unpacked geometry and a sky prepared from Three.js. Three is licensed under Apache 2.0. [Third-party notices](https://github.com/AttilaTheFun/three/tree/main/ThirdParty) cover the model, Three.js and stb_image.
