.pragma library

// greysFromWallpaper: a stock theme's greys take a little of the wallpaper's hue, and its error colour takes that hue,
// muted (agartha's spec/visual.md: "matugen reaches the greys, extremely subtly", 2026-12-08; "alerts take the
// wallpaper's own hue", 2026-10-25). the greys keep their own lightness and move a tenth of the way toward the hue at
// agartha-concept's chroma (0.07 in dark, 0.04 in light), so they end near 0.007 and 0.004: there, not seen. white and
// black stay exact, as the ink and what sits on it. all in oklab.

// a colour this chromatic is a colour, not a grey, and keeps its own hue
const GREY_CHROMA = 0.04;
// the tint the greys move toward, and how far
const TINT_CHROMA_DARK = 0.07;
const TINT_CHROMA_LIGHT = 0.04;
const TINT_MIX = 0.1;
// the error colour's chroma, muted: about libagartha's alerts (#a8564f, #e39a91)
const ALERT_CHROMA = 0.09;
// a wallpaper whose most colourful part is greyer than this has no hue to give
const MIN_WALLPAPER_CHROMA = 0.02;
// theme keys that are colours of the error family
const ALERT_KEYS = ["error", "errorContainer"];

function _toLinear(c) {
    return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function _fromLinear(c) {
    return c <= 0.0031308 ? 12.92 * c : 1.055 * Math.pow(c, 1 / 2.4) - 0.055;
}

// "#rrggbb" or "#aarrggbb" to { r, g, b, a } in 0..1; null when it isn't one
function parseHex(hex) {
    if (typeof hex !== "string")
        return null;
    const m = /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.exec(hex.trim());
    if (!m)
        return null;
    const v = m[1];
    const off = v.length === 8 ? 2 : 0;
    const a = v.length === 8 ? parseInt(v.slice(0, 2), 16) / 255 : 1;
    return {
        r: parseInt(v.slice(off, off + 2), 16) / 255,
        g: parseInt(v.slice(off + 2, off + 4), 16) / 255,
        b: parseInt(v.slice(off + 4, off + 6), 16) / 255,
        a: a
    };
}

function _hex2(x) {
    const v = Math.round(Math.max(0, Math.min(1, x)) * 255);
    return (v < 16 ? "0" : "") + v.toString(16);
}

function toHex(rgb) {
    const body = _hex2(rgb.r) + _hex2(rgb.g) + _hex2(rgb.b);
    return "#" + (rgb.a !== undefined && rgb.a < 1 ? _hex2(rgb.a) : "") + body;
}

function rgbToOklab(rgb) {
    const r = _toLinear(rgb.r), g = _toLinear(rgb.g), b = _toLinear(rgb.b);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return {
        L: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    };
}

function _oklabToLinear(lab) {
    const l = Math.pow(lab.L + 0.3963377774 * lab.a + 0.2158037573 * lab.b, 3);
    const m = Math.pow(lab.L - 0.1055613458 * lab.a - 0.0638541728 * lab.b, 3);
    const s = Math.pow(lab.L - 0.0894841775 * lab.a - 1.2914855480 * lab.b, 3);
    return {
        r: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        g: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        b: -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    };
}

function _inGamut(lin) {
    const e = 1e-4;
    return lin.r >= -e && lin.r <= 1 + e && lin.g >= -e && lin.g <= 1 + e && lin.b >= -e && lin.b <= 1 + e;
}

// oklch to an sRGB colour, the chroma reduced until it fits
function oklchToRgb(L, C, h) {
    const rad = h * Math.PI / 180;
    let lo = 0, hi = C, c = C;
    let lin = _oklabToLinear({ L: L, a: c * Math.cos(rad), b: c * Math.sin(rad) });
    if (!_inGamut(lin)) {
        for (let i = 0; i < 24; i++) {
            c = (lo + hi) / 2;
            lin = _oklabToLinear({ L: L, a: c * Math.cos(rad), b: c * Math.sin(rad) });
            if (_inGamut(lin))
                lo = c;
            else
                hi = c;
        }
        lin = _oklabToLinear({ L: L, a: lo * Math.cos(rad), b: lo * Math.sin(rad) });
    }
    return { r: _fromLinear(Math.max(0, lin.r)), g: _fromLinear(Math.max(0, lin.g)), b: _fromLinear(Math.max(0, lin.b)) };
}

function oklch(rgb) {
    const lab = rgbToOklab(rgb);
    const C = Math.hypot(lab.a, lab.b);
    let h = Math.atan2(lab.b, lab.a) * 180 / Math.PI;
    if (h < 0)
        h += 360;
    return { L: lab.L, C: C, h: h };
}

// the wallpaper's hue from its quantized colours (each a bucket of equal share): the most colourful one's, or -1 when
// the picture has none to give. colours are { r, g, b } in 0..1 (a QML color will do)
function wallpaperHue(colors) {
    let best = null;
    for (let i = 0; i < colors.length; i++) {
        const c = colors[i];
        if (!c)
            continue;
        const o = oklch({ r: c.r, g: c.g, b: c.b });
        if (!best || o.C > best.C)
            best = o;
    }
    if (!best || best.C < MIN_WALLPAPER_CHROMA)
        return -1;
    return Math.round(best.h * 10) / 10;
}

// one grey moved a tenth of the way toward the hue, at its own lightness; a colour, white or black as it was
function tintGrey(hex, hue, light) {
    const rgb = parseHex(hex);
    if (!rgb)
        return hex;
    const o = oklch(rgb);
    if (o.C >= GREY_CHROMA || o.L >= 0.995 || o.L <= 0.005)
        return hex;
    const lab = rgbToOklab(rgb);
    const rad = hue * Math.PI / 180;
    const chroma = light ? TINT_CHROMA_LIGHT : TINT_CHROMA_DARK;
    const a = lab.a + (chroma * Math.cos(rad) - lab.a) * TINT_MIX;
    const b = lab.b + (chroma * Math.sin(rad) - lab.b) * TINT_MIX;
    const out = oklchToRgb(lab.L, Math.hypot(a, b), Math.atan2(b, a) * 180 / Math.PI);
    out.a = rgb.a;
    return toHex(out);
}

// an alert colour in the hue, muted, at its own lightness
function tintAlert(hex, hue) {
    const rgb = parseHex(hex);
    if (!rgb)
        return hex;
    const o = oklch(rgb);
    const out = oklchToRgb(o.L, Math.min(o.C, ALERT_CHROMA), hue);
    out.a = rgb.a;
    return toHex(out);
}

// a copy of a stock theme with its greys and alerts tinted; the theme itself when there is no hue
function tintTheme(theme, hue, light) {
    if (!theme || hue < 0)
        return theme;
    const out = {};
    for (const key in theme) {
        const value = theme[key];
        if (typeof value !== "string" || !parseHex(value))
            out[key] = value;
        else if (ALERT_KEYS.indexOf(key) >= 0)
            out[key] = tintAlert(value, hue);
        else
            out[key] = tintGrey(value, hue, light);
    }
    return out;
}

// files of other programs (gtk's css, ghostty's config) tinted as the shell's greys are: a template's tokens are
// colours, tinted for the wallpaper's hue and written as #rrggbb (the colour itself when hue < 0):
//   {{light:#f4f4f5}}            a grey of light mode
//   {{dark:#131314}}             a grey of dark mode
//   {{mode:#f4f4f5|#131314}}     the grey of whichever mode is on, for a program that can't ask (gtk 3); a mode token
//                                of other values ({{mode:0.50|0.20}}) picks the mode's value as written
// a light or dark token whose colour isn't #rgb, #rrggbb or #aarrggbb is left as it is.
const TOKEN = /\{\{(light|dark):\s*(#[0-9a-fA-F]{3,8})\s*\}\}|\{\{mode:\s*([^|{}]+?)\s*\|\s*([^|{}]+?)\s*\}\}/g;

function renderTemplate(text, hue, light) {
    return String(text ?? "").replace(TOKEN, (whole, kind, hex, lightValue, darkValue) => {
        let value = hex;
        let asLight = kind === "light";
        if (!kind) {
            value = light ? lightValue : darkValue;
            asLight = light;
            if (!parseHex(value))
                return value;
        }
        if (!parseHex(value))
            return whole;
        return hue < 0 ? value : tintGrey(value, hue, asLight);
    });
}
