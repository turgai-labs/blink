#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Blink's glass as SwiftUI runs it on a layer of what's behind the glass, already softened: what's behind read from
// further in by the map's red and green, coloured as Apple's glass colours, measured, tinted, and its light added from
// the map's blue. The map and the measured lines come from the glass map and GlassOptics, where they're written once.
//
// area: where the map lies in the layer, and how big; bend: how far the map's red and green reach, from one end to the
// other; lines: the brightness out, a base and a slope in the brightness in, then how much of each channel's distance
// from it is kept, likewise; tint: its colour, and how opaque.
[[ stitchable ]] half4 blinkGlass(
    float2 position, SwiftUI::Layer layer, texture2d<half> map, float4 area, float bend, float4 lines, float4 tint)
{
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    half4 here = map.sample(linear, (position - area.xy) / area.zw);
    float3 colour = float3(layer.sample(position + (float2(here.rg) - 0.5) * bend).rgb);
    float luma = dot(colour, float3(0.2126, 0.7152, 0.0722));
    float lifted = lines.x + lines.y * luma;
    colour = clamp(lifted + (lines.z + lines.w * luma) * (colour - luma), 0.0, 1.0);
    colour = mix(colour, tint.rgb, tint.a * 0.5);
    colour += float(here.b) * 0.5;
    return half4(half3(clamp(colour, 0.0, 1.0)), 1.0h);
}
