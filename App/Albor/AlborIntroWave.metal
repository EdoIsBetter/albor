// Licensed under GPL-3.0. See LICENSE.
//
//  AlborIntroWave.metal
//  Albor
//
//  The paper hills of the intro move like slow waves: each column of a layer rises and falls on
//  two sine waves travelling at different speeds, so the motion never quite repeats.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] float2 alborPaperWave(float2 position, float time, float amplitude, float wavelength,
                                       float speed, float phase) {
    float twoPi = 6.2831853;
    float y = sin(position.x / wavelength * twoPi + time * speed + phase) * amplitude;
    y += sin(position.x / (wavelength * 0.47) * twoPi - time * speed * 0.7 + phase * 1.7) * amplitude * 0.35;
    return float2(position.x, position.y - y);
}
