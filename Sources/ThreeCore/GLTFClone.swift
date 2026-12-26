extension GLTF {
    /// Copy a loaded model at its current local pose, ready for a new mixer.
    /// Joints and deforming geometries are independent. The clips, bind data,
    /// static geometries, materials and textures are shared. Editing a shared
    /// material affects every copy. The new scene starts without a parent.
    ///
    /// Throws if a modified hierarchy contains objects outside the loaded
    /// node and mesh graph that this operation cannot reproduce.
    public func clone() throws -> GLTF {
        let copy = Scene()
        let groups: [Object3D] = nodes.map { _ in Group() }
        var mapped = [UInt64: Object3D]()
        for (node, group) in zip(nodes, groups) { mapped[node.id] = group }
        let deforming = Set(skins.map { $0.mesh.id })
        let unsupported = GLTFError.unsupported("Cannot clone a modified glTF hierarchy")

        func copyState(_ source: Object3D, to target: Object3D) {
            target.name = source.name
            target.visible = source.visible
            target.layers = source.layers
            target.renderOrder = source.renderOrder
            target.position = source.position
            target.scale = source.scale
            target.rotation = source.rotation
            target.quaternion = source.quaternion
        }

        // Start with the indexed nodes, including those outside the selected
        // scene. Animation tracks address them by index, not by traversal order.
        for (source, target) in zip([scene] + nodes, [copy] + groups) {
            if source !== scene, let parent = source.parent, parent !== scene, mapped[parent.id] == nil {
                throw unsupported
            }
            copyState(source, to: target)
            for child in source.children {
                if let group = mapped[child.id] {
                    guard target.add(group) else { throw unsupported }
                } else if let mesh = child as? Mesh, type(of: mesh) == Mesh.self, mesh.children.isEmpty {
                    let geometry = deforming.contains(mesh.id) ? mesh.geometry.clone() : mesh.geometry
                    let replica = Mesh(geometry: geometry, material: mesh.material)
                    copyState(mesh, to: replica)
                    replica.castShadow = mesh.castShadow
                    replica.receiveShadow = mesh.receiveShadow
                    mapped[mesh.id] = replica
                    target.add(replica)
                } else { throw unsupported }
            }
        }

        let bindings = try skins.map { skin -> Skin in
            guard let mesh = mapped[skin.mesh.id] as? Mesh else { throw unsupported }
            let joints = try skin.joints.map { joint -> Object3D in
                guard let node = mapped[joint.id] else { throw unsupported }
                return node
            }
            return Skin(mesh: mesh, bind: skin.bind, joints: joints,
                        inverseBind: skin.inverseBind, weights: skin.weights,
                        generateFaceNormals: skin.generateFaceNormals)
        }
        let result = GLTF(scene: copy, nodes: groups, animations: animations, skins: bindings)
        try result.updateSkins()
        return result
    }
}
