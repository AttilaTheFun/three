Three brings the Three.js scene model to Swift 6. This first release includes perspective and orthographic cameras, indexed meshes, basic and Lambert materials, environment lighting, instancing, picking and an embedded GLB loader.

[Explore Littlest Tokyo](https://attilathefun.github.io/three/app/) in a WebGPU browser or download the gallery for iPhone, iPad or Mac. Drag to orbit, zoom in on the shops and pause as the tram passes. The gallery shares its Swift scene and Metal shaders across Apple Metal and Isomer's WebGPU backend. The gallery requires macOS 14, iOS 17 or iPadOS 17 or later. The Mac disk image contains the notarized app. The IPA runs on devices in its development profile.

The Apple gallery reports its installed build to Shireworks. Shake the device or choose Help → Report a Bug on Mac to file a report. With a shared GitHub sign-in, the gallery can automatically file crash reports as public issues on its next launch.

The Three library continues to support macOS 13 and iOS 16 or later.

See the [Swift example and capability table](https://github.com/AttilaTheFun/three#draw-a-scene) for supported features and limitations. This is an independent port of a subset of Three.js r188. Animation support covers one linear glTF clip with four skin weights per vertex.

[Littlest Tokyo](https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042) by Glen Fox is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The gallery uses unpacked geometry and a sky prepared from Three.js. Three is licensed under Apache 2.0. [Third-party notices](https://github.com/AttilaTheFun/three/tree/main/ThirdParty) cover the model, Three.js and stb_image.
