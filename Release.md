The [Three Gallery](https://attilathefun.github.io/three/examples/) now has twelve examples. Try the new scenes on the web, Mac, iPhone or iPad. Choose **FPS** to see frame intervals, draw calls and render resolution.

## Five new examples

- [Multiple animations](https://attilathefun.github.io/three/examples/#fox) plays three clips on separate foxes. Choose one clip to synchronize them.
- [HDR environments](https://attilathefun.github.io/three/examples/#environment) lets you compare four environments and adjust exposure, metalness and roughness.
- [Selective bloom](https://attilathefun.github.io/three/examples/#bloom) lets you choose which objects glow. Use a desktop browser or the native app for this scene.
- [Flower scatter](https://attilathefun.github.io/three/examples/#scatter) grows 2,000 flowers on a knot in three draw calls. Switch between even coverage and UV-weighted sampling.
- [Marching cubes](https://attilathefun.github.io/three/examples/#marching) turns a changing field into a surface. Pause, add walls and lower the threshold to see the shapes merge. While paused, the scene redraws when you change a setting, move the camera or resize the view.

## Website and navigation

The four pages and the full-screen Gallery now share a Wasm build that loads in parts. The [homepage](https://attilathefun.github.io/three/) requests Tokyo’s model, lighting and sky together. On a phone, drag the center of Tokyo to orbit or swipe beside the scene to scroll.

All four navigation tabs fit on small phones and tablets while the page loads. Use Tab to reach playback controls and sidebar choices. Quick Start and Documentation give scrollable Swift examples accessible names.

## Changes for developers

Three now uses Isomer 0.82.1. On the web, Isomer uploads large textures in smaller batches and releases the WebGPU canvas context when a MetalView leaves the page.

Dynamic meshes now reuse vertex and index buffers after earlier frames finish, even when the number of triangles changes.

- Clone a glTF model with `try model.clone()` to animate each copy independently. Copies share static geometry, materials and textures.
- Control the active part of an instanced mesh with `count`. Snapshot consumers should use `DrawPacket.instanceCount` for the number of instances to draw. The backing array can contain inactive transforms and colors.
- Use point lights and directional lights with Lambert and standard materials. Up to three direct lights contribute. One directional light can cast shadows from opaque meshes onto Lambert receivers.
- Handle `SceneError.invalidShadow` and `ToneMapping.neutral` in exhaustive switches. Check reference images for double-sided Lambert materials and glTF files with missing normals. Back faces now receive lighting from the visible side, and the loader can split vertices where faces meet.

## Installation and credits

On Mac, open **Applications → Three** in Shireworks or download the notarized disk image. On iPhone and iPad, install through Shireworks on a device in the development profile or [build and sign the Gallery](https://github.com/AttilaTheFun/three#run-from-source) with your development team. The Gallery requires macOS 14, iOS 17 or iPadOS 17. Open it once to register the installed version with Shireworks. With a shared GitHub sign-in, crash reports can be filed as public issues on the next launch.

Three is an independent Swift port of part of Three.js r188, licensed under [Apache 2.0](https://github.com/AttilaTheFun/three/blob/main/LICENSE). See the [asset credits](https://github.com/AttilaTheFun/three/blob/main/Examples/Gallery/Sources/Gallery/Assets/Credits.md) and [third-party notices](https://github.com/AttilaTheFun/three/tree/main/ThirdParty).
