pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "Widgets"

// lockScreenStyle "xmb": agartha's lock screen (agartha's spec/desktop.md, the lock screen; agartha-concept's desktop,
// 2026-12-10, "should use the xmb clock at the very least, perhaps with a cool media player UI"). the wallpaper as a
// slowly moving braille dither, faded into from the wallpaper on locking and back out of it on unlocking; the clock on
// the right and under it, while something plays, the player, without shapes of their own; on the left a column in the xmb's manner (the user and the password, the media,
// suspend, reboot, power off), walked with the arrows, the lit item glowing with its hint open, the focus gliding on
// the small spring. the password is lockAuth's own widget, so pam, fingerprints and security keys work as they do in
// the widget lock. typing from anywhere in the column goes back to the password. reboot and power off ask for a
// second enter.
FocusScope {
    id: root

    required property Item lockHost   // LockScreenContent

    // the lock is dark whatever the mode: the dither's ground is the wallpaper at a tenth
    readonly property color ink: "#e4e2e3"
    readonly property real rowHeight: 40
    readonly property real hintHeight: 16
    readonly property real fieldHeight: 44

    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property MprisPlayer meta: player ? MprisController.bestMetadataPlayer(player) : null
    readonly property bool hasTrack: (meta?.trackTitle ?? "") !== ""
    readonly property bool playing: player?.isPlaying ?? false

    readonly property var items: {
        const list = ["user"];
        if (hasTrack)
            list.push("media");
        list.push("suspend", "reboot", "poweroff");
        return list;
    }
    property int focusIndex: 0
    readonly property string focusedItem: items[Math.min(focusIndex, items.length - 1)] ?? "user"
    property string armed: ""

    onItemsChanged: {
        if (focusIndex > items.length - 1)
            moveFocus(items.length - 1);
    }

    function moveFocus(index) {
        focusIndex = Math.max(0, Math.min(items.length - 1, index));
        focusMotion.retarget(focusIndex);
        armed = "";
        if (focusedItem === "user")
            lockHost.focusPasswordField();
        else
            keyCatcher.forceActiveFocus();
    }

    function act(item) {
        switch (item) {
        case "media":
            if (player?.canTogglePlaying)
                player.togglePlaying();
            return;
        case "suspend":
            SessionService.suspend();
            return;
        case "reboot":
        case "poweroff":
            if (armed !== item) {
                armed = item;
                armTimer.restart();
                return;
            }
            armed = "";
            if (item === "reboot")
                SessionService.reboot();
            else
                SessionService.poweroff();
            return;
        }
    }

    // keys the password field leaves alone come up here: up and down walk the column from the password too
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            moveFocus(focusIndex + (event.key === Qt.Key_Up ? -1 : 1));
            event.accepted = true;
        }
    }

    Timer {
        id: armTimer
        interval: 4000
        onTriggered: root.armed = ""
    }

    SpringMotion {
        id: showMotion
        stiffness: Anims.surfaceSpring.stiffness
        damping: Anims.surfaceSpring.damping
        mass: Anims.surfaceSpring.mass
        Component.onCompleted: {
            snapTo(0);
            retarget(1);
        }
    }

    SpringMotion {
        id: focusMotion
        stiffness: Anims.smallSpring.stiffness
        damping: Anims.smallSpring.damping
        mass: Anims.smallSpring.mass
        Component.onCompleted: snapTo(0)
    }

    // the item the focus is on, and the ones beside it as it glides: 1 lit, 0 not
    function litOf(index) {
        return Math.max(0, Math.min(1, 1 - Math.abs(index - focusMotion.value)));
    }

    // ---- the ground: the wallpaper, then the wallpaper as a braille dither ----
    // the desktop's own wallpaper (not the lock's), as the desktop draws it, so the lock begins as the screen was and
    // dithers out of it, and unlocking fades back to it
    readonly property string wallpaperPath: SessionData.getMonitorWallpaperImage(lockHost.screenName) ?? ""
    readonly property bool wallpaperIsColour: wallpaperPath.startsWith("#")
    readonly property real screenScale: CompositorService.getScreenScale(Quickshell.screens.find(s => s.name === lockHost.screenName) ?? null)

    Item {
        id: wallpaper
        anchors.fill: parent
        Rectangle {
            anchors.fill: parent
            color: root.wallpaperIsColour ? root.wallpaperPath : "black"
        }
        // decoded at once, not in the background: the lock opens on it, and a frame of black between the desktop and
        // the lock is the flash the fade is there to avoid
        Image {
            id: wallImage
            anchors.fill: parent
            visible: !root.wallpaperIsColour && root.wallpaperPath !== ""
            source: visible ? "file://" + root.wallpaperPath.split("/").map(encodeURIComponent).join("/") : ""
            sourceSize: Qt.size(Math.round(root.width * root.screenScale), Math.round(root.height * root.screenScale))
            fillMode: Theme.getFillMode(SessionData.getMonitorWallpaperFillMode(root.lockHost.screenName))
            asynchronous: false
            cache: true
        }
    }

    ShaderEffect {
        id: dither
        anchors.fill: parent
        property var source: ShaderEffectSource {
            sourceItem: wallpaper
            hideSource: true
            live: true
        }
        property real widthPx: width
        property real heightPx: height
        property real t: 0
        // 0 the wallpaper as it is, 1 the dither
        property real amount: Math.max(0, Math.min(1, fadeMotion.value))
        fragmentShader: Qt.resolvedUrl("../../Shaders/qsb/braille_dither.frag.qsb")
    }

    // ambient, so on the clock and not every frame: thirty a second is smooth for a swell this slow. the wall clock's
    // seconds within the hour, as the braille screensaver counts them, so the swell carries on from it unbroken
    Timer {
        interval: 33
        repeat: true
        triggeredOnStart: true
        running: root.visible && !IdleService.monitorsOff
        onTriggered: dither.t = (Date.now() % 3600000) / 1000
    }

    // locking fades the wallpaper into the dither (about a second and a half), unlocking back out of it (quicker, as
    // someone is waiting): springs critically damped, so nothing overshoots into a flash
    property bool unlockingFade: false
    // the fade into the dither starts once the wallpaper is there to fade from
    readonly property bool groundReady: !wallImage.visible || wallImage.status === Image.Ready || wallImage.status === Image.Error
    property bool fadePending: false
    function fadeIn() {
        // from the braille screensaver the screen is already the dither: carry on from it
        if (IdleService.lockFromDither) {
            fadePending = false;
            fadeMotion.snapTo(1);
            return;
        }
        fadeMotion.snapTo(0);
        fadePending = true;
        if (groundReady) {
            fadePending = false;
            fadeMotion.retarget(1);
        }
    }
    onGroundReadyChanged: {
        if (groundReady && fadePending) {
            fadePending = false;
            fadeMotion.retarget(1);
        }
    }
    SpringMotion {
        id: fadeMotion
        stiffness: root.unlockingFade ? 36 : 7
        damping: 2 * Math.sqrt(stiffness)
        mass: 1
        Component.onCompleted: root.fadeIn()
    }

    // each lock starts from the wallpaper as the desktop showed it
    function playLock() {
        unlockTimer.stop();
        _afterFade = null;
        unlockingFade = false;
        fadeIn();
        showMotion.snapTo(0);
        showMotion.retarget(1);
        moveFocus(0);
    }

    // the unlock waits for the fade back to the wallpaper, then lets go
    property var _afterFade: null
    function playUnlock(done) {
        _afterFade = done;
        unlockingFade = true;
        IdleService.lockFromDither = false;
        fadeMotion.retarget(0);
        showMotion.retarget(0);
        unlockTimer.restart();
    }
    Timer {
        id: unlockTimer
        interval: 750
        onTriggered: {
            const done = root._afterFade;
            root._afterFade = null;
            if (done)
                done();
        }
    }

    // what lies over the dither reads on a soft dark ground
    component Legible: MultiEffect {
        shadowEnabled: true
        shadowColor: "black"
        shadowBlur: 0.8
        shadowOpacity: 0.85
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // the right side, without a shape of its own (no notch to borrow one from): the xmb's clock, the day/month before
    // the time, the weekday short and secondary, the time light; under it, while something has a track, the player.
    // both come in from the right edge
    readonly property real rightMargin: 56
    readonly property real slide: (1 - Math.max(0, Math.min(1, showMotion.value))) * 80

    Row {
        id: clockRow
        x: root.width - root.rightMargin - width + root.slide
        y: 64
        height: 52
        spacing: 14
        opacity: Math.max(0, Math.min(1, showMotion.value))
        layer.enabled: true
        layer.effect: Legible {}

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: clock.date.toLocaleDateString(I18n.locale(), "ddd").toLowerCase() + " " + clock.date.getDate() + "/" + (clock.date.getMonth() + 1)
            font.pixelSize: 13
            font.features: ({ "tnum": 1 })
            color: Qt.alpha(root.ink, 0.7)
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: clock.date.toLocaleTimeString(I18n.locale(), SettingsData.use24HourClock ? "HH:mm" : "h:mm")
            font.pixelSize: 30
            font.weight: Font.Light
            font.features: ({ "tnum": 1 })
            color: root.ink
        }
    }

    // ---- the player, while something has a track ----
    readonly property int mediaIndex: items.indexOf("media")
    readonly property real mediaLit: mediaIndex >= 0 ? litOf(mediaIndex) : 0
    property real coverT: 0

    function seedOf(text) {
        let h = 2166136261;
        for (let i = 0; i < text.length; i++)
            h = Math.imul(h ^ text.charCodeAt(i), 16777619);
        return ((h >>> 0) % 1000) / 1000;
    }

    // the cover: a braille field drawn from the title, moving while it plays (agartha-concept's brailleField)
    function brailleField(seed, cols, rows, t) {
        const bitsOf = [[0x01, 0x08], [0x02, 0x10], [0x04, 0x20], [0x40, 0x80]];
        const a = 0.22 + seed * 0.2, b = 0.3 + seed * 0.25, c = seed * 6.28;
        let out = "";
        for (let r = 0; r < rows; r++) {
            for (let k = 0; k < cols; k++) {
                let bits = 0;
                for (let dy = 0; dy < 4; dy++) {
                    for (let dx = 0; dx < 2; dx++) {
                        const x = k * 2 + dx, y = r * 4 + dy;
                        const v = Math.sin(x * a + t * 0.9 + c) + Math.sin(y * b - t * 0.6 + c * 2) + Math.sin((x + y) * 0.15 + t * 0.4);
                        if (v > 0.35)
                            bits |= bitsOf[dy][dx];
                    }
                }
                out += String.fromCharCode(0x2800 + bits);
            }
            if (r < rows - 1)
                out += "\n";
        }
        return out;
    }

    Timer {
        interval: 125
        repeat: true
        running: root.visible && root.hasTrack && root.playing && !IdleService.monitorsOff
        onTriggered: root.coverT += 0.12
    }

    Item {
        id: playerBox
        visible: root.hasTrack
        width: 380
        height: playerColumn.implicitHeight
        x: root.width - root.rightMargin - width + root.slide * 1.3
        y: 140
        opacity: Math.max(0, Math.min(1, showMotion.value * 1.15 - 0.15))
        layer.enabled: true
        layer.effect: Legible {}

        Column {
            id: playerColumn
            width: parent.width
            spacing: 14

            Text {
                width: parent.width
                height: 75
                clip: true
                horizontalAlignment: Text.AlignRight
                text: root.brailleField(root.seedOf(root.meta?.trackTitle ?? ""), 30, 5, root.coverT)
                font.pixelSize: 15
                lineHeight: 15
                lineHeightMode: Text.FixedHeight
                color: Qt.alpha(root.ink, root.playing ? 0.55 + 0.35 * root.mediaLit : 0.35)
            }

            Row {
                width: parent.width
                spacing: 16
                layoutDirection: Qt.RightToLeft

                // the album art, large: the player's picture
                Rectangle {
                    width: 128
                    height: 128
                    radius: Theme.windowRadius
                    color: "#222222"
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: root.meta?.trackArtUrl ?? ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(256, 256)
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 128 - 16
                    spacing: 2
                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignRight
                        text: root.meta?.trackTitle ?? ""
                        font.pixelSize: 17
                        elide: Text.ElideRight
                        color: root.ink
                    }
                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignRight
                        text: root.meta?.trackArtist ?? ""
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        color: Qt.alpha(root.ink, 0.6)
                    }
                    Item {
                        width: 1
                        height: 8
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: -6
                        spacing: 6
                        Repeater {
                            model: [
                                { icon: "skip_previous", act: "previous" },
                                { icon: root.playing ? "pause" : "play_arrow", act: "toggle" },
                                { icon: "skip_next", act: "next" }
                            ]
                            Rectangle {
                                id: transportButton
                                required property var modelData
                                width: 30
                                height: 30
                                radius: 15
                                color: transportArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                                DIcon {
                                    anchors.centerIn: parent
                                    name: transportButton.modelData.icon
                                    size: 16
                                    color: root.ink
                                }
                                MouseArea {
                                    id: transportArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.transport(transportButton.modelData.act)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    function transport(act) {
        const p = player;
        if (!p)
            return;
        if (act === "previous" && p.canGoPrevious)
            p.previous();
        else if (act === "next" && p.canGoNext)
            p.next();
        else if (act === "toggle" && p.canTogglePlaying)
            p.togglePlaying();
    }

    // ---- the column ----
    function iconOf(item) {
        switch (item) {
        case "user":
            return "person";
        case "suspend":
            return "bedtime";
        case "reboot":
            return "restart_alt";
        case "poweroff":
            return "power_settings_new";
        }
        return "music_note";
    }

    function labelOf(item) {
        switch (item) {
        case "user":
            return UserInfoService.fullName || UserInfoService.username;
        case "media":
            return root.meta?.trackTitle || I18n.tr("Media");
        case "suspend":
            return I18n.tr("Suspend", "verb, power menu action");
        case "reboot":
            return I18n.tr("Reboot", "verb, power menu action");
        case "poweroff":
            return I18n.tr("Power off");
        }
        return "";
    }

    // the hint under the lit item: the keys it takes, in glyphs, or the second enter's ask
    function hintOf(item) {
        if (armed === item)
            return I18n.tr("Confirm") + "  ⏎";
        switch (item) {
        case "media":
            return "←  →    ⏎";
        case "suspend":
        case "reboot":
        case "poweroff":
            return "⏎";
        }
        return "";
    }

    // the user's row opens to hold the field and what hangs under it (caps lock, a wrong password)
    function extraOf(item) {
        if (item !== "user")
            return root.hintHeight;
        return Math.max(root.fieldHeight, auth.y + auth.implicitHeight + auth.bottomOverflow + 6 - root.rowHeight);
    }

    Item {
        id: column
        x: 160
        y: Math.round(root.height * 0.4) + (1 - showMotion.value) * 16
        width: 360
        height: 400
        opacity: Math.max(0, Math.min(1, showMotion.value))

        // the dots behind are busy: a soft dark ground for the column's words
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowBlur: 0.8
            shadowOpacity: 0.85
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
        }

        Repeater {
            model: root.items

            Item {
                id: entry
                required property string modelData
                required property int index
                readonly property real lit: root.litOf(index)
                width: column.width
                height: root.rowHeight + root.extraOf(modelData) * lit
                y: {
                    let y = 0;
                    for (let i = 0; i < index; i++)
                        y += root.rowHeight + root.extraOf(root.items[i]) * root.litOf(i);
                    return y;
                }
                opacity: 0.5 + 0.5 * lit

                Item {
                    width: 26
                    height: 22
                    DIcon {
                        anchors.centerIn: parent
                        visible: entry.modelData !== "media"
                        name: root.iconOf(entry.modelData)
                        size: 18
                        color: root.ink
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        visible: entry.modelData === "media"
                        width: 18
                        height: 18
                        radius: 4
                        color: "#222222"
                        clip: true
                        Image {
                            anchors.fill: parent
                            source: entry.modelData === "media" ? (root.meta?.trackArtUrl ?? "") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(36, 36)
                        }
                    }
                }

                StyledText {
                    id: label
                    x: 40
                    width: parent.width - 40
                    height: 22
                    verticalAlignment: Text.AlignVCenter
                    text: root.labelOf(entry.modelData)
                    elide: Text.ElideRight
                    font.pixelSize: 17
                    color: root.ink
                    layer.enabled: entry.lit > 0.01
                    layer.effect: MultiEffect {
                        shadowEnabled: true
                        shadowColor: "white"
                        shadowBlur: 0.5
                        shadowOpacity: 0.55 * entry.lit
                        shadowHorizontalOffset: 0
                        shadowVerticalOffset: 0
                    }
                }

                StyledText {
                    x: 40
                    y: 22
                    visible: entry.modelData !== "user"
                    height: root.hintHeight
                    verticalAlignment: Text.AlignVCenter
                    text: root.hintOf(entry.modelData)
                    font.pixelSize: 11
                    color: Qt.alpha(root.ink, 0.6)
                    opacity: Math.max(0, Math.min(1, entry.lit * 2 - 1))
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: entry.modelData !== "user" || entry.lit < 0.5
                    onClicked: {
                        if (root.focusIndex === entry.index && entry.modelData !== "user")
                            root.act(entry.modelData);
                        else
                            root.moveFocus(entry.index);
                    }
                }
            }
        }

        // the password: lockAuth's own widget, under the user's name while the user is lit
        LockAuthWidget {
            id: auth
            x: 40
            y: 28
            width: 240
            lockHost: root.lockHost
            instanceData: ({
                    "config": {
                        "style": "glass",
                        "profileVisibility": "never",
                        "passwordVisibility": "always"
                    }
                })
            readonly property real lit: root.litOf(0)
            opacity: Math.max(0, Math.min(1, lit * 2 - 1))
            // by the focus's target, not its glide: typing elsewhere moves the focus here and the key follows at once
            enabled: root.focusIndex === 0
        }
    }

    // the column off the password takes the keys itself
    Item {
        id: keyCatcher
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Up:
            case Qt.Key_Down:
                root.moveFocus(root.focusIndex + (event.key === Qt.Key_Up ? -1 : 1));
                event.accepted = true;
                return;
            case Qt.Key_Escape:
                root.moveFocus(0);
                event.accepted = true;
                return;
            case Qt.Key_Left:
            case Qt.Key_Right:
                if (root.focusedItem === "media")
                    root.transport(event.key === Qt.Key_Left ? "previous" : "next");
                event.accepted = true;
                return;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
                root.act(root.focusedItem);
                event.accepted = true;
                return;
            }
            // anything typed goes back to the password, the key with it
            if (event.text.length > 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && event.text.charCodeAt(0) >= 32) {
                root.moveFocus(0);
                root.lockHost.passwordEdited(root.lockHost.passwordBuffer + event.text);
                event.accepted = true;
            }
        }
    }
}
