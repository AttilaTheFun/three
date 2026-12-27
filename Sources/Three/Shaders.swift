extension ToneMapping {
    var shaderMode: Float {
        switch self {
        case .none: 0
        case .acesFilmic: 1
        case .neutral: 2
        }
    }
}

extension Renderer {
    nonisolated static let colorShader = """

    float encodeChannel(float value) {
        if (value <= 0.0031308) { return value * 12.92; }
        return 1.055 * pow(value, 0.416666667) - 0.055;
    }

    float3 encodeColor(float3 color, float manual) {
        if (manual > 0.5) {
            return float3(encodeChannel(color.r), encodeChannel(color.g), encodeChannel(color.b));
        }
        return color;
    }

    float3 aces(float3 c) {
        float3 v = float3(dot(c, float3(0.59719, 0.35458, 0.04823)),
                          dot(c, float3(0.07600, 0.90834, 0.01566)),
                          dot(c, float3(0.02840, 0.13383, 0.83777))) / 0.6;
        float3 a = v * (v + float3(0.0245786)) - float3(0.000090537);
        float3 b = v * (0.983729 * v + float3(0.4329510)) + float3(0.238081);
        float3 fit = a / b;
        float3 outRGB = float3(dot(fit, float3(1.60475, -0.53108, -0.07367)),
                               dot(fit, float3(-0.10208, 1.10813, -0.00605)),
                               dot(fit, float3(-0.00327, -0.07276, 1.07602)));
        return clamp(outRGB, float3(0.0), float3(1.0));
    }

    // Khronos PBR Neutral, as used by three.js NeutralToneMapping.
    float3 neutral(float3 color) {
        float x = min(color.r, min(color.g, color.b));
        float offset = 0.04;
        if (x < 0.08) { offset = x - 6.25 * x * x; }
        float3 shifted = color - float3(offset);
        float peak = max(shifted.r, max(shifted.g, shifted.b));
        if (peak < 0.76) { return shifted; }
        float compressed = 1.0 - 0.0576 / (peak - 0.52);
        float desaturate = 1.0 - 1.0 / (0.15 * (peak - compressed) + 1.0);
        return mix(shifted * (compressed / peak), float3(compressed), desaturate);
    }

    float4 displayColor(float4 base, float4 settings) {
        float3 color = base.rgb;
        if (settings.x > 1.5) { color = neutral(color * settings.y); }
        else if (settings.x > 0.5) { color = aces(color * settings.y); }
        return float4(encodeColor(color, settings.z), mix(1.0, base.a, settings.w));
    }

    """


    private nonisolated static let sharedShader = """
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
        float4x4 model;
        float4 eye;
        float4 outputSettings;
        float4 properties;
        float4 emission;
        float4x4 shadowClip;
        float4 shadowParams;
    };

    struct MeshVertex {
        float3 position [[attribute(0)]];
        float3 normal [[attribute(1)]];
        float2 uv [[attribute(2)]];
        float2 uv1 [[attribute(3)]];
        float4 axisX [[attribute(4)]];
        float4 axisY [[attribute(5)]];
        float4 axisZ [[attribute(6)]];
        float4 translation [[attribute(7)]];
        float4 tint [[attribute(8)]];
    };

    struct Surface {
        float4 position [[position]];
        float2 uv;
        float3 normal;
        float4 color;
        float2 uv1;
        float3 view;
    };

    """ + colorShader + """

    // XYZ points from the surface to the light. W attenuates its radiance.
    float4 incident(float3 world, float4 source, float cutoff) {
        if (cutoff < 0.0) { return float4(source.xyz, 1.0); }
        float3 delta = source.xyz - world;
        float d = length(delta);
        float attenuation = 1.0;
        if (source.w > 0.0) { attenuation = 1.0 / max(pow(d, source.w), 0.01); }
        if (cutoff > 0.0) {
            float ratio = d / cutoff;
            float fade = clamp(1.0 - ratio * ratio * ratio * ratio, 0.0, 1.0);
            attenuation *= fade * fade;
        }
        return float4(delta / max(d, 0.000001), attenuation);
    }

    float3 lambert(float3 n, float3 world, float3 visibility, float3 ambient,
                   float4 a, float4 colorA, float4 b, float4 colorB, float4 c, float4 colorC) {
        float4 toA = incident(world, a, colorA.w);
        float4 toB = incident(world, b, colorB.w);
        float4 toC = incident(world, c, colorC.w);
        float3 irradiance = ambient + colorA.rgb * (max(dot(n, toA.xyz), 0.0) * visibility.x * toA.w);
        irradiance += colorB.rgb * (max(dot(n, toB.xyz), 0.0) * visibility.y * toB.w);
        irradiance += colorC.rgb * (max(dot(n, toC.xyz), 0.0) * visibility.z * toC.w);
        return irradiance;
    }

    """

    // Keep depth texture and comparison sampler requirements out of the
    // library compiled at renderer creation.
    public nonisolated static let shadowShader = sharedShader + """

    // Depth only. The color and shadow passes consume the same deformed
    // vertex buffers and instance transforms for this frame.
    struct DepthVertex {
        float4 position [[position]];
    };

    vertex DepthVertex shadowVertex(MeshVertex input [[stage_in]], constant Draw &draw [[buffer(1)]]) {
        float3 p = input.position;
        float4 local = input.axisX * p.x + input.axisY * p.y + input.axisZ * p.z + input.translation;
        DepthVertex result;
        result.position = draw.shadowClip * (draw.model * local);
        return result;
    }

    fragment float4 shadowLambertFragment(Surface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                          texture2d<float> image [[texture(0)]], sampler linearSampler [[sampler(0)]],
                                          bool facing [[front_facing]], depth2d<float> shadowMap [[texture(1)]]) {
        constexpr sampler cmp(coord::normalized, address::clamp_to_edge, filter::linear, compare_func::less_equal);
        float4 color = image.sample(linearSampler, input.uv) * draw.tint * input.color;
        float3 n = normalize(input.normal);
        if (!facing && draw.options.z > 0.5) { n = -n; }
        float3 world = draw.eye.xyz - input.view + n * draw.shadowParams.y;
        float4 projected = draw.shadowClip * float4(world, 1.0);
        float2 uv = projected.xy * float2(0.5, -0.5) + float2(0.5);
        float refDepth = projected.z + draw.shadowParams.x;
        float d = draw.shadowParams.z;
        float a = shadowMap.sample_compare(cmp, uv + float2(-d, -d), refDepth);
        float b = shadowMap.sample_compare(cmp, uv + float2(d, -d), refDepth);
        float c = shadowMap.sample_compare(cmp, uv + float2(-d, d), refDepth);
        float e = shadowMap.sample_compare(cmp, uv + float2(d, d), refDepth);
        float amount = (a + b + c + e) * 0.25;
        if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0 ||
            projected.z < 0.0 || projected.z > 1.0) {
            amount = 1.0;
        }
        if (color.a < draw.options.y) { discard_fragment(); }
        float light = draw.shadowParams.w;
        float3 visibility = float3(light < 0.5 ? amount : 1.0,
                                   abs(light - 1.0) < 0.5 ? amount : 1.0,
                                   light > 1.5 ? amount : 1.0);
        float3 energy = lambert(n, draw.eye.xyz - input.view, visibility, draw.ambient.rgb, draw.lightDirection, draw.lightColor,
                                draw.direction2, draw.color2, draw.direction3, draw.color3);
        return displayColor(float4(color.rgb * energy * 0.318309886, color.a), draw.outputSettings);
    }

    """

    public nonisolated static let shader = sharedShader + """

    vertex Surface meshVertex(MeshVertex input [[stage_in]], constant Draw &draw [[buffer(1)]]) {
        float3 p = input.position;
        float v = input.uv.y;
        Surface result;
        float4 axisX = input.axisX;
        float4 axisY = input.axisY;
        float4 axisZ = input.axisZ;
        float4 local = axisX * p.x + axisY * p.y + axisZ * p.z + input.translation;
        float4 world = draw.model * local;
        result.view = draw.eye.xyz - world.xyz;
        result.uv1 = input.uv1;
        result.position = draw.clip * local;
        result.color = input.tint;
        result.uv = float2(input.uv.x, mix(v, 1.0 - v, draw.options.x));
        float3 n = input.normal;
        float3 nx = cross(axisY.xyz, axisZ.xyz);
        float3 ny = cross(axisZ.xyz, axisX.xyz);
        float3 nz = cross(axisX.xyz, axisY.xyz);
        n = nx * n.x + ny * n.y + nz * n.z;
        result.normal = float3(dot(draw.inverseX.xyz, n), dot(draw.inverseY.xyz, n), dot(draw.inverseZ.xyz, n));
        return result;
    }

    // Opaque, unlit meshes need only the clip position and base UV. Avoid
    // evaluating normal transforms or carrying unused attributes to the rasterizer.
    struct BasicSurface {
        float4 position [[position]];
        float2 uv;
    };

    struct BasicVertex {
        float3 position [[attribute(0)]];
        float2 uv [[attribute(2)]];
    };

    vertex BasicSurface basicVertex(BasicVertex input [[stage_in]], constant Draw &draw [[buffer(1)]]) {
        BasicSurface result;
        result.position = draw.clip * float4(input.position, 1.0);
        float v = input.uv.y;
        result.uv = float2(input.uv.x, mix(v, 1.0 - v, draw.options.x));
        return result;
    }

    fragment float4 basicFragment(BasicSurface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                  texture2d<float> image [[texture(0)]], sampler linearSampler [[sampler(0)]]) {
        float3 color = image.sample(linearSampler, input.uv).rgb * draw.tint.rgb;
        return float4(encodeColor(color, draw.outputSettings.z), 1.0);
    }

    // Map a world-space direction to a clamped texel in the 3 x 2 cube atlas.
    float2 environmentUV(float3 d, float lod) {
        float3 a = abs(d);
        float2 face = float2(0.0, 0.0);
        float2 coord = float2(0.0, 0.0);
        if (a.x >= a.y && a.x >= a.z) {
            if (d.x > 0.0) { coord = float2(-d.z, -d.y) / a.x; }
            else { face = float2(1.0, 0.0); coord = float2(d.z, -d.y) / a.x; }
        } else if (a.y >= a.z) {
            if (d.y > 0.0) { face = float2(2.0, 0.0); coord = float2(d.x, d.z) / a.y; }
            else { face = float2(0.0, 1.0); coord = float2(d.x, -d.z) / a.y; }
        } else {
            if (d.z > 0.0) { face = float2(1.0, 1.0); coord = float2(d.x, -d.y) / a.z; }
            else { face = float2(2.0, 1.0); coord = float2(-d.x, -d.y) / a.z; }
        }
        float extent = 256.0 * exp2(-lod);
        float2 within = clamp((coord * 0.5 + float2(0.5)) * extent, float2(0.5), float2(extent - 0.5));
        return (face * extent + within + float2(0.0, 1024.0 - 4.0 * extent)) / float2(768.0, 1008.0);
    }

    float3 scattering(float3 f0, float2 dfg) {
        float3 single = f0 * dfg.x + float3(dfg.y);
        float3 average = f0 + (float3(1.0) - f0) * 0.047619;
        return single / (float3(1.0) - (1.0 - dfg.x - dfg.y) * average);
    }

    float3 occlusion(float visibility, float3 albedo) {
        float3 a = 2.0404 * albedo - float3(0.3324);
        float3 b = -4.7951 * albedo + float3(0.6417);
        float3 c = 2.7552 * albedo + float3(0.6903);
        return max(float3(visibility), ((visibility * a + b) * visibility + c) * visibility);
    }

    // Metallic-roughness BRDF with Schlick Fresnel and height-correlated
    // Smith visibility. The lookup table compensates for multiple scattering.
    float3 directGGX(float3 world, float3 n, float3 v, float nv, float rough,
                     float3 albedo, float3 f0, float3 compensation, float4 source, float4 energy) {
        if (energy.w < -1.5) { return float3(0.0); }
        float4 ray = incident(world, source, energy.w);
        float nl = clamp(dot(n, ray.xyz), 0.0, 1.0);
        if (nl <= 0.0) { return float3(0.0); }
        float3 h = normalize(ray.xyz + v);
        float vh = clamp(dot(v, h), 0.0, 1.0);
        float nh = clamp(dot(n, h), 0.0, 1.0);
        float3 fresnel = mix(f0, float3(1.0), exp2((-5.55473 * vh - 6.98316) * vh));
        float a2 = rough * rough * rough * rough;
        float gv = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
        float gl = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
        float visibility = 0.5 / max(gv + gl, 0.000001);
        float denominator = nh * nh * (a2 - 1.0) + 1.0;
        float distribution = a2 / (denominator * denominator);
        float3 specular = fresnel * compensation * (visibility * distribution);
        float3 diffuse = albedo * (float3(1.0) - fresnel);
        return (diffuse + specular) * energy.rgb * (nl * ray.w * 0.318309886);
    }

    // Lambert lighting only uses the base map. In particular, adding
    // metallic-roughness lights must not affect the cost of this pipeline.
    fragment float4 lambertFragment(Surface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                    bool facing [[front_facing]], texture2d<float> image [[texture(0)]],
                                    sampler linearSampler [[sampler(0)]]) {
        float4 color = image.sample(linearSampler, input.uv) * draw.tint * input.color;
        float3 n = normalize(input.normal);
        if (!facing && draw.options.z > 0.5) { n = -n; }
        float3 energy = lambert(n, draw.eye.xyz - input.view, float3(1.0), draw.ambient.rgb,
                                draw.lightDirection, draw.lightColor, draw.direction2, draw.color2,
                                draw.direction3, draw.color3);
        return displayColor(float4(color.rgb * energy * 0.318309886, color.a), draw.outputSettings);
    }

    fragment float4 meshFragment(Surface input [[stage_in]], constant Draw &draw [[buffer(1)]],
                                 bool facing [[front_facing]], texture2d<float> image [[texture(0)]],
                                 texture2d<float> ao [[texture(1)]], texture2d<float> sky [[texture(2)]],
                                 sampler linearSampler [[sampler(0)]], sampler aoSampler [[sampler(1)]],
                                 texture2d<float> emissive [[texture(3)]], sampler emissiveSampler [[sampler(3)]],
                                 sampler skySampler [[sampler(2)]]) {
        float4 color = image.sample(linearSampler, input.uv) * draw.tint * input.color;
        if (color.a < draw.options.y) { discard_fragment(); }
        if (draw.properties.z > 1.5) {
            float2 uv = environmentUV(-input.view, 0.0);
            if (draw.properties.w > 0.5) {
                float3 packedSky = image.sample(linearSampler, uv * float2(1.0, 1.96875)).rgb;
                color = float4(exp2(3.0 * packedSky) - float3(1.0), 1.0);
            } else {
                color = float4(sky.sample(skySampler, uv).rgb, 1.0);
            }
        } else if (draw.properties.z > 0.5) {
            float3 n = normalize(input.normal);
            if (!facing) { n = -n; }
            float3 v = normalize(input.view);
            float nv = clamp(dot(n, v), 0.0, 1.0);
            float3 delta = max(abs(dfdx(n)), abs(dfdy(n)));
            float rough = min(max(draw.properties.y, 0.045) + max(max(delta.x, delta.y), delta.z), 1.0);
            float metalness = draw.properties.x;
            float2 lookup = clamp(float2(rough, nv) * 16.0, float2(0.5), float2(15.5));
            float2 brdfUV = lookup / 16.0;
            float3 diffuse = draw.ambient.rgb * 0.318309886;
            // Uniform ambient radiance also contributes to glossy reflections.
            float3 specular = diffuse;
            if (draw.options.w > 0.5) {
                float lod = 5.0 * rough * (2.0 - rough);
                float3 r = normalize(mix(2.0 * nv * n - v, n, rough * rough * rough * rough));
                float3 lo = sky.sample(skySampler, environmentUV(r, floor(lod))).rgb;
                float3 hi = sky.sample(skySampler, environmentUV(r, ceil(lod))).rgb;
                specular += mix(lo, hi, lod - floor(lod));
                diffuse += sky.sample(skySampler, environmentUV(n, 5.0)).rgb;
                brdfUV = (lookup + float2(512.0)) / float2(768.0, 1008.0);
            }
            float2 dfg = sky.sample(skySampler, brdfUV).rg;
            float3 dielectric = scattering(float3(0.04), dfg);
            float3 conductor = scattering(color.rgb, dfg);
            float3 reflected = specular * mix(dielectric, conductor, metalness);
            float3 scattered = diffuse * color.rgb * (1.0 - metalness) * (float3(1.0) - dielectric);
            float visibility = ao.sample(aoSampler, mix(input.uv, input.uv1, draw.properties.w)).r;
            float specVisibility = clamp(pow(nv + visibility, exp2(-16.0 * rough - 1.0)) - 1.0 + visibility, 0.0, 1.0);
            scattered *= occlusion(visibility, color.rgb * (1.0 - metalness));
            reflected *= occlusion(specVisibility, mix(float3(0.04), color.rgb, metalness));
            float3 emission = emissive.sample(emissiveSampler, input.uv).rgb * draw.emission.rgb;
            float3 radiance = scattered + reflected + emission;
            if (draw.lightColor.w > -1.5) {
                float3 f0 = mix(float3(0.04), color.rgb, metalness);
                float3 compensation = float3(1.0) + f0 * (1.0 / max(dfg.x + dfg.y, 0.000001) - 1.0);
                float3 albedo = color.rgb * (1.0 - metalness);
                float3 world = draw.eye.xyz - input.view;
                radiance += directGGX(world, n, v, nv, rough, albedo, f0, compensation, draw.lightDirection, draw.lightColor);
                radiance += directGGX(world, n, v, nv, rough, albedo, f0, compensation, draw.direction2, draw.color2);
                radiance += directGGX(world, n, v, nv, rough, albedo, f0, compensation, draw.direction3, draw.color3);
            }
            color = float4(radiance, color.a);
        } else if (draw.ambient.w > 0.5) {
            float3 unitNormal = normalize(input.normal);
            if (!facing && draw.options.z > 0.5) { unitNormal = -unitNormal; }
            float3 irradiance = lambert(unitNormal, draw.eye.xyz - input.view, float3(1.0), draw.ambient.rgb,
                                        draw.lightDirection, draw.lightColor, draw.direction2,
                                        draw.color2, draw.direction3, draw.color3);
            color = float4(color.rgb * irradiance * 0.318309886, color.a);
        }
        return displayColor(color, draw.outputSettings);
    }
    """
}
