[stb_image v2.30](../Sources/CThreeImages/stb_image.h) by Sean Barrett and contributors, copied verbatim from [Isomer v0.78.1](https://github.com/AttilaTheFun/isomer/blob/v0.78.1/swift_map/shared/stb_decode/stb_image.h). The header includes the MIT and public domain license alternatives. SHA256 is `594c2fe35d49488b4382dbfaec8f98366defca819d916ac95becf3e75f4200b3`.

Three builds only the PNG and JPEG paths, with private symbols, no filesystem reads and a limit of 16 megapixels per image. Decoded bytes are straight-alpha RGBA8.
