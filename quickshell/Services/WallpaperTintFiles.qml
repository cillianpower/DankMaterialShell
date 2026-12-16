pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import "../Common/WallpaperTint.js" as WallpaperTint

// greysFromWallpaper beyond the shell: other programs' files (gtk's css, ghostty's config) rendered from templates
// with the greys tinted as the shell's are (WallpaperTint.renderTemplate), whenever the wallpaper's hue, the mode, the
// setting or the list changes. each entry of SettingsData.wallpaperTintFiles is {template, output, reload}: reload
// "gtk" flips gtk's theme so open apps read the css again, "ghostty" signals ghostty to reload its config. with the
// tint off (or a wallpaper without a hue) the templates are written untinted, so the files are always there and
// always match the mode.
Singleton {
    id: root

    readonly property var log: Log.scoped("WallpaperTintFiles")
    readonly property var entries: Array.isArray(SettingsData.wallpaperTintFiles) ? SettingsData.wallpaperTintFiles : []
    readonly property real hue: Theme._wallpaperTints ? Theme.wallpaperHue : -1
    readonly property bool light: SessionData.isLightMode
    // what each output last got, so an unchanged file isn't rewritten nor its program reloaded
    property var written: ({})

    readonly property string key: JSON.stringify([entries, hue, light])
    onKeyChanged: renderTimer.restart()
    Component.onCompleted: renderTimer.restart()

    Timer {
        id: renderTimer
        interval: 250
        onTriggered: root.renderAll()
    }

    function renderAll() {
        root.entries.forEach((entry, index) => {
            if (!entry || !entry.template || !entry.output)
                return;
            const template = Paths.expandTilde(String(entry.template));
            const output = Paths.expandTilde(String(entry.output));
            Proc.runCommand("wallpaperTintRead" + index, ["cat", template], (text, exitCode) => {
                if (exitCode !== 0) {
                    root.log.warn("can't read " + template);
                    return;
                }
                root.write(output, WallpaperTint.renderTemplate(text, root.hue, root.light), String(entry.reload ?? ""), index);
            });
        });
    }

    function write(output, text, reload, index) {
        if (root.written[output] === text)
            return;
        // through a temporary file, so a program reading it never sees half
        const script = 'mkdir -p "$(dirname "$1")" && printf "%s" "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"';
        Proc.runCommand("wallpaperTintWrite" + index, ["sh", "-c", script, "sh", output, text], (out, exitCode) => {
            if (exitCode !== 0) {
                root.log.warn("can't write " + output);
                return;
            }
            const next = Object.assign({}, root.written);
            next[output] = text;
            root.written = next;
            if (reload === "gtk")
                Theme.refreshGtkTheme(true);
            else if (reload === "ghostty")
                Proc.runCommand("wallpaperTintGhostty", ["pkill", "-USR2", "-x", "ghostty"], () => {});
        });
    }
}
