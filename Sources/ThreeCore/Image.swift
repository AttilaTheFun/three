import CThreeImages
import Foundation

/// Straight-alpha RGBA8. Color interpretation is selected by the material.
public struct DecodedImage: Sendable {
    public let width, height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) throws {
        guard width > 0, height > 0, width <= Int.max / 4 / height,
              pixels.count == width * height * 4 else { throw AssetError.invalidDimension }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(data: Data) throws {
        guard !data.isEmpty, let size = Int32(exactly: data.count) else { throw AssetError.invalidDimension }
        var w: Int32 = 0, h: Int32 = 0
        guard let pixels = data.withUnsafeBytes({ bytes in
            three_decode_rgba(bytes.bindMemory(to: UInt8.self).baseAddress, size, &w, &h)
        }) else { throw AssetError.invalidAttribute("Expected PNG or JPEG") }
        defer { three_free_rgba(pixels) }
        try self.init(width: Int(w), height: Int(h),
                      pixels: Array(UnsafeBufferPointer(start: pixels, count: Int(w) * Int(h) * 4)))
    }
}
