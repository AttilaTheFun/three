# Cube reference

These are test inputs. The gallery and library never load JavaScript from Three.js.
The two initial PNGs in `Fixtures/Cube` were captured with Chrome 157 on Linux arm64 using SwiftShader WebGL, at 512 × 512 CSS and physical pixels. The reference page builds its geometry, projection, materials and transforms with Three.js r188. The exact example parameters and deviations are in `Fixtures/Cube/scene.json`.

To inspect the reference, copy `index.html` to an empty temporary directory. Put the two modules from `build/` at [the pinned commit](https://github.com/mrdoob/three.js/tree/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/build) beside it and verify them with `sha256sum -c` using this directory’s `SHA256SUMS`. Serve the temporary directory over HTTP, then open `/?ISO_THREE_TIME=0` and `/?ISO_THREE_TIME=1` at scale 1. Compare proposed new images in a separate review. CI only reads the checked-in images.

The reference adapts the [MIT-licensed Three.js example](../../ThirdParty/Three.js-LICENSE). The crate pattern is original to Three.
