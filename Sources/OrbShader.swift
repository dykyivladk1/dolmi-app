/// A liquid sphere, drawn per pixel. The Metal source is compiled on the device when the app starts, so building
/// the app needs no extra Metal toolchain. If it cannot be compiled, OrbView shows a simple orb instead.
enum OrbShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    static float orbHash(float3 p) {
        p = fract(p * 0.3183099 + 0.1);
        p *= 17.0;
        return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
    }

    static float orbNoise(float3 x) {
        float3 i = floor(x);
        float3 f = fract(x);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(mix(orbHash(i + float3(0, 0, 0)), orbHash(i + float3(1, 0, 0)), f.x),
                       mix(orbHash(i + float3(0, 1, 0)), orbHash(i + float3(1, 1, 0)), f.x), f.y),
                   mix(mix(orbHash(i + float3(0, 0, 1)), orbHash(i + float3(1, 0, 1)), f.x),
                       mix(orbHash(i + float3(0, 1, 1)), orbHash(i + float3(1, 1, 1)), f.x), f.y), f.z);
    }

    static float orbFbm(float3 p) {
        return 0.57 * orbNoise(p) + 0.29 * orbNoise(p * 2.03 + 11.7) + 0.14 * orbNoise(p * 4.01 + 27.1);
    }

    /// time: seconds of animation (runs faster while searching), level: loudness 0...1,
    /// gold: 0 cool colours ... 1 gold, energy: 0...1 while searching.
    static float4 orb(float2 position, float2 size, float time, float level, float gold, float energy) {
        float side = min(size.x, size.y);
        float2 uv = (position - 0.5 * size) / (0.5 * side);
        float len = length(uv);
        float2 dir = len > 0.0001 ? uv / len : float2(1.0, 0.0);

        // The outline breathes, drifts like a drop of liquid, and shakes with the voice.
        float breathe = 0.022 * sin(time * 1.5);
        float wobble = orbNoise(float3(dir * 1.6, time * 0.5)) - 0.5;
        float ripple = orbNoise(float3(dir * 3.6 + 4.0, time * 1.7)) - 0.5;
        float radius = 0.66 + breathe + level * 0.05 + wobble * (0.07 + level * 0.2) + ripple * level * 0.15;

        float2 q = uv / radius;
        float r = length(q);
        float soft = 2.0 / (side * radius);
        float inside = 1.0 - smoothstep(1.0 - soft, 1.0 + soft, r);

        float z = sqrt(max(0.0, 1.0 - min(r * r, 1.0)));
        float3 n = float3(q, z);

        // The surface turns slowly and its colours fold into each other.
        float a = time * 0.22;
        float3 s = float3(n.x * cos(a) + n.z * sin(a), n.y, -n.x * sin(a) + n.z * cos(a));
        float3 warp = float3(orbFbm(s * 1.5 + time * 0.2),
                             orbFbm(s * 1.5 + 5.2 - time * 0.16),
                             orbFbm(s * 1.5 + 9.7 + time * 0.12));
        float3 bent = s * 1.8 + (warp - 0.5) * (2.6 + level * 2.4 + energy * 1.2);
        float flowA = orbFbm(bent + time * 0.14);
        float flowB = orbFbm(bent.zxy * 0.9 + 3.1 - time * 0.1);

        float3 deep = mix(float3(0.05, 0.06, 0.32), float3(0.34, 0.11, 0.01), gold);
        float3 first = mix(float3(0.08, 0.42, 1.00), float3(1.00, 0.55, 0.04), gold);
        float3 second = mix(float3(0.66, 0.22, 0.96), float3(0.96, 0.28, 0.07), gold);
        float3 light = mix(float3(0.28, 0.96, 0.92), float3(1.00, 0.91, 0.52), gold);

        float3 base = mix(deep, first, smoothstep(0.28, 0.66, flowA));
        base = mix(base, second, smoothstep(0.42, 0.74, flowB));
        base = mix(base, light, smoothstep(0.54, 0.80, flowA * 0.55 + flowB * 0.45));

        float3 normal = normalize(n + (warp - 0.5) * (0.55 + level * 0.8));
        float3 lamp = normalize(float3(-0.5, -0.65, 0.58));
        float diffuse = 0.62 + 0.5 * max(0.0, dot(normal, lamp));
        float shine = pow(max(0.0, reflect(-lamp, normal).z), 26.0);
        float rim = pow(1.0 - z, 2.4);

        float3 shimmer = 0.5 + 0.5 * cos(6.2831 * (rim * 0.7 + flowB + float3(0.0, 0.33, 0.67)));
        shimmer = mix(shimmer, float3(1.0, 0.82, 0.42), gold);

        float3 body = base * diffuse
            + shimmer * rim * 0.5
            + light * rim * (0.45 + level * 0.35)
            + float3(shine * 0.75);
        body = min(body, float3(1.0));

        // A halo that fades out before the edge of the view.
        float3 halo = mix(float3(0.30, 0.40, 1.00), float3(1.00, 0.62, 0.12), gold);
        float glow = exp(-max(0.0, len - radius) * 9.0) * (0.34 + level * 0.45 + energy * 0.2)
            * (1.0 - smoothstep(0.82, 1.0, len));

        float alpha = inside + (1.0 - inside) * glow;
        float3 rgb = body * inside + halo * glow * (1.0 - inside);
        return float4(rgb, alpha);   // premultiplied
    }

    struct OrbUniforms {
        float2 size;
        float time;
        float level;
        float gold;
        float energy;
    };

    vertex float4 orbVertex(uint id [[vertex_id]]) {
        // One triangle that covers the whole view.
        float2 corner = float2(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0);
        return float4(corner, 0.0, 1.0);
    }

    fragment float4 orbFragment(float4 position [[position]], constant OrbUniforms &u [[buffer(0)]]) {
        return orb(position.xy, u.size, u.time, u.level, u.gold, u.energy);
    }
    """
}
