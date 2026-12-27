import Foundation

/// A set of keyframes that animate the position, rotation or scale of model nodes. The duration
/// is in seconds. Pass the clip’s index to AnimationMixer.play(_:).
public struct AnimationClip: Sendable {
    public let name: String
    public let duration: Float
    let tracks: [Track]

    struct Track: Sendable {
        enum Path: String, Sendable { case translation, scale, rotation }
        let node: Int
        let path: Path
        let times: [Float]
        let values: [SIMD4<Float>]

        @MainActor func sample(at time: Float, into object: Object3D) {
            var low = 0, high = times.count - 1
            while high - low > 1 {
                let mid = (low + high) / 2
                if times[mid] > time { high = mid } else { low = mid }
            }
            let weight = low == high ? 0 : min(1, max(0, (time - times[low]) / (times[high] - times[low])))
            let a = values[low], b = values[high]
            switch path {
            case .translation: object.position = a.xyz + (b.xyz - a.xyz) * weight
            case .scale: object.scale = a.xyz + (b.xyz - a.xyz) * weight
            case .rotation:
                let start = Quaternion(a.x, a.y, a.z, a.w)
                object.quaternion = start.slerp(to: Quaternion(b.x, b.y, b.z, b.w), t: weight)
            }
        }
    }
}

/// Evaluates one glTF clip using absolute seconds. A single pose is applied
/// to the entire skeleton before any of its meshes are deformed.
@MainActor
public final class AnimationMixer {
    public let model: GLTF
    public private(set) var time: Double = 0
    public var loop = true
    public var timeScale: Double = 1
    private var clip: AnimationClip?

    public init(_ model: GLTF) { self.model = model }

    public func play(_ index: Int = 0) throws {
        clip = try model.animations.checked(index, "animation")
        try setTime(0)
    }

    public func update(_ seconds: Double) throws {
        try setTime(time + seconds * timeScale)
    }

    public func setTime(_ seconds: Double) throws {
        guard let clip else { return }
        guard seconds.isFinite else { throw GLTFError.malformed("Animation time") }
        time = seconds
        let duration = Double(clip.duration)
        var sample = min(duration, max(seconds, 0))
        if loop && duration > 0 {
            sample = seconds.truncatingRemainder(dividingBy: duration)
            if sample < 0 { sample += duration }
        }
        for track in clip.tracks { track.sample(at: Float(sample), into: model.nodes[track.node]) }
        try model.updateSkins()
    }
}

extension GLB {
    func animationClips(nodeCount: Int) throws -> [AnimationClip] {
        try (document.animations ?? []).map { animation in
            var tracks: [AnimationClip.Track] = []
            var duration: Float = 0
            for channel in animation.channels {
                let sampler = try animation.samplers.checked(channel.sampler, "animation sampler")
                guard (sampler.interpolation ?? "LINEAR") == "LINEAR",
                      let path = AnimationClip.Track.Path(rawValue: channel.target.path)
                else { throw GLTFError.unsupported("Expected LINEAR transform tracks") }
                guard (0..<nodeCount).contains(channel.target.node) else {
                    throw GLTFError.malformed("Animation node")
                }
                let input = try stream(sampler.input, "SCALAR")
                let output = try stream(sampler.output, path == .rotation ? "VEC4" : "VEC3", count: input.count)
                var times: [Float] = [], values: [SIMD4<Float>] = []
                try bytes.withUnsafeBytes { buffer in
                    for i in 0..<input.count {
                        let time = input.float(buffer, i, 0)
                        let value = path == .rotation ? output.vector4(buffer, i) : SIMD4(output.vector3(buffer, i), 0)
                        guard time.isFinite, time >= 0, time >= (times.last ?? -1),
                              value.x.isFinite, value.y.isFinite, value.z.isFinite, value.w.isFinite
                        else { throw GLTFError.malformed("Animation keys") }
                        // The upstream Tokyo asset has repeated Float timestamps.
                        // Select the last authored value at a coincident key.
                        if times.last == time {
                            values[values.count - 1] = value
                            continue
                        }
                        times.append(time)
                        values.append(value)
                        duration = max(time, duration)
                    }
                }
                tracks.append(.init(node: channel.target.node, path: path, times: times, values: values))
            }
            return AnimationClip(name: animation.name ?? "", duration: duration, tracks: tracks)
        }
    }
}
