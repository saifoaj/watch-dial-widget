// The back of the watch: the movement behind its glass. Its parts are carved into a relief one by one, light is traced
// over them once, and what moves - the rotor, the balance and a winding wheel - is lit live on top.

enum Finish : uint { POLISHED, BRUSHED, STRIPED, PERLED, CIRCULAR, SUNRAY, BLASTED, RUBY, BLUED, GILT, BRASS, DARKF, KEEP, RINGF, WALLF };
struct Stamp { float4 box, tint; float2 centre; float size, angle, z, bevel, dome, relative; uint first, count, finish, over; };

constant float BACKTOP = .275;
/// The case back in section: the brushed wall round the movement, stepped polished rings, a mirror band that slopes away, a rounded shoulder, and the case.
static float ringZ(float r) {
    if (r < .966f) return mix(.040f, .176f, saturate((r - .893f) / .073f));
    if (r < .974f) return .176f;
    if (r < 1.038f) { float u = (r - .974f) / .064f; return .182f + .034f * u + .0052f * abs(sin(u * PI * 2)); }
    if (r < 1.200f) return .222f - .150f * (r - 1.038f);
    if (r < 1.364f) { float u = (r - 1.284f) / .084f; return .186f + .046f * sqrt(max(0.f, 1 - u*u)); }
    if (r < 1.369f) return .160f;
    return .186f - .55f * (r - 1.369f) - 5.f * max(0.f, r - 1.394f);
}

/// Signed distance to an outline made of straight pieces, negative inside.
static float distanceTo(float2 p, constant float4 *line, uint first, uint count) {
    float d = 1e9; int wind = 0;
    for (uint i = first; i < first + count; i++) {
        float2 a = line[i].xy, e = line[i].zw - a, q = p - a; float t = saturate(dot(q, e) / max(dot(e, e), 1e-14f)); d = min(d, length_squared(q - e * t));
        bool up = a.y <= p.y, up2 = line[i].w <= p.y; if (up != up2) { float c = e.x * q.y - e.y * q.x; if (up && c > 0) wind++; else if (!up && c < 0) wind--; }
    }
    return wind ? -sqrt(d) : sqrt(d);
}

kernel void carve(texture2d<float, access::read_write> H [[texture(0)]], texture2d<uint, access::write> M [[texture(1)]], constant Stamp &S [[buffer(0)]], constant float4 *line [[buffer(1)]],
                  constant uint4 &at [[buffer(2)]], uint2 id2 [[thread_position_in_grid]]) {
    uint2 id = id2 + at.xy; if (id.x >= H.get_width() || id.y >= H.get_height()) return;
    float px = 2 * VIEW / H.get_width(); float2 p = (float2(id) + .5f) * px - VIEW; float was = H.read(id).r;
    if (S.finish == RINGF) {
        float r = length(p); if (r < .893f) return;
        if (r > 1.402f) { M.write(uint4(0), id); H.write(float4(0), id); return; }
        H.write(float4(ringZ(r)), id); M.write(uint4(at.z), id); return;
    }
    float d = distanceTo(p, line, S.first, S.count), a = saturate(.5f - d / px); if (a <= 0) return;
    float in = max(-d, 0.f), cut = S.bevel > 0 ? 1 - saturate(in / S.bevel) : 0.f, drop = S.dome > 0 ? S.bevel * (1 - sqrt(max(0.f, 1 - cut*cut))) : S.bevel * .8f * cut;
    float z = S.relative > 0 ? was + S.z * (1 - (S.dome > 0 ? cut*cut : cut)) : S.z - drop;
    H.write(float4(mix(was, z, a)), id); if (a > .5f && S.finish != KEEP) M.write(uint4(at.z), id);
}

// ---------- the light at the back ----------
/// Above the watch hangs a broad panel, brighter towards the top. Past its edge it is light above and black below, which is what the mirror band shows.
static float backRoom(float2 p, float3 d) {
    float2 q = p + d.xy / max(d.z, .03f) * 1.6f; float r = length(q), v = q.y / max(r, .9f);
    float in = mix(.95f, .66f + .28f * smoothstep(.10f, -.62f, v), smoothstep(.86f, 1.12f, r));
    float out = .93f * (1 - smoothstep(-.36f, .56f, v)) + .004f;
    out = mix(out, .72f + .16f * -v, smoothstep(1.95f, 2.5f, r)); out = mix(out, .30f - .22f * v, smoothstep(5.f, 9.f, r));
    return mix(in, out, smoothstep(1.40f, 1.56f, r));
}
/// Broad ribs, each cut on a slope, so that it runs from dark to light; `turn` is how the light has moved across them.
constant float RIB = .1662f;
static float ribTone(float x, float turn) { float f = fract((x - .012f) / RIB + 40); return mix(.33f, .98f, smoothstep(.0f, .74f, f + turn)) * mix(1.f, .93f, smoothstep(.92f, 1.f, f)); }
static float ribLines(float2 p, float pitch) { float u = dot(p, float2(.875f, -.484f)) - .22f * dot(p, p); return .87f + .13f * (.5f + .5f * sin(u * 2 * PI / pitch)) * (.6f + .8f * vnoise(float2(u * 130 + 400, p.y * 6 + 60))); }
static float grain(float2 p, float a) { float2 q = float2(cos(a) * p.x + sin(a) * p.y, -sin(a) * p.x + cos(a) * p.y); return .55f * vnoise(float2(q.x * 14 + 90, q.y * 420 + 900)) + .45f * vnoise(float2(q.x * 30 + 90, q.y * 190 + 900)); }
/// Overlapping spots, each polished in circles, laid in rings round the plate: the last one laid covers the rest.
static float pearls(float2 p, float turn) {
    const float R = .0560f, gap = .0640f, along = .0480f; float r = length(p), az = atan2(p.y, p.x) + PI, tone = .80f; int j0 = int(floor((.930f - r) / gap));
    for (int j = j0; j <= j0 + 1; j++) {                       // outer rings lie over inner ones
        float at = .905f - j * gap; if (at < .03f || j < 0) continue; float n = floor(2 * PI * at / along), pitch = 2 * PI / n; int i0 = int(floor(az / pitch));
        for (int i = i0 + 2; i >= i0 - 2; i--) {
            float a = (i + .5f) * pitch - PI; float2 q = p - at * float2(cos(a), sin(a)); float d = length(q); if (d > R) continue;
            float h = cos(2 * (atan2(q.y, q.x) - a - 1.1f - turn)); return tone = .69f + .22f * h * smoothstep(0.f, .020f, d) + .050f * (vnoise(float2(d * 900 + 30, i * 7 + j * 31 + 50)) - .5f) - .13f * smoothstep(R - .008f, R, d) + .05f * (vnoise(float2(i * 3.7f + 11, j * 5.3f + 9)) - .5f);
        }
    }
    return tone;
}
static float hourglass(float2 q, float turn, float wide) { float az = atan2(q.x, -q.y) - turn, h = .5f + .5f * cos(2 * az); return pow(h, wide); }

struct Skin2 { float3 base; float tone, rough, metal; float3 n; };
static Skin2 skinOf(constant Stamp &S, float2 p, float3 n, float turn) {
    Skin2 k = { float3(.93f, .935f, .94f), 1, .06f, 1, n }; float2 q = p - S.centre; float R = length(q);
    switch (S.finish) {
        case BRUSHED: k.tone = .80f + .28f * (grain(p, S.angle) - .5f) + .08f * sin(dot(p, float2(sin(S.angle), -cos(S.angle))) * 9 + turn * 4); k.rough = .30f; break;
        case STRIPED: k.tone = ribTone(p.x, turn) * ribLines(p, .0088f); k.rough = .28f; break;
        case PERLED: { float r = length(p); k.tone = pearls(p, turn) * mix(1.f, .30f + .75f * vnoise(float2(atan2(p.y, p.x) * 34 + 200, r * 14)), smoothstep(.845f, .885f, r)); k.rough = .30f; } break;
        case CIRCULAR: k.tone = .74f + .20f * (1 - hourglass(q, .5f + turn, 2)) + .16f * (vnoise(float2(R * 520 + 40, 3)) - .5f) + .06f * (vnoise(float2(R * 210 + 40, atan2(q.y, q.x) * 3 + 20)) - .5f); k.rough = .24f; break;
        case SUNRAY: { float az = atan2(q.x, -q.y); k.tone = .78f - .56f * hourglass(q, turn, 3) + .22f * (vnoise(float2(az * 60 + 700, 5)) - .5f) + .16f * (vnoise(float2(az * 150 + 900, 9)) - .5f); k.rough = .2f; } break;
        case BLASTED: { float g = vnoise(p * 330) * .6f + vnoise(p * 620 + 50) * .4f; k.base = float3(.80f, .805f, .815f); k.tone = .86f + .16f * (g - .5f); k.rough = .62f; k.n = normalize(n + float3(g - .5f, vnoise(p * 330 + 90) - .5f, 0) * .14f); } break;
        case RUBY: { float r = R / S.size; float dots = S.angle > 0 ? smoothstep(.10f, .0f, abs(r - .70f)) * smoothstep(-.2f, .5f, cos(atan2(q.y, q.x) * 10)) : 0;
            k.base = mix(float3(.40f, .075f, .19f), float3(.60f, .20f, .36f), smoothstep(.55f, .95f, r) * .8f) + dots * float3(.30f, .30f, .30f); k.tone = 1; k.metal = 0; k.rough = .10f; } break;
        case BLUED: k.base = mix(float3(.082f, .252f, .53f), float3(.028f, .090f, .245f), smoothstep(-.5f, .7f, q.y / S.size)); k.tone = .95f + .16f * (vnoise(p * 300) - .5f); k.rough = .16f; break;
        case GILT: k.base = float3(.90f, .49f, .105f); k.tone = 1.0f; k.rough = .30f; break;
        case BRASS: k.base = float3(1.0f, .70f, .19f); k.tone = .92f; k.rough = .24f; break;
        case DARKF: k.base = float3(.020f, .020f, .022f); k.metal = 0; k.rough = .5f; break;
        case RINGF:
            R = length(p);
            if (R < .966f) { float az = atan2(p.x, -p.y); k.tone = .27f + .13f * vnoise(float2(R * 600, az * 2 + 9)) + .16f * pow(abs(cos(az)), 3.f) + .05f * sin(az * 3 + 1); k.rough = .5f; k.n = normalize(float3(n.xy * .15f, 1)); }
            else if (R < .974f) { k.base = float3(.66f, .74f, .80f); k.rough = .10f; }
            else k.rough = R < 1.038f ? .10f : R < 1.2f ? .03f : .06f; break;
        default: break;
    }
    k.base *= S.tint.rgb; return k;
}

static bool climb(texture2d<float> H, float3 o, float3 d, thread Rng &g, thread float3 &hit) {
    if (d.z < .015) d.z = .015; float tmax = min((BACKTOP - o.z) / d.z, 1.7f); const int N = 30; float j = g.next();
    for (int i = 0; i < N; i++) { float u = (i + j) / N; float3 q = o + d * (tmax * u * u + .0006f); if (heightAt(H, q.xy) > q.z + .0004f) { hit = q; return true; } }
    return false;
}

kernel void backTrace(texture2d<float, access::read_write> acc [[texture(0)]], texture2d<float> H [[texture(1)]], texture2d<uint> M [[texture(2)]], constant Params &P [[buffer(0)]], constant Stamp *S [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * VIEW / acc.get_width(); Rng g = { (id.x * 1973u + id.y * 9277u + P.frame * 26699u) | 1u }; g.next(); g.next();
    float4 sum = 0; bool sunOnly = P.lean.z > 0; float3 there = lampAt(P.sun.w);
    for (uint i = 0; i < P.spp; i++) {
        float2 p = (float2(id) + float2(g.next(), g.next())) * px - VIEW; if (length(p) > 1.402f) continue;
        uint m = matAt(M, p); float3 o = float3(p, heightAt(H, p) + .0008f), n = normalAt(H, p), L = 0, T = 1;
        for (int b = 0; b < 3; b++) {
            Skin2 k = skinOf(S[m], o.xy, n, 0); float3 d, hit; bool mirrored = k.metal > .5f || g.next() < .3f;
            if (mirrored) { d = gloss(k.n, k.rough, g); T *= k.metal > .5f ? k.base * k.tone : float3(.16f); if (dot(d, n) < .01f) d = normalize(d + n * (.02f - dot(d, n))); }
            else { d = cosine(k.n, g); T *= k.base * k.tone / .7f; }
            if (sunOnly) {
                float w = 1 + log(max(g.next(), 1e-6f)) / LAMP, a = 2 * PI * g.next(); float3 l = basis(there) * float3(sqrt(max(0.f, 1 - w*w)) * float2(cos(a), sin(a)), w);
                if ((!mirrored || k.rough > .25f) && l.z > .015f && dot(l, k.n) > 0 && !climb(H, o, l, g, hit)) L += T * dot(l, k.n) * (mirrored ? .6f : 2.f) / LAMP * LAMPGAIN;
                if (!climb(H, o, d, g, hit)) { if (mirrored) L += T * lamp(d, P.sun.w); break; }
            } else if (!climb(H, o, d, g, hit)) { L += T * backRoom(o.xy, d); break; }
            if (b == 2) { if (!sunOnly) L += T * .10f; break; }
            if (length(hit.xy) > 1.402f) break;
            m = matAt(M, hit.xy); o = float3(hit.xy, heightAt(H, hit.xy) + .0008f); n = normalAt(H, hit.xy);
        }
        sum += float4(min(L, 6.f), 1);
    }
    acc.write(acc.read(id) + sum / float(P.spp), id);
}

/// For what moves with the pointer: which way polished parts face, where there are ribs (1) or pearls (-1), and, apart, what lies over the balance.
kernel void backFacets(texture2d<float> H [[texture(0)]], texture2d<uint> M [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], texture2d<float, access::write> over [[texture(3)]], constant Stamp *S [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float px = 2 * VIEW / out.get_width(); float4 sum = 0; float top = 0;
    for (int i = 0; i < 4; i++) {
        float2 p = (float2(id) + float2(i & 1, i >> 1) * .5f + .25f) * px - VIEW; uint m = matAt(M, p), f = S[m].finish; top += S[m].over; if (length(p) > 1.402f) continue;
        if (f == POLISHED || (f == RINGF && length(p) > .974f)) sum += float4(normalAt(H, p).xy, 1, 0); else if (f == STRIPED) sum.w += 1; else if (f == PERLED) sum.w -= 1;
    }
    out.write(sum / 4, id); over.write(float4(top / 4), id);
}
/// How far the rotor's outline and its openings are, hanging at rest.
kernel void rotorField(texture2d<float, access::write> out [[texture(0)]], constant float4 *line [[buffer(1)]], constant uint4 &at [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 p = ((float2(id) + .5f) / out.get_width() * 2 - 1) * .92f; float a = distanceTo(p, line, at.x, at.y), b = distanceTo(p, line, at.z, at.w); out.write(float4(max(a, -b), b, a, 0), id);
}

// ---------- live ----------
/// `B`: how far the rotor hangs from rest and how fast it turns, in radians and radians a frame; the balance; the winding wheel.
struct Beating { float rotor, blur, balance, swing; float wheel, spare; float2 spare2; };

/// An angle brought between minus and plus half a turn.
static float around(float a) { return a - 2 * PI * round(a / (2 * PI)); }
static float3 roseGold(float t) { t = saturate(t); float3 a = float3(.085f, .030f, .014f), b = float3(.46f, .235f, .140f), c = float3(.965f, .735f, .560f); return t < .5f ? mix(a, b, smoothstep(0.f, .5f, t)) : mix(b, c, smoothstep(.5f, 1.f, t)); }
static float4 rotorAt(texture2d<float> F, float2 q) { constexpr sampler smp(filter::linear, address::clamp_to_edge); return F.sample(smp, q / .92f * .5f + .5f, level(0)); }

/// The rotor at q, in its own frame, turned by `a`; the light stays where it is.
static float3 rotorTone(texture2d<float> F, float2 q, float2 p, float a, float2 lean, float px) {
    float4 f = rotorAt(F, q); float R = length(q), az = atan2(p.x, -p.y); float t;
    float fine = saturate(.0030f / px);                           // detail gives way before it would shimmer
    if (R > .750f && q.y > .04f) {                                // the heavy rim: brushed all round, its light standing still as it swings
        float z = az - lean.x * 2.2f, down = PI * .944f; float w = around(z - down) / (around(z - down) < 0 ? .98f : .66f);
        t = .15f + .86f * exp(-w * w) + .10f * exp(-pow(around(z - 1.75f) / .30f, 2.f)) + .20f * exp(-pow(around(z + 1.62f) / .42f, 2.f)) + .5f * exp(-z * z / .5f);
        float line = sin((atan2(q.y, q.x) + R * 1.1f) * R * 640); t += (.022f * line + .05f * (vnoise(float2(atan2(q.y, q.x) * 240 + 900, R * 8)) - .5f)) * fine;
        t = mix(t, 1.05f, smoothstep(.758f, .752f, R)); t *= mix(.45f, 1.f, smoothstep(.7565f, .7600f, R) + smoothstep(.7575f, .7540f, R)); t *= mix(.55f, 1.f, smoothstep(.885f, .8785f, R));
    } else {
        float s = fract(q.x / RIB + 40), way = .80f * cos(a) + .60f * sin(a) + lean.x * 1.6f; t = .60f + ((smoothstep(0.f, .80f, s) - .5f) * .62f - .16f * exp(-s / .06f)) * clamp(way * 1.25f, -1.f, 1.f) + .10f * -sin(a) * .5f + lean.y * .6f;
        float u = dot(q, float2(.57f, -.82f)) + .20f * dot(q, q); t += (.030f * sin(u * 2 * PI / .0112f) + .04f * (vnoise(float2(u * 260 + 700, dot(q, float2(.82f, .57f)) * 9 + 50)) - .5f)) * fine;
        t = mix(t, .80f + .12f * -p.y / max(R, .01f), smoothstep(.216f, .211f, R));
        if (f.g < .019f) { float n = vnoise(q * 420) * .6f + vnoise(q * 800 + 30) * .4f; t = mix(.70f + .22f * (n - .5f), t, smoothstep(.0165f, .0190f, f.g)); t = mix(t, .93f, smoothstep(.0045f, .0015f, f.g) * .6f); }        // frosted borders round the openings
        if (R > .744f) t *= .55f;
    }
    // the bevel round its outside catches the light where it faces up
    float e = .0025f; float2 out = float2(rotorAt(F, q + float2(e, 0)).b - rotorAt(F, q - float2(e, 0)).b, rotorAt(F, q + float2(0, e)).b - rotorAt(F, q - float2(0, e)).b) / (2 * e);
    float2 world = float2(cos(a) * out.x - sin(a) * out.y, sin(a) * out.x + cos(a) * out.y); if (R < .86f) t = mix(t, .42f - .34f * world.y, smoothstep(-.0065f, -.0035f, f.b));
    return roseGold(t);
}

struct BackView { float2 lean; float px, dither; };
static float3 backScene(float2 p, texture2d<float> base, texture2d<float> sun, texture2d<float> facet, texture2d<float> over, texture2d<float> F, constant Params &P, constant Beating &B, float px, float dither) {
    constexpr sampler smp(filter::linear, mip_filter::linear); float2 lean = P.lean.xy; float r = length(p);
    // what lies deeper moves less as the watch leans
    float deep = r < .893f ? .050f : r < .966f ? mix(.050f, .176f, (r - .893f) / .073f) : .20f; float2 q = p - lean * (deep - .20f), uv = q / (2*VIEW) + .5f;
    float4 b = base.sample(smp, uv), k = facet.sample(smp, uv); float3 room = roomAt(p, P), c = b.rgb / max(b.a, 1e-4f), s = P.sun.x > 0 ? sun.sample(smp, uv).rgb : float3(0);
    if (any(lean != 0)) {
        if (k.z > .02f) { float3 n = normalize(float3(k.xy / k.z, sqrt(max(.04f, 1 - length_squared(k.xy / k.z))))), v = normalize(float3(-lean * 1.3f, 1)); float was = backRoom(q, 2 * n.z * n - float3(0, 0, 1)), now = backRoom(q, 2 * dot(n, v) * n - v); c = max(c + (now - was) * .80f * k.z * min(1.f, max(c.g, .15f) / max(was, .15f)), .004f); }
        if (k.w > .02f) { float turn = lean.x * 2.4f; c *= mix(1.f, ribTone(q.x, turn) / ribTone(q.x, 0), k.w); }
        else if (k.w < -.02f) c *= mix(1.f, pearls(q, lean.x * 4 - lean.y * 3) / pearls(q, 0), -k.w);
    }
    if (r < .966f) {
        // the balance
        float2 g = p - lean * (.060f - .20f) - float2(.0564f, .4680f); float R = length(g), hide = over.sample(smp, uv).r;
        if (R < .275f && hide < 1) {
            float4 w = 0; float3 brass = float3(1.0f, .690f, .170f); float az = atan2(g.x, -g.y);
            // its hairspring, breathing
            float grow = 1 + .055f * sin(B.balance) , coil = (R / grow - .030f) / .0052f - az / (2 * PI), l = abs(fract(coil) - .5f) * .0052f; if (R > .066f && R < .112f * grow) { float a = saturate(.5f + (.0010f - l) / px) * .85f; w = float4(float3(.30f, .31f, .34f) * (.5f + .7f * hourglass(g, .7f, 2)) * a, a); }
            // two arms and four weights, spread over the time the frame lasts
            float arm = 0, weight = 0; const int N = 10;
            for (int i = 0; i < N; i++) { float a = B.balance + B.swing * ((i + dither) / N - .5f); float2 u = float2(cos(a) * g.x + sin(a) * g.y, -sin(a) * g.x + cos(a) * g.y); arm += saturate(.5f + (mix(.0230f, .0150f, saturate(abs(u.x) / .22f)) - abs(u.y)) / px); weight += saturate(.5f - sdBox(abs(u) - float2(.2010f, .1450f), float2(.013f, .010f), .002f) / px); }
            arm *= smoothstep(.224f, .220f, R) / N; weight /= N; w = mix(w, float4(brass * float3(.62f, .52f, .50f) * (.62f + .30f * cos(az - .5f)), 1), arm); w = mix(w, float4(brass * .70f, 1), weight * step(.235f, R));
            float rim = saturate(.5f + (.0088f - abs(R - .2300f)) / px); float3 gold = brass * (.80f + .24f * cos(az - .9f) + .10f * cos(3 * az)) * mix(.42f, 1.10f, smoothstep(-.0095f, -.0010f, R - .2300f - .003f) * smoothstep(.0095f, .0050f, R - .2300f)); w = mix(w, float4(gold, 1), rim);
            float under = 1 - .55f * over.sample(smp, uv - float2(0, .010f), level(4.5f)).r; float shade = 1 - .35f * smoothstep(.030f, 0.f, abs(R - .236f - .006f)); c *= mix(shade, 1.f, hide); c = mix(c, w.rgb * under + c * (1 - w.a), 1 - hide);
        }
        // the wheel that the rotor winds through
        float2 t = p - lean * (.075f - .20f) - float2(.3096f, .0540f); R = length(t);
        if (R < .124f) {
            float a = atan2(t.y, t.x) + B.wheel, tooth = abs(fract(a * 39 / (2 * PI)) - .5f) * 2, edge = mix(.1165f, .0980f, smoothstep(.22f, .72f, tooth)); float cover = saturate(.5f + (edge - R) / px) * saturate(.5f + (R - .0665f) / px);
            float tone_ = (.60f + .30f * (1 - hourglass(t, .6f + lean.x * 3, 2)) + .10f * (vnoise(float2(R * 700, 4)) - .5f)) * mix(1.f, .55f, smoothstep(.0035f, 0.f, edge - R)) * mix(.4f, 1.f, smoothstep(.0665f, .0700f, R)); c = mix(c * mix(.45f, 1.f, smoothstep(0.f, .02f, R - edge)), float3(tone_), cover);
        }
        // the rotor, its shadow, and its glow on the wall around it
        float2 h = p - lean * (.125f - .20f); float ca = cos(B.rotor), sa = sin(B.rotor); float2 u = float2(ca * h.x + sa * h.y, -sa * h.x + ca * h.y), low = h - float2(.002f, .015f), ul = float2(ca * low.x + sa * low.y, -sa * low.x + ca * low.y);
        float4 f = rotorAt(F, u); float under = rotorAt(F, ul).r; if (length(h) < .197f) f.r = 1;
        float dark = max(.80f * smoothstep(.011f, -.006f, under), .34f * smoothstep(.055f, -.02f, f.r)); if (length(h) > .19f) { c *= 1 - dark * smoothstep(.93f, .890f, r); s *= 1 - dark * smoothstep(.93f, .890f, r); }
        float a = saturate(.5f - f.r / px); a *= smoothstep(.1945f, .1975f, length(h));
        if (B.blur > .004f && length(h) < .90f) { a = 0; for (int i = 0; i < 8; i++) { float d = B.rotor + B.blur * ((i + dither) / 8 - .5f); float2 w = float2(cos(d) * h.x + sin(d) * h.y, -sin(d) * h.x + cos(d) * h.y); a += saturate(.5f - rotorAt(F, w).r / px) / 8; } a *= smoothstep(.1945f, .1975f, length(h)); }
        if (a > 0) { float3 gold = rotorTone(F, u, h, B.rotor, lean, px); c = mix(c, gold, a); s = mix(s, roseGold(.8f) * lamp(normalize(float3(-lean.x * 2 + .10f * sin(u.x * 38), h.y * .25f, 1)), P.sun.w) * 1.4f + .05f, a); }
        if (r > .888f) { float2 w = p / r * .87f; w = float2(ca * w.x + sa * w.y, -sa * w.x + ca * w.y); float near_ = smoothstep(.03f, -.03f, rotorAt(F, w).b) * smoothstep(.888f, .898f, r) * smoothstep(.975f, .960f, r); c = mix(c, c * float3(1.62f, 1.02f, .72f) + float3(.05f, .02f, .01f), near_ * .85f); }
        // the glass over it all
        float glare = smoothstep(.0f, 1.f, dot(p, float2(-.5f, -.8f)) + 3.f * dot(lean, float2(-.6f, -.8f))) * .030f; c += glare;
    }
    return c * room + s * P.sun.rgb;
}
fragment float4 backF(VOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> sun [[texture(1)]], texture2d<float> facet [[texture(2)]], texture2d<float> over [[texture(3)]], texture2d<float> F [[texture(4)]], constant Params &P [[buffer(0)]], constant Beating &B [[buffer(1)]]) {
    float2 p = in.p; float px = fwidth(p.x), r = length(p), dither = hash(uint2(in.pos.xy)), a = saturate(.5f + (1.402f - r) / px);
    float sh = .42f * exp(-pow(max(0.f, length(p - float2(0, .018f)) - 1.375f) / .028f, 2.f)); if (a <= 0) return float4(0, 0, 0, sh);
    float3 c = tone(backScene(p, base, sun, facet, over, F, P, B, px, dither), P.exposure) + (dither - .5f) / 255; return float4(encode(c) * a, a + (1 - a) * sh);
}

// ---------- turning over ----------
/// `angle` as the frame opens and closes; `bare` 1 without lugs, crown and strap; `shadow` 0 where something else draws it.
struct Turn { float from, to, bare, shadow; };

/// The case in section: how far it reaches in front of its middle, and behind it, `r` from its axis.
static float caseFront(float r) { return .355f - .200f * smoothstep(1.22f, 1.402f, r); }
static float caseRear(float r) { return -.330f + .110f * smoothstep(1.20f, 1.402f, r); }
/// The stretch of a ray, x = o.x + d.x h and z = o.y + d.y h, that lies in a box of x from b.x to b.y and z from b.z to b.w. Empty when it ends before it begins.
static float2 within(float2 o, float2 d, float4 b) {
    d = select(d, float2(1e-6f), abs(d) < 1e-6f); float2 u = (b.xz - o) / d, v = (b.yw - o) / d, lo = min(u, v), hi = max(u, v); return float2(max(lo.x, lo.y), min(hi.x, hi.y));
}
struct Strike { float h; int part; float front, rear; };            // part: 1 the case, 2 a lug, 3 the strap, 4 the crown
/// The first thing met from above by the ray, whose height in the picture is y (1 - k h). Each part is a box at any one height; where that shifts with h, a second look settles it.
static Strike strike(float2 o, float2 d, float y, float k, float bare, int style) {
    Strike s = { -9, 0, 0, 0 };
    #define MEET(P, SEEN, B) { float h_ = 0; bool in_ = false; float4 b_ = 0; for (int i_ = 0; i_ < 3; i_++) { float Y = y * (1 - k * h_), t = abs(Y); in_ = SEEN; if (!in_) break; b_ = B; float2 m = within(o, d, b_); in_ = m.x < m.y; if (!in_ || k == 0) { h_ = m.y; break; } h_ = m.y; } if (in_ && h_ > s.h) { s.h = h_; s.part = P; s.front = b_.w; s.rear = b_.z; } }
    if (bare == 0) {
        MEET(3, t > 1.262f, float4(-strapHalf(t, style), strapHalf(t, style), -.110f - .120f * smoothstep(1.4f, 2.4f, t) - (style == 3 ? .03f : 0.f), .060f - .120f * smoothstep(1.4f, 2.4f, t)))
        if (abs(y) < 2.1f) {
            #define TIP (Y < 0 ? 1.522f : 1.702f)
            #define OUT (lugEdge(max(t, 1.02f), Y < 0) - (t > TIP - .05f ? .05f - sqrt(max(0.f, .0025f - pow(t - TIP + .05f, 2.f))) : 0.f))
            #define BELOW (-.205f - .085f * smoothstep(1.15f, 1.50f, t))
            #define SLOPE (.140f - .230f * pow(saturate((t - 1.02f) / (TIP - 1.02f)), 2.f))
            MEET(2, t < TIP && t > .95f, float4(.706f, OUT, BELOW, SLOPE))
            MEET(2, t < TIP && t > .95f, float4(-OUT, -.706f, BELOW, SLOPE))
            #define ROUND(R) sqrt(max(0.f, R * R - (Y - .038f) * (Y - .038f)))
            MEET(4, abs(Y - .038f) < .188f, float4(1.39f, 1.527f, -ROUND(.188f), ROUND(.188f)))
            MEET(4, abs(Y - .038f) < .155f, float4(1.52f, 1.577f, -ROUND(.155f), ROUND(.155f)))
        }
    }
    if (abs(y) < 1.72f) { MEET(1, t < 1.402f, float4(-sqrt(max(0.f, 1.965604f - Y * Y)), sqrt(max(0.f, 1.965604f - Y * Y)), -.220f, .155f)) }          // its wall
    if (abs(y) < 1.72f) for (int e = 0; e < 2; e++) {       // it narrows towards either face, and those two slices are searched
        float2 m = within(o, d, float4(-1.402f, 1.402f, e ? -.330f : .155f, e ? -.220f : .355f)); float hi = m.y, was = m.y; const int N = 9;
        if (m.x < m.y && hi > s.h) for (int i = 0; i <= N; i++) {
            float h = mix(m.y, m.x, float(i) / N), r = length(float2(o.x + d.x * h, y * (1 - k * h))), z = o.y + d.y * h;
            if (r < 1.402f && z <= caseFront(r) && z >= caseRear(r)) {
                float in = h; hi = was; for (int j = 0; j < 7 && i > 0; j++) { float a = (hi + in) * .5f; r = length(float2(o.x + d.x * a, y * (1 - k * a))); z = o.y + d.y * a; if (r < 1.402f && z <= caseFront(r) && z >= caseRear(r)) in = a; else hi = a; }
                if (in > s.h) { r = length(float2(o.x + d.x * in, y * (1 - k * in))); s = { in, 1, caseFront(r), caseRear(r) }; } break;
            }
            was = h;
        }
    }
    return s;
}
/// Both sides of the watch as they lie flat, dial or movement over the body: premultiplied, for display.
static float4 flat_(float2 q, float2 fine, texture2d<float> disc, texture2d<float> body, texture2d<float> sun, bool rear, float bare, constant Params &P, bool still = false) {
    if (still) q = select(q, ((floor((q / (2*VIEW) + .5f) * disc.get_width()) + .5f) / disc.get_width() - .5f) * (2*VIEW), length(q) < 1.402f);          // to the pixel, so that lettering stays as crisp as in its own window
    constexpr sampler smp(filter::linear, mip_filter::linear, max_anisotropy(8), address::clamp_to_zero); float4 d = max(abs(q.x), abs(q.y)) < VIEW ? disc.sample(smp, q / (2*VIEW) + .5f, gradient2d(float2(fine.x / (2*VIEW), 0), float2(0, fine.y / (2*VIEW)))) : float4(0);
    if (bare > 0) return d; float4 b = bodyAt(body, q, fine.x, true) * smoothstep(1.345f, 1.360f, length(q)); if (b.a <= 0) return d;
    float3 c; if (rear) { c = b.rgb / b.a * roomAt(q, P); if (P.sun.x > 0) c += bodyAt(sun, q, fine.x, true).rgb / b.a * P.sun.rgb; } else c = bodyLight(q, fine.x, b, sun, P);
    return d + (1 - d.a) * float4(encode(tone(c, P.exposure)) * b.a, b.a);
}
/// The band of the case, the edges of the lugs and strap, and the crown, seen from the side; `n` in the watch's frame, `w` in the room's.
static float3 edgeTone(int part, float3 q, float3 w, int style, constant Params &P) {
    float up = -w.y, facing = max(w.z, 0.f), l = .20f + .62f * pow(facing, .8f) + .26f * up * facing;
    if (part == 1) { float a = atan2(q.y, q.x), g = vnoise(float2(q.z * 420 + 300, a * 9 + 40)) * .6f + vnoise(float2(q.z * 900 + 900, a * 30 + 90)) * .4f; l *= .86f + .28f * (g - .5f); l = mix(l, .95f * facing + .05f, smoothstep(.115f, .135f, q.z) + smoothstep(-.185f, -.205f, q.z)); l *= mix(.4f, 1.f, smoothstep(0.f, .008f, min(abs(q.z - .125f), abs(q.z + .195f)))); }
    else if (part == 3) { if (style != 3) return hideOf(style).scale * (.45f + .6f * facing) * roomAt(q.xy, P); l *= .62f; }
    else if (part == 2) { float t = abs(q.y); l *= .42f + .66f * smoothstep(.95f, 1.62f, t); }
    else if (part == 4) l *= .55f + .45f * sin((atan2(q.z, q.y - .038f)) * 17.f);
    return float3(max(l, .01f)) * float3(.985f, .99f, 1.f) * roomAt(q.xy, P);
}
fragment float4 turnF(VOut in [[stage_in]], texture2d<float> dial [[texture(0)]], texture2d<float> body [[texture(1)]], texture2d<float> bodySun [[texture(2)]], texture2d<float> movement [[texture(3)]], texture2d<float> behind [[texture(4)]], texture2d<float> behindSun [[texture(5)]],
                      constant Params &P [[buffer(0)]], constant Turn &S [[buffer(1)]]) {
    float2 p = in.p; float px = fwidth(p.x), dither = hash(uint2(in.pos.xy)), mid = (S.from + S.to) * .5f, cm = cos(mid), sm = sin(mid); int style = wears(P);
    if (abs(sm) < 1e-4f && abs(S.from - S.to) < 1e-4f) { bool rear = cm < 0; return rear ? flat_(p, px, movement, behind, behindSun, true, S.bare, P, true) : flat_(p, px, dial, body, bodySun, false, S.bare, P, true); }
    float wide = (S.bare > 0 ? 1.402f : 1.60f) * abs(cm) + .40f * abs(sm); float4 sum = 0; float cover = 0; const int N = 4;
    if (abs(p.x) < wide * 1.12f + .05f + abs(S.from - S.to)) for (int i = 0; i < N; i++) {
        float2 o = p + (float2((i + .5f) / N, fract((i + .5f) * .618f + .3f)) - .5f) * px; float a = mix(S.from, S.to, (i + dither) / N), c = cos(a), s = sin(a), k = s * s / 9.f;          // in perspective only while it turns, so that it starts and ends as it lies
        // along the ray, by height h over the desktop: where it is in the watch's own frame, across and through
        float2 from = float2(c * o.x, s * o.x), way = float2(-(s + c * o.x * k), c - s * o.x * k); Strike hit = strike(from, way, o.y, k, S.bare, style); if (!hit.part) continue;
        int part = hit.part; float2 xz = from + way * hit.h; float3 q = float3(xz.x, o.y * (1 - k * hit.h), xz.y); float r = length(q.xy);
        float tol = .004f; float2 fine = float2(px / max(abs(c), .06f), px); float3 col; bool wall = part == 1 && r > 1.4005f, front = !wall && q.z > hit.front - tol && way.y > 0, rear = !wall && q.z < hit.rear + tol && way.y < 0;
        if (front || rear) {
            float2 at = front ? q.xy : float2(-q.x, q.y); float4 f = front ? flat_(at, fine, dial, body, bodySun, false, S.bare, P) : flat_(at, fine, movement, behind, behindSun, true, S.bare, P); col = f.rgb / max(f.a, .5f);
            // it leaves the light as it turns away, and a reflection of the window runs across the glass
            col *= mix(.50f, 1.f, smoothstep(0.f, .75f, abs(c))); float glass = front ? 1.19f : .966f; if (length(at) < glass) { float band = at.x * .55f - at.y * .22f + 1.9f * (abs(c) - .74f); col += .34f * exp(-band * band / .010f) * smoothstep(.02f, .20f, abs(s)) * (1 - col); }
        } else {
            float3 n = part == 4 ? (q.x > 1.565f ? float3(1, 0, 0) : float3(0, normalize(float2(q.y - .038f, q.z)))) : part == 1 ? float3(normalize(q.xy), 0) : float3(sign(q.x), 0, 0); float3 w = float3(c * n.x + s * n.z, n.y, -s * n.x + c * n.z);
            col = encode(tone(edgeTone(part, q, w, style, P), P.exposure));
        }
        sum += float4(col, 1); cover += 1;
    }
    // the shadow narrows with the watch
    float dark = 0; if (S.shadow > 0) {
        float n = sqrt(cm * cm + .068f * sm * sm), way = cm < 0 ? -1.f : 1.f; float2 up = (p - CAST) * float2(way / n, 1), here = p * float2(way / n, 1), low = float2(p.x / n, p.y - .018f);
        if (S.bare == 0) dark = cast(outline(up, style) * n, outline(here, style) * n); float disc = .42f * exp(-pow(max(0.f, (length(low) - 1.375f) * mix(n, 1.f, abs(p.y) / 1.5f)) / .028f, 2.f)) * smoothstep(1.46f, 1.44f, length(low)); dark = (1 - (1 - dark) * (1 - disc)) * mix(1.f, .62f, sm * sm);
    }
    sum /= N; return float4(saturate(sum.rgb + (dither - .5f) / 255 * sum.a), sum.a + (1 - sum.a) * dark);
}
