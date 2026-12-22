// The living picture, step 2: every dot becomes a letter.
sampler2D src : register(s0);
sampler2D dots : register(s1);         // step 1
sampler2D letters : register(s2);      // 15 letters next to each other, from empty to full
float4 c0 : register(c0);              // cells across, cells down, width in cells, height in cells
float3 ramp(float b, float3 a0, float3 a1, float3 a2, float3 a3) { return b < 0.3 ? lerp(a0, a1, b / 0.3) : b < 0.62 ? lerp(a1, a2, (b - 0.3) / 0.32) : lerp(a2, a3, (b - 0.62) / 0.38); }
float4 main(float2 uv : TEXCOORD) : COLOR {
    float2 p = uv * c0.zw, c = floor(p), f = p - c;
    float2 d = tex2Dlod(dots, float4((c + 0.5) / c0.xy, 0, 0)).rg;
    float i = floor(d.x * 14.0 + 0.5), a = i < 0.5 ? 0.0 : tex2Dlod(letters, float4((i + f.x) / 15.0, f.y, 0, 0)).r;
    float3 k = d.y < 0.5 ? ramp(d.x, float3(0.05, 0.17, 0.13), float3(0.14, 0.44, 0.34), float3(0.33, 0.84, 0.64), float3(0.93, 1, 0.97))
                         : ramp(d.x, float3(0.2, 0.03, 0.06), float3(0.6, 0.11, 0.17), float3(1, 0.19, 0.27), float3(1, 0.8, 0.82));
    return float4(float3(0.004, 0.012, 0.008) + k * a + k * d.x * 0.1, 1);
}
