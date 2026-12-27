// Offline companion to PrepareTokyo.swift. Compare this model by the data
// each primitive, skin and animation references, independent of packing.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';

const digest = bytes => createHash('sha256').update(bytes).digest('hex');

function scene(path, unpacked) {
    const file = readFileSync(path);
    const end = 20 + file.readUInt32LE(12);
    const {buffers, bufferViews, accessors, ...doc} = JSON.parse(file.subarray(20, end));
    const bin = file.subarray(end + 8);
    assert.equal(buffers.length, 1);
    assert.equal(buffers[0].byteLength, bin.length);
    function view(index) {
        const {byteOffset = 0, byteLength} = bufferViews[index];
        assert.ok(byteOffset + byteLength <= bin.length);
        return bin.subarray(byteOffset, byteOffset + byteLength);
    }
    for (const image of doc.images) {
        image.bytes = digest(view(image.bufferView));
        delete image.bufferView;
    }
    assert.equal(doc.images.length, 4);
    assert.ok(doc.materials.every(material => !material.normalTexture));

    const used = new Set();
    function resolve(index) {
        used.add(index);
        const {bufferView, byteOffset = 0, ...description} = accessors[index];
        const width = {5126: 4, 5123: 2}[description.componentType] *
            {SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16}[description.type];
        const stride = bufferViews[bufferView].byteStride ?? width;
        const data = view(bufferView);
        assert.ok(width > 0 && stride >= width);
        assert.ok(byteOffset + (description.count - 1) * stride + width <= data.length);
        const hash = createHash('sha256');
        for (let i = 0, start = byteOffset; i < description.count; i++, start += stride) {
            hash.update(data.subarray(start, start + width));
        }
        return {...description, bytes: hash.digest('hex')};
    }

    for (const mesh of doc.meshes) {
        for (const primitive of mesh.primitives) {
            const attributes = primitive.attributes;
            if (unpacked) delete attributes.TANGENT;
            for (const key of Object.keys(attributes)) attributes[key] = resolve(attributes[key]);
            primitive.indices = resolve(primitive.indices);
        }
    }
    for (const skin of doc.skins) skin.inverseBindMatrices = resolve(skin.inverseBindMatrices);
    for (const animation of doc.animations) {
        for (const sampler of animation.samplers) {
            sampler.input = resolve(sampler.input);
            sampler.output = resolve(sampler.output);
        }
    }
    assert.equal(used.size, 547);
    assert.equal(accessors.length - used.size, unpacked ? 71 : 0);
    return doc;
}

assert.deepEqual(scene(process.argv[2], true), scene(process.argv[3], false));
console.log('Verified 547 retained accessors, 4 images and scene metadata.');
