#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

struct Uniforms {
    float time;
    float padding1;
    float2 resolution;
    float density;
    float speed;
    float blur;
    float padding2;
};

vertex VertexOut vertex_main(uint vertexID [[vertex_id]]) {
    float2 positions[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    
    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.uv = positions[vertexID] * 0.5 + 0.5;
    out.uv.y = 1.0 - out.uv.y;
    return out;
}

float N21(float2 p) {
    p = fract(p * float2(123.34, 345.45));
    p += dot(p, p + 34.345);
    return fract(p.x * p.y);
}

// Sporo, glatko klizanje s blagim zastajkivanjem
float DropSlide(float t) {
    float f = fract(t);
    return f - 0.10 * sin(f * 6.283185);
}

// Vijugava putanja po cijeloj visini ekrana
float GetPathX(float y, float n) {
    float phase = n * 6.283185;
    float wave = sin(y * 9.0 + phase) * 0.14 + sin(y * 21.0 + phase * 1.7) * 0.05;
    return (n - 0.5) * 0.65 + wave;
}

// Sloj kapi koje putuju od vrha do samog dna ekrana
float3 RainLayer(float2 uv, float t, float screenAspect, float columns, float seed, float densityThreshold) {
    // Dijelimo ekran na stupce po X, dok Y ostaje u rasponu 0.0 (vrh) -> 1.0 (dno)
    float numCols = columns * screenAspect;
    float colIndex = floor(uv.x * numCols);
    float gvX = fract(uv.x * numCols) - 0.5;
    
    // Jedinstveni nasumični broj za svaki stupac
    float n = N21(float2(colIndex, seed));
    
    // Provjera je li ovaj stupac aktivan (da nemamo kap u svakom stupcu)
    float activeCol = step(densityThreshold, fract(n * 31.7));
    if (activeCol < 0.5) {
        return float3(0.0);
    }
    
    // Sporo putovanje od iznad vrha (-0.15) do ispod samog dna ekrana (1.15)
    float speed = 0.032 + fract(n * 19.3) * 0.022;
    float cycle = t * speed + n * 17.3;
    float slide = DropSlide(cycle);
    float yPos = mix(-0.15, 1.15, slide);
    
    // Svaki novi prolaz (kad kap izađe dolje i krene nova gore) dobiva novu putanju
    float tripId = floor(cycle);
    float tripSeed = N21(float2(colIndex, seed + tripId * 7.13));
    
    float sizeScale = mix(0.90, 1.12, fract(tripSeed * 57.1));
    
    float x = GetPathX(uv.y, tripSeed);
    float dropCenterX = GetPathX(yPos, tripSeed);
    
    // Izračun oblika kapljice u ispravnim proporcijama piksela
    float dx = (gvX - dropCenterX) / numCols * screenAspect;
    float dy = uv.y - yPos;
    
    float taper = mix(0.85, 1.15, clamp((dy + 0.025) * 20.0, 0.0, 1.0));
    float2 dropShape = float2(dx / taper, dy * 0.78);
    
    float dropRadius = 0.017 * sizeScale;
    float drop = smoothstep(dropRadius, dropRadius * 0.45, length(dropShape));
    
    // Trag prati putanju kapi od vrha ekrana pa sve do trenutne pozicije kapi
    float distFromPath = abs(gvX - x) / numCols * screenAspect;
    float aboveDrop = smoothstep(yPos + 0.002, yPos - 0.015, uv.y);
    // Trag polako blijedi tek daleko iza kapi (visoko iznad nje)
    float fadeTail = smoothstep(yPos - 0.65, yPos - 0.05, uv.y);
    float fogTrail = aboveDrop * fadeTail * smoothstep(dropRadius * 0.85, dropRadius * 0.45, distFromPath);
    
    // Sitne zaostale kapljice u tragu iza glavne kapi
    float microTrailY = (fract(uv.y * 32.0 + tripSeed * 5.0) - 0.5) / 32.0;
    float2 microPos = float2((gvX - x) / numCols * screenAspect, microTrailY);
    float trailBeads = smoothstep(0.005 * sizeScale, 0.002 * sizeScale, length(microPos)) * fogTrail;
    
    float2 offs = drop * float2(dx, dy) * 3.8 + trailBeads * microPos * 1.4;
    return float3(offs, fogTrail);
}

// Sloj sitne statične rosulje po staklu
float2 StaticDrops(float2 uv, float t, float screenAspect) {
    float2 aspect = float2(screenAspect, 1.0);
    float2 st = uv * aspect * 24.0;
    
    float2 id = floor(st);
    float2 gv = fract(st) - 0.5;
    float n = N21(id);
    
    float2 offset = (float2(fract(n * 17.3), fract(n * 43.1)) - 0.5) * 0.72;
    float life = sin(t * 0.25 + n * 6.2831) * 0.5 + 0.5;
    float size = mix(0.10, 0.22, fract(n * 91.7)) * (0.65 + 0.35 * life);
    
    float2 d = gv - offset;
    float mask = smoothstep(size, size * 0.4, length(d));
    mask *= step(0.55, fract(n * 13.9));
    
    return d * mask * 0.035;
}

fragment float4 fragment_main(VertexOut in [[stage_in]],
                              texture2d<float> cityTexture [[texture(0)]],
                              constant Uniforms &uniforms [[buffer(0)]]) {
    constexpr sampler textureSampler(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    
    float2 uv = in.uv;
    float t = uniforms.time * uniforms.speed;
    float screenAspect = uniforms.resolution.x / max(uniforms.resolution.y, 1.0);
    
    // Pretvaranje gustoće (0.1 - 1.0) u prag aktivnih stupaca (0.85 - 0.15)
    float threshold = mix(0.85, 0.15, uniforms.density);
    
    float3 drops = RainLayer(uv, t, screenAspect, 7.0, 11.3, threshold);
    drops += RainLayer(uv + float2(0.037, 0.0), t * 0.94, screenAspect, 8.5, 29.7, min(0.95, threshold + 0.07)) * 0.92;
    drops += RainLayer(uv - float2(0.021, 0.0), t * 1.06, screenAspect, 6.0, 47.1, min(0.95, threshold + 0.13)) * 0.95;
    
    float trailMask = clamp(drops.z, 0.0, 1.0);
    
    float2 staticOffs = StaticDrops(uv, t, screenAspect) * (1.0 - trailMask);
    float2 distortion = drops.xy + staticOffs;
    
    float blurAmount = mix(uniforms.blur, 0.0, trailMask);
    float4 color = float4(0.0);
    
    const int samples = 16;
    for (int i = 0; i < samples; i++) {
        float angle = float(i) * (6.283185 / float(samples));
        float2 offset = float2(cos(angle), sin(angle)) * blurAmount;
        color += cityTexture.sample(textureSampler, uv - distortion * 2.5 + offset);
    }
    color /= float(samples);
    
    float4 fogTint = float4(0.86, 0.91, 0.96, 1.0);
    color = mix(color * fogTint, color, trailMask * 0.55 + 0.45);
    
    return color;
}
