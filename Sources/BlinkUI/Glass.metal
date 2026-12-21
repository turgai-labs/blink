#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Blink's glass as SwiftUI runs it on a layer of what's behind the glass, already softened: what's behind read from
// further in by the map's red and green, coloured as Apple's glass colours, measured, tinted, and its light added from
// the map's blue. The map and the measured numbers come from the glass map and GlassOptics, where they're written once.
//
// sRGB's stored values to linear and back.
float3 decode(float3 c) {
    float3 a = abs(c);
    return sign(c) * select(pow((a + 0.055) / 1.055, 2.4), a / 12.92, a <= 0.04045);
}
float3 encode(float3 c) {
    float3 a = abs(c);
    return sign(c) * select(1.055 * pow(a, 1.0 / 2.4) - 0.055, a * 12.92, a <= 0.0031308);
}
// Three rows of weights, starting at `from` in `rows`, times a colour.
float3 times(device const float *rows, int from, float3 c) {
    return float3(dot(float3(rows[from], rows[from + 1], rows[from + 2]), c),
        dot(float3(rows[from + 3], rows[from + 4], rows[from + 5]), c),
        dot(float3(rows[from + 6], rows[from + 7], rows[from + 8]), c));
}

// area: where the map lies in the layer, and how big; bend: how far the map's red and green reach, from one end to the
// other; lines: the lightness out, a base and a slope in P3's lightness in, then the saturation; spaces: from
// ColorSpace, the rows taking linear sRGB into P3, the rows taking it back, and P3's lightness weights; tint: its table
// from GlassOptics, a red, green and blue at each evenly spaced step of what it reads behind, from 0 to 1; tinting:
// how much it's tinted, and whether its tint reads the lightness behind (1) or each channel (0).
[[ stitchable ]] half4 blinkGlass(
    float2 position, SwiftUI::Layer layer, texture2d<half> map, float4 area, float bend, float4 lines,
    device const float *spaces, int spacesCount, device const float *tint, int tintCount, float2 tinting)
{
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    half4 here = map.sample(linear, (position - area.xy) / area.zw);
    float3 behind = float3(layer.sample(position + (float2(here.rg) - 0.5) * bend).rgb);
    float luma = dot(behind, float3(0.2126, 0.7152, 0.0722));
    // Its colour worked out in P3's stored values, as Apple's glass works it, then back in sRGB.
    float3 p3 = encode(times(spaces, 0, decode(behind)));
    float lightness = dot(p3, float3(spaces[18], spaces[19], spaces[20]));
    float3 shown = clamp(lines.x + lines.y * lightness + lines.z * (p3 - lightness), 0.0, 1.0);
    float3 colour = clamp(encode(times(spaces, 9, decode(shown))), 0.0, 1.0);
    if (tinting.x > 0.0) {
        int last = tintCount / 3 - 1;
        float3 read = clamp(mix(behind, float3(luma), tinting.y), 0.0, 1.0) * float(last);
        float3 tinted;
        for (int c = 0; c < 3; c++) {
            int step = min(int(read[c]), last - 1);
            tinted[c] = mix(tint[step * 3 + c], tint[(step + 1) * 3 + c], read[c] - float(step));
        }
        colour = mix(colour, tinted, tinting.x);
    }
    colour += float(here.b) * 0.5;
    return half4(half3(clamp(colour, 0.0, 1.0)), 1.0h);
}
