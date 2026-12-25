# Three

Three is a Swift 6 library for building 3D scenes with the [Three.js](https://threejs.org/) programming model. The renderer targets classic Metal on Apple devices and [Isomer](https://github.com/AttilaTheFun/isomer) on the web.

## Rendering probe

With Swift 6.2 or later on a Metal-capable Mac, run the tests and open the gallery from this directory.

```sh
THREE_CAPTURE="$PWD/probe.png" swift test
swift run --package-path Examples/Gallery Gallery
```

Two indexed triangle instances overlap on a blue background. In the offscreen RGBA8 test the left triangle samples an sRGB red value of 128 and writes 55 after conversion to linear space. It sits in front of the green triangle. The test checks the overlap, the green side, the clear color and the depth attachment after resize.

For an iOS simulator build on a Mac with Xcode, run

```sh
cd Examples/Gallery
xcodebuild -project Three.xcodeproj -scheme ThreeGallery -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

On Linux, run `swift test` for portable math tests. With Bazelisk and clang installed, `bazel run //:ShaderChecks` builds the same renderer against Isomer Metal and translates both probe entry points to WGSL. The Bazel build uses Isomer 0.78.1, the release pinned in SwiftPM.

## Package layout

- `ThreeCore` holds portable math, independent of GPU frameworks.
- `Three` exposes the scene API and renders into Metal targets.
- `ThreeIsomer` adapts an Isomer view frame to a render target.

The Apple package targets macOS 13 and iOS 16. The gallery is a separate package. The public API is under development.

## License

Three is licensed under [Apache 2.0](LICENSE). The [Three.js license](ThirdParty/Three.js-LICENSE) applies to material adapted from Three.js. Example assets retain their own licenses.
