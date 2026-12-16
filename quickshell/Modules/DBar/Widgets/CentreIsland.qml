pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.DCommon.Widgets

// agartha's island on a screen without a notch (agartha-concept, concepts/desktop: "on a display without a notch the
// island is the shell's: it grows from nothing at the bar's centre to the same shapes, and is gone at rest"). it sits in
// the bar's centre and takes what the notch would: a level while it changes (volume, the microphone, brightness), and
// music: playing, it stays as a live activity (the art left, a waveform right); a track starting, changing, played or
// paused brings out its row for a moment (the title, the artist, the transport), as the pointer on it does. without a
// notch the bar's centre is free, so the row sits in the bar and nothing grows down. the island's own material is the
// notch's, dark in light mode too: a black shape where there is no hardware would draw a notch that isn't there, so it
// is dark glass over the bar's blur, hanging from the screen's top edge with the window radius below.
//
// while a bar has one, the island on the right leaves levels and the media pulse to it (IslandSystemSource) and keeps
// its face, notifications and the rest.
Item {
    id: root

    property var parentScreen: null
    property real barThickness: 24
    property real widgetThickness: 24
    property string section: "center"

    // the concept's shapes ([width], the strip's height): a level 220, music playing 84, its row 380
    readonly property int levelWidth: 220
    readonly property int mediaCompactWidth: 84
    readonly property int mediaWidth: 380
    readonly property int levelMs: 1500
    readonly property int peekMs: 3000
    readonly property int hoverLeaveMs: 500
    readonly property color ink: "#e4e2e3"

    // ---- what it shows ----
    property string levelKind: ""
    property bool mediaPeek: false
    property bool hovered: false
    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property MprisPlayer meta: player ? MprisController.bestMetadataPlayer(player) : null
    readonly property bool hasTrack: !!player && !!(meta?.trackTitle) && player.playbackState !== MprisPlaybackState.Stopped && !MprisController.isFirefoxYoutubeHoverPreview(player)
    readonly property bool playing: hasTrack && (player?.isPlaying ?? false)
    readonly property string activity: levelKind !== "" ? "level" : hasTrack && (mediaPeek || hovered) ? "media" : playing ? "media-compact" : ""
    // the face keeps what it showed while it folds away
    property string shown: ""
    onActivityChanged: if (activity !== "")
        shown = activity
    // the spring follows the shape itself: read in onActivityChanged, the width was still the last activity's
    onTargetWidthChanged: widthMotion.retarget(targetWidth)
    readonly property real targetWidth: activity === "level" ? levelWidth : activity === "media" ? mediaWidth : activity === "media-compact" ? mediaCompactWidth : 0
    readonly property real islandWidth: Math.max(0, widthMotion.value)
    // how far it is into the shape it shows (or folds away from), for the face to come in and go on
    readonly property real shownWidth: shown === "level" ? levelWidth : shown === "media" ? mediaWidth : shown === "media-compact" ? mediaCompactWidth : 0
    readonly property real grown: shownWidth > 0 ? Math.max(0, Math.min(1, islandWidth / shownWidth)) : 0
    // it springs its own width: the bar's slot only comes and goes
    readonly property bool primarySizeAnimated: true
    readonly property bool primarySizeMoving: widthMotion.running

    width: islandWidth
    implicitWidth: islandWidth
    implicitHeight: widgetThickness
    height: widgetThickness
    visible: islandWidth > 0.5

    SpringMotion {
        id: widthMotion
        stiffness: Anims.surfaceSpring.stiffness
        damping: Anims.surfaceSpring.damping
        mass: Anims.surfaceSpring.mass
        positionEpsilon: 0.1
        velocityEpsilon: 0.1
        Component.onCompleted: snapTo(0)
    }

    // ---- levels ----
    // the level the face shows: the last one, kept while it folds away
    property string faceKind: ""
    readonly property var audio: faceKind === "mic" ? AudioService.source?.audio : AudioService.sink?.audio
    readonly property string brightnessDeviceId: BrightnessService.screenLeadDevice(parentScreen)
    readonly property var brightnessDevice: BrightnessService.getCurrentDeviceInfoByName(brightnessDeviceId)
    readonly property bool muted: faceKind !== "brightness" && !!audio && (audio.muted ?? false)
    readonly property real levelValue: {
        switch (faceKind) {
        case "volume":
            return AudioService.sinkVolumePercent;
        case "mic":
            return AudioService.sourceVolumePercent;
        case "brightness":
            BrightnessService.brightnessVersion;
            return BrightnessService.getDeviceBrightness(brightnessDeviceId);
        }
        return 0;
    }
    readonly property real levelMaximum: faceKind === "volume" ? AudioService.sinkMaxVolume : faceKind === "brightness" ? BrightnessService.brightnessMaximum(brightnessDevice) : 100
    readonly property real levelRatio: muted ? 0 : levelMaximum > 0 ? Math.max(0, Math.min(1, levelValue / levelMaximum)) : 0
    readonly property string levelIcon: {
        switch (faceKind) {
        case "volume":
            return AudioService.sinkVolumeIconName;
        case "mic":
            return muted ? "mic_off" : "mic";
        case "brightness":
            return BrightnessService.brightnessIconName(brightnessDevice, levelValue);
        }
        return "";
    }
    readonly property string levelText: muted ? I18n.tr("Muted", "island system face: muted value label") : Math.round(levelValue) + (faceKind === "brightness" ? BrightnessService.brightnessUnit(brightnessDevice) : "%")
    onLevelRatioChanged: if (levelKind !== "")
        levelMotion.retarget(levelRatio)

    // a fresh level grows from where it was last shown; one already showing carries on from where its spring is. the
    // signal comes after the change, so where it was is what the island last saw of it
    property var lastRatios: ({})
    function showLevel(kind) {
        if (SessionData.suppressOSD)
            return;
        const fresh = levelKind !== kind;
        levelKind = kind;
        faceKind = kind;
        if (fresh)
            levelMotion.snapTo(lastRatios[kind] ?? levelRatio);
        levelMotion.retarget(levelRatio);
        lastRatios[kind] = levelRatio;
        levelTimer.restart();
    }

    SpringMotion {
        id: levelMotion
        stiffness: Anims.surfaceSpring.stiffness
        damping: Anims.surfaceSpring.damping
        mass: Anims.surfaceSpring.mass
        positionEpsilon: 0.001
        velocityEpsilon: 0.001
    }

    Timer {
        id: levelTimer
        interval: root.levelMs
        onTriggered: {
            root.lastRatios[root.levelKind] = root.levelRatio;
            root.levelKind = "";
        }
    }

    Connections {
        target: AudioService.sink?.audio ?? null

        function onVolumeChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.showLevel("volume");
        }

        function onMutedChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.showLevel("volume");
        }
    }

    Connections {
        target: AudioService

        function onMicVolumeChanged() {
            if (SettingsData.osdMicVolumeEnabled)
                root.showLevel("mic");
        }
    }

    Connections {
        target: AudioService.source?.audio ?? null

        function onMutedChanged() {
            if (SettingsData.osdMicMuteEnabled)
                root.showLevel("mic");
        }
    }

    Connections {
        target: BrightnessService

        function onBrightnessChanged(showOsd) {
            if (showOsd && SettingsData.osdBrightnessEnabled && BrightnessService.screenTargetsLastDevice(root.parentScreen))
                root.showLevel("brightness");
        }
    }

    // ---- music ----
    // a track starting, changing, played or paused: the row, for a moment. a player that comes with its track already
    // loaded sends no change, so music appearing is a start too
    property string trackShown: ""
    onHasTrackChanged: {
        if (!hasTrack)
            return;
        // what an earlier player last showed doesn't count: music appearing is new, whatever its track
        trackShown = "";
        trackWatch.update();
    }
    function peek() {
        mediaPeek = true;
        peekTimer.restart();
    }

    Timer {
        id: peekTimer
        interval: root.peekMs
        onTriggered: root.mediaPeek = false
    }

    Connections {
        id: trackWatch
        target: root.player

        function update() {
            if (!root.hasTrack)
                return;
            const key = [MprisController.displayTrackTitle(root.meta), root.meta?.trackArtist ?? "", root.player.isPlaying].join("\n");
            if (key === root.trackShown)
                return;
            root.trackShown = key;
            root.peek();
        }

        // the title and artist themselves: on metadataChanged they were still the last track's
        function onTrackTitleChanged() {
            update();
        }

        function onTrackArtistChanged() {
            update();
        }

        function onIsPlayingChanged() {
            update();
        }
    }

    Timer {
        id: hoverLeaveTimer
        interval: root.hoverLeaveMs
        onTriggered: root.hovered = false
    }

    // ---- the island ----
    // it hangs from the screen's top edge through the bar's whole height, wherever the bar puts the widget's slot. an
    // empty centre lays out at no height, so where the slot is is read again each time the island comes out
    property real topOffset: 0
    function placeTop() {
        topOffset = root.mapToItem(null, 0, 0).y;
    }
    Component.onCompleted: Qt.callLater(placeTop)
    onYChanged: Qt.callLater(placeTop)
    onHeightChanged: Qt.callLater(placeTop)
    onVisibleChanged: Qt.callLater(placeTop)
    onShownWidthChanged: Qt.callLater(placeTop)

    Item {
        id: island
        x: 0
        y: -root.topOffset
        width: root.islandWidth
        height: root.barThickness
        readonly property real radius: Math.min(Theme.windowRadius, height / 2, width / 2)

        // the notch's glass: dark over the bar's blur, a little light from above, a hairline below and at the sides
        Rectangle {
            id: body
            anchors.fill: parent
            anchors.topMargin: -island.radius
            radius: island.radius
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.rgba(0.2, 0.2, 0.22, 0.74)
                }
                GradientStop {
                    position: 0.6
                    color: Qt.rgba(0.11, 0.11, 0.125, 0.72)
                }
            }
            border.width: 0.5
            border.color: Qt.rgba(1, 1, 1, 0.14)
        }

        // clips the face to the island while it grows
        Item {
            anchors.fill: parent
            clip: true

            // the level: its glyph, the fill on its own spring, the figure
            Row {
                id: levelFace
                anchors.centerIn: parent
                width: root.levelWidth - 28
                height: parent.height
                spacing: 8
                visible: root.shown === "level"
                opacity: Math.max(0, (root.grown - 0.45) / 0.55)

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.levelIcon
                    size: 14
                    color: root.ink
                }

                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: levelFace.width - 14 - figure.width - 2 * levelFace.spacing
                    height: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.18)

                    Rectangle {
                        width: track.width * Math.max(0, Math.min(1, levelMotion.value))
                        height: parent.height
                        radius: parent.radius
                        color: root.ink
                    }
                }

                Text {
                    id: figure
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    horizontalAlignment: Text.AlignRight
                    text: root.levelText
                    color: root.ink
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    font.features: {
                        "tnum": 1
                    }
                }
            }

            // music: the art left, the row (opened), the waveform right
            Item {
                id: mediaFace
                anchors.fill: parent
                visible: root.shown === "media" || root.shown === "media-compact"
                opacity: Math.max(0, Math.min(1, (root.islandWidth - 16) / (root.mediaCompactWidth - 16)))

                Rectangle {
                    id: art
                    x: 9
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 20
                    radius: 5
                    color: "#222222"
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: root.meta?.trackArtUrl ?? ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 64
                        sourceSize.height: 64
                        asynchronous: true
                        visible: status === Image.Ready
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: "transparent"
                        border.width: 0.5
                        border.color: Qt.rgba(1, 1, 1, 0.12)
                    }
                }

                Row {
                    id: row
                    anchors.left: art.right
                    anchors.leftMargin: 9
                    anchors.right: wave.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    visible: root.shown === "media"
                    opacity: Math.max(0, (root.islandWidth - root.mediaCompactWidth) / (root.mediaWidth - root.mediaCompactWidth) * 1.6 - 0.6)

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: row.width - transport.width - row.spacing
                        elide: Text.ElideRight
                        textFormat: Text.StyledText
                        text: {
                            const title = MprisController.displayTrackTitle(root.meta) || "";
                            const artist = root.meta?.trackArtist || "";
                            const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
                            return artist ? esc(title) + "<font color=\"#99e4e2e3\"> · " + esc(artist) + "</font>" : esc(title);
                        }
                        color: root.ink
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    Row {
                        id: transport
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Repeater {
                            model: [
                                {
                                    "icon": "skip_previous",
                                    "act": "previous"
                                },
                                {
                                    "icon": root.playing ? "pause" : "play_arrow",
                                    "act": "toggle"
                                },
                                {
                                    "icon": "skip_next",
                                    "act": "next"
                                }
                            ]

                            delegate: Rectangle {
                                id: button
                                required property var modelData
                                width: 22
                                height: 22
                                radius: 5
                                color: buttonArea.containsMouse ? Qt.rgba(1, 1, 1, 0.15) : "transparent"

                                DIcon {
                                    anchors.centerIn: parent
                                    name: button.modelData.icon
                                    size: 14
                                    color: root.ink
                                }

                                MouseArea {
                                    id: buttonArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: hoverLeaveTimer.stop()
                                    onClicked: {
                                        const p = root.player;
                                        if (!p)
                                            return;
                                        if (button.modelData.act === "previous" && p.canGoPrevious)
                                            p.previous();
                                        else if (button.modelData.act === "next" && p.canGoNext)
                                            p.next();
                                        else if (button.modelData.act === "toggle" && p.canTogglePlaying)
                                            p.togglePlaying();
                                    }
                                }
                            }
                        }
                    }
                }

                // a stand-in for the output's level: five bars on their own springs, new heights a few times a second while
                // the music plays, down to dots when it stops
                Row {
                    id: wave
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 16
                    spacing: 2.5

                    Repeater {
                        id: bars
                        model: 5

                        delegate: Rectangle {
                            id: bar
                            required property int index
                            property real level: 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: 3 + 12 * Math.max(0, Math.min(1, barMotion.value))
                            radius: 1.5
                            color: root.ink
                            onLevelChanged: barMotion.retarget(level)

                            SpringMotion {
                                id: barMotion
                                stiffness: Anims.surfaceSpring.stiffness
                                damping: Anims.surfaceSpring.damping
                                mass: Anims.surfaceSpring.mass
                                positionEpsilon: 0.002
                                velocityEpsilon: 0.002
                            }
                        }
                    }
                }

                Timer {
                    interval: 170
                    repeat: true
                    running: mediaFace.visible && root.islandWidth > 1
                    onTriggered: {
                        for (let i = 0; i < bars.count; i++) {
                            const edge = i === 0 || i === bars.count - 1 ? 0.6 : 1;
                            bars.itemAt(i).level = root.playing ? (0.3 + 0.7 * Math.random()) * edge : 0;
                        }
                    }
                }
            }
        }

        // the pointer on the island brings the row out; a click on music playing plays or pauses it
        MouseArea {
            anchors.fill: parent
            z: -1
            hoverEnabled: true
            enabled: root.hasTrack
            onEntered: {
                hoverLeaveTimer.stop();
                root.hovered = true;
            }
            onExited: hoverLeaveTimer.restart()
            onClicked: {
                if (root.activity === "media-compact" && root.player?.canTogglePlaying) {
                    root.player.togglePlaying();
                    root.mediaPeek = false;
                }
            }
        }
    }
}
