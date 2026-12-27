# Littlest Tokyo

[Littlest Tokyo](https://sketchfab.com/models/94b24a60dc1b48248de50bf087c0f042) by [Glen Fox (glenatron)](https://sketchfab.com/glenatron) is licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).

The example uses the [Three.js r188 distribution](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/models/gltf/LittlestTokyo.glb). We used glTF Transform CLI 4.5.1 to unpack Draco geometry, remove unused tangents and store vertex attributes separately in Tokyo.glb. The original author and license fields, textures, skin and animation remain embedded. The screenshots show the model rendered with Three's Swift renderer.

The daylight environment was baked from the Three.js r188 Sky at the example's settings. It is covered by the [Three.js MIT license](https://github.com/AttilaTheFun/three/blob/main/ThirdParty/Three.js-LICENSE). See the [asset preparation notes](https://github.com/AttilaTheFun/three/blob/main/Compatibility/Reference/README.md).

# Fox

[Fox](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/6927e3f720516e33929f0361d564a2c075f4b3d2/Models/Fox) comes from the Khronos glTF sample collection. The binary is unchanged.

- Model by PixelMannen (2014), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
- Rigging and animation by tomkranis (2014), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Conversion to glTF by @AsoboStudio and @scurest (2017), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

# HDR environments

[Venice Sunset](https://polyhaven.com/a/venice_sunset) by Greg Zaal, via Poly Haven, is released under [CC0](https://creativecommons.org/publicdomain/zero/1.0/). We converted the 1K HDR panorama to a prefiltered cube map with three.js r188.

The studio and test room use prefiltered lighting generated from [RoomEnvironment](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/jsm/environments/RoomEnvironment.js) and [DebugEnvironment](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/jsm/environments/DebugEnvironment.js) from three.js r188. See the three.js MIT license in Notices.txt. Studio lighting follows the model-viewer reference room.

# Flower

[Flower](https://github.com/mrdoob/three.js/tree/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/models/gltf/Flower) comes from [Kenney’s Nature Pack](https://www.kenney.nl/assets/nature-pack), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Don McCurdy separated the blossom and stem meshes and adjusted their colors. The gallery loads the unmodified GLB from three.js r188 and varies the blossom colors per instance.
