/// The moving picture themes, for the graphics chip. Compiled when a theme is first shown, so no Xcode is needed.
/// Each theme adds its `backdrop` (behind the cards), and `front` and `cursor` (over them, see-through), to the shared part.
enum Shaders {
    static func source(_ theme: Theme) -> String? {
        let own: String? = switch theme { case .dock, .iron, .film: nil; case .potter: potter; case .doom: doom }
        return own.map { shared + $0 + over }
    }
    private static let shared = #"""
#include <metal_stdlib>
using namespace metal;

// b[0] size, pointer · b[1] time, scale, pull, style · b[2] boost, samples, origin · b[3...8] clicks: x, y, age, style
struct Scene { float2 size, pointer; float time, scale, pull, style, boost; int samples; };
static Scene scene(constant float4 *b) { return Scene{b[0].xy, b[0].zw, b[1].x, b[1].y, b[1].z, b[1].w, b[2].x, int(b[2].y)}; }
vertex float4 whole(uint i [[vertex_id]]) { return float4(float2((i << 1) & 2, i & 2) * 2 - 1, 0, 1); }

static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y); }
static float2 turn(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
static float cut(float d, float w) { return smoothstep(w, -w, d); }

/// Light falling off around a point.
static float glow(float2 d, float r) { return exp(-dot(d, d) / (r * r)); }
static float bolt(float2 p, float2 a, float2 b, float seed, float wild) { // distance to a jagged line
    float2 d = b - a; float l = length(d); d /= l; float2 q = p - a; float u = dot(q, d), v = d.x * q.y - d.y * q.x, k = clamp(u / l, 0., 1.);
    float j = (noise(float2(u * .045, seed)) - .5) * 2 + (noise(float2(u * .16, seed + 9)) - .5) * .8 + (noise(float2(u * .5, seed + 4)) - .5) * .3;
    return length(float2(max(0., max(-u, u - l)), v - j * wild * sin(k * 3.14159)));
}
static float4 over(float4 a, float4 b) { return a + b * (1 - a.a); } // both already multiplied by their alpha
static float4 light(float3 c, float a) { return float4(c * a, clamp(a, 0., 1.) * .35); }
"""#


    /// A picture with its debris cut loose; see Photo.
    private static let doom = #"""
// The picture is 1600 x 1000. b[0] and b[1] as above; its width on the panel and its top edge are fixed here and in Bits.
constant float2 full = float2(1600, 1000);
static float2 lean(Scene s) { return -s.pull * (s.pointer - s.size * float2(.5, .3)) * .014; }
static float2 place(Scene s, float2 q) { return float2(s.size.x * .5 + (q.x - 800) * .37, -34 + q.y * .37) + lean(s); }
fragment float4 backdrop(float4 at [[position]], constant float4 *b [[buffer(0)]], texture2d<float> plate [[texture(0)]]) {
    constexpr sampler m(filter::linear, address::mirrored_repeat); Scene s = scene(b); float2 p = at.xy / s.scale, q = (p - place(s, float2(0))) / .37; float t = s.time;
    // The clouds roll; he stands still.
    float away = smoothstep(330., 560., abs(q.x - 780 - max(0., q.y - 600) * .15)); float2 w = float2(noise(q * .006 + t * .10), noise(q * .006 + 40 - t * .08)) - .5; float3 c = plate.sample(m, (q + w * 46 * away) / full).rgb;
    float3 green = float3(.10, 1, .22); float beat = .75 + .25 * sin(t * 3.1) + .18 * noise(float2(t * 9, 1)); float power = beat * .35 + s.boost * 1.5;
    c += green * power * (glow(q - float2(690, 185), 62) * .55 + glow(q - float2(690, 200), 210) * .30); c += float3(.8, 1, .8) * glow(q - float2(676, 190), 26) * power * .6;
    c += green * (glow((q - float2(874, 412)) * float2(1, 1.7), 13) + glow((q - float2(944, 431)) * float2(1, 1.7), 11)) * (.30 + .25 * sin(t * 1.7) + s.boost * 1.6);
    // Lightning far inside the cloud, now and then, and a lamp under the pointer.
    float k = floor(t * .42), f = fract(t * .42); c *= 1 + step(.55, hash(float2(k, 3))) * exp(-f * 7) * (1.1 + .5 * sin(f * 60)) * glow(q - float2(hash(float2(k, 5)) * 1600, 260), 420) * away; float lamp = glow(p - s.pointer, 95) * s.pull; c = c * (1 + lamp * .8) + green * lamp * .045;
    float low = smoothstep(560., 1000., q.y); c *= mix(1., .42, low); c = mix(c, float3(.010, .030, .020), smoothstep(900., 1500., q.y) * .55);
    float edge = smoothstep(0., 90., p.x) * smoothstep(0., 90., s.size.x - p.x); return float4(c * mix(.72, 1., edge) * smoothstep(2., 38., p.y) + (hash(at.xy) - .5) / 255, 1);
}
struct Bit { float4 box; float4 at; }; // place in the cut-out sheet and size · centre, angle, light
struct BitOut { float4 p [[position]]; float2 uv; float light; };
vertex BitOut bitCorner(uint v [[vertex_id]], uint i [[instance_id]], constant float4 *b [[buffer(0)]], const device Bit *bits [[buffer(1)]]) {
    Scene s = scene(b); Bit k = bits[i]; float2 c = float2(v & 1, v >> 1), q = turn((c - .5) * k.box.zw * .37, k.at.z) + k.at.xy + lean(s) * (1.6 + min(1.6, k.box.w * .02)); BitOut o; o.p = float4(q / s.size * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = (k.box.xy + c * k.box.zw) / 1024; o.light = k.at.w; return o;
}
fragment float4 bitPixel(BitOut in [[stage_in]], texture2d<float> sheet [[texture(0)]], constant float4 *b [[buffer(0)]]) {
    constexpr sampler l(filter::linear); float4 c = sheet.sample(l, in.uv); float vivid = saturate((c.g - max(c.r, c.b)) * 4); c.rgb *= in.light * (1 + vivid * .5); float top = smoothstep(2., 38., in.p.y / b[1].y); return c * float4(float3(top), 1);
}
/// Green lightning from his hand, and a seal that burns where it lands.
static float4 front(Scene s, float2 p, float2 at, float age, float style) {
    float3 g = float3(.30, 1, .50); float2 from = place(s, float2(682, 190)); float fade = saturate(1 - age / 1.3), b = saturate(1 - age / .55), k = floor(age * 26); float4 c = 0;
    if (b > 0) for (int i = 0; i < 3; i++) { float d = bolt(p, from, at, style * 3 + k * 1.7 + i * 11, 16 + 14 * i); c += light(g, (exp(-d / 6) * .55) * b) + light(float3(.9, 1, .93), smoothstep(1.9 - i * .5, .3, d) * b); }
    float2 d = p - at; float r = length(d), a = atan2(d.y, d.x) + age * .7, grow = 1 - pow(1 - saturate(age / .35), 3.), z = 46 * grow; float seal = smoothstep(1.6, .4, abs(r - z)) + smoothstep(1.1, .3, abs(r - z * .80)) * .8 + smoothstep(1.1, .3, abs(r - z * .42)) * .7;
    float2 q = turn(d, age * .7); for (int i = 0; i < 3; i++) { float2 e = abs(turn(q, i * 1.0472)); seal += smoothstep(1.2, .3, abs(e.y - z * .40)) * step(r, z * .80) * .7; }
    seal += step(z * .82, r) * step(r, z * .97) * step(.42, noise(float2(a * 11, 3))) * step(.35, fract(a / 6.28318 * 28)) * .5; c += light(g, seal * fade) + light(g, exp(-r / (16 + 20 * grow)) * fade * .7); return c;
}
static float4 cursor(Scene s, float2 p) {
    float2 d = p - s.pointer; float r = length(d), k = saturate(s.pull); float4 c = light(float3(.25, 1, .45), exp(-r / 15) * .55 * k); float q = floor(s.time * 14);
    for (int i = 0; i < 3; i++) { float a = hash(float2(q, i)) * 6.283; float e = bolt(p, s.pointer, s.pointer + float2(cos(a), sin(a)) * (18 + 16 * hash(float2(q, i + 4))), q + i * 5, 7); c += light(float3(.7, 1, .8), smoothstep(1.2, .2, e) * k * .8); } return c;
}
"""#

    /// A picture in three layers: paper, a drawn circle that turns, and the figure in front; see Chart.
    private static let potter = #"""
constant float2 sheet = float2(1600, 897), middle = float2(860, 667); constant float3 cream = float3(.957, .941, .894);
static float2 place(Scene s, float2 q) { return float2(s.size.x * .5 + (q.x - 690) * .5, q.y * .5); }
static float2 rnd(float k) { return float2(hash(float2(k, 1.7)), hash(float2(k, 8.3))); }
/// Drops of blue ink thrown from a point: how much ink is here.
static float drops(float2 d, float age, float seed, float reach) {
    float v = 0; for (int i = 0; i < 22; i++) { float2 h = rnd(seed + i); float a = h.x * 6.283, far = reach * (.25 + h.y) * (1 - exp(-age * 3.2)); float2 c = float2(cos(a), sin(a)) * far + float2(0, 26 * age * age); v = max(v, cut(length(d - c) - (.7 + 2.3 * hash(h)), .8)); }
    return v;
}
fragment float4 backdrop(float4 at [[position]], constant float4 *b [[buffer(0)]], texture2d<float> paper [[texture(0)]], texture2d<float> disc [[texture(1)]], texture2d<float> figure [[texture(2)]]) {
    constexpr sampler l(filter::linear, address::clamp_to_edge); Scene s = scene(b); float2 p = at.xy / s.scale, q = (p - place(s, 0)) / .5; float angle = b[1].w;
    // Paper, plain where the picture ends.
    float2 in2 = smoothstep(0., 50., q) * smoothstep(0., 50., sheet - q); float3 g = mix(float3(1), paper.sample(l, q / sheet).rgb / .941, in2.x * smoothstep(0., 50., sheet.y - q.y));
    // The circle turns as three rings, one against the other.
    float2 d = q - middle - s.pull * (s.pointer - s.size * .5) * .03; float r = length(d); float2 e = turn(d, -angle * (r > 560 ? 1. : r > 385 ? -1.4 : 1.9)); float3 k = disc.sample(l, (e + 700) / 1400).rgb / .941; g = mix(g, k, smoothstep(657., 653., r));
    float3 c = cream * g; float lamp = glow(p - s.pointer, 105) * s.pull, ink = saturate((1 - g.b) * 2.2) * smoothstep(660., 650., r);
    c = mix(c, float3(.78, .50, .06), ink * (.25 + .75 * max(lamp, s.boost * .8))); c += float3(.05, .035, -.05) * lamp;
    // Ink flies from the tip of the wand.
    float2 tip = place(s, float2(50, 148)); float a = fract(s.time * .28); c = mix(c, float3(.09, .42, .66), drops(p - tip, a * 1.6, floor(s.time * .28) * 31, 46) * (1 - a) * .8);
    c = mix(c, float3(.25, .66, .95), saturate(s.boost * (glow(p - tip, 26) + .5 * glow(p - tip, 70))));
    float4 f = figure.sample(l, q / sheet) * step(0., q.x) * step(q.x, sheet.x) * step(0., q.y) * smoothstep(890., 770., q.y); c = f.rgb + c * (1 - f.a);
    return float4(c + (hash(at.xy) - .5) / 255, 1);
}
static float4 front(Scene s, float2 p, float2 at, float age, float style) {
    float2 d = p - at; float r = length(d), R = 74 * (1 - exp(-age * 4)), fade = smoothstep(1.5, .5, age), a = atan2(d.y, d.x) + age * 1.6;
    float ring = cut(abs(r - R) - .7, .7) + cut(abs(r - R * .82) - .4, .6) + cut(abs(r - R * .91) - R * .06, .8) * step(.72, fract(a * 24 / 6.2832)); float gold = saturate(ring) * fade, blue = drops(d, age, style * 37, 96) * fade;
    return over(float4(float3(.09, .42, .66) * blue, blue), float4(float3(.72, .47, .08) * gold, gold));
}
static float4 cursor(Scene s, float2 p) {
    float2 d = p - s.pointer; float r = length(d), a = atan2(d.y, d.x) + s.time * .8, v = (cut(abs(r - 15) - .4, .6) + cut(abs(r - 12.5) - 1.4, .7) * step(.7, fract(a * 12 / 6.2832))) * s.pull * .75; v = saturate(v); return float4(float3(.72, .47, .08) * v, v);
}
"""#

    private static let over = #"""
fragment float4 effects(float4 at [[position]], constant float4 *b [[buffer(0)]]) {
    Scene s = scene(b); float2 p = at.xy / s.scale; float4 c = 0;
    for (int i = 3; i < 9; i++) if (b[i].z >= 0) c = over(front(s, p, b[i].xy, b[i].z, b[i].w), c);
    c = over(cursor(s, p), c); return clamp(float4(c.rgb, max(c.a, 0.)), 0., 1.);
}
"""#
}
