// Everything round the dial: lugs, crown and an alligator strap that runs on for as long as the screen needs.
// Proportions are read off the reference photo, in dial units like the rest.
constant float BODY_X = 1.75;
/// How far up and down a texture of the body reaches.
static float reachOf(texture2d<float> t) { return BODY_X * t.get_height() / t.get_width(); }
constant float4 LUGT = float4(-.4321, .2564, -.4065, .9213), LUGB = float4(-.5675, .3990, -.2991, .9337);
constant float LAP = 3.32;                       // beyond |y| 3.5 the strap repeats every four rows of scales

static float strapHalf(float t) { return .63 + .07 * exp(-(t - 1.3) / 1.0) * (1 - smoothstep(2.9f, 3.5f, t)); }
static float smin(float a, float b, float k) { return -smax(-a, -b, k); }
static float cell(int k, int salt) { return hash(uint2(uint(k * 7 + 101), uint(salt + 31))); }

struct Skin { float e, along, across; };
/// Distance to the border of the scale at p: positive on the scale, negative down in the crease.
static Skin skin(float x, float t, bool top) {
    const float pitch = .83; float first = top ? 1.86 : 1.91;
    int k = int(floor((t - first) / pitch + 1));                 // row 0 touches the case
    Skin s; s.e = 9; s.along = x; s.across = 0;
    float dh = 9;
    for (int j = k - 1; j <= k + 1; j++) {
        if (j < 0) continue;
        int id = (j < 2 ? j : 2 + (j - 2) % 4) + (top ? 40 : 0);
        float line = first + pitch * j + .045 * (.45 - x * x / .36) + .030 * sin(x * 3.1 + 6.28 * cell(id, 1)) + .022 * (vnoise(float2(x * 5 + 9, id * 3.7)) - .5);
        float half_ = .026 + .018 * vnoise(float2(x * 3 + 5, id * 9.1));
        float d = abs(t - line) - half_;
        if (d < dh) { dh = d; s.across = t - line; }
    }
    int id = (k < 2 ? k : 2 + (k - 2) % 4) + (top ? 40 : 0);
    float mid = first + pitch * (k - .5), u = t - mid;
    // one or two creases run lengthwise through each row
    float a = k == 0 ? (top ? .325f + .10f * u : -.355f + .09f * u) : k == 1 && !top ? -.36f + .20f * u : (cell(id, 2) < .5 ? -1 : 1) * (.30f + .10f * cell(id, 3)) + .22f * (cell(id, 4) - .5f) * u;
    float b = k == 0 && top ? -.585f + .30f * (u + .1f) : -sign(a) * (.545f + .03f * cell(id, 5)) + .10f * (cell(id, 6) - .5f) * u;
    float wob = .016 * (vnoise(float2(t * 7, id * 5.3)) - .5);
    float d1 = abs(x - a - wob) - (.009f + .007f * vnoise(float2(t * 6, id * 2.1))), d2 = abs(x - b + wob) - .008f;
    float dv = min(d1, d2);
    if (dv < dh) { s.along = t; s.across = d1 < d2 ? x - a : x - b; }
    s.e = smin(dh, dv, .055);
    return s;
}

struct Part { float z; int m; float e; float fibre; };       // m: 0 nothing, 1 scale, 2 crease, 3 thread
static Part strap(float2 p) {
    bool top = p.y < 0; float t = abs(p.y), w = strapHalf(t), x = p.x;
    Part s = { -1, 0, 0, 0 };
    float edge = w - abs(x); if (edge < 0 || t < 1.262f + .012f * (1 - x*x/.5f)) return s;
    Skin k = skin(x, t, top);
    s.e = k.e; s.m = k.e > 0 ? 1 : 2;
    float round_ = saturate(edge / .075f);
    s.z = .105f * (1 - pow(1 - round_, 2.4f)) + .030f * (1 - x*x / (w*w));                        // padded, thin at the edges
    s.z += .062f * exp(-pow((t - 1.66f) / .21f, 2.f)) - .030f * smoothstep(1.7f, 3.3f, t);         // the hump at the lugs
    s.z += .017f * (1 - exp(-max(k.e, 0.f) / .022f)) + .020f * (1 - exp(-max(k.e, 0.f) / .16f));
    s.fibre = vnoise(float2(k.along * 16 + 3, k.across * 190 + 50)) * .65f + vnoise(float2(k.along * 38, k.across * 420 + 90)) * .35f;
    if (k.e <= 0) s.z += .010f * (s.fibre - .5f);
    else s.z += .0005f * (vnoise(float2(x * 9, t * 95)) - .5f) + .0008f * (vnoise(p * 34) - .5f) + .00026f * (vnoise(p * 210) - .5f);
    // saddle stitching in a pressed channel
    if (t > 1.52f) {
        float u = abs(x) - (w - .140f); s.z -= .014f * exp(-pow(u / .026f, 2.f)) * smoothstep(1.53f, 1.62f, t);
        float f = (t - 1.60f) / .1038f, a = (fract(f) - .5f) * .1038f, side = x > 0 ? 1.f : -1.f;
        float2 q = float2(u * side, a); q = float2(.966f * q.x + .259f * q.y, -.259f * q.x + .966f * q.y);
        float d = length(float2(q.x, max(abs(q.y) - .0255f, 0.f))) - .0145f;
        if (t < 1.60f) d = 1;
        if (d < 0) { s.m = 3; float h = sqrt(max(0.f, 1 - pow((d + .0145f) / .0145f, 2.f))); s.z += .016f * h + .0030f * sin((q.y * 1.0f + q.x * 1.1f) * 330.f) * h; s.fibre = .5f + .5f * sin((q.y + q.x * 1.1f) * 330.f); }
        else if (d < .010f) s.z -= .010f * (1 - d / .010f);
    }
    return s;
}

/// The strap's relief is worked out once, then only looked up while light is traced.
kernel void bodyRelief(texture2d<float, access::write> Z [[texture(0)]], texture2d<float, access::write> K [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * BODY_X / Z.get_width();
    Part s = strap((float2(id) + .5f) * px - float2(BODY_X, BODY_X * Z.get_height() / Z.get_width()));
    Z.write(s.z, id); K.write(float4(s.m / 3.f, saturate(s.e * 8 + .5f), saturate(s.fibre), 1), id);
}
static Part strapAt(texture2d<float> Z, texture2d<float> K, float2 p) {
    constexpr sampler near(filter::nearest);
    float2 uv = float2(p.x / BODY_X, p.y / reachOf(Z)) * .5f + .5f; float4 k = K.sample(near, uv, level(0));
    return { Z.sample(near, uv, level(0)).r, int(k.r * 3 + .5f), (k.g - .5f) / 8, k.b };
}

/// Outer line of a lug at height t, fitted to the photo; the camera sits a little below the watch.
static float lugEdge(float t, bool top) { float u = t - 1.2f; return top ? LUGT.x*u*u*u + LUGT.y*u*u + LUGT.z*u + LUGT.w : LUGB.x*u*u*u + LUGB.y*u*u + LUGB.z*u + LUGB.w; }
static float lugSide(float2 p, thread float &u, thread float &v, thread float &rim) {
    bool top = p.y < 0; float t = abs(p.y), x = abs(p.x), end = top ? 1.522f : 1.702f, o = lugEdge(t, top);
    u = saturate((x - .706f) / max(o - .706f, .02f)); v = saturate((t - 1.02f) / (end - 1.02f)); rim = o - x;
    float2 c = float2(x - o + .05f, t - end + .05f);                                                // rounded outer corner
    float corner = length(max(c, 0.f)) + min(max(c.x, c.y), 0.f) - .05f;
    return max(corner, max(.706f - x, .80f - t));
}

/// Smooth, rounded distance to the watch, for its shadow only.
static float outline(float2 p) {
    float2 a = abs(p);
    float d = smin(length(p) - 1.402f, sdBox(a - float2(.42f, 1.0f), float2(.42f, p.y < 0 ? .50f : .68f), .12f), .10f);
    d = smin(d, a.x - strapHalf(max(a.y, 1.3f)), .06f);
    return smin(d, sdBox(p - float2(1.485f, .038f), float2(.092f, .188f), .03f), .03f);
}
/// Light in a polished lug. Above, it mirrors the panel from end to end; below, it dips through a black flag before the tip.
static float lugLight(float2 p, float u, float v, float rim) {
    float l;
    if (p.y < 0) l = mix(.74f, .95f, smoothstep(0.f, .55f, v)) - .10f * (1 - smoothstep(0.f, .35f, u));
    else { float w = v + .13f * u * u - .03f * sin(u * 3.f);
        l = mix(.70f, .93f, smoothstep(.05f, .5f, v)) - .16f * smoothstep(.35f, .72f, w);
        l = mix(l, .018f, smoothstep(.70f, .80f, w)); l = mix(l, .70f, smoothstep(.935f, .950f, v + .02f * u)); }
    l = mix(l, .05f, smoothstep(.022f, .014f, rim) * (p.y < 0 ? .85f : .7f)); l = mix(l, .80f, smoothstep(.009f, .005f, rim));
    return mix(l, .10f, smoothstep(.035f, .010f, u * .15f));
}

/// The leather's own light: the overhead panel, very bright on black, and two long strips that draw its edges.
static float leatherLight(float2 p, float3 d) {
    float z = max(d.z, .05f); float2 q = float2(p.x, sign(p.y) * min(abs(p.y), 3.5f)) + d.xy / z * 1.6f;
    float panel = 1 - smoothstep(-.25f, .60f, sdBox(q - float2(0, -.02), float2(1.45, 1.12), .45));
    float s = abs(d.x) / z, strip = smoothstep(.45f, .9f, s) * (1 - smoothstep(1.4f, 2.6f, s));
    return panel * 4.9f + strip * .9f + .05f;
}

kernel void bodyTrace(texture2d<float, access::read_write> acc [[texture(0)]], texture2d<float> Z [[texture(1)]], texture2d<float> K [[texture(2)]], constant Params &P [[buffer(0)]],
                      constant float *table [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * BODY_X / acc.get_width(), reach = reachOf(Z);
    Rng g = { (id.x * 1973u + id.y * 9277u + P.frame * 26699u) | 1u }; g.next(); g.next();
    float4 sum = 0; bool sunOnly = P.lean.z > 0;
    for (uint i = 0; i < P.spp; i++) {
        float2 p = (float2(id) + float2(g.next(), g.next())) * px - float2(BODY_X, reach);
        float r = length(p), u, v, rim; float3 c = 0; float a = 0;
        float sx = sign(p.x), sy = sign(p.y), t = abs(p.y);
        Part s = strapAt(Z, K, p);
        if (lugSide(p, u, v, rim) < 0 && r > 1.33f) {
            c = sunOnly ? float3((sx == P.sun.w ? .10f + 1.05f * u * u : .06f) * smoothstep(1.400f, 1.46f, r)) : lugLight(p, u, v, rim) * mix(.30f, 1.f, smoothstep(1.400f, 1.432f, r)) * float3(.985f, .99f, 1.f); a = 1;
        } else if (s.m > 0 && r > 1.33f) {
            float e = 2 * BODY_X / Z.get_width(); float3 n = float3(0, 0, 1);
            Part x0 = strapAt(Z, K, p - float2(e, 0)), x1 = strapAt(Z, K, p + float2(e, 0)), y0 = strapAt(Z, K, p - float2(0, e)), y1 = strapAt(Z, K, p + float2(0, e));
            float2 gr = float2(x0.m && x1.m ? x0.z - x1.z : sx * .008f, y0.m && y1.m ? y0.z - y1.z : 0.f) / (2 * e);
            n = normalize(float3(clamp(gr, -2.5f, 2.5f), 1));
            float cs = n.z, fres = .04f + .96f * pow(1 - cs, 5.f);
            float rough = s.m == 1 ? .30f : .60f, gain = s.m == 1 ? 1.f : .45f;
            float3 d = gloss(n, rough, g); if (d.z < .02f) d.z = .02f; float spec = fres * gain * (sunOnly ? 1.1f * lamp(d, P.sun.w) : leatherLight(p, normalize(d)));
            float3 dd = cosine(n, g); float irr = sunOnly ? .8f * max(0.f, dot(n, lampAt(P.sun.w))) : leatherLight(p, dd) * .22f + (s.m == 1 ? .20f : .95f);
            float3 base = s.m == 1 ? float3(.0058f, .0056f, .0057f) : s.m == 2 ? float3(.004f + .24f * s.fibre * s.fibre * s.fibre) : float3(.10f + .24f * s.fibre);
            float ao = s.m == 1 ? mix(.35f, 1.f, smoothstep(0.f, .018f, s.e)) : s.m == 2 ? mix(.95f, .30f, smoothstep(-.010f, 0.f, s.e)) : 1;
            float under = smoothstep(1.405f, 1.53f, r + .02f * (1 - abs(p.x)));                      // the case hangs over the start of the strap
            float side = smoothstep(0.f, .03f, strapHalf(t) - abs(p.x)) * .8f + .2f; if (t < (p.y < 0 ? 1.52f : 1.70f)) side *= smoothstep(-.01f, .05f, .706f - abs(p.x));
            c = (base * irr + spec) * ao * mix(.10f, 1.f, under) * side; a = 1;
        } else {
            float2 q = p - float2(1.48f, .038f); float R = q.x < .047f ? .188f : .155f;              // crown, a fluted cylinder on its side
            if (q.x > -.085f && q.x < .097f && abs(q.y) < R - (q.x < -.030f ? (-.030f - q.x) * 1.1f : 0.f)) {
                float f = asin(clamp(q.y / R, -1.f, 1.f)), tilt = 0;
                bool ribs = q.x > -.040f && q.x < .047f;
                if (ribs) f += .62f * sin(f * 17.f + .6f); if (q.x > .083f) tilt = (q.x - .083f) * 55; if (ribs && q.x > .036f) tilt = .7f; if (ribs && q.x < -.028f) tilt = -.7f;
                float3 n = normalize(float3(tilt, sin(f), max(cos(f), .12f))), d = gloss(n, ribs ? .16f : .12f, g); d.z = max(d.z, .02f);
                c = .92f * (sunOnly ? float3(lamp(d, P.sun.w) + .10f) : studio(p * .75f, d, table)) * (q.x < -.040f ? .30f : 1.f); if (abs(q.x - .047f) < .004f) c *= .25f; a = 1;
            }
        }
        if (a == 0 && abs(p.x) < .73f && t > 1.1f && t < (p.y < 0 ? 1.50f : 1.68f)) { c = sunOnly ? 0.f : .004f; a = 1; }     // the slit between strap and lug
        if (a == 0) {                                                                                // soft shadow on whatever lies beneath
            float d = max(outline(p - float2(.012f, .045f)), 0.f), n = max(outline(p), 0.f);
            a = saturate(.26f * exp(-d * d / .0045f) + .24f * exp(-d / .11f) + .20f * exp(-n * n / .0003f)) * smoothstep(.34f, .10f, n);
        }
        sum += float4(min(c, 6.f), a);
    }
    acc.write(acc.read(id) + sum / float(P.spp), id);
}
