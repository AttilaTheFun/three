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
    };

    struct Surface {
        float4 position [[position]];
        float2 uv;
        float3 normal;
    };

    vertex Surface meshVertex(uint id [[vertex_id]], const device float *vertices [[buffer(0)]],
                              constant Draw &draw [[buffer(1)]]) {
        uint i = id * 10u;
        float3 p = float3(vertices[i], vertices[i+1u], vertices[i+2u]);
        float v = vertices[i+7u];
        Surface result;
        result.position = draw.clip * float4(p, 1.0);
        result.uv = float2(vertices[i+6u], mix(v, 1.0 - v, draw.options.x));
        float3 n = float3(vertices[i+3u], vertices[i+4u], vertices[i+5u]);
        result.normal = float3(dot(draw.inverseX.xyz, n), dot(draw.inverseY.xyz, n), dot(draw.inverseZ.xyz, n));
        return result;
    }

    float encodeChannel(float value) {
        if (value <= 0.0031308) { return value * 12.92; }
        return 1.055 * pow(value, 0.416666667) - 0.055;
    }

    fragment float4 meshFragment(Surface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                 texture2d<float> image [[texture(0)]], sampler linearSampler [[sampler(0)]]) {
        float4 color = image.sample(linearSampler, input.uv) * draw.tint;
        if (color.a < draw.options.y) { discard_fragment(); }
        if (draw.ambient.w > 0.5) {
            float cosine = max(dot(normalize(input.normal), draw.lightDirection.xyz), 0.0);
            float3 irradiance = draw.ambient.rgb + draw.lightColor.rgb * cosine;
            color = float4(color.rgb * irradiance * 0.318309886, color.a);
        }
        if (draw.options.z > 0.5) {
            color = float4(encodeChannel(color.r), encodeChannel(color.g), encodeChannel(color.b), color.a);
        }
        return float4(color.rgb, mix(1.0, color.a, draw.options.w));
    }
    """
}
