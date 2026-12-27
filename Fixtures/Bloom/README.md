# Selective bloom

Open **Selective bloom** or use `?ISO_THREE_DEMO=bloom`. The [shared Swift scene](../../Examples/Gallery/Sources/Gallery/BloomDemo.swift) adapts [webgl_postprocessing_unreal_bloom_selective](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_postprocessing_unreal_bloom_selective.html).

Use a desktop browser for this example. If the shorter edge of the web viewport is under 500 CSS pixels, the gallery shows a notice before initializing the HDR passes. A full-resolution run lost the WebGPU device on a Pixel 3a. The lower-resolution path still needs physical phone validation. Native apps use the compact target limit described below.

Drag to orbit, pinch to zoom and use **Toggle center** to change whether the closest sphere at the center glows. On Apple platforms you can also tap a sphere directly. Edit bloom to adjust the luminance threshold, strength, blur radius and exposure. **Info** shows the actual internal HDR resolution and draw count.

The scene contains 50 reflective spheres with fixed initial positions and colors. For the glow source it temporarily renders spheres outside the bloom layer with a black material, so they still block light from objects behind them. It then renders the full scene in linear HDR and composites a five-level blur pyramid over that image before tone mapping.

The gallery submits a new frame only when a control, camera or viewport changes. Compact layouts limit the internal HDR targets to 480,000 pixels while preserving the aspect ratio and output canvas size. The renderer's `UnrealBloomPass.maximumPixelCount` defaults to nil. Applications can choose their own limit.
