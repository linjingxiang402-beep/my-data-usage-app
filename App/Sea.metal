// 海水。每个像素自己算颜色：水面以上是天空和远处的海，水面以下是水、阳光和气泡。
// 坐标单位和界面一样是点，左上角是原点，往下是正。
#include <metal_stdlib>
using namespace metal;

// 顺序和 Sea.swift 里的 SeaInput 一样。
struct SeaInput {
    float2 size;
    float scale;
    float time;
    float surface;   // 水面的平均高度
    float tilt;      // 水面和手机底边的夹角
    float night;
    float low;       // 1 表示流量快用完了，天变成红色
};

static float random1(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float noise1(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(random1(i), random1(i + float2(1.0, 0.0)), f.x),
               mix(random1(i + float2(0.0, 1.0)), random1(i + float2(1.0, 1.0)), f.x), f.y);
}

static float cloudy(float2 p) {
    return noise1(p) * 0.55 + noise1(p * 2.03 + 7.1) * 0.3 + noise1(p * 4.1 + 3.7) * 0.15;
}

// 阳光透过水波，在水里形成的一张亮网。
static float lightNet(float2 uv, float t) {
    float2 p = fract(uv) * 6.2832 - 250.0;
    float2 i = p;
    float c = 1.0;
    for (int n = 0; n < 4; n++) {
        float s = t * (1.0 - 3.5 / float(n + 1));
        i = p + float2(cos(s - i.x) + sin(s + i.y), sin(s - i.y) + cos(s + i.x));
        float a = sin(i.x + s);
        float b = cos(i.y + s);
        c += 200.0 * abs(a * b) / max(length(float2(p.x * b, p.y * a)), 0.0001);
    }
    return pow(abs(1.17 - pow(c / 4.0, 1.4)), 8.0);
}

// q 是相对海平线的位置，往上是负数。
static float3 skyColor(float2 q, float2 sun, float time, float night, float low) {
    float v = clamp((q.y + 260.0) / 260.0, 0.0, 1.0);
    float3 day = mix(float3(0.36, 0.62, 0.90), float3(0.93, 0.84, 0.74), pow(v, 1.5));
    float3 alarm = mix(float3(0.45, 0.24, 0.38), float3(1.0, 0.52, 0.34), pow(v, 1.3));
    float3 dark = mix(float3(0.02, 0.04, 0.12), float3(0.10, 0.17, 0.34), pow(v, 1.6));
    float3 color = mix(mix(day, alarm, low), dark, night);

    float cloud = smoothstep(0.50, 0.82, cloudy(float2(q.x / 120.0 + time * 0.012, q.y / 34.0)));
    cloud *= smoothstep(-260.0, -60.0, q.y) * 0.55;
    color = mix(color, mix(float3(1.0, 0.95, 0.90), float3(0.22, 0.28, 0.44), night), cloud);

    float d = length(q - sun);
    float3 glow = mix(float3(1.0, 0.80, 0.52), float3(0.86, 0.92, 1.0), night);
    color += glow * (0.55 * exp(-d / 46.0) + 0.28 * exp(-d / 130.0));
    color = mix(color, mix(float3(1.0, 0.97, 0.86), glow, night), (1.0 - smoothstep(25.0, 30.0, d)) * (1.0 - cloud * 0.4));

    if (night > 0.5) {
        float2 cell = floor(q / 22.0);
        float r = random1(cell);
        float2 o = (float2(random1(cell + 3.0), random1(cell + 9.0)) - 0.5) * 16.0;
        float star = 1.0 - smoothstep(0.2, 1.3, length(fract(q / 22.0) * 22.0 - 11.0 - o));
        color += step(0.80, r) * star * (0.5 + 0.5 * sin(time * 2.0 + r * 90.0)) * (1.0 - v * 0.7);
    }
    return color;
}

// 手机歪着时，q 是转回真实水平方向以后的位置。
static float3 farSea(float2 q, float horizon, float2 sun, float time, float night, float low) {
    float k = (q.y - horizon) / 30.0;
    float near = 1.0 / (k * 1.6 + 0.16);
    float ripple = cloudy(float2(q.x * 0.055 * near + time * 0.25, near * 9.0 - time * 0.5));
    float glint = noise1(float2(q.x * 0.16 * near - time * 0.4, near * 17.0 + time * 0.8));
    float3 color = mix(float3(0.45, 0.74, 0.90), float3(0.07, 0.44, 0.72), clamp(k, 0.0, 1.0));
    color = mix(color, float3(0.55, 0.36, 0.42), low * 0.5);
    color = mix(color, float3(0.04, 0.10, 0.24), night * 0.9);
    color += (ripple - 0.5) * 0.30 * (1.0 - night * 0.6);
    float path = exp(-abs(q.x - sun.x) / (26.0 + k * 46.0));
    return color + mix(float3(1.0, 0.78, 0.5), float3(0.8, 0.88, 1.0), night) * path * smoothstep(0.52, 0.80, glint) * 1.1;
}

static float3 bubbles(float2 p, float time, float depth) {
    float3 light = float3(0.0);
    for (int layer = 0; layer < 2; layer++) {
        float cellSize = layer == 0 ? 96.0 : 58.0;
        float2 b = float2(p.x, p.y + time * (layer == 0 ? 17.0 : 10.0)) / cellSize;
        float2 cell = floor(b);
        float r = random1(cell + float(layer) * 17.0);
        if (r > 0.62) {
            float2 o = (float2(random1(cell + 2.0), random1(cell + 5.0)) - 0.5) * cellSize * 0.6;
            o.x += sin(time * 1.1 + r * 40.0) * 4.0;
            float2 e = (fract(b) - 0.5) * cellSize - o;
            float radius = (layer == 0 ? 5.5 : 2.6) * (0.5 + r * 0.7);
            float l = length(e);
            float inside = 1.0 - smoothstep(radius - 1.1, radius, l);
            float rim = inside * smoothstep(radius * 0.45, radius, l);
            float shine = 1.0 - smoothstep(0.0, radius * 0.35, length(e + radius * 0.35));
            light += float3(0.8, 0.96, 1.0) * (rim * 0.5 + shine * 0.6 + inside * 0.06);
        }
    }
    return light * smoothstep(4.0, 40.0, depth) * exp(-depth / 620.0);
}

static float3 waterColor(float2 p, float depth, float middle, float sunX, float time, float tilt, float night) {
    float k = depth / 640.0;
    float3 color = mix(float3(0.13, 0.66, 0.84), float3(0.05, 0.45, 0.78), smoothstep(0.0, 0.14, k));
    color = mix(color, float3(0.035, 0.28, 0.62), smoothstep(0.10, 0.42, k));
    color = mix(color, float3(0.015, 0.11, 0.34), smoothstep(0.38, 1.0, k));
    color = mix(color, float3(0.008, 0.05, 0.17), smoothstep(0.95, 1.7, k));
    color = mix(color, color * float3(0.34, 0.42, 0.62), night);

    // 一束束照进水里的光。
    float angle = (p.x - middle - sunX * 0.7) / (depth + 230.0) + tilt * 0.6;
    float ray = noise1(float2(angle * 15.0 + time * 0.10, time * 0.12)) * noise1(float2(angle * 33.0 - time * 0.16, 4.0 + time * 0.07));
    ray = smoothstep(0.05, 0.75, ray) * 0.34 * exp(-depth / 270.0) * (1.0 - night * 0.45);
    color += mix(float3(0.55, 0.88, 1.0), float3(0.35, 0.5, 0.8), night) * ray;

    if (depth < 700.0) {
        float2 uv = float2(p.x / 230.0 + sin(depth * 0.012 + time * 0.2) * 0.03, (depth + 40.0) / 170.0);
        color += float3(0.6, 0.95, 1.0) * lightNet(uv, time * 0.42 + 23.0) * 0.30 * exp(-depth / 170.0) * (1.0 - night * 0.6);
    }
    if (depth < 160.0) {
        // 从水下看水面，是一道道横着的亮纹。
        float under = cloudy(float2(p.x / 46.0 + time * 0.22, depth / 7.0 - time * 0.35));
        color += float3(0.75, 0.97, 1.0) * smoothstep(0.45, 0.85, under) * 0.55 * exp(-depth / 26.0) * (1.0 - night * 0.6);
    }
    color += bubbles(p, time, depth);

    float edge = 1.0 - night * 0.62;
    color = mix(color, float3(0.86, 0.98, 1.0), exp(-depth / 1.7) * 0.85 * edge);
    return color + float3(0.5, 0.8, 0.9) * exp(-depth / 7.0) * 0.35 * edge;
}

vertex float4 seaVertex(uint id [[vertex_id]]) {
    // 一个盖住整个屏幕的大三角形。
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
}

fragment half4 seaFragment(float4 position [[position]],
                           constant SeaInput &s [[buffer(0)]],
                           constant float *heights [[buffer(1)]]) {
    float2 p = position.xy / s.scale;
    float middle = s.size.x * 0.5;
    float f = clamp(p.x / s.size.x, 0.0, 1.0) * 63.0;
    int left = int(f);
    float depth = p.y - s.surface - mix(heights[left], heights[min(left + 1, 63)], f - float(left));

    float2 sun = float2(104.0, -92.0);
    float3 color = float3(0.0);
    if (depth > 0.0) {
        color = waterColor(p, depth, middle, sun.x, s.time, s.tilt, s.night);
    }
    if (depth < 1.2) {
        float ca = cos(s.tilt);
        float sa = sin(s.tilt);
        float2 r = float2(p.x - middle, p.y - s.surface);
        float2 q = float2(r.x * ca + r.y * sa, r.y * ca - r.x * sa);
        float horizon = -30.0;
        float3 above = skyColor(q - float2(0.0, horizon), sun - float2(0.0, horizon), s.time, s.night, s.low);
        if (q.y > horizon) {
            above = mix(above, farSea(q, horizon, sun, s.time, s.night, s.low), smoothstep(0.0, 1.5, q.y - horizon));
        }
        float n = cloudy(float2(p.x / 26.0 + s.time * 0.5, s.time * 0.45));
        float foam = (1.0 - smoothstep(0.0, 1.0 + n * 7.0, -depth)) * smoothstep(0.30, 0.80, n);
        above = mix(above, mix(float3(1.0), float3(0.55, 0.70, 0.95), s.night), foam * 0.8);
        color = mix(above, color, smoothstep(0.0, 1.2, depth));
    }
    // 加一点点杂点，深色的地方才不会出现一条条色带。
    color += (random1(position.xy * 0.37) - 0.5) / 180.0;
    return half4(float4(clamp(color, 0.0, 1.0), 1.0));
}
