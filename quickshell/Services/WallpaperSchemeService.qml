pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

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
    onWallpaperChanged: judge()
    Component.onCompleted: judge()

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
        id: quantizer
        depth: 0
        rescaleSize: 64
        onColorsChanged: root.measured()
    }
}
