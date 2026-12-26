extension Renderer {
    public nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Draw {
        float4x4 clip;
        float4 tint;
        float4 options;
        float4 inverseX;
        float4 inverseY;
        float4 inverseZ;
        float4 ambient;
        float4 lightDirection;
        float4 lightColor;
        float4 direction2;
        float4 color2;
        float4 direction3;
        float4 color3;
    };

    struct Surface {
        float4 position [[position]];
        float2 uv;
        float3 normal;
        float4 color;
    };

    vertex Surface meshVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                              const device float4 *records [[buffer(2)]],
                              const device float *vertices [[buffer(0)]],
                              constant Draw &draw [[buffer(1)]]) {
        uint i = id * 10u;
        float3 p = float3(vertices[i], vertices[i+1u], vertices[i+2u]);
        float v = vertices[i+7u];
        Surface result;
        uint start = instance * 5u;
        float4 axisX = records[start];
        float4 axisY = records[start+1u];
        float4 axisZ = records[start+2u];
        float4 local = axisX * p.x + axisY * p.y + axisZ * p.z + records[start+3u];
        result.position = draw.clip * local;
        result.color = records[start+4u];
        result.uv = float2(vertices[i+6u], mix(v, 1.0 - v, draw.options.x));
        float3 n = float3(vertices[i+3u], vertices[i+4u], vertices[i+5u]);
        float3 nx = cross(axisY.xyz, axisZ.xyz);
        float3 ny = cross(axisZ.xyz, axisX.xyz);
        float3 nz = cross(axisX.xyz, axisY.xyz);
        n = nx * n.x + ny * n.y + nz * n.z;
        result.normal = float3(dot(draw.inverseX.xyz, n), dot(draw.inverseY.xyz, n), dot(draw.inverseZ.xyz, n));
        return result;
    }

    float encodeChannel(float value) {
        if (value <= 0.0031308) { return value * 12.92; }
        return 1.055 * pow(value, 0.416666667) - 0.055;
    }

    fragment float4 meshFragment(Surface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                 texture2d<float> image [[texture(0)]], sampler linearSampler [[sampler(0)]]) {
        float4 color = image.sample(linearSampler, input.uv) * draw.tint * input.color;
        if (color.a < draw.options.y) { discard_fragment(); }
        if (draw.ambient.w > 0.5) {
            float3 unitNormal = normalize(input.normal);
            float cosine = max(dot(unitNormal, draw.lightDirection.xyz), 0.0);
            float3 irradiance = draw.ambient.rgb + draw.lightColor.rgb * cosine;
            irradiance += draw.color2.rgb * max(dot(unitNormal, draw.direction2.xyz), 0.0);
            irradiance += draw.color3.rgb * max(dot(unitNormal, draw.direction3.xyz), 0.0);
            color = float4(color.rgb * irradiance * 0.318309886, color.a);
        }
        if (draw.options.z > 0.5) {
            color = float4(encodeChannel(color.r), encodeChannel(color.g), encodeChannel(color.b), color.a);
        }
        return float4(color.rgb, mix(1.0, color.a, draw.options.w));
    }
    """
}
