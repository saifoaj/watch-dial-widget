// The strap and lugs under the dial on the desktop, and the show.

/// The body at p, `px` dial units to a pixel. With `loop` the strap goes on for ever.
static float4 bodyAt(texture2d<float> body, float2 p, float px, bool loop) {
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float reach = reachOf(body), t = abs(p.y);
    if (loop && t > 6.85f) t = 3.53f + fmod(t - 3.53f, LAP);
    if (abs(p.x) > BODY_X || t > reach) return 0;
    float2 uv = float2(p.x / BODY_X, sign(p.y) * t / reach) * .5f + .5f;
    return body.sample(smp, uv, gradient2d(float2(px / (2 * BODY_X), 0), float2(0, px / (2 * reach))));
}
static float3 encode(float3 c) { return saturate(select(1.055 * pow(max(c, 0.f), 1/2.4) - .055, 12.92 * c, c < .0031308)); }

/// The body under the light of the hour, its lugs mirroring the lean of the watch.
static float3 bodyLight(float2 p, float px, float4 b, texture2d<float> sun, constant Params &P) {
    float3 room = roomAt(p, P), c = b.rgb / b.a * room; float u, v, rim;
    if (P.sun.x > 0) c += bodyAt(sun, p, px, true).rgb / b.a * P.sun.rgb;
    if (length_squared(P.lean.xy) > 0 && abs(p.y) < 1.72f && lugSide(p, u, v, rim) < -.004f) {
        float s = sign(p.y) * P.lean.y * 1.5f + sign(p.x) * P.lean.x * .8f, to = saturate(v + s);
        c = max(c + (lugLight(p, u, to, rim) - lugLight(p, u, v, rim)) * smoothstep(1.405f, 1.44f, length(p)) * room * (1 + .6f * s), .01f);
    } else if (length_squared(P.lean.xy) > 0 && wears(P) == 3 && length(p) > 1.402f) {              // steel links too, on their open faces
        Steel k = steel(p); float open = k.kind ? smoothstep(0.f, max(px, .004f), k.face) : 0;
        if (open > 0) { float3 up = float3(0, 0, 1), from = normalize(float3(-P.lean.xy * 1.3f, 1)); float d = steelGlow(k, from) - steelGlow(k, up), e = P.sun.x > 0 ? steelSun(k, from, P.sun.w) - steelSun(k, up, P.sun.w) : 0;
            c = max(c + (d * room + min(e, 3.f) * P.sun.rgb) * open, .01f); }
    }
    return c;
}

fragment float4 bodyF(VOut in [[stage_in]], texture2d<float> body [[texture(1)]], texture2d<float> sun [[texture(3)]], constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]]) {
    if (any(P.crown.xy != 0) && in.p.x > 1.39f && abs(in.p.y - .038f) < .56f && length(in.p) > 1.36f) {          // the crown in the hand is lit live, with its shadow
        float px = fwidth(in.p.x), noise = hash(uint2(in.pos.xy)); Rng g = { (uint(in.pos.x) * 1973u + uint(in.pos.y) * 9277u) | 1u }; g.next(); g.next(); float4 sum = 0; const int N = 24;
        for (int i = 0; i < N; i++) {
            float2 p = in.p + (fract(float2(.7549f, .5698f) * (i + noise)) - .5f) * px; float3 c, s = 0; float u, v, rim; if (lugSide(p, u, v, rim) < 0) continue;
            if (crownAt(p, P.crown.x, P.crown.y, P.crown.z, false, 0, table, g, c)) { if (P.sun.x > 0) crownAt(p, P.crown.x, P.crown.y, P.crown.z, true, P.sun.w, table, g, s); sum += float4(min(c, 6.f) * roomAt(p, P) + min(s, 6.f) * P.sun.rgb, 1); }
        }
        float a = sum.w / N, dark = cast(outline(in.p - CAST, wears(P), P.crown.x), outline(in.p, wears(P), P.crown.x)) * mix(1.f, smoothstep(1.75f, 1.62f, in.p.x), saturate(P.crown.x * 20)); float u, v, rim;
        if (a > 0 || lugSide(in.p, u, v, rim) > px) return float4(a > 0 ? encode(tone(sum.rgb / sum.w, P.exposure) + (noise - .5f) / 255) * a : float3(0), a + (1 - a) * dark);
    }
    float4 b = bodyAt(body, in.p, fwidth(in.p.x), true) * smoothstep(1.345f, 1.360f, length(in.p)); if (b.a <= 0) return 0;      // nothing under the dial
    float3 c = tone(bodyLight(in.p, fwidth(in.p.x), b, sun, P), P.exposure) + (hash(uint2(in.pos.xy)) - .5) / 255;
    return float4(encode(c) * b.a, b.a);
}

// ---------- a change of strap ----------
/// `S`: how far out the strap's halves are, and how much of the picture is the watch and strap as one, `body`.
fragment float4 swapF(VOut in [[stage_in]], texture2d<float> body [[texture(1)]], texture2d<float> bodySun [[texture(3)]], texture2d<float> casing [[texture(4)]], texture2d<float> casingSun [[texture(5)]],
                      texture2d<float> strap [[texture(6)]], texture2d<float> strapSun [[texture(7)]], constant Params &P [[buffer(0)]], constant float2 &S [[buffer(1)]]) {
    float2 p = in.p; float px = fwidth(p.x), clear = smoothstep(1.345f, 1.360f, length(p)), noise = (hash(uint2(in.pos.xy)) - .5f) / 255; if (clear <= 0) return 0;
    int style = wears(P); float4 out = 0;
    if (S.y < 1) {
        float2 up = p - CAST; out.a = cast(min(outlineCase(up), outlineStrap(up, style, S.x)), min(outlineCase(p), outlineStrap(p, style, S.x)));
        #define LAY(C, A) { float a_ = (A); out = float4(encode(tone(C, P.exposure) + noise) * a_, a_) + out * (1 - a_); }
        float t = abs(p.y) - S.x, wide = strapHalf(1.5f, style), at = p.y < 0 ? 1.455f : 1.560f;
        float2 tip = float2(abs(p.x) - wide - .008f, t - at); float pin = sdBox(tip, float2(.018f, .017f), .008f);      // the sprung pins that hold it between the lugs
        if (S.x > .03f && pin < px) { float h = clamp(tip.y / .017f, -1.f, 1.f) * (p.y < 0 ? -1 : 1); LAY(float3(mix(.75f, .05f, smoothstep(-.5f, .7f, h)) + .5f * exp(-pow((h + .45f) / .2f, 2.f))) * roomAt(p, P), saturate(.5f - pin / px)) }
        if (t > 1.2f) {
            float2 q = float2(p.x, sign(p.y) * t); float4 s = bodyAt(strap, q, px, true);
            if (s.a > 0) { float3 c = s.rgb / s.a * roomAt(p, P); if (P.sun.x > 0) c += bodyAt(strapSun, q, px, true).rgb / s.a * P.sun.rgb; LAY(c * overhang(p, style), s.a) }
        }
        float4 k = bodyAt(casing, p, px, false); if (k.a > 0) LAY(bodyLight(p, px, k, casingSun, P), k.a)
    }
    if (S.y > 0) { float4 b = bodyAt(body, p, px, true); out = mix(out, b.a > 0 ? float4(encode(tone(bodyLight(p, px, b, bodySun, P), P.exposure) + noise) * b.a, b.a) : float4(0), S.y); }
    return out * clear;
}

// ---------- the show ----------
struct Stage { float2 centre, size; float unit, roll, dim, key; float head, rim, sweep, focus; float flash, trail, ripple, sparks; float strap, exposure; };
constant float2 LANDING = float2(-.715, .715);      // where the red tip stops, on the 16th

fragment float4 stageF(VOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> body [[texture(1)]], texture2d<float> fine [[texture(2)]],
                       texture2d<float> sun [[texture(3)]], texture2d<float> facet [[texture(4)]], texture2d<float> bodySun [[texture(5)]],
                       constant Params &P [[buffer(0)]], constant float *table [[buffer(1)]], constant Stage &S [[buffer(2)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear);
    float px = 1 / S.unit, dither = hash(uint2(in.pos.xy)) - .5f;
    float2 p = rot((in.pos.xy - S.centre) * px, S.roll);
    // a ring runs out through the picture from where the hand lands
    float ring = 0;
    if (S.ripple >= 0) { float2 v = p - LANDING; float l = max(length(v), 1e-3f), k = (l - 4.2f * S.ripple) / .15f; ring = exp(-k * k) * exp(-3.2f * S.ripple); p -= v / l * ring * .011f; }
    float r = length(p);
    if (r > 1.75f && abs(p.x) > 1.30f) return float4(float3(0), S.dim);

    float d = dot(p, float2(.62f, -.78f)), lit = mix(S.key, 1.f, smoothstep(S.sweep + .45f, S.sweep - .30f, d));
    float gleam = S.sweep > -3.9f && S.sweep < 3.9f ? exp(-pow((d - S.sweep) / .13f, 2.f)) : 0;
    lit *= mix(1.f, .055f + .945f * smoothstep(1.22f, .42f, length((p - float2(0, .74f)) * float2(.82f, 1.15f))), S.focus);
    // the light that runs round the bezel, from 7 o'clock
    float lobe = 0;
    if (S.rim > 0) {
        float a = fract(atan2(p.x, -p.y) / (2*PI) - 210.f/360 + 1), soft = r > 1.402f ? .045f : .012f;
        for (int lap = 0; lap < 2; lap++) { float b = S.head - lap - a; if (b > 0) lobe += exp(-b / .085f) * smoothstep(0.f, soft, b) * (lap ? 1.f : smoothstep(0.f, .09f, a)); }
        lobe += .13f * smoothstep(0.f, .06f, S.head - a) * mix(smoothstep(0.f, .16f, a), 1.f, saturate((S.head - 1) / .16f)); lobe *= S.rim;
    }
    float hit = S.flash * (.16f + .42f * exp(-length_squared(p - LANDING) / .45f)), bright = lit * (1 + hit) + ring * .35f;

    float4 out = 0;
    if (S.strap > 0) {
        float4 b = bodyAt(body, p, px, true);
        if (abs(p.y) < 2.05f) b = mix(bodyAt(fine, p, px, false), b, smoothstep(1.9f, 2.05f, abs(p.y)));
        if (b.a > 0) { float3 c = bodyLight(p, px, b, bodySun, P); c = tone(c * (bright + gleam * .9f + lobe * .5f) + gleam * .006f, S.exposure); out = float4(encode(c + dither / 255) * b.a, b.a) * S.strap; }
    }
    if (r < VIEW) {
        float sh = .42f * exp(-pow(max(0.f, length(p - float2(0, .018f)) - 1.375f) / .028f, 2.f)); out = float4(out.rgb * (1 - sh), sh + (1 - sh) * out.a);
        float g = px / (2*VIEW);
        float4 w = withHands(p, px, base.sample(smp, p / (2*VIEW) + .5f, gradient2d(float2(g, 0), float2(0, g))),
                             P.sun.x > 0 ? sun.sample(smp, p / (2*VIEW) + .5f, gradient2d(float2(g, 0), float2(0, g))).rgb : float3(0), facet, P, table, dither + .5f);
        if (w.a > 0) {
            float3 c = w.rgb * (bright + gleam * .75f);
            if (r < 1.21f) c += gleam * .10f + lobe * .05f * exp((r - 1.2f) / .10f);                    // on the crystal
            c += lobe * float3(.90f, .96f, 1.f) * (1.1f * exp(-pow((r - 1.2385f) / .008f, 2.f)) + 1.3f * exp(-pow((r - 1.361f) / .010f, 2.f)) + .42f * smoothstep(1.250f, 1.262f, r) * smoothstep(1.402f, 1.340f, r));
            if (S.trail > 0 && r < 1.12f) {                                                           // what the eye keeps of the hand's flight
                float a = atan2(p.x, -p.y) * 180 / PI; if (a < 0) a += 360; float reach = clamp(P.date, 135.f, 225.f), f = (a - 135) / max(reach - 135, 1.f);
                if (f > 0 && f < 1) { float k = S.trail * pow(f, 1.8f); c += k * (float3(1.f, .10f, .07f) * exp(-pow((r - 1.0f) / .040f, 2.f)) * 1.2f + float3(1.f, .75f, .66f) * exp(-pow((r - 1.0f) / .012f, 2.f)) + .16f * smoothstep(.1f, 1.f, r) * float3(1, .93f, .9f)); }
            }
            c += S.flash * float3(1.f, .16f, .12f) * .55f * exp(-length_squared(p - LANDING) / .010f);
            c = tone(c, S.exposure) + dither / 255; out = float4(encode(c) * w.a, w.a) + out * (1 - w.a);
        }
    }
    float3 glow = lobe * float3(.75f, .88f, 1.f) * .16f * exp(-max(0.f, r - 1.40f) / .06f) * step(1.40f, r);         // spill into the dark
    return float4(saturate(out.rgb + encode(glow) * (1 - out.a)), out.a + (1 - out.a) * S.dim);
}

struct Spark { float4 pos [[position]]; float2 q; float glow; };
/// Glints thrown off where the hand stops dead.
vertex Spark sparkV(uint v [[vertex_id]], uint i [[instance_id]], constant Stage &S [[buffer(0)]]) {
    float h0 = hash(uint2(i, 1)), h1 = hash(uint2(i, 2)), h2 = hash(uint2(i, 3)), h3 = hash(uint2(i, 4)), t = max(S.sparks, 0.f);
    float a = -135 + (h0 + h3 - 1) * 105, speed = 1.3f + 4.6f * h1 * h1; float2 dir = float2(cos(a * PI / 180), sin(a * PI / 180));
    float2 at = LANDING + dir * speed * (1 - exp(-4.2f * t)) / 4.2f + float2(0, .55f * t * t), vel = dir * speed * exp(-4.2f * t) + float2(0, 1.1f * t);
    float len = .010f + .030f * length(vel), wide = .0035f + .0040f * h2; float2 f = normalize(vel + 1e-5f), n = float2(-f.y, f.x), c = float2(v & 1, v >> 1) * 2 - 1;
    float2 s = S.centre + (at + f * c.x * len + n * c.y * wide * 2) * S.unit;
    Spark o; o.pos = float4(s.x / S.size.x * 2 - 1, 1 - s.y / S.size.y * 2, 0, 1); o.q = c; o.glow = exp(-t * (2.6f + 3.5f * h3)) * (.45f + .55f * h2) * smoothstep(1.35f, .9f, t); return o;
}
fragment float4 sparkF(Spark in [[stage_in]]) {
    float k = in.glow * exp(-in.q.y * in.q.y * 5) * saturate(1 - in.q.x * in.q.x);
    return float4(k * float3(1.f, .93f, .84f), 0);
}
