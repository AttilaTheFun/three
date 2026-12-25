# Three

Three is a Swift 6 library for building 3D scenes with the [Three.js](https://threejs.org/) programming model. The renderer targets classic Metal on Apple devices and [Isomer](https://github.com/AttilaTheFun/isomer) on the web.

This repository is at the package setup stage. There is no released API yet.

## Package layout

- `ThreeCore` holds portable math, scene objects and CPU assets.
- `Three` exposes the scene API and renders into Metal targets.
- `ThreeIsomer` adapts an Isomer view frame to a render target.

The package targets Swift 6.2, macOS 13 and iOS 16. The gallery will live outside the library package.

## License

Three is licensed under [Apache 2.0](LICENSE). The [Three.js license](ThirdParty/Three.js-LICENSE) applies to material adapted from Three.js. Example assets retain their own licenses.
