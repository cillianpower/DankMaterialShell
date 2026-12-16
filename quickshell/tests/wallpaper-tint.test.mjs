import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const context = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/WallpaperTint.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), context);
const tint = context;
const lch = hex => tint.oklch(tint.parseHex(hex));

const monochromeDark = {
    name: "Monochrome",
    primary: "#ffffff",
    surface: "#2a2a2a",
    surfaceText: "#e4e2e3",
    background: "#131315",
    surfaceContainer: "#353535",
    error: "#ffb4ab",
    matugen_type: "scheme-monochrome"
};

test("a green wallpaper's hue comes from its most colourful bucket", () => {
    const colors = [{ r: 0.1, g: 0.12, b: 0.1 }, { r: 0.2, g: 0.45, b: 0.25 }, { r: 0.5, g: 0.5, b: 0.5 }];
    const hue = tint.wallpaperHue(colors);
    assert.ok(hue > 120 && hue < 160, `hue ${hue}`);
});

test("a grey wallpaper has no hue to give", () => {
    assert.equal(tint.wallpaperHue([{ r: 0.5, g: 0.5, b: 0.51 }, { r: 0.1, g: 0.1, b: 0.1 }]), -1);
    assert.equal(tint.wallpaperHue([]), -1);
});

test("greys keep their lightness and take the hue, barely", () => {
    const out = tint.tintTheme(monochromeDark, 140, false);
    for (const key of ["surface", "surfaceText", "background", "surfaceContainer"]) {
        const before = lch(monochromeDark[key]), after = lch(out[key]);
        assert.ok(Math.abs(after.L - before.L) < 0.01, `${key} lightness ${before.L} -> ${after.L}`);
        assert.ok(after.C > 0.003 && after.C < 0.015, `${key} chroma ${after.C}`);
        assert.ok(Math.abs(after.h - 140) < 40, `${key} hue ${after.h}`);
    }
});

test("light greys are tinted less than dark ones", () => {
    const dark = lch(tint.tintGrey("#353535", 240, false)), light = lch(tint.tintGrey("#e8e8ea", 240, true));
    assert.ok(light.C < dark.C, `light ${light.C} dark ${dark.C}`);
});

test("white, black and colours stay as they were", () => {
    assert.equal(tint.tintGrey("#ffffff", 140, false), "#ffffff");
    assert.equal(tint.tintGrey("#000000", 140, false), "#000000");
    assert.equal(tint.tintGrey("#1976d2", 140, false), "#1976d2");
});

test("the error colour takes the hue, muted, at its own lightness", () => {
    const out = tint.tintTheme(monochromeDark, 240, false);
    const before = lch(monochromeDark.error), after = lch(out.error);
    assert.ok(Math.abs(after.L - before.L) < 0.01);
    assert.ok(after.C <= 0.0905 && after.C > 0.05, `chroma ${after.C}`);
    assert.ok(Math.abs(after.h - 240) < 2, `hue ${after.h}`);
});

test("names and other values pass through; no hue leaves the theme alone", () => {
    const out = tint.tintTheme(monochromeDark, 140, false);
    assert.equal(out.name, "Monochrome");
    assert.equal(out.matugen_type, "scheme-monochrome");
    assert.equal(tint.tintTheme(monochromeDark, -1, false), monochromeDark);
});

test("an alpha colour keeps its alpha", () => {
    const out = tint.tintGrey("#80353535", 140, false);
    assert.equal(out.slice(0, 3), "#80");
});

test("a template's greys are tinted for their mode, the rest left as it is", () => {
    const out = tint.renderTemplate("a {{dark:#131314}} b {{light:#f4f4f5}} c", 160, false);
    const [, dark, light] = out.match(/^a (#[0-9a-f]{6}) b (#[0-9a-f]{6}) c$/);
    assert.equal(dark, tint.tintGrey("#131314", 160, false));
    assert.equal(light, tint.tintGrey("#f4f4f5", 160, true));
    assert.notEqual(dark, "#131314");
});

test("a mode token takes the grey of the mode that is on", () => {
    assert.equal(tint.renderTemplate("{{mode:#f4f4f5|#131314}}", 240, true), tint.tintGrey("#f4f4f5", 240, true));
    assert.equal(tint.renderTemplate("{{mode:#f4f4f5|#131314}}", 240, false), tint.tintGrey("#131314", 240, false));
});

test("without a hue a template's colours come out as written", () => {
    assert.equal(tint.renderTemplate("x {{dark:#131314}} {{mode:#ffffff|#000000}}", -1, false), "x #131314 #000000");
});

test("a malformed token is left alone", () => {
    assert.equal(tint.renderTemplate("{{dark:red}} {{mode:#123456}}", 100, false), "{{dark:red}} {{mode:#123456}}");
});

test("a mode token of other values picks the mode's as written", () => {
    assert.equal(tint.renderTemplate("alpha(x, {{mode:0.50|0.20}})", 100, true), "alpha(x, 0.50)");
    assert.equal(tint.renderTemplate("alpha(x, {{mode:0.50|0.20}})", 100, false), "alpha(x, 0.20)");
});
