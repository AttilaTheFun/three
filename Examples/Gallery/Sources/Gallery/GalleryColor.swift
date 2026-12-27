import Foundation
import Three

/// Decode an sRGB hexadecimal color into Three’s linear working space.
func galleryColor(_ rgb: Int) -> Vector3 {
    func channel(_ shift: Int) -> Float {
        let v = Float((rgb >> shift) & 255) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return [channel(16), channel(8), channel(0)]
}
