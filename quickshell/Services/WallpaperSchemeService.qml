pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/WallpaperTint.js" as WallpaperTint

// lightModeFromWallpaper: picking a wallpaper picks light or dark with it, from its brightness, so a light wallpaper
// brings light mode and a dark one dark. the dark mode toggle still overrides it, until the next wallpaper: the
// wallpaper last judged is kept in the session (lightModeWallpaper), so a restart doesn't undo the toggle. it stands
// aside while the automatic theme mode (time or location), a wallpaper per mode or matugen's smart mode is on, as those
// decide the mode.
Singleton {
    id: root
    readonly property var log: Log.scoped("WallpaperSchemeService")

    // the mean of the picture's luma (rec. 601, 0 to 255) at which a wallpaper is light: agartha-concept's
    readonly property real lightThreshold: 140
    readonly property bool enabled: SettingsData.lightModeFromWallpaper && !SessionData.themeModeAutoEnabled && !SessionData.perModeWallpaper && !SettingsData.matugenSmartMode
    readonly property string wallpaper: Theme.rawWallpaperPath
    // what a judgement is for, so one that lands after the wallpaper changed again is dropped
    property string _judging: ""

    onEnabledChanged: judge()
    onWallpaperChanged: {
        judge();
        measureHue();
    }
    Component.onCompleted: {
        judge();
        measureHue();
    }

    // greysFromWallpaper: the wallpaper's hue for Theme, from eight buckets of the picture (the most colourful one's)
    readonly property bool hueEnabled: SettingsData.greysFromWallpaper
    property string _hueFor: ""
    onHueEnabledChanged: measureHue()

    function measureHue() {
        if (!hueEnabled || wallpaper === "") {
            Theme.wallpaperHue = -1;
            return;
        }
        if (wallpaper.startsWith("#")) {
            Theme.wallpaperHue = WallpaperTint.wallpaperHue([Qt.color(wallpaper)]);
            return;
        }
        const still = VideoWallpaperService.imageFor(wallpaper) || wallpaper;
        _hueFor = wallpaper;
        const url = "file://" + still.split("/").map(encodeURIComponent).join("/");
        if (hueQuantizer.source.toString() === url) {
            hueMeasured();
            return;
        }
        hueQuantizer.source = url;
    }

    function hueMeasured() {
        const colors = Array.from(hueQuantizer.colors);
        if (_hueFor === "" || _hueFor !== wallpaper || colors.length === 0)
            return;
        const hue = WallpaperTint.wallpaperHue(colors);
        log.info(`${_hueFor}: hue ${hue}`);
        Theme.wallpaperHue = hue;
        _hueFor = "";
    }

    function luma(color) {
        return 255 * (0.299 * color.r + 0.587 * color.g + 0.114 * color.b);
    }

    function judge() {
        if (!enabled || wallpaper === "" || wallpaper === SessionData.lightModeWallpaper)
            return;
        if (wallpaper.startsWith("#")) {
            decide(wallpaper, luma(Qt.color(wallpaper)));
            return;
        }
        // a video wallpaper is judged by its still, as the theme's colours are
        const still = VideoWallpaperService.imageFor(wallpaper) || wallpaper;
        _judging = wallpaper;
        const url = "file://" + still.split("/").map(encodeURIComponent).join("/");
        if (quantizer.source.toString() === url) {
            measured();
            return;
        }
        quantizer.source = url;
    }

    function measured() {
        const colors = Array.from(quantizer.colors);
        if (_judging === "" || _judging !== wallpaper || colors.length === 0)
            return;
        // one bucket at depth 0: the picture's mean colour, whose luma is the mean of its pixels' lumas
        decide(_judging, luma(colors[0]));
        _judging = "";
    }

    function decide(path, value) {
        const light = value >= lightThreshold;
        log.info(`${path}: luma ${Math.round(value)}, ${light ? "light" : "dark"}`);
        SessionData.lightModeWallpaper = path;
        // through Theme, as the dark mode toggle does, so matugen, gtk and the portal follow
        if (light !== SessionData.isLightMode)
            Theme.setLightMode(light, true, true);
        else
            SessionData.saveSettings();
    }

    ColorQuantizer {
        id: hueQuantizer
        depth: 3
        rescaleSize: 64
        onColorsChanged: root.hueMeasured()
    }

    ColorQuantizer {
        id: quantizer
        depth: 0
        rescaleSize: 64
        onColorsChanged: root.measured()
    }
}
