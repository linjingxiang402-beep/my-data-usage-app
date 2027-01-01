#include <metal_stdlib>
using namespace metal;

// 真实的海：不是画出来的，是按光在水里怎么走算出来的。
//   第一步 waveMap  把几十个浪加起来，得到这一刻水面的高低
//   第二步 lightMap 水面把阳光聚成一张晃动的亮网
//   第三步 seaFragment 每个点看出去：水面以上是天和远处的海，水面以下是抬头看到的水面和光束

// 顺序和 Sea.swift 里的 SeaInput 一样。
struct SeaInput {
    float2 size;
    // 太阳或月亮在哪个方向：左右和高低。
    float2 sun;
    float scale;
    float time;
    float surface;
    float tilt;
    float eye;
    // 下面都是 0 到 1。
    float night;
    float dusk;
    float shine;
    float cloud;
    float rain;
    float snow;
    float fog;
    float flash;
    // 第几道闪电，每道的位置和形状不一样。
    float bolt;
};

constexpr sampler wrap(filter::linear, mip_filter::linear, address::repeat);

// 一米在屏幕上有多少点；一块海浪图有几米宽，和 OceanWaves.size 一样。
constant float metre = 300.0;
constant float tile = 2.6;
// 眼睛离屏幕多远。
constant float eyeBack = 1.12;

static float random1(float2 p) {
    float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
    q += dot(q, float3(q.y, q.z, q.x) + 33.33);
    return fract((q.x + q.y) * q.z);
}

static float noise1(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(random1(i), random1(i + float2(1.0, 0.0)), f.x),
               mix(random1(i + float2(0.0, 1.0)), random1(i + float2(1.0, 1.0)), f.x), f.y);
}

static float cloudy(float2 p) {
    float sum = 0.0;
    float size = 0.5;
    for (int n = 0; n < 5; n++) {
        sum += noise1(p) * size;
        p = float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) + 3.1;
        size *= 0.5;
    }
    return sum;
}

// 云有多厚。几朵云不挡光，全阴了才看不见太阳。
static float overcast(constant SeaInput &s) {
    return smoothstep(0.45, 1.0, s.cloud);
}

// 阳光或月光的颜色和强弱。
static float3 sunColor(constant SeaInput &s) {
    float3 color = mix(mix(float3(1.0, 0.90, 0.74), float3(1.0, 0.46, 0.17), s.dusk), float3(0.10, 0.13, 0.19), s.night);
    return color * s.shine * (1.0 - 0.97 * overcast(s));
}

// 天空的颜色，不含云和太阳本身。都是线性的亮度，最后才转成屏幕颜色。
static float3 skyLight(float3 d, float3 sun, constant SeaInput &s) {
    float up = clamp(d.y, 0.0, 1.0);
    float horizon = exp(-up * 5.5);
    float3 day = mix(float3(0.10, 0.25, 0.58), float3(0.56, 0.72, 0.88), horizon);
    float3 dusk = mix(float3(0.13, 0.14, 0.30), float3(0.95, 0.42, 0.20), exp(-up * 4.2));
    float3 dark = mix(float3(0.0025, 0.005, 0.016), float3(0.016, 0.028, 0.055), horizon);
    float3 color = mix(mix(day, dusk, s.dusk), dark, s.night);
    float3 grey = mix(mix(float3(0.37, 0.43, 0.50), float3(0.34, 0.27, 0.29), s.dusk), float3(0.010, 0.013, 0.021), s.night);
    grey *= (0.66 + 0.55 * horizon) * (1.0 - 0.76 * s.rain * (1.0 - 0.40 * horizon));
    color = mix(color, grey, 0.94 * overcast(s));
    float c = max(0.0, dot(d, sun));
    color += sunColor(s) * (0.16 * pow(c, 8.0) + (1.0 - overcast(s)) * (0.45 * pow(c, 70.0) + 1.6 * pow(c, 600.0) + 5.0 * pow(c, 4000.0)));
    // 闪电把云照亮。
    float side = d.x / max(d.z, 0.2) - (fract(s.bolt * 0.618) - 0.5) * 0.9;
    return color + float3(0.34, 0.40, 0.58) * s.flash * (0.12 + 0.75 * exp(-side * side * 9.0));
}

static float3 fullSky(float3 d, float3 sun, constant SeaInput &s) {
    float3 color = skyLight(d, sun, s);
    float c = max(0.0, dot(d, sun));
    float thick = overcast(s);
    // 云铺在高处的一个平面上，越远越密。风越大走得越快。
    float2 p = d.xz / (max(d.y, 0.0) + 0.10);
    float2 drift = float2(s.time * (0.006 + 0.012 * s.rain), 2.3);
    float density = cloudy(p * 1.15 + drift);
    float cover = smoothstep(mix(0.60, 0.20, s.cloud), mix(0.92, 0.56, s.cloud), density) * smoothstep(0.0, 0.05, d.y);
    float lit = cloudy(p * 1.15 + drift + sun.xz * 0.16);
    float shade = clamp(0.62 + (density - lit) * 2.6, 0.25, 1.15);
    float3 cloud = mix(mix(float3(0.95, 0.96, 1.0), float3(1.1, 0.52, 0.32), s.dusk), float3(0.030, 0.036, 0.052), s.night);
    // 阴天的云底是灰的，下雨时更暗。
    float3 heavy = color * mix(1.0, 0.30 + 1.45 * (1.0 - density), 0.75 + 0.25 * s.rain);
    cloud = mix(cloud, heavy, thick);
    cloud = cloud * mix(shade, 1.0, thick * 0.7) + sunColor(s) * pow(c, 24.0) * 0.8;
    color = mix(color, cloud, cover * mix(0.72, 0.95, thick));
    // 太阳太亮，看起来就是一团白光。
    color += sunColor(s) * mix(mix(30.0, 22.0, s.dusk), 9.0, s.night) * smoothstep(mix(0.9988, 0.99945, s.night), mix(0.9999, 0.99965, s.night), c) * (1.0 - cover * 0.6)
        * (1.0 - smoothstep(0.15, 0.7, thick));
    if (s.night > 0.3) {
        float2 q = d.xy * 190.0;
        float2 cell = floor(q);
        float r = random1(cell);
        float2 o = (float2(random1(cell + 31.0), random1(cell + 77.0)) - 0.5) * 0.7;
        float star = (1.0 - smoothstep(0.02, 0.13, length(fract(q) - 0.5 - o))) * step(0.93, r);
        color += star * (r - 0.92) * 9.0 * (0.7 + 0.3 * sin(s.time * 2.0 + r * 900.0)) * (1.0 - cover) * (1.0 - thick) * smoothstep(0.3, 0.9, s.night);
    }
    if (s.flash > 0.0) {
        // 一道弯弯曲曲的闪电，从云里打到海面。
        float x = d.x / max(d.z, 0.2);
        float y = d.y * 9.0;
        float path = (fract(s.bolt * 0.618) - 0.5) * 0.9 + (noise1(float2(y, s.bolt * 7.3)) - 0.5) * 0.20
            + (noise1(float2(y * 4.0, s.bolt * 3.1)) - 0.5) * 0.055 + (noise1(float2(y * 15.0, s.bolt)) - 0.5) * 0.014;
        float w = abs(x - path);
        color += float3(0.75, 0.82, 1.0) * s.flash * (0.0035 / (w + 0.0012) * exp(-w * 26.0)) * (1.0 - smoothstep(0.30, 0.52, d.y));
    }
    return color;
}

// 雨点打在水面上，一圈一圈散开。返回水面多歪了多少。
static float2 rainRings(float2 p, float time) {
    float2 sum = float2(0.0);
    for (int n = 0; n < 2; n++) {
        float2 g = p * (6.5 + float(n) * 4.3) + float(n) * 5.7;
        float2 cell = floor(g);
        float h = random1(cell + float(n) * 41.0);
        float t = time * 1.5 + h * 7.0;
        float age = fract(t);
        float2 o = (float2(random1(cell + floor(t) * 1.7), random1(cell + floor(t) * 2.3 + 9.0)) - 0.5) * 0.5;
        float2 v = fract(g) - 0.5 - o;
        float far = length(v) + 0.001;
        float wave = (far - age * 0.42) * 26.0;
        sum += v / far * sin(wave * 1.6) * exp(-wave * wave * 0.35) * (1.0 - age);
    }
    return sum * 0.34;
}

// x 是高度，yz 是两个方向的坡度。用两层不同大小、不同方向的浪，看不出重复。
static float3 waves(texture2d<float> map, float2 p, float level0) {
    float4 a = map.sample(wrap, p / tile, level(level0));
    float2 q = float2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
    float4 b = map.sample(wrap, q / (tile * 3.7) + 0.37, level(max(0.0, level0 - 1.9)));
    float2 slope = float2(b.y * 0.8 + b.z * 0.6, b.z * 0.8 - b.y * 0.6);
    return float3(a.x + b.x * 1.5, a.yz + slope * 0.57);
}

// 更细的小波纹，只影响反光，不影响水面高低。
static float2 fineSlope(texture2d<float> map, float2 p, float level0) {
    float2 q = float2(p.x * 0.28 + p.y * 0.96, p.y * 0.28 - p.x * 0.96);
    float2 c = map.sample(wrap, q / (tile * 0.27) + 0.61, level(level0 + 1.9)).yz;
    return float2(c.x * 0.28 - c.y * 0.96, c.x * 0.96 + c.y * 0.28) * 0.30;
}

static float3 filmic(float3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

// 光在水里走得越远，红色越少，最后只剩蓝色。
constant float3 absorb = float3(1.25, 0.42, 0.30);

static float3 deepLight(float depth, float3 d, float3 sun, constant SeaInput &s) {
    float3 body = mix(float3(0.012, 0.190, 0.330), float3(0.020, 0.115, 0.185), s.dusk);
    // 阴天的海发灰发绿。
    body = mix(body, float3(0.016, 0.105, 0.135) * (1.0 - 0.3 * s.rain), overcast(s) * 0.85);
    float3 light = body * exp(-max(depth, 0.0) * float3(2.4, 1.12, 0.66));
    // 再深也留一点蓝，不会变成全黑。
    light += float3(0.0008, 0.0085, 0.0320) * (1.0 - exp(-max(depth, 0.0)));
    // 朝着太阳的方向更亮一些。
    float3 r = normalize(float3(sun.x * 0.72, 0.75, sun.z * 0.62));
    float c = max(0.0, dot(d, r));
    float sunny = s.shine * (1.0 - overcast(s));
    light *= 0.62 + sunny * (0.75 * pow(c, 3.0) + 1.3 * pow(c, 18.0)) + (1.0 - sunny) * 0.25;
    light *= mix(1.0, 0.42, smoothstep(0.1, -0.9, d.y));
    return light * (mix(1.0, 0.16, s.night) + 0.8 * s.flash);
}

vertex float4 seaVertex(uint id [[vertex_id]]) {
    // 一个盖住整个屏幕的大三角形。
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
}

// 第一步：把几十个浪加起来，存成一张可以无限拼接的图。
fragment float4 waveMap(float4 position [[position]], constant float4 *wave [[buffer(0)]]) {
    float2 p = position.xy / 256.0;
    float3 sum = float3(0.0);
    float2 curve = float2(0.0);
    for (int n = 0; n < 72; n++) {
        float4 w = wave[n];
        float a = (w.x * p.x + w.y * p.y) * 6.2831853 + w.w;
        float s = sin(a) * w.z;
        float c = cos(a) * w.z;
        // 浪尖比浪谷尖一些，真的水就是这样。
        sum += float3(s, c * w.x * 6.2831853 / tile, c * w.y * 6.2831853 / tile);
    }
    return float4(sum, 1.0);
}

// 第二步：水面像无数个小透镜，把阳光聚成一张晃动的亮网。
fragment float4 lightMap(float4 position [[position]], texture2d<float> map [[texture(0)]]) {
    float2 q = position.xy / 512.0 * tile;
    float deep = 0.62 * 0.25;
    float2 p = q;
    for (int n = 0; n < 5; n++) {
        p = q + deep * map.sample(wrap, p / tile, level(0.0)).yz;
    }
    float e = tile / 256.0;
    float2 dx = map.sample(wrap, (p + float2(e, 0.0)) / tile, level(0.0)).yz - map.sample(wrap, (p - float2(e, 0.0)) / tile, level(0.0)).yz;
    float2 dz = map.sample(wrap, (p + float2(0.0, e)) / tile, level(0.0)).yz - map.sample(wrap, (p - float2(0.0, e)) / tile, level(0.0)).yz;
    float k = deep / (2.0 * e);
    float area = (1.0 - k * dx.x) * (1.0 - k * dz.y) - k * k * dx.y * dz.x;
    return float4(min(1.0 / max(abs(area), 0.06), 9.0), 0.0, 0.0, 1.0);
}

fragment half4 seaFragment(float4 position [[position]],
                           constant SeaInput &s [[buffer(0)]],
                           constant float *heights [[buffer(1)]],
                           texture2d<float> map [[texture(0)]],
                           texture2d<float> net [[texture(1)]]) {
    float2 p = position.xy / s.scale;
    float middle = s.size.x * 0.5;
    // 转回真实的水平方向，再换成米，往上是正。
    float2 r = float2(p.x - middle, p.y - s.surface);
    float ca = cos(s.tilt);
    float sa = sin(s.tilt);
    float2 q = float2(r.x * ca + r.y * sa, r.x * sa - r.y * ca) / metre;

    // 手机晃动激起的波纹，只在靠近屏幕的地方有。
    float f = clamp(p.x / s.size.x, 0.0, 1.0) * 63.0;
    int left = int(f);
    float splash = -mix(heights[left], heights[min(left + 1, 63)], f - float(left)) / metre;
    float2 shift = float2(0.0, s.time * 0.05);
    float line = waves(map, float2(q.x, 0.0) + shift, 0.0).x + splash;
    float depth = line - q.y;

    // 手机往后仰，等于低头看海：海平线升高，看到更多海面。水下看到的是抬头的样子。
    float eyeAbove = 0.15 + (s.eye > 0.0 ? s.eye * 0.0024 : s.eye * 0.0012);
    float eyeBelow = 1.15 - s.eye * 0.0011;

    float3 sun = normalize(float3(s.sun, 1.0));
    float thick = overcast(s);
    float sunny = s.shine * (1.0 - thick);
    float3 color = float3(0.0);
    float grain = fract(52.9829189 * fract(dot(position.xy, float2(0.06711056, 0.00583715))));
    float pixel = 1.0 / (metre * s.scale);

    if (depth < 0.0) {
        float3 d = normalize(float3(q.x, q.y - eyeAbove, eyeBack));
        // 先往前走，看会不会碰到浪。
        float hit = -1.0;
        float top = 0.15;
        if (d.y < 0.02) {
            float from = q.y > top ? (top - q.y) / min(d.y, -0.0001) : 0.0;
            float to = d.y < -0.0005 ? min((-top - q.y) / d.y, 60.0) : 60.0;
            float before = 0.02;
            float t = from;
            float last = from;
            for (int n = 0; n < 18; n++) {
                float u = float(n + 1) / 18.0;
                t = from + (to - from) * u * u;
                float3 a = float3(q.x, q.y, 0.0) + d * t;
                float level0 = clamp(log2(max(t * pixel * 3.0 / (tile / 256.0) * 1.6, 1.0)), 0.0, 6.0);
                float gap = a.y - waves(map, a.xz + shift, level0).x - splash * exp(-a.z * 3.0);
                if (gap < 0.0) {
                    hit = mix(last, t, before / (before - gap));
                    break;
                }
                before = gap;
                last = t;
            }
            // 往下看一定会看到水。
            if (hit < 0.0 && d.y < -0.0005) { hit = to; }
        }
        if (hit >= 0.0) {
            float3 a = float3(q.x, q.y, 0.0) + d * hit;
            // 越远的浪越小，看不清单个的浪，只剩粗糙的反光。
            float level0 = clamp(log2(max(hit * pixel * 2.2 / (tile / 256.0), 1.0)), 0.0, 7.0);
            float3 w = waves(map, a.xz + shift, level0);
            float2 fine = fineSlope(map, a.xz + shift, level0);
            if (s.rain > 0.0) {
                fine += rainRings(a.xz + shift, s.time) * s.rain * exp(-hit * 0.45);
            }
            float3 n = normalize(float3(-w.y - fine.x, 1.0, -w.z - fine.y));
            float facing = max(dot(n, -d), 0.0);
            float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
            float3 m = reflect(d, n);
            // 远处看到的都是浪朝着我们的那一面，照出来的是更高处的天空。
            m.y = abs(m.y) + 0.03 + 0.055 * level0;
            m = normalize(m);
            float3 mirror = skyLight(m, sun, s);
            float rough = 0.05 + 0.05 * level0 + 0.03 * s.rain;
            float3 h = normalize(sun - d);
            float nh = max(dot(n, h), 0.0);
            float a2 = rough * rough;
            float gg = nh * nh * (a2 * a2 - 1.0) + 1.0;
            float glint = a2 * a2 / (3.1416 * gg * gg) * 0.055;
            mirror += sunColor(s) * min(glint, 26.0);
            float3 body = mix(float3(0.006, 0.070, 0.115), float3(0.016, 0.045, 0.075), s.dusk) * mix(1.0, 0.05, s.night);
            body = mix(body, float3(0.012, 0.046, 0.058) * mix(1.0, 0.06, s.night), thick * 0.8);
            // 浪尖薄，光能透过来，带一点绿。
            float thin = clamp(w.x * 14.0 + 0.35, 0.0, 1.0);
            body += mix(float3(0.01, 0.16, 0.15), float3(0.10, 0.08, 0.05), s.dusk) * thin * thin * (0.55 - 0.38 * thick) * mix(1.0, 0.05, s.night);
            color = mix(body, mirror, fresnel);
            float3 far = skyLight(normalize(float3(d.x, 0.01, d.z)), sun, s);
            color = mix(color, far, (1.0 - exp(-hit * 0.022)) * 0.8);
        } else {
            hit = 60.0;
            color = fullSky(normalize(float3(d.x, max(d.y, 0.002), d.z)), sun, s);
        }
        if (s.fog > 0.0) {
            float3 mist = skyLight(normalize(float3(d.x, 0.06, d.z)), sun, s) * 0.96;
            float veil = (1.0 - exp(-hit * 0.55)) * exp(-max(d.y, 0.0) * 2.2);
            color = mix(color, mist, veil * s.fog * 0.93);
        }
        float3 air = skyLight(normalize(float3(d.x, 0.25, d.z)), sun, s);
        if (s.rain > 0.0) {
            // 三层雨丝，近的粗、快，远的细、密。
            for (int n = 0; n < 3; n++) {
                float k = 7.0 + float(n) * 8.0;
                float x = (q.x + q.y * 0.10) * k + float(n) * 3.3;
                float column = floor(x);
                float h = random1(float2(column, float(n) * 13.0));
                float y = q.y * (1.5 + float(n) * 0.8) + s.time * (6.0 + h * 2.0 - float(n) * 0.8) + h * 40.0;
                float drop = random1(float2(column, floor(y)));
                float v = fract(y);
                float w = (fract(x) - 0.5 - (drop - 0.5) * 0.7) / (0.026 + 0.014 * float(n));
                float streak = exp(-w * w) * smoothstep(0.0, 0.25, v) * (1.0 - smoothstep(0.30, 0.62, v)) * step(1.0 - s.rain * 0.75, drop);
                color += (air * 0.70 + 0.010) * streak * (0.50 - 0.11 * float(n));
            }
        }
        if (s.snow > 0.0) {
            for (int n = 0; n < 4; n++) {
                float k = 4.5 + float(n) * 3.5;
                float2 c = float2(q.x + sin(s.time * 0.5 + q.y * 3.0 + float(n)) * 0.05, q.y + s.time * (0.28 - 0.035 * float(n))) * k + float(n) * 9.1;
                float2 cell = floor(c);
                float h = random1(cell + float(n) * 23.0);
                float2 v = fract(c) - 0.5 - (float2(random1(cell + 3.0), random1(cell + 8.0)) - 0.5) * 0.7;
                float size = 0.035 + 0.055 * h * h;
                float flake = exp(-dot(v, v) / (size * size)) * step(1.0 - s.snow * 0.8, h);
                color = mix(color, (air + 0.015) * 1.9 + 0.01, flake * 0.85);
            }
        }
    } else {
        float3 d = normalize(float3(q.x, q.y + eyeBelow, eyeBack));
        float3 eye = float3(q.x, q.y, 0.0);
        float end = 9.0;
        float3 above = float3(0.0);
        bool sees = false;
        if (d.y > 0.004) {
            float t = -q.y / d.y;
            float3 w = float3(0.0);
            float level0 = 0.0;
            // 水面不平，来回修正几次，找到真正碰到水面的地方。
            for (int n = 0; n < 5; n++) {
                float3 a = eye + d * t;
                level0 = clamp(log2(max(t * pixel * 2.2 / (tile / 256.0) / max(d.y, 0.05) * 0.35, 1.0)), 0.0, 7.0);
                w = waves(map, a.xz + shift, level0);
                float goal = (w.x + splash * exp(-a.z * 3.0) - q.y) / d.y;
                t = max(0.0, mix(t, goal, 0.75));
            }
            if (t < end) {
                sees = true;
                end = t;
                float2 fine = fineSlope(map, eye.xz + d.xz * t + shift, level0);
                if (s.rain > 0.0) {
                    fine += rainRings(eye.xz + d.xz * t + shift, s.time) * s.rain * exp(-t * 0.5);
                }
                float3 n = normalize(float3(w.y + fine.x, -1.0, w.z + fine.y));
                float ci = max(dot(-d, n), 0.0);
                float k = 1.0 - 1.777 * (1.0 - ci * ci);
                // 从水里斜着看水面，它像一面镜子，照出深处的蓝色。
                float3 m = reflect(d, n);
                float3 mirror = deepLight(0.10, float3(m.x, -abs(m.y), m.z), sun, s) * (0.75 + 0.9 * (1.0 - abs(m.y)));
                if (k > 0.0) {
                    float3 o = normalize(1.333 * d + (1.333 * ci - sqrt(k)) * n);
                    float ct = sqrt(k);
                    float fresnel = 0.02 + 0.98 * pow(1.0 - min(ct, 1.0), 2.2);
                    float3 sky = skyLight(normalize(float3(o.x, abs(o.y), o.z)), sun, s);
                    float c = max(0.0, dot(o, sun));
                    // 越靠近头顶，天越蓝越暗；斜着看到的是天边，最亮。
                    sky = sky * float3(0.13, 0.50, 0.56) * (0.62 + 0.62 * exp(-abs(o.y) * 3.0));
                    sky += sunColor(s) * (5.0 * pow(c, 500.0) + 0.55 * pow(c, 26.0));
                    above = mix(sky, mirror, fresnel);
                } else {
                    above = mirror;
                }
            }
        }
        // 沿着视线一段段地看：水里的光被波浪聚成一束一束的。
        float3 toSun = normalize(float3(sun.x * 0.62, 0.84, sun.z * 0.42));
        float3 through = float3(1.0);
        float3 fog = float3(0.0);
        float beams = 0.0;
        float far = min(end, 5.0);
        float t0 = 0.0;
        for (int n = 0; n < 16; n++) {
            float u = (float(n) + grain) / 16.0;
            float t = far * u * u + 0.02;
            float3 a = eye + d * t;
            float below = max(-a.y, 0.0);
            float2 up = a.xz + toSun.xz / toSun.y * below + shift;
            float bright = net.sample(wrap, up / tile, level(1.8 + below * 1.8 + t * 0.4)).x;
            beams += (bright - 1.0) * exp(-t * 0.75 - below * 1.35) * (t - t0);
            t0 = t;
        }
        float towards = pow(max(dot(d, toSun), 0.0), 2.0);
        fog = deepLight(-q.y * 0.9 - d.y * 0.25, d, sun, s);
        float3 ray = mix(mix(float3(0.10, 0.50, 0.62), float3(0.42, 0.34, 0.26), s.dusk), float3(0.006, 0.014, 0.024), s.night);
        through = exp(-absorb * end * 1.15) * (1.0 - smoothstep(2.5, 8.5, end));
        color = fog * (1.0 - through * 0.8) + (sees ? above * through : float3(0.0));
        color += ray * beams * (0.35 + towards) * 0.55 * sunny;
        color = max(color, fog * 0.35);

        // 水里飘着的小颗粒，近的大而模糊，远的小。
        for (int n = 0; n < 3; n++) {
            float z = 0.25 + float(n) * 0.35;
            float2 c = (q + float2(d.x, d.y) * z) * (5.0 + float(n) * 3.0) + float2(s.time * 0.02, -s.time * (0.03 + float(n) * 0.01)) + float(n) * 7.7;
            float2 cell = floor(c);
            float r1 = random1(cell + float(n) * 19.0);
            float2 o = (float2(random1(cell + 5.0), random1(cell + 11.0)) - 0.5) * 0.8;
            float size = (0.010 + 0.018 * r1) * (1.0 + float(2 - n) * 0.5);
            float dust = exp(-dot(fract(c) - 0.5 - o, fract(c) - 0.5 - o) / (size * size)) * step(0.74, r1);
            color += ray * dust * (0.10 + 0.20 * r1) * exp(q.y * 1.7);
        }
    }

    // 水面贴着镜头的那一圈：先一道暗边，再一道亮边。
    float edge = depth * metre;
    float dark = exp(-pow((edge - 1.6) / 2.2, 2.0));
    float shine = exp(-pow((edge - 5.2) / 2.6, 2.0));
    float3 rim = skyLight(normalize(float3(q.x, 0.5, 1.0)), sun, s);
    color *= 1.0 - 0.62 * dark;
    color += rim * shine * 0.20;

    color = filmic(color * mix(1.02, 1.5, s.night));
    color = pow(color, float3(1.0 / 2.2));
    color += (random1(position.xy) - 0.5) / 128.0;
    return half4(float4(clamp(color, 0.0, 1.0), 1.0));
}
