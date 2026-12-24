// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGenie.metal
//  Albor
//
//  A split view pane flowing into its thumbnail and back, as a window does into the Dock. Fitted to
//  Dia's, frame by frame (docs/albor/motion-apple.md, "A pane and its thumbnail"): the far edge
//  widens with `s`, the near edge with s⁵, between them a shoulder, as a bottle's, and the height runs
//  ahead of both. Drawn by AlborSplitStage, on a thread of its own.
//

#include <metal_stdlib>
using namespace metal;

/// As AlborSplitStage.Sheet. Points, from the top left.
struct Sheet {
    float4 card;     // x, y, width, height
    float4 small;
    float4 shape;    // s: 1 as the card, 0 as the thumbnail; bend: 1 genie, 0 straight; what the thumbnail shows of the card: from, how much
    float4 look;     // the thumbnail's radius, the card's, the toolbar's height, opacity
    float4 page;     // the page's picture in the card: left, width, height; 1 if there is one
    float4 ground;   // premultiplied
    float4 edge;     // the outline of a page not seen yet, premultiplied
    float4 more;     // shadow, 1 with a toolbar picture, 1 with an icon, pixels per point
    float4 view;     // width, height
    float4 quad;     // what to draw: x, y, width, height
};

struct SheetPoint {
    float4 position [[position]];
    float2 p;
};

vertex SheetPoint alborSheetVertex(uint id [[vertex_id]], constant Sheet &sheet [[buffer(0)]]) {
    float2 p = sheet.quad.xy + float2(id & 1, id >> 1) * sheet.quad.zw;
    SheetPoint out;
    out.p = p;
    out.position = float4(p.x / sheet.view.x * 2 - 1, 1 - p.y / sheet.view.y * 2, 0, 1);
    return out;
}

fragment float4 alborSheetFragment(SheetPoint in [[stage_in]], constant Sheet &sheet [[buffer(0)]],
                                   texture2d<float> page [[texture(0)]], texture2d<float> bar [[texture(1)]], texture2d<float> icon [[texture(2)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, max_anisotropy(8), address::clamp_to_edge);
    float2 p = in.p;
    float4 card = sheet.card, small = sheet.small;
    float s = clamp(sheet.shape.x, 0.0, 1.0), bend = sheet.shape.y;
    float q = mix(s, 1.0 - (1.0 - s) * (1.0 - s), bend);
    float top = mix(small.y, card.y, s);
    float height = max(1.0, mix(small.w, card.w, q));

    // Its sides at a height of its own.
    auto row = [&](float y) {
        float v = clamp((y - top) / height, 0.0, 1.0);
        float h = pow(s, mix(1.0, pow(5.0, pow(1.0 - v, 1.5)), bend));
        return float2(mix(small.x, card.x, h), max(1.0, mix(small.z, card.z, h)));
    };

    float4 color = float4(0);
    if (sheet.more.x > 0.001) {
        float y = p.y - 5.0;
        float2 r = row(y);
        float2 out = float2(max(r.x - p.x, p.x - r.x - r.y), max(top - y, y - top - height));
        float away = out.x > 0 && out.y > 0 ? length(out) : max(out.x, out.y);
        color = float4(0, 0, 0, sheet.more.x * (1.0 - smoothstep(-20.0, 20.0, away)));
    }

    float v = (p.y - top) / height;
    float2 r = row(p.y);
    float left = r.x, width = r.y, u = (p.x - left) / width;
    if (v > -0.01 && v < 1.01 && u > -0.02 && u < 1.02) {
        // Rounded where it is now, not where the picture was.
        float2 in = float2(min(p.x - left, left + width - p.x), min(v, 1.0 - v) * height);
        float radius = min(mix(sheet.look.x, sheet.look.y, q), min(width, height) * 0.5);
        float2 corner = max(float2(radius) - in, 0.0);
        float edge = (corner.x > 0.0 && corner.y > 0.0) ? radius - length(corner) : min(in.x, in.y);
        float cover = clamp(edge * sheet.more.w + 0.5, 0.0, 1.0);

        float from = mix(sheet.shape.z, 0.0, q), part = mix(sheet.shape.w, 1.0, q);
        float2 at = float2(clamp(u, 0.0, 1.0) * card.z, (from + clamp(v, 0.0, 1.0) * part) * card.w);
        // Of the card, under one pixel.
        float2 dx = float2(card.z / width, 0) / sheet.more.w, dy = float2(0, card.w * part / height) / sheet.more.w;
        float4 seen = sheet.ground;
        float barHeight = sheet.look.z;
        if (at.y < barHeight) {
            if (sheet.more.y > 0.5) {
                float2 size = float2(card.z, barHeight);
                float4 over = bar.sample(smooth, at / size, gradient2d(dx / size, dy / size));
                seen = over + seen * (1.0 - over.a);
            }
        } else if (sheet.page.w > 0.5) {
            float2 size = sheet.page.yz, uv = float2(at.x - sheet.page.x, at.y - barHeight) / size;
            if (uv.y <= 1.0) {
                float4 over = page.sample(smooth, uv, gradient2d(dx / size, dy / size));
                seen = over + seen * (1.0 - over.a);
            }
        } else if (sheet.more.z > 0.5) {
            float2 uv = (at - float2(card.z, card.w + barHeight) * 0.5) / 32.0 + 0.5;
            if (all(uv > 0.0) && all(uv < 1.0)) {
                float4 over = icon.sample(smooth, uv, gradient2d(dx / 32.0, dy / 32.0));
                seen = over + seen * (1.0 - over.a);
            }
        }
        if (edge < 1.0) { seen = sheet.edge + seen * (1.0 - sheet.edge.a); }
        color = seen * cover + color * (1.0 - cover);
    }
    return color * sheet.look.w;
}
