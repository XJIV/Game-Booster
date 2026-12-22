// The living picture, step 1: one dot per letter. Red channel = how bright, green = red or not.
// Step 2 (letters.hlsl) turns every dot into a letter. Compiled for Windows' own ps_3_0.
sampler2D src : register(s0);
sampler2D noiseMap : register(s1);     // 258 x 258 random dots, made by Picture.ps1 (edges repeat)
float4 c0 : register(c0);              // cells across, cells down, cell width, cell height
float4 c1 : register(c1);              // middle x, middle y, size, time
float4 c2 : register(c2);              // four state numbers, 0 to 1 (see each picture)
float4 c3 : register(c3);              // look x, look y, cos yaw, sin yaw
float4 c4 : register(c4);              // cos pitch, sin pitch, blink, spin
#define T c1.w
static const float TAU = 6.2831853;
static const float3 L = float3(-0.4615, 0.6019, 0.6521);

float2 rnd(float2 p) { return tex2Dlod(noiseMap, float4((frac(floor(p) / 256.0) * 256.0 + 1.5) / 258.0, 0, 0)).rg; }
float h21(float2 p) { return rnd(p).r; }
float2 smoothMap(float2 p) { float2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f);
    return tex2Dlod(noiseMap, float4((frac(i / 256.0) * 256.0 + 1.5 + f) / 258.0, 0, 0)).rg; }
float n2(float2 p) { return smoothMap(p).r; }
float n3(float3 p) { float k = floor(p.z), f = p.z - k; f = f * f * (3.0 - 2.0 * f);
    float2 r = smoothMap(p.xy + k * float2(37, 17)); return lerp(r.r, r.g, f); }
float ell(float3 p, float3 r) { return (length(p / r) - 1.0) * min(r.x, min(r.y, r.z)); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
float3 toModel(float3 v) { float y = v.y * c4.x - v.z * c4.y, z = v.y * c4.y + v.z * c4.x; return float3(v.x * c3.z - z * c3.w, y, v.x * c3.w + z * c3.z); }
float3 toView(float3 p) { float x = p.x * c3.z + p.z * c3.w, z = -p.x * c3.w + p.z * c3.z; return float3(x, p.y * c4.x + z * c4.y, -p.y * c4.y + z * c4.x); }

// loose letters in the background, kept away from the picture
float2 ground(float2 c, float2 u, float dist, float bad) {
    float bx = floor(c.x / 4.0);
    float n = n2(u * float2(4, 7) + float2(63, 69)) * 0.62 + n2(u * float2(13, 22) + 140.0) * 0.38;
    float k = floor(T * 0.5 + h21(float2(bx, c.y)) * 9.0), a = smoothstep(1.02, 1.7, dist);
    float r = bad * step(0.72, h21(float2(bx + 55.0, c.y + 5.0)));
    float2 o = 0;
    if (h21(float2(bx + 3.0, c.y + k * 3.0)) > 0.99) o = float2(0.2 * a, 0);
    if (n > 0.63 && h21(float2(bx + k * 7.0, c.y)) > 0.3) o = float2((0.14 + (n - 0.63) * 2.0) * a, r);
    return o;
}
float2 draw(float2 c, float2 u);
float4 main(float2 uv : TEXCOORD) : COLOR {
    float2 c = min(floor(uv * c0.xy), c0.xy - 1.0);
    float2 u = float2((c.x + 0.5) * c0.z - c1.x, c1.y - (c.y + 0.5) * c0.w) / c1.z;
    return float4(saturate(draw(c, u)), 0, 1);
}

// Finds the surface, then measures its slope, in one loop (so the shape is compiled only once).
#define MARCH(SHAPE, uu, RAD, STEPS, EASE) \
    float z = -9.0, d0 = 0; float3 n = float3(0, 0, 1), hp = 0; int kind = 0; float4 mark = 0; \
    float qq = dot(uu, uu); \
    if (qq < RAD * RAD) { \
        float zz = sqrt(RAD * RAD - qq), endz = -zz, phase = 0; float3 g = 0; \
        [loop] for (int i = 0; i < STEPS; i++) { \
            float3 v = float3(uu, zz); \
            if (phase > 1.5) v += phase < 2.5 ? float3(0.012, 0, 0) : phase < 3.5 ? float3(0, 0.012, 0) : float3(0, 0, 0.012); \
            float4 m; int id; float3 p = toModel(v); float d = SHAPE(p, id, m); \
            if (phase < 0.5) { \
                if (d < 0.006) { phase = 2.0; z = zz; d0 = d; hp = p; kind = id; mark = m; } \
                else { zz -= max(0.008, d * EASE); if (zz < endz) break; } \
            } else { \
                if (phase < 2.5) g.x = d - d0; else if (phase < 3.5) g.y = d - d0; else g.z = d - d0; \
                phase += 1.0; if (phase > 4.5) break; \
            } } \
        n = normalize(g + 1e-5); }

// Game Booster: a turbine. It turns slowly when ready and spins up with the boost.
// c2 = trouble, speed, -, -
#define BAD c2.x
#define SPIN c4.w
float2 draw(float2 c, float2 u) {
    float S = smoothstep(0.2, 1.0, c2.y);
    float3 g = toView(float3(0, 0, 1));                                    // the axis of the turbine
    float2 F = toModel(float3(u, -dot(u, g.xy) / g.z)).xy; float rf = length(F);
    float2 o = 0;
    if (rf > 0.86 && rf < 1.04) {                                          // the ring
        float q = (rf - 0.95) / 0.09, th = atan2(F.y, F.x);
        float3 n = normalize(float3(cos(th) * q, sin(th) * q, sqrt(max(0.0, 1.0 - q * q)) + 0.05));
        float b = 0.08 + 0.85 * pow(max(0.0, dot(n, L)), 1.6);
        if (abs(frac(th * 28.0 / TAU) - 0.5) < 0.08 && abs(q - 0.1) < 0.2) b = 0.02;
        if (q < -0.82) b = max(b, 0.5 + 0.5 * S);
        o = float2(b, BAD);
    } else if (rf <= 0.86) {
        float Q = 0.26, m = length(u - g.xy * 0.02); float3 v = float3(u, sqrt(max(0.0, Q * Q - m * m))), p = toModel(v);
        float2 B = toModel(float3(u, (-0.22 - dot(u, g.xy)) / g.z)).xy; float rb = length(B);
        if (m < Q && p.z > 0.0) {                                          // the nose with its spiral
            float rr = length(p.xy) / Q, s = frac((atan2(p.y, p.x) + SPIN - rr * 5.0) / TAU), l = max(0.0, dot(v / Q, L));
            o = float2(s < 0.17 && rr > 0.12 ? 1.0 : 0.08 + 0.6 * l * l, BAD);
        } else if (rb > 0.88) o = float2(0.1 + 0.22 * pow(abs(sin((rb - 0.88) * 70.0)), 6.0) + 0.1 * S, BAD);
        else {                                                            // the blades
            float th = atan2(B.y, B.x), f = frac((th - SPIN * 0.8 + rb * 1.25) * 18.0 / TAU), sh = 0.5 + 0.5 * sin(th * 2.0 + 1.2);
            float edge = smoothstep(0.0, 0.1, f) * (1.0 - smoothstep(0.1, 0.2, f)), b = (0.62 - 0.6 * f) * (0.25 + 0.75 * sh) * (0.55 + 0.5 * rb) + edge * 0.6;
            if (f > 0.86) b = 0.02;
            float ta = frac((th - SPIN * 0.24) / TAU) * TAU;
            float bl = pow(n2(float2(rb * 30.0, 20.0 + abs(ta - TAU * 0.5) * 2.2)), 1.6) * 0.55 + 0.12 * sh + pow(0.5 + 0.5 * sin(th * 5.0 - SPIN * 1.2 + rb * 7.0), 3.0) * 0.34;
            b = lerp(b, bl, S * 0.8); b = max(b, S * (1.0 - smoothstep(0.27, 0.56, rb)) * (0.75 + 0.35 * h21(c + floor(T * 24.0))));
            if (abs(rb - 0.62) < 0.011) b = max(b, 0.55);
            if (rb < 0.31) b *= 0.35 + S * 0.8;
            o = float2(max(0.03, b), BAD);
        }
    } else {
        o = ground(c, u, rf, BAD) * float2(1.0 - S * 0.6, 1);
        if (BAD > 0.5 && rf < 1.7 && h21(float2(floor(c.x / 3.0) + floor(T * 9.0), c.y)) > 0.992) o = float2(0.9, 1);
        float ln = floor(atan2(u.y, u.x) * 52.0 / 3.14159) + 99.0, hh = h21(float2(ln, 5));
        if (S > 0.05 && hh > 0.5 && rf > 1.1) {                            // air, pulled in
            float f = frac(rf * 0.6 + T * (1.1 + hh * 1.6) * S + h21(float2(ln, 8)) * 3.0), len = 0.14 + 0.24 * hh;
            if (f < len) o = float2((1.0 - f / len) * S * (1.0 - smoothstep(1.1, 3.0, rf)) * 0.95, 0);
        }
    }
    return o;
}
