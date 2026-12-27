import Foundation
import Metal
import Testing
import Three

/// Alternating left and right triangles makes overwritten vertices and
/// same-length index edits observable in the color attachment.
@MainActor private struct DynamicTriangles {
    let camera = OrthographicCamera()
    let scene = Scene()
    let geometry = BoxGeometry()

    init() {
        camera.position.z = 3
        scene.add(Mesh(geometry: geometry, material: MeshBasicMaterial()))
    }

    func pose(flipped: Bool, second: Bool) throws {
        let x: Float = flipped ? 0.5 : -0.5
        func triangle(_ center: Float) -> [Vertex] {
            [Vertex([center - 0.4, -0.5, 0]), Vertex([center + 0.4, -0.5, 0]), Vertex([center, 0.5, 0])]
        }
        geometry.data = try GeometryData(vertices: triangle(x) + triangle(-x),
                                         indices: second ? [3, 4, 5] : [0, 1, 2])
    }

    func check(_ target: RenderTarget, left: Bool) throws {
        let texture = try #require(target.pass.colorAttachments[0].texture)
        func red(_ x: Int) -> UInt8 {
            var bytes = [UInt8](repeating: 0, count: 4)
            bytes.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: 4,
                                 from: MTLRegionMake2D(x, 32, 1, 1), mipmapLevel: 0)
            }
            return bytes[0]
        }
        #expect(red(16) == (left ? 255 : 0))
        #expect(red(48) == (left ? 0 : 255))
    }
}

@Test @MainActor func deferredGeometryCommands() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let model = DynamicTriangles()
    var pending = [(any MTLCommandBuffer, RenderTarget, Bool)]()
    for i in 0..<5 {
        let flipped = i == 1 || i == 2
        let second = i >= 2
        try model.pose(flipped: flipped, second: second)
        let target = try RenderTarget.offscreen(queue: queue, width: 64, height: 64)
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(model.scene, camera: model.camera, into: target, commandBuffer: command)
        #expect(renderer.uploadedBytes == 240 + (i == 0 || i == 2 ? 12 : 0))
        pending.append((command, target, flipped == second))
    }
    // None of these commands had even been committed at the time of the edits.
    for (command, target, left) in pending {
        let completed = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        try model.check(target, left: left)
    }
}

@Test @MainActor func retiredVertexSlots() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let model = DynamicTriangles()
    let (events, completion) = AsyncStream<Bool>.makeStream()
    defer { completion.finish() }
    renderer.onFrameComplete = { result in
        if case .success = result { completion.yield(true) } else { completion.yield(false) }
    }
    var iterator = events.makeAsyncIterator()
    let targets = try (0..<3).map { _ in
        try RenderTarget.offscreen(queue: queue, width: 64, height: 64)
    }
    for batch in 0..<4 {
        for (i, target) in targets.enumerated() {
            try model.pose(flipped: !(batch + i).isMultiple(of: 2), second: false)
            let submitted = try renderer.render(model.scene, camera: model.camera, into: target)
            try #require(submitted)
            if batch >= 2 {
                #expect(renderer.transientAllocations == 0)
                #expect(renderer.uploadedBytes == 240)
            }
        }
        for _ in targets {
            let result = await iterator.next()
            try #require(result == true)
        }
        for (i, target) in targets.enumerated() {
            try model.check(target, left: (batch + i).isMultiple(of: 2))
        }
    }
}

@Test @MainActor func clonedSkinStreams() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Tokyo.glb"))
    let source = try await GLTFLoader().load(data)
    let camera = OrthographicCamera()
    camera.position.z = 2
    let scene = Scene()
    let mixers = try [source.clone(), source.clone()].map { AnimationMixer($0) }
    var meshes = [Mesh]()
    for mixer in mixers {
        try mixer.play()
        let primitive = try #require(mixer.model.nodes[8].children.first as? Mesh)
        let copy = Mesh(geometry: primitive.geometry, material: MeshBasicMaterial())
        scene.add(copy)
        meshes.append(copy)
    }

    let size = meshes[0].geometry.data.vertexCount * GeometryData.stride
    let indices = meshes[0].geometry.data.indices.count * 4
    for frame in 0..<3 {
        for (i, mixer) in mixers.enumerated() {
            try mixer.setTime(Double(i + frame))
            let geometry = meshes[i].geometry.data
            let extent = geometry.maximum - geometry.minimum
            let scale = 0.75 / max(1, extent.max())
            meshes[i].scale = Vector3(repeating: scale)
            meshes[i].position = (geometry.minimum + geometry.maximum) * (-0.5 * scale)
            meshes[i].position.x += i == 0 ? -0.5 : 0.5
        }
        let target = try RenderTarget.offscreen(queue: queue, width: 64, height: 64)
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
        #expect(renderer.drawCount == 2)
        #expect(renderer.uploadedBytes == 2 * (size + (frame == 0 ? indices : 0)))
        let completed = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
    }
}

/// Exercise odd and even index counts across the 16-bit boundary. The last
/// vertex is essential to the triangle, so a truncated index loses the image.
@Test @MainActor func changingTopology() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let model = DynamicTriangles()
    let (events, completion) = AsyncStream<Bool>.makeStream()
    defer { completion.finish() }
    renderer.onFrameComplete = { result in
        if case .success = result { completion.yield(true) } else { completion.yield(false) }
    }
    var iterator = events.makeAsyncIterator()
    let targets = try (0..<3).map { _ in
        try RenderTarget.offscreen(queue: queue, width: 64, height: 64)
    }
    for (batch, count) in [6, 65536, 65537, 65536, 6, 6, 6].enumerated() {
        for (slot, target) in targets.enumerated() {
            let x: Float = (slot + batch).isMultiple(of: 2) ? -0.5 : 0.5
            var vertices = Array(repeating: Vertex([x - 0.4, -0.5, 0]), count: count)
            vertices[1] = Vertex([x + 0.4, -0.5, 0])
            vertices[count - 1] = Vertex([x, 0.5, 0])
            let triangle: [UInt32] = [0, 1, UInt32(count - 1)]
            let doubled = batch == 0 ? slot != 0 : batch.isMultiple(of: 2)
            let indices = doubled ? triangle + triangle : triangle
            model.geometry.data = try GeometryData(vertices: vertices, indices: indices)
            let submitted = try renderer.render(model.scene, camera: model.camera, into: target)
            try #require(submitted)
            let wide = count > 65536 || (batch == 0 && slot == 0)
            let indexBytes = wide ? indices.count * 4 : doubled ? 12 : 8
            #expect(renderer.uploadedBytes == count * GeometryData.stride + indexBytes)
            if batch >= 5 { #expect(renderer.transientAllocations == 0) }
        }
        for _ in targets {
            let result = await iterator.next()
            try #require(result == true)
        }
        for (i, target) in targets.enumerated() {
            try model.check(target, left: (batch + i).isMultiple(of: 2))
        }
    }
}
