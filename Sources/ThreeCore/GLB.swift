import Foundation

/// A problem reading a binary glTF model. The cases distinguish malformed data, unsupported
/// features, required extensions and image decoding failures.
public enum GLTFError: Error, Equatable {
    case malformed(String)
    case unsupported(String)
    case requiredExtension(String)
    case image(Int)
}

extension Array {
    func checked(_ index: Int, _ kind: String) throws -> Element {
        guard indices.contains(index) else { throw GLTFError.malformed(kind) }
        return self[index]
    }
}

/// glTF 2.0 metadata. Decode only the supported subset, and explicitly
/// reject features whose absence would change mesh topology or transforms.
struct GLTFDocument: Decodable {
    struct Asset: Decodable { let version: String }
    struct Buffer: Decodable { let byteLength: Int; let uri: String? }
    struct View: Decodable {
        let buffer, byteLength: Int
        let byteOffset, byteStride: Int?
    }
    struct Accessor: Decodable {
        struct Sparse: Decodable {}
        let bufferView, byteOffset: Int?
        let count, componentType: Int
        let type: String
        let normalized: Bool?
        let sparse: Sparse?
    }
    struct Image: Decodable {
        let bufferView: Int?
        let mimeType, uri: String?
    }
    struct Texture: Decodable { let source: Int; let sampler: Int? }
    struct Sampler: Decodable {
        let minFilter, magFilter, wrapS, wrapT: Int?
        func sampling() throws -> TextureSampling {
            func wrap(_ code: Int?) throws -> TextureSampling.Wrap {
                switch code ?? 10497 {
                case 10497: return .repeatUV
                case 33071: return .clampToEdge
                case 33648: return .mirroredRepeat
                default: throw GLTFError.malformed("Texture wrap")
                }
            }
            let min = minFilter ?? 9987, mag = magFilter ?? 9729
            guard [9728, 9729, 9984, 9985, 9986, 9987].contains(min), mag == 9728 || mag == 9729 else {
                throw GLTFError.malformed("Texture filter")
            }
            return try TextureSampling(wrapS: wrap(wrapS), wrapT: wrap(wrapT),
                                       min: min.isMultiple(of: 2) ? .nearest : .linear,
                                       mag: mag == 9728 ? .nearest : .linear,
                                       mip: min < 9984 ? nil : (min < 9986 ? .nearest : .linear))
        }
    }
    let samplers: [Sampler]?
    struct Map: Decodable { let index: Int; let texCoord: Int? }
    struct Material: Decodable {
        struct PBR: Decodable {
            let baseColorFactor: [Float]?
            let baseColorTexture: Map?
            let metallicFactor, roughnessFactor: Float?
        }
        let pbrMetallicRoughness: PBR?
        let doubleSided: Bool?
        let alphaMode: String?
        let alphaCutoff: Float?
        let emissiveFactor: [Float]?
        let occlusionTexture, emissiveTexture: Map?
    }
    struct Primitive: Decodable {
        let indices, material, mode: Int?
        let attributes: [String: Int]
        let targets: [[String: Int]]?
    }
    struct Mesh: Decodable { let primitives: [Primitive] }
    struct Node: Decodable {
        let name: String?
        let children: [Int]?
        let mesh, skin: Int?
        let matrix, translation, rotation, scale: [Float]?
    }
    struct Scene: Decodable { let nodes: [Int]?; let name: String? }
    struct Animation: Decodable {
        struct Channel: Decodable {
            struct Target: Decodable { let node: Int; let path: String }
            let sampler: Int
            let target: Target
        }
        struct Sampler: Decodable {
            let input, output: Int
            let interpolation: String?
        }
        let name: String?
        let channels: [Channel]
        let samplers: [Sampler]
    }
    struct Skin: Decodable {
        let inverseBindMatrices: Int?
        let joints: [Int]
    }
    let animations: [Animation]?
    let skins: [Skin]?
    let asset: Asset
    let extensionsRequired: [String]?
    let buffers: [Buffer]?
    let bufferViews: [View]?
    let accessors: [Accessor]?
    let images: [Image]?
    let textures: [Texture]?
    let materials: [Material]?
    let meshes: [Mesh]?
    let nodes: [Node]?
    let scenes: [Scene]?
    let scene: Int?
}

struct GLB: Sendable {
    let document: GLTFDocument
    let bytes: Data

    init(_ data: Data) throws {
        // Every integer read below is bounded before conversion to Wasm Int.
        func u32(_ offset: Int) throws -> UInt32 {
            guard offset >= 0, offset <= data.count - 4 else { throw GLTFError.malformed("Truncated header") }
            return data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        guard try u32(0) == 0x46546c67, try u32(4) == 2, try u32(8) == data.count else {
            throw GLTFError.malformed("GLB 2 header")
        }
        var cursor = 12
        func chunk(_ expected: UInt32) throws -> Data {
            guard let count = try Int(exactly: u32(cursor)), count % 4 == 0,
                  cursor <= data.count - 8, count <= data.count - 8 - cursor,
                  try u32(cursor + 4) == expected else { throw GLTFError.malformed("GLB chunk") }
            cursor += 8
            let start = cursor
            cursor += count
            return data.subdata(in: (data.startIndex + start)..<(data.startIndex + cursor))
        }
        let json = try chunk(0x4e4f534a)
        do { document = try JSONDecoder().decode(GLTFDocument.self, from: json) }
        catch { throw GLTFError.malformed("glTF JSON: \(error)") }
        guard document.asset.version == "2.0" else { throw GLTFError.unsupported("glTF version") }
        if let name = document.extensionsRequired?.first { throw GLTFError.requiredExtension(name) }
        guard let buffers = document.buffers, buffers.count == 1, buffers[0].uri == nil else {
            throw GLTFError.unsupported("Expected one embedded buffer")
        }
        let bin = try chunk(0x004e4942)
        let length = buffers[0].byteLength
        guard cursor == data.count, length >= 0, length <= bin.count, bin.count - length <= 3 else {
            throw GLTFError.malformed("BIN length")
        }
        bytes = bin.prefix(length)
    }

    func view(_ index: Int) throws -> (Range<Int>, Int?) {
        let view = try (document.bufferViews ?? []).checked(index, "bufferView")
        let start = view.byteOffset ?? 0
        guard view.buffer == 0, start >= 0, view.byteLength > 0, start <= bytes.count - view.byteLength else {
            throw GLTFError.malformed("bufferView range")
        }
        if let stride = view.byteStride, !(4...252).contains(stride) || stride % 4 != 0 {
            throw GLTFError.malformed("byteStride")
        }
        return (start..<(start + view.byteLength), view.byteStride)
    }

    struct Stream {
        let start, count, stride, componentType: Int

        func uint(_ bytes: UnsafeRawBufferPointer, _ i: Int, _ channel: Int = 0) -> UInt32 {
            let at = start + i * stride
            switch componentType {
            case 5121: return UInt32(bytes[at + channel])
            case 5123: return UInt32(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: at + channel * 2, as: UInt16.self)))
            default: return UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: at + channel * 4, as: UInt32.self))
            }
        }
        func float(_ bytes: UnsafeRawBufferPointer, _ i: Int, _ channel: Int) -> Float {
            Float(bitPattern: uint(bytes, i, channel))
        }
        func vector4(_ bytes: UnsafeRawBufferPointer, _ i: Int, _ offset: Int = 0) -> SIMD4<Float> {
            [float(bytes, i, offset), float(bytes, i, offset+1), float(bytes, i, offset+2), float(bytes, i, offset+3)]
        }
        func vector3(_ bytes: UnsafeRawBufferPointer, _ i: Int) -> Vector3 {
            [float(bytes, i, 0), float(bytes, i, 1), float(bytes, i, 2)]
        }
        func vector2(_ bytes: UnsafeRawBufferPointer, _ i: Int) -> SIMD2<Float> {
            [float(bytes, i, 0), float(bytes, i, 1)]
        }
    }

    func stream(_ index: Int, _ shape: String, unsigned: Bool = false, count: Int? = nil) throws -> Stream {
        let a = try (document.accessors ?? []).checked(index, "accessor")
        guard a.sparse == nil, let viewIndex = a.bufferView else { throw GLTFError.unsupported("Sparse accessor") }
        let (range, step) = try view(viewIndex)
        guard a.type == shape, a.normalized != true, a.count > 0,
              count == nil || a.count == count else { throw GLTFError.malformed("Accessor shape or count") }
        let size: Int
        switch (unsigned, a.componentType) {
        case (true, 5121): size = 1
        case (true, 5123): size = 2
        case (true, 5125), (false, 5126): size = 4
        default: throw GLTFError.unsupported("Accessor component \(a.componentType)")
        }
        let channels: Int
        switch shape {
        case "SCALAR": channels = 1
        case "VEC2": channels = 2
        case "VEC3": channels = 3
        case "VEC4": channels = 4
        case "MAT4": channels = 16
        default: throw GLTFError.unsupported(shape)
        }
        let offset = a.byteOffset ?? 0, length = channels * size
        let stride = step ?? length
        guard stride >= length, offset >= 0, offset <= range.count - length,
              offset % size == 0, range.lowerBound % size == 0,
              a.count - 1 <= (range.count - length - offset) / stride else {
            throw GLTFError.malformed("Accessor range")
        }
        return Stream(start: range.lowerBound + offset, count: a.count, stride: stride, componentType: a.componentType)
    }
}
