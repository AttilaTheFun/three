# Native Tokyo reference

The two PNGs are unchanged copies of `screens/macos/tokyo-0.png` and `screens/macos/tokyo-1.png` from the [Three v0.5.1 proof](https://github.com/AttilaTheFun/three/releases/download/v0.5.1/proof.zip), commit `08fc892617c068e3919093ddf1207cb11567239f`. That proof used Apple Metal on the Apple Paravirtual device. The Mac and simulator PNGs were byte-identical. The archive's SHA-256 is `f06db56934d48d4779335462227bf2d3d724b6e029f7f2d8cdaa49f20b46059f`. [SHA256SUMS](SHA256SUMS) pins each extracted image.

For an intentional scene or renderer change, capture replacements by hand on a real Mac, check them against the original WebKit limits, and submit the old and new pictures together for review in a pull request. Record the source commit, device, software versions and hashes. Never regenerate the reference in CI or use Juicebox output as its own reference.
