#include <metal_stdlib>
using namespace metal;

// Units: the ring of hour dots has radius 1. x right, y down, z toward the viewer.
constant float PI = 3.14159265;
constant float VIEW = 1.46;            // half-width of the canvas
constant float2 SUB = float2(0, .536); // small-seconds centre
constant float ZTOP = .16;

enum Mat : uint { DIAL, RING, STEEL, LUME, SUBRING, SUBFIELD, SKY, MOON, DISC, BLACK, SATIN, EDGE, OUTSIDE };

struct Params {
    uint width, frame, spp; float moon;
    float hour, minute, seconds, date;
    float exposure, hideHands, sprite, dateSpan;   // dateSpan: degrees the date hand crosses during this frame
    float4 rect;                       // centre x, y, half-width, half-height; all zero = whole canvas
    float4 ambient, sun;               // the room's light and a low sun's, rgb; sun.w: its side, 1 right, -1 left
    float4 lean;                       // xy: how far the watch leans towards the pointer; z: 1 while only the sun is being traced
    float4 crown;                      // how far out, how far turned, how blurred by turning; w: 1 while the calendar is not today's
    float4 span;                       // degrees the hour and the minute hand cross during this frame
    float4 tilt;                       // how the watch is tipped as it is carried; see Tilt.metal
};

// ---------- shapes ----------
static float sdBox(float2 p, float2 b, float r) { float2 q = abs(p) - b + r; return length(max(q, 0.f)) + min(max(q.x, q.y), 0.f) - r; }
static float2 rot(float2 p, float deg) { float a = deg * PI / 180, c = cos(a), s = sin(a); return float2(c*p.x + s*p.y, -s*p.x + c*p.y); }
/// to a frame where +x points outward along the given clock angle, +y clockwise
static float2 radial(float2 p, float deg) { return rot(p, deg - 90); }
static float hash(uint2 v) { v = v * 1664525u + 1013904223u; v.x += v.y * 1664525u; v.y += v.x * 1664525u; v ^= v >> 16; v.x += v.y * 1664525u; return float(v.x >> 8) / 16777216.f; }
static float vnoise(float2 p) { int2 i = int2(floor(p)); float2 f = fract(p); f = f*f*(3 - 2*f);
    #define H(a,b) hash(uint2(i + int2(a,b) + 40000))
    return mix(mix(H(0,0),H(1,0),f.x), mix(H(0,1),H(1,1),f.x), f.y); }

static float smax(float a, float b, float k) { float h = saturate(.5 + .5*(a - b)/k); return mix(b, a, h) + k*h*(1 - h); }

/// Faceted applied marker: a long roof with a sloped outer end, tapering to the centre.
static float marker(float2 p, float deg, float r0, float r1, float halfW, thread float &h) {
    float2 q = radial(p, deg);
    float t = saturate((q.x - r0) / (r1 - r0));
    float w = mix(.005f, halfW, t);
    float side = w - abs(q.y);
    float inside = min(side, min(q.x - r0, r1 - q.x));
    h = .006 + min(min(side * .34f, (r1 - q.x) * .24f), (q.x - r0 + .004f) * 1.5f);
    return -inside;
}

struct Surf { float z; uint mat; };

/// The whole watch without its hands, as relief seen from straight above.
static Surf surface(float2 p, float moonAngle, texture2d<float> relief, sampler smp) {
    float r = length(p);
    Surf s = { 0, DIAL };
    if (r < 1.048) s = { 0, DIAL };
    else if (r < 1.056) s = { -.006, DIAL };
    else if (r < 1.142) { float k = (r - 1.056); s = { .001f + k*.05f + k*k*.55f, RING }; }
    else if (r < 1.158) { float k = (r - 1.142) / .016; s = { .012f + .010f * sin(k * PI), STEEL }; }
    else if (r < 1.200) { float k = (r - 1.158); s = { .012f + k * .55f, SATIN }; }
    else if (r < 1.209) s = { .030, BLACK };
    else if (r < 1.222) { float k = (r - 1.2155) / .0065; s = { .070f + .006f * sqrt(max(0.f, 1 - k*k)), STEEL }; }
    else if (r < 1.227) s = { .058, STEEL };
    else if (r < 1.250) { float k = (r - 1.2385) / .0115; s = { .078f + .010f * sqrt(max(0.f, 1 - k*k)), STEEL }; }
    else if (r < 1.357) { float k = (r - 1.250); s = { .090f - k * .50f - k*k*.9f, STEEL }; }
    else if (r < 1.366) s = { .012, STEEL };
    else if (r < 1.402) { float k = (r - 1.366) / .036; s = { .026f - .022f * k*k, SATIN }; }
    else s = { -.05, OUTSIDE };

    if (r < 1.05) {
        // small-seconds counter
        float2 q = p - SUB; float d = length(q);
        if (d < .404) {
            if (d > .400) s = { -.001f - (.404f - d) * 1.1f, SUBRING };
            else if (d > .335) s = { -.0055, SUBRING };
            else if (d > .328) s = { -.0055f + .0016f * sin((d - .328f) / .007f * PI), SUBRING };
            else {
                s = { -.0075, SUBFIELD };
                // moon window: half disc, minus two humps and the arbor boss
                float a = 90;
                float2 L = float2(-sin(a*PI/180) * .197f, -.010f), R = float2(-L.x, L.y);
                float win = abs(q.x) < .15f ? max(d - .326f, q.y + .004f) : smax(d - .326f, q.y + .064f, .016f);
                float hump = min(min(length(q - L) - .131f, length(q - R) - .131f), length(q) - .052f);
                // round the outer corners
                win = max(win, -hump);
                if (win < 0) {
                    float2 m = float2(sin(moonAngle*PI/180), -cos(moonAngle*PI/180)) * .194;
                    s = { -.046, SKY };
                    if (length(q - m) < .117 || length(q + m) < .117) {
                        float e = min(length(q - m), length(q + m)) / .117;
                        s = { -.046f + .020f * sqrt(1 - e*e*.94f), MOON };
                    }
                } else s.z += .004 * smoothstep(0.f, .006f, win) - .004;
            }
        }
        // day and month windows
        for (int i = -1; i <= 1; i += 2) {
            float2 w = p - float2(.2505 * i, -.3095);
            float frame = sdBox(w, float2(.1290, .0800), .002);
            if (frame < 0) {
                float2 hq = abs(w) - float2(.0960, .0440); float hole = max(hq.x, hq.y);
                if (hole < 0) s = { -.032, DISC };
                else if (hole < .021) s = { -.0015f - (.021f - hole) * .30f, SATIN };
                else s = { .0025, STEEL };
            }
        }
        // luminous dots, each in a fine bright cup
        float a = atan2(p.x, -p.y); float k = round(a / (PI/6)); float2 c = float2(sin(k*PI/6), -cos(k*PI/6));
        float dd = length(p - c);
        if (dd < .0298) s = dd < .0272 ? Surf{ .003f + .0065f * sqrt(1 - pow(dd/.0272f, 2) * .97f), LUME } : Surf{ -.004, EDGE };
        // faceted hour markers
        const float ang[8] = { 30, 60, 120, 150, 210, 240, 300, 330 };
        for (int i = 0; i < 8; i++) {
            bool small = i == 3 || i == 4; float h;
            float m = marker(p, ang[i], small ? .800 : .672, small ? .928 : .935, small ? .0265 : .0300, h);
            if (m < 0) s = { h, STEEL }; else if (m < .003) { float h2; if (marker(p - float2(0, .0022), ang[i], small ? .800 : .672, small ? .928 : .935, small ? .0265 : .0300, h2) < 0) s = { -.002, EDGE }; }
        }
        // applied numerals and emblem, from a signed distance field
        float sd = relief.sample(smp, p / (2*VIEW) + .5, level(0)).r;
        if (sd < 0) { float e = saturate(-sd / .0060); s = { .0150f + .0062f * sqrt(1 - (1-e)*(1-e)), STEEL }; }
        else if (sd < .02) {
            // the lower flank shows because the camera sits slightly below the dial's axis
            float wall = 1;
            for (int i = 1; i <= 6; i++) if (relief.sample(smp, (p - float2(0, .0016 * i)) / (2*VIEW) + .5, level(0)).r < 0) { wall = (i - 1) / 6.f; break; }
            if (wall < 1) s = { .0095f - .0052f * wall, STEEL };
            else if (sd < .0020) s = { -.002, EDGE };
        }
    }
    return s;
}

kernel void buildRelief(texture2d<float, access::write> outH [[texture(0)]],
                        texture2d<uint, access::write> outM [[texture(1)]],
                        texture2d<float> relief [[texture(2)]],
                        constant Params &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler smp(filter::linear);
    float n = outH.get_width(); float px = 2*VIEW/n;
    float2 p = (float2(id) + .5) * px - VIEW;
    if (P.rect.z > 0) { float2 c = abs(p - P.rect.xy) - P.rect.zw - .10f; if (max(c.x, c.y) > 0) return; }        // only a part is wanted; the rest stays as it was
    float z = 0;
    for (int i = 0; i < 16; i++) z += surface(p + (float2(i&3, i>>2) - 1.5) * px / 4, P.moon, relief, smp).z;
    outH.write(z / 16, id);
    outM.write(uint4(surface(p, P.moon, relief, smp).mat), id);
}

// ---------- the studio ----------
// A finite softbox overhead, black flags at its edges, and a cyclorama whose brightness round
// the horizon is measured from the reflections in the polished bezel of the reference photo.
static float cyc(float az, constant float *table) {
    float f = fract(az / (2*PI) + 1) * 360; int i = int(f);
    return mix(table[i % 360], table[(i + 1) % 360], f - i);
}
static float3 studio(float2 p, float3 d, constant float *table) {
    float z = max(d.z, .03f);
    float2 q = p + d.xy / z * 1.6;
    float box = sdBox(q - float2(0, -.10), float2(1.42, 1.36), .45);
    float panel = 1 - smoothstep(-.16f, .10f, box);
    float fall = clamp(1.02 - .15 * q.y, .80, 1.20) - .04 * saturate(length(q));
    float wall = cyc(atan2(d.x, -d.y), table);
    float out = smoothstep(2.0f, 3.1f, length(q));
    float l = max(panel * fall, mix(.035f, wall, out));
    return l * float3(.996, 1, 1.004);
}

// A low sun: a broad lamp a little above the horizon, to one side. Its light adds to the studio's, so it is traced
// once by itself and mixed in with whatever colour and strength the hour calls for.
constant float LAMP = 14, LAMPGAIN = 5.2;
static float3 lampAt(float side) { return normalize(float3(.84f * side, -.24f, .48f)); }
static float lamp(float3 d, float side) { return LAMPGAIN * exp(LAMP * (dot(normalize(d), lampAt(side)) - 1)); }

/// The light of the room at p. At night it is one lamp above and to the left, falling away down the watch.
static float3 roomAt(float2 p, constant Params &P) {
    float f = 1.62f - 1.05f * smoothstep(-1.7f, 1.9f, dot(p, float2(.42f, .91f)));
    return P.ambient.rgb * mix(1.f, f, P.ambient.w);
}

// ---------- light transport ----------
struct Rng { uint s; float next() { s = s * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28) + 4)) ^ s) * 277803737u; w = (w >> 22) ^ w; return float(w >> 8) / 16777216.f; } };

static float heightAt(texture2d<float> H, float2 p) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    return H.sample(smp, p / (2*VIEW) + .5, level(0)).r;
}
static uint matAt(texture2d<uint> M, float2 p) { int n = M.get_width(); return M.read(uint2(clamp(int2((p / (2*VIEW) + .5) * n), 0, n - 1))).r; }
static float3 normalAt(texture2d<float> H, float2 p) {
    float e = 1.25 * 2*VIEW / H.get_width();
    return normalize(float3(heightAt(H, p - float2(e,0)) - heightAt(H, p + float2(e,0)), heightAt(H, p - float2(0,e)) - heightAt(H, p + float2(0,e)), 2*e));
}
static bool march(texture2d<float> H, float3 o, float3 d, thread Rng &g, thread float3 &hit) {
    if (d.z < .015) d.z = .015;
    float tmax = min((ZTOP - o.z) / d.z, 1.6f); const int N = 28; float j = g.next();
    for (int i = 0; i < N; i++) {
        float u = (i + j) / N; float3 q = o + d * (tmax * u * u + .0006);
        if (heightAt(H, q.xy) > q.z + .0004) { hit = q; return true; }
    }
    return false;
}
static float3x3 basis(float3 n) { float3 t = normalize(abs(n.x) > .9 ? cross(n, float3(0,1,0)) : cross(n, float3(1,0,0))); return float3x3(t, cross(n, t), n); }
static float3 cosine(float3 n, thread Rng &g) { float a = 2*PI*g.next(), r = sqrt(g.next()); return basis(n) * float3(r*cos(a), r*sin(a), sqrt(max(0.f, 1 - r*r))); }
/// reflect the straight-down view ray about a microfacet normal
static float3 gloss(float3 n, float rough, thread Rng &g) {
    float a = rough*rough, u = g.next(), ph = 2*PI*g.next();
    float ct = sqrt((1 - u) / (1 + (a*a - 1) * u)), st = sqrt(max(0.f, 1 - ct*ct));
    float3 h = basis(n) * float3(st*cos(ph), st*sin(ph), ct);
    float3 d = 2 * h.z * h - float3(0,0,1);
    return d;
}

struct Look { float3 base; float rough, metal, coat; };
static Look lookOf(uint m, float2 p, float4 ink, float3 n) {
    Look k;
    switch (m) {
        case STEEL:    k = { float3(.93,.935,.94), .035, 1, 0 }; break;
        case SATIN:    k = { float3(.84,.845,.855), .40, 1, 0 }; break;
        case LUME:     k = { float3(1.10,1.10,1.085), .36, .86, 0 }; break;
        case SKY:      k = { float3(.0052,.0230,.108), .12, 0, .008 }; break;
        case MOON:     k = { float3(.98,.98,.97), .46, .62, 0 }; break;
        case EDGE:     k = { float3(.16,.165,.175), .5, .5, 0 }; break;
        case DISC:     k = { float3(.78,.80,.84), .5, 0, .03 }; break;
        case BLACK:    k = { float3(.05), .5, 0, .02 }; break;
        case SUBFIELD: k = { float3(.86,.865,.87), .40, .62, 0 }; break;
        case SUBRING:  k = { float3(.86,.865,.87), .36, .62, 0 }; break;
        case RING:     k = { float3(.84,.845,.85), .42, .60, 0 }; break;
        default:       k = { float3(.855,.86,.866), .36, .66, 0 }; break;
    }
    k.base = mix(k.base, ink.rgb / max(ink.a, .001f), ink.a);
    k.metal *= 1 - ink.a; k.coat = max(k.coat, .012f * ink.a);
    return k;
}

kernel void trace(texture2d<float, access::read_write> acc [[texture(0)]],
                  texture2d<float> H [[texture(1)]], texture2d<uint> M [[texture(2)]], texture2d<float> ink [[texture(3)]],
                  constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]],
                  uint2 id [[thread_position_in_grid]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear);
    float px = 2*VIEW / acc.get_width();
    if (P.rect.z > 0) { float2 c = abs((float2(id) + .5) * px - VIEW - P.rect.xy) - P.rect.zw - 3*px; if (max(c.x, c.y) > 0) return; }
    Rng g = { (id.x * 1973u + id.y * 9277u + P.frame * 26699u) | 1u }; g.next(); g.next();
    float4 sum = 0;
    bool sunOnly = P.lean.z > 0; float3 there = lampAt(P.sun.w);
    for (uint i = 0; i < P.spp; i++) {
        float2 p = (float2(id) + float2(g.next(), g.next())) * px - VIEW;
        uint m = matAt(M, p);
        if (m == OUTSIDE) continue;
        float3 o = float3(p, heightAt(H, p) + .0008), n = normalAt(H, p), L = 0, T = 1;
        for (int b = 0; b < 3; b++) {
            float4 c = ink.sample(smp, o.xy / (2*VIEW) + .5, level(0));
            Look k = lookOf(m, o.xy, c, n);
            float R = length(o.xy);
            if (m == SKY) { float2 q = o.xy - SUB; k.base *= mix(1.15f, .30f, smoothstep(.15f, .325f, -q.y) * .9f); }
            // brushed and grained finishes live in the normal, not the colour
            float3 nn = n;
            if (m == DIAL && c.a < .5) {
                float az = atan2(o.x, -o.y);
                float brush = vnoise(float2(az * 420, R * 5)) + .6 * vnoise(float2(az * 1100 + 31, R * 9)) - .8;
                float2 tang = float2(cos(az), sin(az));
                nn = normalize(n + float3(tang * (brush * .014 + (g.next() - .5) * .62), 0));
                k.rough = .17;
            } else if (m == RING || m == SUBFIELD) {
                float2 u = rot(o.xy, 45) * 150;
                nn = normalize(n + float3((sin(u.x * PI) * .010) + (vnoise(o.xy * 520) - .5) * .05, (sin(u.y * PI) * .010) + (vnoise(o.xy * 520 + 77) - .5) * .05, 0));
            }
            bool metallic = k.metal > .01, mirrored = false; float3 d; float pick = g.next(), spec = metallic ? k.metal : (k.coat > 0 ? .3f : 0.f);
            if (pick < spec) { mirrored = true; d = gloss(nn, k.rough, g); T *= metallic ? k.base : float3(k.coat / spec); if (dot(d, n) < .01) d = normalize(d + n * (.02 - dot(d, n))); }
            else { d = cosine(nn, g); T *= metallic ? k.base : k.base / (1 - spec); }
            float3 hit;
            if (sunOnly) {
                if (!mirrored) {            // aim at the lamp instead of waiting to hit it by chance
                    float w = 1 + log(max(g.next(), 1e-6f)) / LAMP, a = 2*PI*g.next(); float3 l = basis(there) * float3(sqrt(max(0.f, 1 - w*w)) * float2(cos(a), sin(a)), w);
                    if (l.z > .015f && dot(l, nn) > 0 && !march(H, o, l, g, hit)) L += T * dot(l, nn) * 2 / LAMP * LAMPGAIN;
                }
                if (!march(H, o, d, g, hit)) { if (mirrored) L += T * lamp(d, P.sun.w); break; }
                if (b == 2) break;
            } else {
            if (!march(H, o, d, g, hit)) { L += T * studio(o.xy, d, table); break; }
            if (b == 2) { L += T * .10; break; }
            }
            m = matAt(M, hit.xy); if (m == OUTSIDE) break;
            o = float3(hit.xy, heightAt(H, hit.xy) + .0008); n = normalAt(H, hit.xy);
        }
        sum += float4(min(L, 6.f), 1);
    }
    acc.write(acc.read(id) + float4(sum.rgb, sum.a) / float(P.spp), id);
}

/// Which way the polished parts face, so that their reflections can move: normal and coverage, and where the dial is sunray-brushed.
kernel void facets(texture2d<float> H [[texture(0)]], texture2d<uint> M [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2*VIEW / out.get_width(); float4 sum = 0;
    for (int i = 0; i < 4; i++) {
        float2 p = (float2(id) + float2(i & 1, i >> 1) * .5f + .25f) * px - VIEW; uint m = matAt(M, p);
        if (m == STEEL) sum += float4(normalAt(H, p).xy, 1, 0); else if (m == DIAL) sum.w += 1;
    }
    out.write(sum / 4, id);
}

// ---------- hands, lit live ----------
struct Hand { float d; float h; float3 n; float3 base; float rough; bool metal; };

/// Dauphine hand: a kite folded along its spine, with a luminous slot let into the ridge.
static Hand dauphine(float2 p, float deg, float tip, float halfW, float tail, float s0, float s1, float px = .002) {
    float2 q = radial(p, deg);
    float w = q.x > 0 ? halfW * (1 - q.x / tip) : halfW * (1 + q.x / tail);
    float slope = q.x > 0 ? halfW / tip : halfW / tail;
    Hand k; k.d = (abs(q.y) - w) / sqrt(1 + slope*slope);
    float t = .21; bool polished = q.y > 0; float2 nq = float2(t * slope * sign(q.x), t * sign(q.y));
    float slot = sdBox(q - float2((s0+s1)/2, 0), float2((s1-s0)/2, .0068), .0066);
    k.h = 0; k.base = polished ? .955 : .79; k.rough = polished ? .10 : .34; k.metal = true;
    float in_ = saturate(.5 - slot / px), rim = in_ * saturate(.5 + (slot + .0022f) / px);
    k.base = mix(k.base, float3(.88,.88,.865), in_); k.base = mix(k.base, float3(.30), rim * .85);
    k.rough = mix(k.rough, .42f, in_); nq *= 1 - in_;
    float2 nn = rot(nq, 90 - deg);
    k.n = normalize(float3(nn, 1));
    return k;
}
static Hand smallSeconds(float2 p, float deg) {
    float2 q = radial(p - SUB, deg);
    float w = q.x > 0 ? mix(.0125f, .0020f, saturate(q.x / .374f)) : mix(.0105f, .0170f, saturate(-q.x / .150f));
    float d = max(abs(q.y) - w, max(q.x - .374f, -q.x - .150f));
    float hub = length(q) - .0385f; d = min(d, hub);
    float2 nq = hub < 0 ? q / .0385f * .28f * smoothstep(.020f, .0385f, length(q)) : float2(0, clamp(q.y / w, -1.f, 1.f) * .22f);
    Hand k; k.d = d; k.h = 0; k.rough = .16; k.metal = true; k.base = float3(.0195,.051,.262);
    float pin = length(q);
    if (pin < .0150) { k.base = pin > .0118 ? float3(.03) : (pin < .0050 ? float3(.02) : float3(.9)); nq = q / .015f * .5f; }
    k.n = normalize(float3(rot(nq, 90 - deg), 1));
    return k;
}
static Hand dateHand(float2 p, float deg) {
    float2 q = radial(p, deg); float R = length(q), a = atan2(q.y, q.x) * 180/PI;
    float needle = max(abs(q.y) - .0032f, max(-q.x, q.x - 1.040f));
    float hub = R - .084f;
    float stem = max(abs(q.y) - .0075f, max(1.026f - q.x, q.x - 1.072f));
    float half_ = 3.55; float2 e = float2(cos(half_*PI/180), sin(half_*PI/180)) * 1.0665;
    // the red anchor: a bar along the date ring, with rounded ends
    float bow = max(abs(R - 1.0665f) - .0082f, (abs(a) - half_) * PI/180 * 1.07f);
    float fluke = length(float2(q.x, abs(q.y)) - e) - .0112f;
    float red = min(min(stem, bow), fluke);
    Hand k; k.h = 0; k.metal = true; k.rough = .14; k.base = hub < 0 ? .90 : .56; k.d = min(min(needle, hub), red);
    float2 nq = float2(0, clamp(q.y / .0032f, -1.f, 1.f) * .30f);
    if (hub < 0) nq = q / .084f * .30f * smoothstep(.070f, .084f, R);
    if (red < 0) { k.base = float3(.60,.020,.070); k.metal = false; k.rough = .3; nq = 0; }
    k.n = normalize(float3(rot(nq, 90 - deg), 1));
    return k;
}
static float cap(float2 p) { return length(p) - .0285f; }

struct VOut { float4 pos [[position]]; float2 p; };
vertex VOut quadV(uint i [[vertex_id]], constant Params &P [[buffer(0)]]) { float2 v = float2(i & 1, i >> 1); VOut o; o.pos = float4(v * 2 - 1, 0, 1); float2 u = float2(v.x*2 - 1, 1 - v.y*2); o.p = P.rect.z > 0 ? P.rect.xy + u * P.rect.zw : u * VIEW; return o; }

constant float Z_DATE = .034, Z_HOUR = .060, Z_MIN = .088, Z_SEC = .020, Z_CAP = .104;

/// Could the date hand, crossing `dateSpan` degrees in this frame, come within `margin` of p?
static bool inSweep(float2 p, float margin, constant Params &P) {
    float r = length(p); if (r < .24f) return true;
    float a = atan2(p.x, -p.y) * 180 / PI - P.date; a -= 360 * round(a / 360);
    return abs(a) < P.dateSpan * .5f + (margin + .075f) / r * 180 / PI;
}

/// share of the softbox's light reaching p at height z that the hands above it block
static float shade(float2 p, float z, int level, constant Params &P, float dither) {
    // a hand farther away than its shadow can reach is left out of all the samples below
    bool near[4];
    #define NEAR(I, L, Z, D) { float2 q = p + float2(-.16, -.62) * (Z - z); near[I] = level < L && z < Z - .001 && (D) < 1.27f * (Z - z) + .01f; }
    NEAR(0, 1, Z_SEC, smallSeconds(q, P.seconds).d)
    NEAR(1, 2, Z_DATE, P.dateSpan < .25f ? dateHand(q, P.date).d : inSweep(q, 1.27f * (Z_DATE - z), P) ? 0.f : 9.f)
    // a hand that spins has no shadow to speak of
    NEAR(2, 3, Z_HOUR, P.span.x < .25f ? dauphine(q, P.hour, .655, .080, .165, .080, .340).d : P.span.x < 40 ? 0.f : 9.f)
    NEAR(3, 4, Z_MIN, P.span.y < .25f ? dauphine(q, P.minute, .982, .076, .152, .094, .508).d : P.span.y < 40 ? 0.f : 9.f)
    if (!(near[0] || near[1] || near[2] || near[3])) return 1;
    float lit = 0; const int N = 56;
    for (int i = 0; i < N; i++) {
        float r = sqrt((i + .5) / N) * 1.25, a = i * 2.39996 + dither * 6.2831;
        // key light sits above centre, so shadows fall down the dial
        float2 s = float2(cos(a), sin(a)) * r + float2(-.16, -.62);
        float b = 0;
        #define UNDER(Z, D) { float2 q = p + s * (Z - z); b = max(b, smoothstep(.0015f, -.0015f, D)); }
        if (near[0]) UNDER(Z_SEC, smallSeconds(q, P.seconds).d)
        if (near[1]) UNDER(Z_DATE, dateHand(q, P.date + P.dateSpan * (fract(i * .618034f) - .5f)).d)
        if (near[2]) UNDER(Z_HOUR, dauphine(q, P.hour + P.span.x * (fract(i * .618034f) - .5f), .655, .080, .165, .080, .340).d)
        if (near[3]) UNDER(Z_MIN, dauphine(q, P.minute + P.span.y * (fract(i * .618034f) - .5f), .982, .076, .152, .094, .508).d)
        lit += 1 - b;
    }
    return lit / N;
}

static float3 handColour(Hand k, float2 p, float z, int level, constant Params &P, constant float *table, float dither) {
    float3 c = 0, v = normalize(float3(-P.lean.xy, 1)); float low = 0; const int N = 64; bool sunny = P.sun.x > 0;
    for (int i = 0; i < N; i++) {
        float u = (i + .5) / N, a = i * 2.39996;
        float3 h; float rr = k.rough * k.rough; float ct = sqrt((1-u)/(1+(rr*rr-1)*u)), st = sqrt(max(0.f,1-ct*ct));
        h = basis(k.n) * float3(st*cos(a), st*sin(a), ct);
        float3 d = 2*dot(h, v)*h - v;
        if (!k.metal) { float r = sqrt(u); d = basis(k.n) * float3(r*cos(a), r*sin(a), sqrt(1-u)); }
        c += studio(p, d, table); if (sunny) low += lamp(d, P.sun.w);
    }
    float occ = shade(p, z, level, P, dither);
    return (c * roomAt(p, P) * mix(.30, 1., occ) + low * P.sun.rgb * .55f) / N * k.base;
}

static float3 tone(float3 c, float e) { c *= e; float3 k = max(c - .82, 0.f); return min(c, .82) + .18 * (1 - exp(-k / .18)); }

/// One hand on its own, for the phone, which can only turn flat pictures.
/// sprite 1 date, 2 hour, 3 minute, 4 seconds, 5 cap; +10 for the matching shadow,
/// blurred about its own centre so that the phone can offset it down the dial at any angle.
static float4 spriteOf(int id, float2 p, float px, constant Params &P, constant float *table) {
    bool shadow = id > 10; if (shadow) id -= 10;
    if (id == 5) { Hand k; k.d = cap(p); k.n = normalize(float3(p / .0285 * .30 * smoothstep(.1f, 1.f, length(p) / .0285f), 1)); k.base = .96; k.rough = .24; k.metal = true;
        float ring = saturate(.5 - (k.d - .0022f) / px), a = saturate(.5 - k.d / px); float3 c = a > 0 ? handColour(k, p, Z_CAP, 5, P, table, 0) : float3(0);
        return float4(c * a, a + (1 - a) * ring * .58); }
    #define SHAPE(Q) (id == 1 ? dateHand(Q, 0) : id == 2 ? dauphine(Q, 0, .655, .080, .165, .080, .340, px) : id == 3 ? dauphine(Q, 0, .982, .076, .152, .094, .508, px) : smallSeconds(Q, 0))
    float z = id == 1 ? Z_DATE : id == 2 ? Z_HOUR : id == 3 ? Z_MIN : Z_SEC;
    if (shadow) {
        float lit = 0; const int N = 96;
        for (int i = 0; i < N; i++) { float r = sqrt((i + .5) / N) * 1.25, a = i * 2.39996; float2 q = p + float2(cos(a), sin(a)) * r * z; lit += 1 - smoothstep(.0015f, -.0015f, SHAPE(q).d); }
        return float4(0, 0, 0, 1 - pow(mix(.16f, 1.f, lit / N), 1/2.3f));   // pictures are blended in display space, not in linear light
    }
    Hand k = SHAPE(p); float a = saturate(.5 - k.d / px);
    return a > 0 ? float4(handColour(k, p, z, 9, P, table, 0) * a, a) : float4(0);
}

/// The share of the frame for which a hand sweeping `span` degrees about `deg` covers p.
static float swept(float2 p, float deg, float span, float tip, float halfW, float tail) {
    float r = max(length(p), 1e-3f), a = atan2(p.x, -p.y) * 180 / PI - deg, sum = 0; span = min(span, 360.f);
    for (int e = 0; e < 2; e++) {                                   // the hand, and its tail on the other side
        float reach = e ? tail : tip; if (r > reach) continue;
        float half_ = min(atan(halfW * (1 - r / reach) / r) * 180 / PI, 90.f), at = a + 180 * e; at -= 360 * round(at / 360);
        for (int k = -1; k <= 1; k++) sum += max(0.f, min(at + 360 * k + half_, span * .5f) - max(at + 360 * k - half_, -span * .5f));
    }
    return saturate(sum / span);
}

/// The baked dial `b` at p with the live hands over it: linear light, and the watch's own coverage.
/// `sun` is the same dial under the low sun alone, `facets` which way its polished parts face.
static float4 withHands(float2 p, float px, float4 b, float3 sun, texture2d<float> facets, constant Params &P, constant float *table, float dither) {
    float3 c = b.rgb / max(b.a, 1e-4f) * roomAt(p, P) + sun / max(b.a, 1e-4f) * P.sun.rgb;
    float r = length(p); float2 lean = P.lean.xy; float far = length(lean); constexpr sampler smp(filter::linear, mip_filter::linear);
    if (far > 1e-4f) {
        // Polished steel that mirrors the studio unobstructed is lit again for the new angle. Hidden or tightly curved parts keep the baked light.
        float turn = abs(fract(atan2(p.x, -p.y) / (.5f * PI) + 4) - .5f); bool bezel = r > 1.24f;
        float flat_ = bezel ? smoothstep(1.2525f, 1.2610f, r) * smoothstep(1.3560f, 1.3500f, r) : r > .66f && r < .945f && turn < .30f ? 1.f : 0.f;     // the bezel and the eight markers
        if (flat_ > 0) {
            float3 v = normalize(float3(-lean, 1)); float now = 0, up = 0, low = 0, cover = 0; const int N = 9; float spread = bezel ? .010f : .022f;
            for (int i = 0; i < N; i++) {              // nine points across the pixel, each with its own facet
                float2 w = fract(float2(.7549f, .5698f) * (i + .5f)) - .5f; float a = i * 2.39996f; float4 f = facets.sample(smp, (p + w * px) / (2*VIEW) + .5f, level(0)); if (f.z < .5f) continue;
                float2 n2 = f.xy / f.z + spread * sqrt((i + .5f) / N) * float2(cos(a), sin(a)); float3 m = normalize(float3(n2, sqrt(max(.05f, 1 - dot(n2, n2))))), d = 2 * dot(m, v) * m - v, e = 2 * m.z * m - float3(0, 0, 1);
                cover += 1; now += studio(p, d, table).y; up += studio(p, e, table).y; if (P.sun.x > 0) low += lamp(d, P.sun.w);
            }
            if (cover > 0) {
                float k = .93f / cover, seen = b.g / max(b.a, 1e-4f), clear = bezel ? 1.f : 1 - smoothstep(.25f, .55f, abs(seen - up * k) * cover / N);
                // swap the steel's share of the pixel; whatever else it covers keeps its light
                float3 was = up * k * roomAt(p, P), lit = now * k * roomAt(p, P) + min(low * k, 6.f) * P.sun.rgb; float share = cover / N * flat_ * clear * smoothstep(0.f, .025f, far);
                c = bezel ? mix(c, lit, share) : max(c + (lit - was) * share, .012f * P.ambient.rgb);
            }
        }
        // the brushed rays light up in two wedges across the lean
        float brushed = facets.sample(smp, p / (2*VIEW) + .5f, gradient2d(float2(px / (2*VIEW), 0), float2(0, px / (2*VIEW)))).w;
        if (brushed > 0) { float along = dot(p / max(r, .05f), lean) / .10f; c *= 1 - brushed * .20f * (1 - exp(-along * along)) * smoothstep(0.f, .3f, r) + brushed * .35f * far; }
    }
    if (r < 1.2 && P.hideHands == 0) {
        c *= mix(.16, 1., shade(p, 0, 0, P, dither));
        #define OVER(K, Z, L) { Hand k = K; float a = saturate(.5 - k.d / px); if (a > 0) c = mix(c, handColour(k, p, Z, L, P, table, dither), a); }
        #define UP(Z) (p - lean * Z)
        OVER(smallSeconds(UP(Z_SEC), P.seconds), Z_SEC, 1)
        if (P.dateSpan < .25) OVER(dateHand(p, P.date), Z_DATE, 2)      // no parallax: it must sit on its number from any side
        else if (r < 1.10 && inSweep(p, px, P)) {               // too fast to freeze: spread the hand over the arc it crosses in this frame
            const int N = 40; float cover = 0, best = 0; float3 base = 0; Hand hand = dateHand(p, P.date);
            for (int i = 0; i < N; i++) {
                Hand k = dateHand(p, P.date + P.dateSpan * ((i + dither) / N - .5f)); float a = saturate(.5 - k.d / px);
                cover += a; base += a * k.base; if (a > best) { best = a; hand = k; }
            }
            if (cover > 0) { hand.base = base / cover; c = mix(c, handColour(hand, p, Z_DATE, 2, P, table, dither), cover / N); }
        }
        #define FLANK(D, G) c = mix(c, float3(G), .85f * saturate(.5 - (D) / px));
        #define SWEPT(Z, L, D, S, ...) { float a = swept(UP(Z), D, S, __VA_ARGS__); if (a > 0) { Hand k; k.d = -1; k.n = float3(0, 0, 1); k.base = .87f; k.rough = .3f; k.metal = true; c = mix(c, handColour(k, p, Z, L, P, table, dither), a); } }
        if (P.span.x >= .25f) SWEPT(Z_HOUR, 3, P.hour, P.span.x, .655, .080, .165) else {
        FLANK(dauphine(UP(Z_HOUR) - float2(0, .0032), P.hour, .655, .080, .165, .080, .340).d, .10)
        OVER(dauphine(UP(Z_HOUR), P.hour, .655, .080, .165, .080, .340, px), Z_HOUR, 3) }
        if (P.span.y >= .25f) SWEPT(Z_MIN, 4, P.minute, P.span.y, .982, .076, .152) else {
        FLANK(dauphine(UP(Z_MIN) - float2(0, .0032), P.minute, .982, .076, .152, .094, .508).d, .07)
        OVER(dauphine(UP(Z_MIN), P.minute, .982, .076, .152, .094, .508, px), Z_MIN, 4) }
        float2 top = UP(Z_CAP); float cd = cap(top);
        { Hand k; k.d = cd; k.n = normalize(float3(top / .0285 * .30 * smoothstep(.1f, 1.f, length(top) / .0285f), 1)); k.base = .96; k.rough = .24; k.metal = true;
          float ring = saturate(.5 - (cd - .0022f) / px); c = mix(c, c * .42, ring);
          float a = saturate(.5 - cd / px); if (a > 0) c = mix(c, handColour(k, p, Z_CAP, 5, P, table, dither), a); }
    }
    if (far > 1e-4f && r < 1.205f) {          // and a breath of reflection slides over the crystal
        float2 to = lean / far; float edge = length(p + to * .34f);
        c += P.ambient.rgb * far * .42f * smoothstep(1.02f, 1.34f, edge) * smoothstep(1.205f, 1.17f, r);
    }
    return float4(c, b.a);
}

/// The low sun on the dial at p. While the calendar is being turned, its windows and the moon take the sun of the dial around them.
static float3 sunAt(texture2d<float> sun, texture2d<float> base, float2 p, float4 b, constant Params &P) {
    constexpr sampler smp(filter::linear, mip_filter::linear); float2 uv = p / (2*VIEW) + .5f, day = abs(float2(abs(p.x) - .2505f, p.y + .3095f)) - float2(.131f, .082f), moon = abs(p - float2(0, .372f)) - float2(.336f, .172f);
    if (P.crown.w == 0 || min(max(day.x, day.y), max(moon.x, moon.y)) > 0) return sun.sample(smp, uv).rgb;
    float3 s = sun.sample(smp, uv, level(log2(sun.get_width() * .030f))).rgb, l = base.sample(smp, uv, level(log2(base.get_width() * .030f))).rgb; return b.rgb * s / max(l, .02f);
}

fragment float4 quadF(VOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> sun [[texture(3)]], texture2d<float> facet [[texture(4)]],
                      constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear);
    float2 p = in.p; float px = fwidth(p.x);
    if (P.sprite > 0) {
        float4 s = spriteOf(int(P.sprite), p, px, P, table); float3 c = tone(s.rgb / max(s.a, 1e-4f), P.exposure);
        return float4(saturate(select(1.055 * pow(max(c, 0.f), 1/2.4) - .055, 12.92 * c, c < .0031308)) * s.a, s.a);
    }
    float dither = hash(uint2(in.pos.xy));
    float4 b = base.sample(smp, p / (2*VIEW) + .5), w = withHands(p, px, b, P.sun.x > 0 ? sunAt(sun, base, p, b, P) : float3(0), facet, P, table, dither); float3 c = w.rgb;
    c = tone(c, P.exposure) + (dither - .5) / 255;
    float alpha = w.a;
    // soft contact shadow on the desktop
    float sh = .42 * exp(-pow(max(0.f, length(p - float2(0, .018)) - 1.375) / .028, 2.f)) ;
    float outA = alpha + (1 - alpha) * sh;
    float3 srgb = select(1.055 * pow(max(c, 0.f), 1/2.4) - .055, 12.92 * c, c < .0031308);
    return float4(saturate(srgb) * alpha, outA);
}

/// divide the running sum by sample count and store premultiplied colour
kernel void resolve(texture2d<float> acc [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                    constant Params &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 a = acc.read(id) / float(P.frame);
    out.write(a, id);
}
