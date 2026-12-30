// The watch tipped one way or another while it is carried about. Its pictures are those of the watch lying flat; what changes is
// where on them each pixel looks, worked out from how high everything stands. Lying flat, the plain shaders draw it and none of this is used.
// `P.tilt`: xy the way its face is tipped, as long as the sine of the angle; z 1 while it lies on its face; w 1 without lugs, crown and strap.

constant float PIVOT = -.05f, CLOSE = 1 / 9.f;          // the height it tips about, and one over the distance it is seen from
/// A line of sight: where it crosses the middle of the watch, and how far each unit of height takes it.
struct Sight { float2 at, by; float2 up(float z) const { return at + by * z; } };
static Sight sight(float2 p, float2 T) {
    float s = length(T); Sight l = { p, float2(0) }; if (s < 1e-5f) return l;
    float2 u = T / s, w = float2(-u.y, u.x); float c = sqrt(1 - s * s), pu = dot(p, u), pw = dot(p, w), d = c - pu * s * CLOSE, a = (pu + PIVOT * s) / d, b = -s / d;
    l.at = u * a + w * pw * (1 + a * s * CLOSE); l.by = u * b + w * pw * b * s * CLOSE; return l;
}
/// How high the case stands `r` from its middle: the dial lies a little under the edge of its glass.
static float caseTop(float r, bool rear) { return rear ? -caseRear(r) : caseFront(r) - .085f * smoothstep(1.250f, 1.185f, r); }
/// The height at which the line meets the face of the case, or would beyond its edge.
static float meet(Sight l, bool rear) { float lo = rear ? .220f : .155f, hi = .356f; for (int i = 0; i < 9; i++) { float m = (lo + hi) * .5f; if (m > caseTop(length(l.up(m)), rear)) hi = m; else lo = m; } return (lo + hi) * .5f; }
/// From the watch's frame to the room's.
static float3 tipped(float3 n, float2 T) { float s = length(T); if (s < 1e-5f) return n; float2 u = T / s; float c = sqrt(1 - s * s), a = dot(n.xy, u); return float3(n.xy + u * (a * (c - 1) + n.z * s), n.z * c - a * s); }
/// It catches more light tipped up towards the window, and less tipped away.
static float caught(float2 T) { return 1 + .55f * dot(T, float2(-.42f, -.90f)); }

/// The band of the case where it shows beside its face: colour, and how much of the pixel it fills. `z` is where the line meets it.
static float4 band(Sight l, float px, float2 T, bool rear, constant Params &P, thread float &z) {
    float lo = rear ? -.155f : -.220f, hi = rear ? .220f : .155f, A = max(length_squared(l.by), 1e-9f), B = dot(l.at, l.by), C = length_squared(l.at) - 1.965604f;
    float d = length(l.up(clamp(-B / A, lo, hi))) - 1.402f, a = saturate(.5f - d / px); z = -9; if (a <= 0) return 0;
    z = clamp((-B + sqrt(max(0.f, B * B - A * C))) / A, lo, hi); float2 q = l.up(z), n = normalize(q); float seen = rear ? -z : z;
    return float4(edgeTone(1, float3(q, seen), tipped(float3(n, 0), T), 0, P), a);
}
/// The soft dark line where the case nearly touches what is under it.
static float hem(Sight l) { return .42f * exp(-pow(max(0.f, length(l.up(-.10f) - float2(0, .018f)) - 1.375f) / .028f, 2.f)); }
/// The face, premultiplied, over the band and the shadow around it, for display. The window of the dial ends where the strap's goes on.
static float4 overBand(float3 c, float a, Sight l, float2 p, float px, float2 T, bool rear, constant Params &P, float dither) {
    float z; float4 w = a < 1 ? band(l, px, T, rear, P, z) : float4(0); float dark = a < 1 ? hem(l) * smoothstep(1.459f, 1.425f, max(abs(p.x), abs(p.y))) : 0;
    float4 out = float4(encode(tone(w.rgb, P.exposure) + (dither - .5f) / 255) * w.a, w.a + (1 - w.a) * dark); return float4(encode(c) * a, a) + out * (1 - a);
}
/// By itself it is drawn a little smaller as it tips, so that all of it stays in its window.
static float room_(constant Params &P) { return 1 + P.tilt.w * .12f * length(P.tilt.xy); }

fragment float4 tiltDialF(VOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> sun [[texture(3)]], texture2d<float> facet [[texture(4)]], constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear); float2 T = P.tilt.xy, p = in.p * room_(P); float px = fwidth(p.x), dither = hash(uint2(in.pos.xy)), g = px / (2*VIEW);
    Sight l = sight(p, T); float2 q = l.up(meet(l, false)); float4 b = base.sample(smp, q / (2*VIEW) + .5f, gradient2d(float2(g, 0), float2(0, g)));
    float4 w = withHands(q, px, b, P.sun.x > 0 ? sunAt(sun, base, q, b, P) : float3(0), facet, P, table, dither); float3 c = tone(w.rgb * caught(T), P.exposure) + (dither - .5f) / 255;
    return saturate(overBand(c, w.a, l, p, px, T, false, P, dither));
}

fragment float4 tiltBackF(VOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> sun [[texture(1)]], texture2d<float> facet [[texture(2)]], texture2d<float> over [[texture(3)]], texture2d<float> F [[texture(4)]], constant Params &P [[buffer(0)]], constant Beating &B [[buffer(1)]]) {
    float2 T = P.tilt.xy, p = in.p * room_(P); float px = fwidth(p.x), dither = hash(uint2(in.pos.xy)); Sight l = sight(p, T); float2 q = l.up(meet(l, true)); float a = saturate(.5f + (1.402f - length(q)) / px);
    float3 c = a > 0 ? tone(backScene(q, base, sun, facet, over, F, P, B, px, dither) * caught(T), P.exposure) + (dither - .5f) / 255 : float3(0); return saturate(overBand(c, a, l, p, px, T, true, P, dither));
}

// ---------- lugs, crown and strap ----------
/// How high each part stands at q, and how far down it goes: 2 a lug, 3 the strap, 4 the crown.
static float2 stands(int part, float2 q, int style, bool rear) {
    float t = abs(q.y); float2 h;
    if (part == 3) { float fall = .120f * smoothstep(1.4f, 2.4f, t); h = float2(.060f - fall, -.110f - fall - (style == 3 ? .03f : 0.f)); }
    else if (part == 2) { float tip = q.y < 0 ? 1.522f : 1.702f; h = float2(.140f - .230f * pow(saturate((t - 1.02f) / (tip - 1.02f)), 2.f), -.205f - .085f * smoothstep(1.15f, 1.50f, t)); }
    else { float y = (q.y - .038f) / .188f, r = .188f * sqrt(max(.2f, 1 - y * y)); h = float2(r, -r); }
    return rear ? -h.yx : h;
}
/// Distance to its outline.
static float edgeOf(int part, float2 q, int style, bool rear) {
    if (part == 3) { float t = abs(q.y); return max(abs(q.x) - strapHalf(max(t, 1.3f), style), 1.262f - t); }
    if (part == 2) { float u, v, rim; return lugSide(q, u, v, rim); }
    return sdBox(q - float2(rear ? -1.485f : 1.485f, .038f), float2(.092f, .188f), .03f);
}
struct Seen { float4 c; float z; };
/// One part along a line of sight: its picture where the line comes down on top of it, its side where it runs into that.
static Seen look(int part, Sight l, float px, float2 T, int style, bool rear, texture2d<float> body, texture2d<float> sun, constant Params &P) {
    Seen s = { float4(0), -9 }; float z = .05f; for (int i = 0; i < 6; i++) z = stands(part, l.up(z), style, rear).x;
    float2 q = l.up(z); float top = edgeOf(part, q, style, rear), low = stands(part, q, style, rear).y, least = top, side = z; const int N = 6;
    for (int i = 1; i <= N && top > -px; i++) { float h = mix(z, low, float(i) / N), e = edgeOf(part, l.up(h), style, rear); if (e < least) { if (least > 0) side = h; least = e; } }
    float a = saturate(.5f - least / px), on = saturate(.5f - top / px); if (a <= 0) return s; s.z = side; float3 c = 0;
    if (on < 1) {
        float2 k = l.up(side), n = part == 4 ? float2(rear ? -1 : 1, 0) : normalize(float2(edgeOf(part, k + float2(.004f, 0), style, rear) - edgeOf(part, k - float2(.004f, 0), style, rear), edgeOf(part, k + float2(0, .004f), style, rear) - edgeOf(part, k - float2(0, .004f), style, rear)) + 1e-6f);
        c = edgeTone(part, float3(k, rear ? -side : side), tipped(float3(n, 0), T), style, P);
    }
    if (on > 0) {
        float4 b = bodyAt(body, q, px, true); float3 t = c;
        if (b.a > .02f) { if (rear) { t = b.rgb / b.a * roomAt(q, P); if (P.sun.x > 0) t += bodyAt(sun, q, px, true).rgb / b.a * P.sun.rgb; } else t = bodyLight(q, px, b, sun, P); t *= caught(T); }
        c = mix(c, t, on);
    }
    s.c = float4(c, a); return s;
}
fragment float4 tiltBodyF(VOut in [[stage_in]], texture2d<float> body [[texture(1)]], texture2d<float> sun [[texture(3)]], constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]]) {
    bool rear = P.tilt.z > 0; int style = wears(P); float2 p = in.p, T = P.tilt.xy, S = T * (1 - smoothstep(1.75f, 4.2f, abs(p.y))); float px = fwidth(p.x), noise = (hash(uint2(in.pos.xy)) - .5f) / 255;
    Sight l = sight(p, T), s = sight(p, S); float r = length(l.up(meet(l, rear))), clear = smoothstep(1.345f, 1.360f, r); if (clear <= 0) return 0;          // nothing under the dial
    float2 low = s.up(-.20f), flip = float2(rear ? -1 : 1, 1); float4 out = float4(0, 0, 0, cast(outline((low - CAST - S * .10f) * flip, style), outline(low * flip, style)) * smoothstep(1.75f, 1.64f, abs(p.x)));
    Seen part[4]; int n = 0;
    if (abs(p.x) < .85f && abs(p.y) > 1.f) part[n++] = look(3, s, px, S, style, rear, body, sun, P);
    if (abs(p.x) < 1.3f && abs(p.y) > .6f && abs(p.y) < 2.f) part[n++] = look(2, l, px, T, style, rear, body, sun, P);
    if ((rear ? -p.x : p.x) > 1.2f && abs(p.y) < .4f) part[n++] = look(4, l, px, T, style, rear, body, sun, P);
    if (r > 1.35f && abs(p.y) < 1.72f) { part[n].c = band(l, px, T, rear, P, part[n].z); n++; }
    for (int i = 1; i < n; i++) for (int j = i; j > 0 && part[j].z < part[j - 1].z; j--) { Seen k = part[j]; part[j] = part[j - 1]; part[j - 1] = k; }          // the highest last
    for (int i = 0; i < n; i++) if (part[i].c.a > 0) out = float4(encode(tone(part[i].c.rgb, P.exposure) + noise) * part[i].c.a, part[i].c.a) + out * (1 - part[i].c.a);
    out = saturate(out) * clear; float gone = smoothstep(0.f, .016f, length(T)); if (gone >= 1) return out;
    // it leaves, and comes back to, the very picture it is when lying flat
    float4 b = bodyAt(body, p, px, true) * smoothstep(1.345f, 1.360f, length(p)), flat = 0; if (b.a > 0) flat = float4(encode(tone(rear ? b.rgb / b.a * roomAt(p, P) + (P.sun.x > 0 ? bodyAt(sun, p, px, true).rgb / b.a * P.sun.rgb : float3(0)) : bodyLight(p, px, b, sun, P), P.exposure) + noise) * b.a, b.a);
    return mix(flat, out, gone);
}
