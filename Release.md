[Documentation](https://attilathefun.github.io/three/documentation/) and [Examples](https://attilathefun.github.io/three/examples/) now respond to taps in Safari. Previously, a page could look ready while the sidebar stayed unresponsive.

On a narrow screen, choose **Browse +** to open the menu. On a wide screen, use the sidebar directly. You can open a guide or example while Swift is still loading. Search, symbol details and interactive graphics become available when the app starts. Existing links to symbols still work.

## For developers

Three now lets a Bazel project that depends on it select its own Swift toolchain and optional Wasm SDK. The Gallery uses Isomer 0.85.1.

## Installation and credits

On Mac, open **Applications → Three** in Shireworks or download the notarized disk image. On iPhone and iPad, install through Shireworks on a device in the development profile or [build and sign the Gallery](https://github.com/AttilaTheFun/three#run-from-source) with your development team. The Gallery requires macOS 14, iOS 17 or iPadOS 17. Open it once to register the installed version with Shireworks. With a shared GitHub sign-in, crash reports can be filed as public issues on the next launch.

Three is an independent Swift port of part of Three.js r188, licensed under [Apache 2.0](https://github.com/AttilaTheFun/three/blob/main/LICENSE). See the [asset credits](https://github.com/AttilaTheFun/three/blob/main/Examples/Gallery/Sources/Gallery/Assets/Credits.md) and [third-party notices](https://github.com/AttilaTheFun/three/tree/main/ThirdParty).
