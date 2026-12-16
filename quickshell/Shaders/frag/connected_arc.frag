#version 450

// Connected frame silhouette: frame ring + chrome bodies as one SDF with elevation shadow.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float widthPx;
    float heightPx;
    vec4 cutoutRadii;   // the cutout's corners: top left, top right, bottom right, bottom left
    vec4 cutout;        // inner cutout edges in px: x=left y=top z=right w=bottom
    vec4 surfaceColor;  // straight (non-premultiplied) rgba
    vec4 edgeColor;     // straight rgba; a = 0: no edge line
    vec4 edgeParam;     // x = the edge line's width in px
    vec4 shadowColor;   // straight rgba; a = 0 disables both shadow terms
    vec4 shadowParam;   // key: x = blur px (niri's model: sigma, softness / 2), y = spread px, z,w = offset px
    vec4 ambientParam;  // ambient: x = blur px, y = spread px, z = alpha
    vec4 shadowModel;   // x > 0.5: niri's window shadow (shellShadowEnabled), with no ambient term
    // Six chrome slots: rect = x,y,w,h px; corner and k = per-corner radii and junction fillets (TL, TR, BR, BL),
    // a corner is sharp exactly where its k > 0; param.x = active.
    vec4 chromeRect0;
    vec4 chromeCorner0;
    vec4 chromeK0;
    vec4 chromeParam0;
    vec4 chromeRect1;
    vec4 chromeCorner1;
    vec4 chromeK1;
    vec4 chromeParam1;
    vec4 chromeRect2;
    vec4 chromeCorner2;
    vec4 chromeK2;
    vec4 chromeParam2;
    vec4 chromeRect3;
    vec4 chromeCorner3;
    vec4 chromeK3;
    vec4 chromeParam3;
    vec4 chromeRect4;
    vec4 chromeCorner4;
    vec4 chromeK4;
    vec4 chromeParam4;
    vec4 chromeRect5;
    vec4 chromeCorner5;
    vec4 chromeK5;
    vec4 chromeParam5;
} ubuf;

// niri's own erf (render_helpers/shaders/shadow.frag), so a straight edge falls off exactly like a window's shadow
float erf1(float x) {
    float s = sign(x), a = abs(x);
    x = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
    x *= x;
    return s - s / (x * x);
}

float sdRoundBox4(vec2 p, vec2 c, vec2 hs, vec4 r) {
    p -= c;
    float rr = (p.x >= 0.0) ? (p.y >= 0.0 ? r.z : r.y) : (p.y >= 0.0 ? r.w : r.x);
    rr = min(rr, min(hs.x, hs.y));
    vec2 q = abs(p) - hs + rr;
    return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - rr;
}

float smin(float a, float b, float k) {
    if (k <= 0.0)
        return min(a, b);
    return max(k, min(a, b)) - length(max(vec2(k) - vec2(a, b), vec2(0.0)));
}

float chromeDist(vec2 px, vec4 rect, vec4 corner) {
    vec2 c = rect.xy + rect.zw * 0.5;
    return sdRoundBox4(px, c, rect.zw * 0.5, corner);
}

float chromeK(vec2 px, vec4 rect, vec4 ks) {
    vec2 p = px - (rect.xy + rect.zw * 0.5);
    return (p.x >= 0.0) ? (p.y >= 0.0 ? ks.z : ks.y) : (p.y >= 0.0 ? ks.w : ks.x);
}

float sceneDist(vec2 px, vec4 cutout) {
    vec2 cutC = vec2((cutout.x + cutout.z) * 0.5, (cutout.y + cutout.w) * 0.5);
    vec2 cutH = vec2((cutout.z - cutout.x) * 0.5, (cutout.w - cutout.y) * 0.5);
    float d = -sdRoundBox4(px, cutC, cutH, ubuf.cutoutRadii);

    if (ubuf.chromeParam0.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect0, ubuf.chromeCorner0), chromeK(px, ubuf.chromeRect0, ubuf.chromeK0));
    if (ubuf.chromeParam1.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect1, ubuf.chromeCorner1), chromeK(px, ubuf.chromeRect1, ubuf.chromeK1));
    if (ubuf.chromeParam2.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect2, ubuf.chromeCorner2), chromeK(px, ubuf.chromeRect2, ubuf.chromeK2));
    if (ubuf.chromeParam3.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect3, ubuf.chromeCorner3), chromeK(px, ubuf.chromeRect3, ubuf.chromeK3));
    if (ubuf.chromeParam4.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect4, ubuf.chromeCorner4), chromeK(px, ubuf.chromeRect4, ubuf.chromeK4));
    if (ubuf.chromeParam5.x > 0.5)
        d = smin(d, chromeDist(px, ubuf.chromeRect5, ubuf.chromeCorner5), chromeK(px, ubuf.chromeRect5, ubuf.chromeK5));
    return d;
}

// the frame's edge: a line just inside the outline, along the bar's foot, the cutout's corners and every surface out of
// the frame, as niri draws a window's focus ring inside nothing but its border. premultiplied. never along the screen's
// own sides: the frame goes on past them (and on demand the cutout's side is the screen's)
// a pixel's coverage by the band between the outline and w inside it, box filtered: a line a whole number of device
// pixels wide on the pixel grid comes out solid, as crisp as niri's ring (the surface's smoothstep spread it over three)
vec4 edgeLine(vec2 px, float d, float fw) {
    float w = ubuf.edgeParam.x;
    if (ubuf.edgeColor.a <= 0.0 || w <= 0.0)
        return vec4(0.0);
    float band = clamp(0.5 - d / fw, 0.0, 1.0) - clamp(0.5 - (d + w) / fw, 0.0, 1.0);
    float m = min(min(px.x, ubuf.widthPx - px.x), min(px.y, ubuf.heightPx - px.y));
    float a = band * clamp((m - w) / fw, 0.0, 1.0) * ubuf.edgeColor.a;
    return vec4(ubuf.edgeColor.rgb, 1.0) * a;
}

void main() {
    vec2 px = qt_TexCoord0 * vec2(ubuf.widthPx, ubuf.heightPx);
    float d = sceneDist(px, ubuf.cutout);
    float fw = max(fwidth(d), 1e-4);
    bool niri = ubuf.shadowModel.x > 0.5;
    // Most of the screen is the cutout interior, far from any edge: skip the shadow pass (a second sceneDist) there.
    // niri stops its shadow at 3 sigma
    float reach = (niri ? ubuf.shadowParam.x * 3.0 + ubuf.shadowParam.y + length(ubuf.shadowParam.zw)
                        : max(ubuf.shadowParam.x + ubuf.shadowParam.y + length(ubuf.shadowParam.zw), ubuf.ambientParam.x + ubuf.ambientParam.y)) + fw;
    if (d > reach) {
        fragColor = vec4(0.0);
        return;
    }
    float cov = 1.0 - smoothstep(-fw, fw, d);
    if (niri) {
        // a screen edge with no bar or panel on it (frameOnDemand) has no frame there: it must not cast a shadow inward
        vec4 cutS = ubuf.cutout;
        if (cutS.x < 0.5) cutS.x -= 4096.0;
        if (cutS.y < 0.5) cutS.y -= 4096.0;
        if (cutS.z > ubuf.widthPx - 0.5) cutS.z += 4096.0;
        if (cutS.w > ubuf.heightPx - 0.5) cutS.w += 4096.0;
        // the surface's own alpha (an untinted frame is 0: its body is niri's blur) scales the surface only, never its shadow
        vec4 col = vec4(ubuf.surfaceColor.rgb, 1.0) * (cov * ubuf.surfaceColor.a);
        if (ubuf.shadowColor.a > 0.0) {
            // the shape grown by spread, moved by offset, blurred by a gaussian of sigma. across a straight edge that is
            // a * 0.5 * (1 - erf(d / (sigma * sqrt(2)))); the corners follow the signed distance, not niri's rounded-box
            // integral
            float dk = sceneDist(px - ubuf.shadowParam.zw, cutS) - ubuf.shadowParam.y;
            float sigma = max(ubuf.shadowParam.x, 0.1);
            float covK = 0.5 * (1.0 - erf1(dk / (sigma * 1.41421356)));
            col += vec4(ubuf.shadowColor.rgb, 1.0) * (covK * ubuf.shadowColor.a * (1.0 - cov));   // outside the shape only, so never inside its blur
        }
        vec4 e = edgeLine(px, d, fw);
        col = e + col * (1.0 - e.a);
        fragColor = col * ubuf.qt_Opacity;
        return;
    }
    vec4 col = vec4(ubuf.surfaceColor.rgb, 1.0) * cov;
    if (ubuf.shadowColor.a > 0.0) {
        float dk = sceneDist(px - ubuf.shadowParam.zw, ubuf.cutout) - ubuf.shadowParam.y;
        float bk = max(ubuf.shadowParam.x, fw);
        float covK = 1.0 - smoothstep(-bk, bk, dk);
        float ba = max(ubuf.ambientParam.x, fw);
        float covA = 1.0 - smoothstep(-ba, ba, d - ubuf.ambientParam.y);
        float sh = 1.0 - (1.0 - covK * ubuf.shadowColor.a) * (1.0 - covA * ubuf.ambientParam.z);
        col += vec4(ubuf.shadowColor.rgb, 1.0) * (sh * (1.0 - col.a));
    }
    vec4 e = edgeLine(px, d, fw);
    fragColor = (e + col * ubuf.surfaceColor.a * (1.0 - e.a)) * ubuf.qt_Opacity;
}
