// Everything round the dial: lugs, crown, and a strap or bracelet that runs on for as long as the screen needs.
// Proportions are read off the reference photo, in dial units like the rest.
constant float BODY_X = 1.75;
/// How far up and down a texture of the body reaches.
static float reachOf(texture2d<float> t) { return BODY_X * t.get_height() / t.get_width(); }
constant float4 LUGT = float4(-.4321, .2564, -.4065, .9213), LUGB = float4(-.5675, .3990, -.2991, .9337);
constant float LAP = 3.32;                       // beyond |y| 3.5 the strap repeats every four rows of scales

/// Which strap it wears: 0 black, 1 brown, 2 navy alligator, 3 the steel bracelet, 4 tan, 5 navy, 6 taupe calfskin.
static int wears(constant Params &P) { return int(P.lean.w + .5f); }
static float strapHalf(float t, int style) { return style == 3 ? .704f - .076f * smoothstep(1.3f, 3.5f, t) : .63 + .07 * exp(-(t - 1.3) / 1.0) * (1 - smoothstep(2.9f, 3.5f, t)); }
static float smin(float a, float b, float k) { return -smax(-a, -b, k); }
static float cell(int k, int salt) { return hash(uint2(uint(k * 7 + 101), uint(salt + 31))); }

struct Skin { float e, along, across; float2 tilt; };
/// Distance to the border of the scale at p: positive on the scale, negative down in the crease.
static Skin skin(float x, float t, bool top, int style) {
    const float pitch = .83; float first = top ? 1.86 : 1.91;
    int k = int(floor((t - first) / pitch + 1));                 // row 0 touches the case
    Skin s; s.e = 9; s.along = x; s.across = 0;
    float dh = 9;
    for (int j = k - 1; j <= k + 1; j++) {
        if (j < 0) continue;
        int id = (j < 2 ? j : 2 + (j - 2) % 4 + style * 8) + (top ? 40 : 0);
        float line = first + pitch * j + .045 * (.45 - x * x / .36) + .030 * sin(x * 3.1 + 6.28 * cell(id, 1)) + .022 * (vnoise(float2(x * 5 + 9, id * 3.7)) - .5);
        float half_ = .026 + .018 * vnoise(float2(x * 3 + 5, id * 9.1));
        float d = abs(t - line) - half_;
        if (d < dh) { dh = d; s.across = t - line; }
    }
    int id = (k < 2 ? k : 2 + (k - 2) % 4 + style * 8) + (top ? 40 : 0);
    float mid = first + pitch * (k - .5), u = t - mid;
    // one or two creases run lengthwise through each row
    float a = k == 0 ? (top ? .325f + .10f * u : -.355f + .09f * u) : k == 1 && !top ? -.36f + .20f * u : (cell(id, 2) < .5 ? -1 : 1) * (.30f + .10f * cell(id, 3)) + .22f * (cell(id, 4) - .5f) * u;
    float b = k == 0 && top ? -.585f + .30f * (u + .1f) : -sign(a) * (.545f + .03f * cell(id, 5)) + .10f * (cell(id, 6) - .5f) * u;
    float wob = .016 * (vnoise(float2(t * 7, id * 5.3)) - .5);
    float d1 = abs(x - a - wob) - (.009f + .007f * vnoise(float2(t * 6, id * 2.1))), d2 = abs(x - b + wob) - .008f;
    float dv = min(d1, d2);
    if (dv < dh) { s.along = t; s.across = d1 < d2 ? x - a : x - b; }
    s.e = smin(dh, dv, .055); int part = id * 3 + (x > max(a, b) ? 2 : x > min(a, b) ? 1 : 0); s.tilt = float2(cell(part, 7), cell(part, 8)) - .5f;
    return s;
}

struct Part { float z; int m; float e; float fibre; };       // m: 0 nothing, 1 scale, 2 crease, 3 thread
/// The pebbles of a smooth hide: soft round bumps of every size, crowded together.
static float pebble(float2 p) {
    int2 c = int2(floor(p)); float2 f = fract(p); float top = 0;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        uint2 k = uint2(c + int2(i, j) + 4096); float2 o = float2(hash(k), hash(k.yx + 977u)); float r = .50f + .42f * hash(k + 3111u);
        float d = length(float2(i, j) + o - f) / r; if (d < 1) top = max(top, (1 - d * d) * (.55f + .45f * r));
    }
    return top;
}
/// One stitch of twisted thread lying at q along y, and the dark holes it dips into at either end. False where neither shows.
static bool stitch(thread Part &s, float2 q, float pitch, float lean) {
    const float thick = .0165f, half_ = .0315f; float2 o = q; q = float2(q.x + lean * q.y, q.y);
    float d = length(float2(q.x, max(abs(q.y) - half_, 0.f))) - thick * mix(1.f, .80f, smoothstep(0.f, half_ + thick, abs(q.y)));
    if (d < 0) { s.m = 3; float h = sqrt(max(0.f, 1 - pow((d + thick) / thick, 2.f))), w = sin((q.y + q.x * 1.5f) * 205.f); s.z += .0170f * h * (1 - .45f * smoothstep(.5f * half_, half_ + thick, abs(q.y))) + .0016f * w * h; s.fibre = (.80f + .20f * w) * (.40f + .60f * h) * (1 - .35f * smoothstep(.4f * half_, half_ + thick, abs(q.y))); return true; }
    float2 k = float2(o.x, (pitch * .5f - abs(o.y)) * .55f); if (length(k) < .0118f) { s.m = 2; s.e = 0; s.fibre = 0; s.z -= .012f; return true; }
    if (d < .012f) s.z -= .010f * (1 - d / .012f);
    return false;
}
/// Clouds in the dye, and in the hide itself. They close up where the strap starts to repeat, as plain leather would show the join.
static float3 clouds(float2 p) { return float3(vnoise(p * 2.6f + 12), vnoise(p * 11 + 80), vnoise(p * 5.5f + 30)) - .5f; }
/// Smooth calfskin: one padded panel inside a seam that runs down both sides and across below the lugs.
static Part calf(float2 p, int style) {
    bool top = p.y < 0; float t = abs(p.y), w = strapHalf(t, style), x = p.x, edge = w - abs(x); Part s = { -1, 0, 0, 0 };
    if (edge < 0 || t < 1.262f + .012f * (1 - x*x/.5f)) return s;
    const float inset = .152f, pitch = LAP / 24; float from = top ? 1.66f : 1.72f, a = edge - inset, b = t - from - .020f * (1 - x*x/.30f), in = smin(a, b, .035f);
    s.m = 1; s.e = 1;
    s.z = .060f * (1 - pow(1 - saturate(edge / .060f), 2.2f)) + .014f * (1 - x*x / (w*w)) + .055f * exp(-pow((t - 1.60f) / .19f, 2.f)) - .030f * smoothstep(1.7f, 3.3f, t);
    s.z += .016f * (1 - exp(-max(in, 0.f) / .040f)) + .020f * (1 - exp(-max(in, 0.f) / .17f)) - .011f * exp(-in * in / .0004f);
    if (in > 0) s.z -= .0034f * exp(-in / .045f) * (.5f + .5f * cos(6.2832f * (a < b ? b : x + 5) / pitch));                  // drawn in a little by each stitch
    float3 cloud = mix(clouds(p), clouds(p - float2(0, sign(p.y) * LAP)), smoothstep(5.6f, 6.84f, t));
    float2 bend = p + .030f * float2(vnoise(p * 7 + 40), vnoise(p * 7 + 70)); float g = .62f * pebble(bend * float2(60, 70)) + .38f * pebble(bend.yx * float2(118, 104) + 31), fine = vnoise(p * 170 + 20);
    s.z += (style == 5 ? .0017f : style == 4 ? .0026f : .0014f) * g + .0003f * (fine - .5f) + .0016f * cloud.z;
    s.fibre = saturate(.24f + .46f * g + .10f * fine + .14f * cloud.x + .14f * cloud.y);      // its tone
    if (abs(a) < .04f && b > 0) stitch(s, float2(-a, (fract(b / pitch) - .5f) * pitch), pitch, .16f);
    else if (abs(b) < .04f && a > -.01f) { float half_ = strapHalf(from, style) - inset, step_ = 2 * half_ / 7; stitch(s, float2(b, (fract((x + half_) / step_) - .5f) * step_), step_, -.16f); }
    return s;
}
static Part strap(float2 p, int style) {
    if (style > 3) return calf(p, style);
    bool top = p.y < 0; float t = abs(p.y), w = strapHalf(t, style), x = p.x;
    Part s = { -1, 0, 0, 0 };
    float edge = w - abs(x); if (edge < 0 || t < 1.262f + .012f * (1 - x*x/.5f)) return s;
    Skin k = skin(x, t, top, style);
    s.e = k.e; s.m = k.e > 0 ? 1 : 2;
    float round_ = saturate(edge / .075f);
    s.z = .105f * (1 - pow(1 - round_, 2.4f)) + .030f * (1 - x*x / (w*w));                        // padded, thin at the edges
    s.z += .062f * exp(-pow((t - 1.66f) / .21f, 2.f)) - .030f * smoothstep(1.7f, 3.3f, t);         // the hump at the lugs
    s.z += .017f * (1 - exp(-max(k.e, 0.f) / .022f)) + .020f * (1 - exp(-max(k.e, 0.f) / .16f));
    s.fibre = vnoise(float2(k.along * 16 + 3, k.across * 190 + 50)) * .65f + vnoise(float2(k.along * 38, k.across * 420 + 90)) * .35f;
    if (k.e <= 0) s.z += .010f * (s.fibre - .5f);
    else s.z += .0005f * (vnoise(float2(x * 9, t * 95)) - .5f) + .0008f * (vnoise(p * 34) - .5f) + .00026f * (vnoise(p * 210) - .5f);
    if (style > 0 && k.e > 0) {                                                                    // the coloured hides are less polished: grain, soft dents, and short wrinkles off each cross crease
        s.z += .0007f * (vnoise(p * 52 + 11) - .5f) + .0004f * (vnoise(p * 104 + 5) - .5f) + .0050f * (vnoise(p * 6.5f + 30) - .5f) + .0014f * (vnoise(p * 17 + 60) - .5f) + dot(k.tilt, float2(x, t - 1.9f - .83f * floor((t - 1.9f) / .83f) - .4f)) * .030f;
        if (k.along == x) { float w_ = vnoise(float2(x * 60 + 40, floor(t * 1.2f) * 7 + 3)), l = .018f + .060f * vnoise(float2(x * 23 + 8, 4)); s.z -= .0050f * smoothstep(.52f, .80f, w_) * smoothstep(l, l * .2f, k.e); }
    }
    // saddle stitching in a pressed channel
    if (t > 1.52f) {
        float u = abs(x) - (w - .140f); s.z -= .014f * exp(-pow(u / .026f, 2.f)) * smoothstep(1.53f, 1.62f, t);
        float f = (t - 1.60f) / .1038f, a = (fract(f) - .5f) * .1038f, side = x > 0 ? 1.f : -1.f;
        float2 q = float2(u * side, a); q = float2(.966f * q.x + .259f * q.y, -.259f * q.x + .966f * q.y);
        float thick = style ? .0118f : .0145f, d = length(float2(q.x, max(abs(q.y) - (style ? .0215f : .0255f), 0.f))) - thick;
        if (t < 1.60f) d = 1;
        if (style && t > 1.60f && length(float2(q.x, (.0519f - abs(q.y)) * .9f)) < .0135f && d > 0) { s.m = 2; s.e = 0; s.fibre = 0; s.z -= .012f; return s; }      // the holes show between the stitches
        if (d < 0) { s.m = 3; float h = sqrt(max(0.f, 1 - pow((d + thick) / thick, 2.f))); s.z += .016f * h + .0030f * sin((q.y * 1.0f + q.x * 1.1f) * 330.f) * h; s.fibre = .5f + .5f * sin((q.y + q.x * 1.1f) * 330.f); }
        else if (d < .010f) s.z -= .010f * (1 - d / .010f);
    }
    return s;
}

/// The inside of a leather strap: smooth, thin at the edges, with the seam coming through.
static Part lining(float2 p, int style) {
    bool top = p.y < 0, scaly = style < 3; float t = abs(p.y), w = strapHalf(t, style), x = p.x, edge = w - abs(x); Part s = { -1, 0, 0, 0 };
    if (edge < 0 || t < 1.262f + .012f * (1 - x*x/.5f)) return s;
    s.m = 1; s.e = 1; float inset = scaly ? .140f : .152f, pitch = scaly ? LAP / 32 : LAP / 24, from = scaly ? 1.58f : top ? 1.66f : 1.72f, a = edge - inset, b = t - from;
    float fine = .6f * pebble(p * float2(128, 138)) + .4f * vnoise(p * 210 + 20);
    s.z = .046f * (1 - pow(1 - saturate(edge / .046f), 2.2f)) + .010f * (1 - x*x / (w*w)) + .0008f * fine - .006f * exp(-a * a / .0005f) * smoothstep(-.05f, .02f, b); s.fibre = saturate(.36f + .30f * fine);
    float2 catch_ = float2(abs(x - (top ? -.52f : .52f)) - .062f, abs(t - 1.395f) - .036f);          // the notch for the lever of the sprung pin
    if (max(catch_.x, catch_.y) < 0) { s.m = 2; s.e = 0; s.fibre = 0; s.z -= .02f; return s; }
    if (abs(a) < .04f && b > 0) stitch(s, float2(-a, (fract(b / pitch) - .5f) * pitch), pitch, .16f);
    return s;
}
/// The strap's relief is worked out once, then only looked up while light is traced.
kernel void bodyRelief(texture2d<float, access::write> Z [[texture(0)]], texture2d<float, access::write> K [[texture(1)]], constant Params &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * BODY_X / Z.get_width();
    float2 p = (float2(id) + .5f) * px - float2(BODY_X, BODY_X * Z.get_height() / Z.get_width()); Part s = P.sprite > 2.5f ? lining(p, wears(P)) : strap(p, wears(P));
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
static float outline(float2 p, int style, float pull = 0) {
    float2 a = abs(p);
    float d = smin(length(p) - 1.402f, sdBox(a - float2(.42f, 1.0f), float2(.42f, p.y < 0 ? .50f : .68f), .12f), .10f);
    d = smin(d, a.x - strapHalf(max(a.y, 1.3f), style), .06f);
    return smin(d, sdBox(p - float2(1.485f + pull, .038f), float2(.092f, .188f), .03f), .03f);
}
/// The same with the strap off, and the strap by itself with its halves drawn `off` away from the case.
static float outlineCase(float2 p) {
    float d = smin(length(p) - 1.402f, sdBox(abs(p) - float2(.773f, 1.0f), float2(.067f, p.y < 0 ? .50f : .68f), .05f), .05f);
    return smin(d, sdBox(p - float2(1.485f, .038f), float2(.092f, .188f), .03f), .03f);
}
constant float STRAPEND = 1.390f;                // the strap's curved end follows the case at this radius
static float outlineStrap(float2 p, int style, float off) { float t = max(abs(p.y) - off, 0.f); return max(abs(p.x) - strapHalf(max(t, 1.3f), style), STRAPEND - length(float2(p.x, t))); }
/// How dark the desktop is, `d` from the shape that is a little nearer the light and `n` from the shape itself.
static float cast(float d, float n) { d = max(d, 0.f); n = max(n, 0.f); return saturate(.26f * exp(-d * d / .0045f) + .24f * exp(-d / .11f) + .20f * exp(-n * n / .0003f)) * smoothstep(.34f, .10f, n); }
constant float2 CAST = float2(.012f, .045f);
/// The case and lugs hang over the start of the strap.
static float overhang(float2 p, int style) {
    float r = length(p), t = abs(p.y); if (style == 3) return mix(.16f, 1.f, smoothstep(1.400f, 1.420f, r));
    float k = mix(.10f, 1.f, smoothstep(1.405f, 1.53f, r + .02f * (1 - abs(p.x)))); return t < (p.y < 0 ? 1.52f : 1.70f) ? k * smoothstep(-.01f, .05f, .706f - abs(p.x)) : k;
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
/// A tall soft window on the left, which only the less polished hides are lit by: it draws the swell of each scale.
static float window(float3 d, float from) { float l = -d.x / max(d.z, .05f); return 3.3f * smoothstep(from, from + .46f, l) * (1 - smoothstep(1.1f, 2.2f, l)); }

/// What sets one leather from another, in linear light, read off the maker's pictures of the straps.
struct Hide { float3 scale, crease, fibre, yarn, twist; float sheen, rough, fill; };
static Hide hideOf(int style) {
    if (style == 1) return { float3(.0880f, .0212f, .0172f), float3(.046f, .0120f, .0090f), float3(.36f, .115f, .088f), float3(.055f, .017f, .009f), float3(.250f, .092f, .050f), .62f, .30f, .62f };
    if (style == 2) return { float3(.0262f, .0264f, .0530f), float3(.0130f, .0130f, .0255f), float3(.150f, .150f, .220f), float3(.010f, .010f, .026f), float3(.060f, .062f, .165f), .64f, .30f, .62f };
    if (style == 4) return { float3(.398f, .0930f, .0205f), float3(.060f, .016f, .006f), float3(0), float3(.150f, .080f, .052f), float3(.60f, .385f, .285f), .34f, .40f, .62f };
    if (style == 5) return { float3(.0085f, .0112f, .0275f), float3(.0015f), float3(0), float3(.005f, .010f, .028f), float3(.040f, .076f, .165f), 1.05f, .17f, .62f };
    if (style == 6) return { float3(.136f, .0860f, .0690f), float3(.026f, .016f, .013f), float3(0), float3(.130f, .100f, .098f), float3(.430f, .350f, .350f), .30f, .44f, .62f };
    return { float3(.0058f, .0056f, .0057f), float3(.004f), float3(.24f), float3(.10f), float3(.24f), 1, .30f, .20f };
}

/// The inside of each strap. No picture shows it, so it is plain calf in the strap's own family of colour.
static Hide liningOf(int style) {
    Hide h = hideOf(style); h.crease = float3(.003f); h.fibre = 0; h.sheen = .30f; h.rough = .42f; h.fill = .62f;
    h.scale = style == 0 ? float3(.0145f, .0138f, .0135f) : style == 1 ? float3(.120f, .0520f, .0300f) : style == 2 || style == 5 ? float3(.0190f, .0215f, .0400f) : style == 4 ? float3(.430f, .205f, .088f) : float3(.225f, .150f, .112f);
    h.yarn *= .8f; h.twist *= .8f; return h;
}

// ---------- the steel bracelet ----------
// Polished outer links; between them broad brushed links, each centred on a gap of the outer row, and slim polished bars.

constant float LINK = LAP / 6;                   // six links to a repeat of the strap
struct Steel { int kind; float3 n; float face; float t; };       // kind: 0 a gap, 1 polished, 2 brushed; face: how far from the nearest bevel

/// 1 within `w` of an edge that is `d` away, with a crisp turn.
static float bevel(float d, float w) { return smoothstep(w + .0028f, w - .0028f, d); }
static Steel steel(float2 p) {
    bool top = p.y < 0; float s = top ? -1 : 1, t = abs(p.y), x = abs(p.x), sx = p.x < 0 ? -1 : 1, first = top ? 1.562f : 1.657f, W = strapHalf(t, 3), u = (t - first) / LINK;
    Steel o = { 0, float3(0, 0, 1), 0, t }; if (x > W) return o;
    float2 n = float2(.012f * p.x, s * .030f * smoothstep(1.9f, 3.5f, t));          // low: how far down a piece, 0 to 1, whichever way the strap runs
    if (x > .386f) {                                                              // outer links
        int k = int(floor(u)), id = (k + 6) % 6 + (top ? 8 : 0); float w = (u - k) * LINK, near_ = k < 0 ? 9 : w - .016f, far = LINK - w - .016f, in = x - .386f, out = W - x;
        if (min(near_, far) < 0) return o;
        float down = top ? near_ : far, up = top ? far : near_, c = k < 0 ? smoothstep(1.30f, first, t) : 2 * w / LINK - 1;
        float low = saturate(.5f + .5f * s * c); n.y += -.115f * pow(1 - low, 2.4f) + .012f + .235f * pow(low, 3.6f) + .026f * (cell(id, 21) - .5f); n.x += sx * .030f * (x - .54f) / .15f + .024f * (cell(id, 22) - .5f);
        // the lower end steps down in two bevels, each drawn by a dark line
        n.y = mix(n.y, .36f, bevel(down, .060f)); n.y = mix(n.y, .53f, bevel(down, .052f)); n.y = mix(n.y, .36f, bevel(down, .038f)); n.y = mix(n.y, .66f, bevel(down, .031f)); n.y = mix(n.y, .36f, bevel(down, .004f));
        n.y = mix(n.y, -1.4f, bevel(up, .007f)); n.x -= sx * .46f * pow(saturate(1 - in / .030f), 1.6f); n.x += sx * .44f * pow(saturate(1 - out / .020f), 1.8f);
        o.kind = 1; o.face = min(min(down - .066f, up - .011f), min(in - .030f, out - .020f));
    } else {
        int j = max(0, int(round(u))); float mid = first + j * LINK, a = j ? mid - .1675f : 0.f, b = mid + (j ? .1675f : .140f); bool bar = false;
        if (t > b + .0195f) { bar = true; a = b + .039f; b = first + (j + 1) * LINK - .2065f; }
        else if (j && t < a - .0195f) { bar = true; b = a - .039f; a = first + (j - 1) * LINK + (j == 1 ? .179f : .2065f); }
        int id = j % 6 + (top ? 8 : 0) + (bar ? 60 : 40); float half_ = bar ? .3845f : .353f, q = (a + b) * .5f, h = (b - a) * .5f;
        float d = -sdBox(float2(p.x, t - q), float2(half_, h), bar ? .006f : .020f); if (d < 0) return o;
        float down = top ? t - a : b - t, up = top ? b - t : t - a, c = a == 0 ? smoothstep(1.35f, b, t) : (t - q) / h, side = half_ - x; if (a == 0) { if (top) down = 9; else up = 9; }
        if (bar) {
            float low = saturate(.5f + .5f * s * c); n.y += -.045f * pow(1 - low, 2.f) + .018f + .150f * pow(low, 4.f) + .022f * (cell(id, 23) - .5f); n.y = mix(n.y, -.36f, bevel(up, .0235f)); n.y = mix(n.y, -.62f, bevel(up, .0165f)); n.y = mix(n.y, .36f, bevel(down, .010f)); n.x = mix(n.x, sx * .318f, bevel(side, .019f));
            o.kind = 1; o.face = min(min(up - .028f, down - .014f), side - .022f);
        } else {
            float turn = max(bevel(up, .010f), max(bevel(down, .010f), bevel(side, .010f)));
            float low = saturate(.5f + .5f * s * c); n.y += .020f + (top ? .165f : .205f) * pow(low, 1.7f) + .022f * (cell(id, 24) - .5f); n.y = mix(n.y, -.60f, bevel(up, .010f)); n.y = mix(n.y, .36f, bevel(down, .012f)); n.y = mix(n.y, .52f, bevel(down, .0055f)); n.x = mix(n.x, sx * .16f, bevel(side, .0055f));
            o.kind = turn > .5f ? 1 : 2; o.face = min(min(up, down), side) - .014f;
        }
    }
    o.n = normalize(float3(n, 1)); return o;
}
/// The studio as the bracelet sees it: a wide panel overhead that dies away downwards, black flags round it, and a strip beyond them.
static float steelLight(float3 d) {
    if (d.z < .04f) return .012f;
    float2 q = d.xy / d.z; float h = abs(q.x), v = q.y, l;
    if (v > 0) { l = mix(.965f, .24f, smoothstep(.03f, .57f, v)); l = mix(l, .010f, smoothstep(.56f, .66f, v)); l = mix(l, .93f, smoothstep(1.02f, 1.30f, v)); l = mix(l, .30f, smoothstep(2.6f, 5.f, v)); }
    else { l = mix(.965f, .66f, smoothstep(.0f, .30f, -v)); l = mix(l, .012f, smoothstep(.62f, .74f, -v)); l = mix(l, .95f, smoothstep(1.02f, 1.30f, -v)); l = mix(l, .02f, smoothstep(3.5f, 6.f, -v)); }
    return l * (1 - smoothstep(.62f, .82f, h)) + .62f * smoothstep(1.2f, 1.6f, h) * smoothstep(5.f, 3.f, h);
}
static float3 bounce(float3 n, float3 v) { return 2 * dot(n, v) * n - v; }
/// What a link shows from `v`. Brushing runs along the strap, so it smears the light across it.
static float steelGlow(Steel k, float3 v) {
    if (k.kind == 1) return steelLight(bounce(k.n, v));
    float sum = 0; for (int i = -4; i <= 4; i++) sum += steelLight(bounce(normalize(k.n + float3(i * .078f, 0, 0)), v)) * (1.f - .10f * i * i / 2.f * .5f); return sum / 7.5f * .70f;
}
static float steelSun(Steel k, float3 v, float side) {
    if (k.kind == 1) return .95f * lamp(bounce(k.n, v), side) + .07f;
    float sum = 0; for (int i = -4; i <= 4; i++) sum += lamp(bounce(normalize(k.n + float3(i * .11f, 0, 0)), v), side); return sum / 9 * .55f + .08f;
}
/// Fine scratches of the brush, along the strap.
static float brushing(float2 p) { return .52f * vnoise(float2(p.x * 430 + 731, p.y * 52 + 450)) + .36f * vnoise(float2(p.x * 235 + 431, p.y * 30 + 350)) + .12f * vnoise(float2(p.x * 90 + 143, p.y * 9 + 70)); }

/// The crown at p, a fluted cylinder on its side: `pull` out along its stem, turned by `angle`, its flutes blurred by `soft`. False beside it.
static bool crownAt(float2 p, float pull, float angle, float soft, bool sunOnly, float side, constant float *table, thread Rng &g, thread float3 &c) {
    float2 q = p - float2(1.48f + pull, .038f); float R = q.x < .047f ? .188f : .155f;
    if (q.x > -.085f && q.x < .097f && abs(q.y) < R - (q.x < -.030f ? (-.030f - q.x) * 1.1f : 0.f)) {
        float f = asin(clamp(q.y / R, -1.f, 1.f)), tilt = 0;
        bool ribs = q.x > -.040f && q.x < .047f;
        if (ribs) f += .62f * (1 - soft) * sin((f + angle) * 17.f + .6f); if (q.x > .083f) tilt = (q.x - .083f) * 55; if (ribs && q.x > .036f) tilt = .7f; if (ribs && q.x < -.028f) tilt = -.7f;
        float3 n = normalize(float3(tilt, sin(f), max(cos(f), .12f))), d = gloss(n, ribs ? .16f : .12f, g); d.z = max(d.z, .02f);
        c = .92f * (sunOnly ? float3(lamp(d, side) + .10f) : studio(p * .75f, d, table)) * (q.x < -.040f ? .30f : 1.f); if (abs(q.x - .047f) < .004f) c *= .25f; return true;
    }
    if (pull > 0 && q.x <= -.085f && p.x > 1.39f && abs(q.y) < .062f) {                          // the stem's tube, seen only when it is out
        float3 n = normalize(float3(.25f * sin(q.x * 420.f), q.y / .062f, sqrt(max(.05f, 1 - q.y * q.y / .003844f)))), d = gloss(n, .22f, g); d.z = max(d.z, .02f);
        c = .62f * (sunOnly ? float3(lamp(d, side) + .06f) : studio(p * .75f, d, table)) * smoothstep(1.395f, 1.430f, p.x) * mix(.45f, 1.f, smoothstep(-.088f, -.112f, q.x)); return true;
    }
    return false;
}

/// The bracelet from behind: brushed links from side to side, between them slim rounded pieces, every edge polished.
static float steelBack(float2 p) {
    bool top = p.y < 0; float t = abs(p.y), x = abs(p.x), W = strapHalf(t, 3), first = top ? 1.470f : 1.426f, s = t - first, f = s - LINK * floor(s / LINK), brushed = .47f * (1 + 1.0f * (brushing(p) - .5f)); if (x > W) return -1;
    float l = brushed, out = 9, in = 9;                      // to the end away from the case, and to the end nearer it
    if (x > .373f) {
        if (s < 0) return brushed * mix(.10f, 1.f, smoothstep(0.f, .050f, -s));
        out = LINK - f - .024f; in = f - .003f; if (min(out, in) < 0) return -1;
    } else {
        float h = f < .160f ? f + LINK : f; if (s < .129f) { h = 0; out = .129f - s; in = 9; if (out < .02f) return .10f; return brushed * 1.08f; }
        if (h < .175f || (h > .335f && h < .380f) || h > .700f) return .004f;
        if (h > .335f) { out = .700f - h; in = h - .380f; l *= .86f; } else return brushed * mix(.35f, 1.f, smoothstep(0.f, .018f, min(h - .175f, .335f - h)));
    }
    float up = top ? out : in, down = top ? in : out;       // light falls on the upper end of each piece and leaves the lower one dark
    if (up < .092f) l = mix(.92f, .60f, smoothstep(.02f, .092f, up)) * mix(1.f, .35f, bevel(abs(up - .090f), .004f)); if (down < .070f) l = mix(.16f, .52f, smoothstep(.0f, .070f, down)) + .55f * exp(-pow((down - .034f) / .009f, 2.f));
    l *= mix(.20f, 1.f, smoothstep(0.f, .008f, min(up, down))); { float h = f < .160f ? f + LINK : f; bool across = h > .175f && h < .335f; if (x > .373f && !across) l *= mix(.25f, 1.f, smoothstep(.373f, .383f, x)); } return l * mix(.45f, 1.f, smoothstep(0.f, .008f, W - x));
}
/// Light in a lug from behind: bright, with a facet at its tip.
static float lugBack(float2 p, float u, float v, float rim) {
    float tip = v - .80f + .10f * pow(abs(u - .35f), 2.f) * 4, l;
    if (p.y < 0) l = mix(mix(.30f, .62f, smoothstep(.15f, .75f, v)), .90f, smoothstep(.35f, .95f, u) * smoothstep(.1f, .7f, v)); else l = mix(.90f, .97f, smoothstep(.2f, .8f, v)) - .20f * smoothstep(.55f, 0.f, v) * u;
    if (tip > 0) l = p.y < 0 ? .84f : mix(.52f, .30f, smoothstep(0.f, .2f, tip)); l *= mix(.55f, 1.f, smoothstep(0.f, .012f, abs(tip)));
    return mix(l, .06f, smoothstep(.020f, .010f, rim) * .85f) * mix(.45f, 1.f, smoothstep(0.f, .03f, u));
}
/// The levers and screws that free the strap, seen only from behind. False beside them.
static bool leverAt(float2 p, int style, thread float &l) {
    bool top = p.y < 0; float t = abs(p.y), x = abs(p.x); float2 q = float2(x - .713f, t - (top ? 1.290f : 1.255f)); float d = sdBox(q, float2(.058f, .050f), .022f);
    if (d < 0) { l = (.62f + .34f * smoothstep(.04f, -.04f, p.y < 0 ? -q.y : q.y)) * mix(.18f, 1.f, smoothstep(0.f, .012f, -d)); return true; }
    float2 c = style == 3 ? float2(x - .655f, t - (top ? 1.452f : 1.356f)) : float2(p.x - (top ? -.545f : .545f), t - 1.395f); float r = length(c), R = style == 3 ? .046f : .027f;
    if (r < R) { float s = abs(dot(c, float2(.42f, .91f))); l = (.55f + .42f * -c.y * (top ? -1 : 1) / R) * mix(.25f, 1.f, smoothstep(0.f, .010f, R - r)); if (s < .007f && style == 3) l = .04f; return true; }
    if (style == 3 && sdBox(float2(x - .600f, t - (top ? 1.405f : 1.352f)), float2(.058f, .028f), .004f) < 0) { l = .035f; return true; }
    return false;
}

kernel void bodyTrace(texture2d<float, access::read_write> acc [[texture(0)]], texture2d<float> Z [[texture(1)]], texture2d<float> K [[texture(2)]], constant Params &P [[buffer(0)]],
                      constant float *table [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * BODY_X / acc.get_width(), reach = reachOf(Z);
    Rng g = { (id.x * 1973u + id.y * 9277u + P.frame * 26699u) | 1u }; g.next(); g.next();
    float4 sum = 0; bool sunOnly = P.lean.z > 0; int style = wears(P); Hide H = hideOf(style);
    int piece = int(P.sprite + .5f); bool behind = piece == 3; if (behind) { piece = 0; H = liningOf(style); } float inner = piece == 2 ? STRAPEND : 1.33f;           // 0 the whole body, 1 the lugs and crown alone, 2 the strap alone; the pieces have no shadow
    for (uint i = 0; i < P.spp; i++) {
        float2 p = (float2(id) + float2(g.next(), g.next())) * px - float2(BODY_X, reach);
        float r = length(p), u, v, rim; float3 c = 0; float a = 0;
        float sx = sign(p.x), sy = sign(p.y), t = abs(p.y);
        Part s = strapAt(Z, K, p);
        float lever; if (behind && r > 1.402f && leverAt(p, style, lever)) { c = sunOnly ? lever * .35f : lever; a = 1; }
        else if (piece != 2 && lugSide(p, u, v, rim) < 0 && r > 1.33f) {
            c = sunOnly ? float3((sx == P.sun.w ? .10f + 1.05f * u * u : .06f) * smoothstep(1.400f, 1.46f, r)) : (behind ? lugBack(p, u, v, rim) : lugLight(p, u, v, rim)) * mix(.30f, 1.f, smoothstep(1.400f, 1.432f, r)) * float3(.985f, .99f, 1.f); a = 1;
        } else if (piece != 1 && style == 3 && r > inner && t > 1.f && abs(p.x) < strapHalf(t, 3)) {
            a = 1; if (behind) { float l = steelBack(p); c = max(l, .004f) * (sunOnly ? .45f : 1.f) * mix(.35f, 1.f, smoothstep(1.402f, 1.425f, r)) * float3(.985f, .99f, 1.f); if (l < 0) c = .004f; sum += float4(c, a); continue; }
            Steel k = steel(p); float3 v = float3(0, 0, 1);
            float l = k.kind == 0 ? (sunOnly ? .001f : .0022f) : sunOnly ? steelSun(k, v, P.sun.w) : steelGlow(k, v); if (k.kind == 2) l *= 1 + 1.12f * (brushing(p) - .5f);
            c = l * mix(1.f, .84f, smoothstep(1.9f, 3.5f, t)) * (piece ? smoothstep(-.01f, .03f, r - STRAPEND) : overhang(p, 3)) * float3(.985f, .99f, 1.f);
        } else if (piece != 1 && style != 3 && s.m > 0 && r > inner) {
            float e = 2 * BODY_X / Z.get_width(); float3 n = float3(0, 0, 1);
            Part x0 = strapAt(Z, K, p - float2(e, 0)), x1 = strapAt(Z, K, p + float2(e, 0)), y0 = strapAt(Z, K, p - float2(0, e)), y1 = strapAt(Z, K, p + float2(0, e));
            float2 gr = float2(x0.m && x1.m ? x0.z - x1.z : sx * .008f, y0.m && y1.m ? y0.z - y1.z : 0.f) / (2 * e);
            n = normalize(float3(clamp(gr, -2.5f, 2.5f), 1));
            float cs = n.z, fres = .04f + .96f * pow(1 - cs, 5.f);
            float rough = s.m == 1 ? H.rough : .60f, gain = s.m == 1 ? H.sheen : .45f;
            float3 d = gloss(n, rough, g); if (d.z < .02f) d.z = .02f; float spec = fres * gain * (sunOnly ? 1.1f * lamp(d, P.sun.w) : leatherLight(p, normalize(d)) + (style ? window(normalize(d), style == 5 ? .20f : .10f) : 0.f));
            float3 dd = cosine(n, g); float irr = sunOnly ? .8f * max(0.f, dot(n, lampAt(P.sun.w))) : leatherLight(p, dd) * .22f + (s.m == 1 ? H.fill : .95f);
            float3 base = s.m == 1 ? H.scale : s.m == 2 ? H.crease + H.fibre * (s.fibre * s.fibre * s.fibre) : H.yarn + H.twist * s.fibre;
            if (style > 3 && s.m == 1) base *= (.60f + .80f * s.fibre) * mix(.22f, 1.f, smoothstep(.004f, .016f, strapHalf(t, style) - abs(p.x)));      // uneven dye, and edges painted dark
            float ao = s.m == 1 ? mix(.35f, 1.f, smoothstep(0.f, .018f, s.e)) : s.m == 2 ? mix(.95f, .30f, smoothstep(-.010f, 0.f, s.e)) : 1;
            float side = smoothstep(0.f, .03f, strapHalf(t, style) - abs(p.x)) * .8f + .2f;
            c = (base * irr + spec) * ao * side * (piece ? .22f + .78f * smoothstep(0.f, .07f, r - STRAPEND) : behind ? mix(.25f, 1.f, smoothstep(1.402f, 1.47f, r)) : overhang(p, style)); a = 1;      // by itself, its end is seen to be rolled over
        } else if (piece != 2) {
            if (crownAt(behind ? float2(-p.x, p.y) : p, 0, 0, 0, sunOnly, behind ? -P.sun.w : P.sun.w, table, g, c)) a = 1;
        }
        if (piece) { sum += float4(min(c, 6.f), a); continue; }
        if (a == 0 && abs(p.x) < .73f && t > 1.1f && t < (p.y < 0 ? 1.50f : 1.68f)) { c = sunOnly ? 0.f : .004f; a = 1; }     // the slit between strap and lug
        if (a == 0) {                                                                                // soft shadow on whatever lies beneath
            a = behind ? cast(outline((p - CAST) * float2(-1, 1), style), outline(p * float2(-1, 1), style)) : cast(outline(p - CAST, style), outline(p, style));
        }
        sum += float4(min(c, 6.f), a);
    }
    acc.write(acc.read(id) + sum / float(P.spp), id);
}
