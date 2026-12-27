The [Three homepage](https://attilathefun.github.io/three/) now opens with a still of Littlest Tokyo from the same camera as the live scene. The tram starts from that pose when the first frame is ready. With Reduce Motion enabled, choose **Play** to start it.

## A steadier first view

The homepage, [Quick Start](https://attilathefun.github.io/three/quick-start/), [Documentation](https://attilathefun.github.io/three/documentation/) and [Examples](https://attilathefun.github.io/three/examples/) now use responsive HTML generated from Swift by Isomer 0.83.1. The page follows the width of the window while Swift loads, including widths between tablet and desktop layouts.

The transparent poster works in light and dark mode. If WebGPU is unavailable, the still remains visible and you can continue reading the guides and browsing the source examples.

## For developers

The [startup measurement guide](https://github.com/AttilaTheFun/three/blob/main/Tools/SiteStartup.md) explains how to trace a cold visit and a repeat visit through deferred Wasm downloads, rendering and the first interaction. Gallery benchmarks can also measure the browser’s idle animation rate to interpret frame intervals on high-refresh displays.

## Installation and credits

On Mac, open **Applications → Three** in Shireworks or download the notarized disk image. On iPhone and iPad, install through Shireworks on a device in the development profile or [build and sign the Gallery](https://github.com/AttilaTheFun/three#run-from-source) with your development team. The Gallery requires macOS 14, iOS 17 or iPadOS 17. Open it once to register the installed version with Shireworks. With a shared GitHub sign-in, crash reports can be filed as public issues on the next launch.

Three is an independent Swift port of part of Three.js r188, licensed under [Apache 2.0](https://github.com/AttilaTheFun/three/blob/main/LICENSE). See the [asset credits](https://github.com/AttilaTheFun/three/blob/main/Examples/Gallery/Sources/Gallery/Assets/Credits.md) and [third-party notices](https://github.com/AttilaTheFun/three/tree/main/ThirdParty).
