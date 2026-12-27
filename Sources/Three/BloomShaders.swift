import Foundation

extension UnrealBloomPass {
    // Merge neighboring Gaussian taps into one linear interpolation. Specialize
    // each radius so the shader needs no dynamic array indexing or loop bound.
    private nonisolated static func blurShader(_ radius: Int) -> String {
        let sigma = Double(radius) / 3
        func weight(_ i: Int) -> Double {
            i < radius ? 0.39894 * exp(-0.5 * Double(i * i) / (sigma * sigma)) / sigma : 0
        }
        var body = """
        fragment float4 blur\(radius)(BloomVertex input [[stage_in]],
                                     texture2d<float> image [[texture(0)]], sampler linearFilter [[sampler(0)]],
                                     constant float4 &stepSize [[buffer(0)]]) {
            float3 sum = image.sample(linearFilter, input.uv).rgb * \(Float(weight(0)));
            float2 offset = float2(0.0);
        """
        for i in stride(from: 1, to: radius, by: 2) {
            let a = weight(i), b = weight(i + 1), total = a + b
            body += """

                offset = stepSize.xy * \(Float(Double(i) + b / total));
                sum += (image.sample(linearFilter, input.uv + offset).rgb
                      + image.sample(linearFilter, input.uv - offset).rgb) * \(Float(total));
            """
        }
        return body + "\n    return float4(sum, 1.0);\n}\n"
    }

    /// The same source is used for native compilation and portability checks.
    public nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    """ + Renderer.colorShader + """

    struct BloomVertex { float4 position [[position]]; float2 uv; };

    vertex BloomVertex bloomVertex(uint id [[vertex_id]]) {
        BloomVertex result;
        float2 uv = float2(float((id << 1u) & 2u), float(id & 2u));
        result.position = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
        result.uv = uv;
        return result;
    }

    fragment float4 bloomBright(BloomVertex input [[stage_in]],
                                texture2d<float> image [[texture(0)]], sampler linearFilter [[sampler(0)]],
                                constant float4 &params [[buffer(0)]]) {
        float3 color = image.sample(linearFilter, input.uv).rgb;
        float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
        return float4(color * smoothstep(params.x, params.x + 0.01, luma), 1.0);
    }

    fragment float4 bloomComposite(BloomVertex input [[stage_in]],
                                   texture2d<float> mip0 [[texture(0)]], texture2d<float> mip1 [[texture(1)]],
                                   texture2d<float> mip2 [[texture(2)]], texture2d<float> mip3 [[texture(3)]],
                                   texture2d<float> mip4 [[texture(4)]], sampler linearFilter [[sampler(0)]],
                                   constant float4 &params [[buffer(0)]]) {
        float2 uv = input.uv;
        float3 glow = mip0.sample(linearFilter, uv).rgb * mix(1.0, 0.2, params.y);
        glow += mip1.sample(linearFilter, uv).rgb * mix(0.8, 0.4, params.y);
        glow += mip2.sample(linearFilter, uv).rgb * 0.6;
        glow += mip3.sample(linearFilter, uv).rgb * mix(0.4, 0.8, params.y);
        glow += mip4.sample(linearFilter, uv).rgb * mix(0.2, 1.0, params.y);
        // Upstream scales the additive contribution by three to retain its historical intensity.
        return float4(glow * (3.0 * params.x), 1.0);
    }

    struct BloomOutput { float4 curve; float4 scale; };
    fragment float4 bloomOutput(BloomVertex input [[stage_in]],
                                texture2d<float> base [[texture(0)]], texture2d<float> selected [[texture(1)]],
                                texture2d<float> blurred [[texture(2)]], sampler linearFilter [[sampler(0)]],
                                constant BloomOutput &params [[buffer(0)]]) {
        float2 uv = input.uv;
        float3 original = base.sample(linearFilter, uv).rgb;
        float3 source = selected.sample(linearFilter, uv).rgb;
        float3 glow = blurred.sample(linearFilter, uv).rgb;
        float3 color = original + source * params.scale.x + glow * params.scale.y;
        return displayColor(float4(color, 1.0), params.curve);
    }

    """ + radii.map { blurShader($0) }.joined(separator: "\n")
}
