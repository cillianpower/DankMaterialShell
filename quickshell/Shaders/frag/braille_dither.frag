#version 450

// the wallpaper as a braille dither: the xmb lock's ground (agartha's spec/desktop.md, the lock screen; ported from
// agartha-concept's src/lib/braille-dither.js). the screen is cut into braille cells (two dots across, four down, the
// dots closer within a cell than across cells, as braille is set), each dot lit by the wallpaper under it against an
// ordered threshold, in the wallpaper's own colour. a slow swell passes over it, so the dots come and go as a
// screensaver's would; each dot fades across a narrow band of the threshold rather than flipping, so nothing snaps.
// sizes are logical px. amount fades between the wallpaper as it is (0) and the dither (1): the lock comes in from the
// desktop's own wallpaper and goes back to it, the drift and the zoom following, so neither end jumps.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float widthPx;   // the screen, logical px
    float heightPx;
    float t;         // seconds: the clock's, not a spring's, as it is ambient
    float amount;    // 0 the wallpaper, 1 the dither
};

layout(binding = 1) uniform sampler2D source; // the desktop's wallpaper

const vec2 CELL = vec2(8.0, 16.0);

void main() {
    // an ordered threshold over the cell's eight dots, spread so any level lights them evenly
    float B[8] = float[8](0.0, 4.0, 6.0, 2.0, 1.0, 5.0, 7.0, 3.0);
    vec2 S = vec2(widthPx, heightPx);
    vec2 p = qt_TexCoord0 * S;
    vec2 cp = floor(p / CELL);
    vec2 lp = p - cp * CELL;
    float cx = lp.x < 4.0 ? 0.0 : 1.0;
    float cy = clamp(floor((lp.y - 0.75) / 3.5), 0.0, 3.0);
    vec2 dc = vec2(2.5 + 3.0 * cx, 2.5 + 3.5 * cy); // the dot's centre within its cell
    vec2 dp = cp * CELL + dc;                         // and on the screen
    // the wallpaper drifts a little, as a screensaver's pan does
    float a = clamp(amount, 0.0, 1.0);
    vec2 uv = (dp - 0.5 * S) / (S * (1.0 + 0.04 * a)) + 0.5 + a * 0.012 * vec2(sin(t * 0.021), cos(t * 0.017));
    vec3 c = texture(source, uv).rgb;
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    // the swell: two slow waves across each other
    float wave = sin(dp.x * 0.0045 - dp.y * 0.003 + t * 0.32) * sin(dp.y * 0.0052 + dp.x * 0.0011 - t * 0.21);
    float v = pow(smoothstep(0.05, 0.62, l), 1.6) + 0.13 * wave - 0.02; // the darks empty, the lights full
    float th = (B[int(cy) * 2 + int(cx)] + 0.5) / 8.0;
    float on = smoothstep(th - 0.05, th + 0.05, v);
    float dotMask = 1.0 - smoothstep(0.85, 1.3, length(lp - dc));
    vec3 ink = mix(c * 1.7 + 0.06, vec3(0.92), 0.3) * (0.55 + 0.45 * smoothstep(0.05, 0.5, l));
    vec3 ground = c * 0.1;
    vec3 dithered = mix(ground, ink, dotMask * on);
    // the dots come up through the picture as it darkens, and sink back into it
    vec3 picture = texture(source, qt_TexCoord0).rgb;
    fragColor = vec4(mix(picture, dithered, smoothstep(0.0, 1.0, a)), 1.0) * qt_Opacity;
}
