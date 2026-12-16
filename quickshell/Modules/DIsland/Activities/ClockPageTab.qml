pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.DDash
import qs.DCommon.Widgets

// islandClockPage "month": the clock's page as agartha redesigned the dash (agartha's spec/visual.md, the clock's page;
// the owner, 2026-12-10, of the dash: "we should redesign or remove this window"). the month, small and light, monday
// first, over the notifications, at the control centre's width, as a mac's notification centre opens from its clock.
// the bell keeps its own page for the notifications alone.
Item {
    id: root

    property bool live: false
    property var transientSurfaceTracker: null

    readonly property color ink: Theme.surfaceText
    readonly property var locale: I18n.locale()

    // the month shown: the first of it. back to this month each time the page opens
    property date month: firstOf(new Date())
    property date today: new Date()

    function firstOf(d) {
        return new Date(d.getFullYear(), d.getMonth(), 1);
    }
    function stepMonth(by) {
        root.month = new Date(root.month.getFullYear(), root.month.getMonth() + by, 1);
    }
    onLiveChanged: {
        if (!live)
            return;
        root.today = new Date();
        root.month = firstOf(root.today);
    }

    // monday first: the days before the 1st from the month before, then whole weeks
    readonly property int lead: (new Date(month.getFullYear(), month.getMonth(), 1).getDay() + 6) % 7
    readonly property int daysIn: new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
    readonly property int weeks: Math.ceil((lead + daysIn) / 7)

    // what DashTabFace and its keys ask of a tab, passed to the notifications
    readonly property Item focusTarget: notes.focusTarget
    readonly property bool blocksTabNavigation: notes.blocksTabNavigation
    function handleKeyEvent(event) {
        return notes.handleKeyEvent(event);
    }

    implicitHeight: monthColumn.implicitHeight + rule.anchors.topMargin + 1 + notes.anchors.topMargin + notes.implicitHeight

    Column {
        id: monthColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingM
        anchors.top: parent.top
        anchors.topMargin: Theme.spacingS
        spacing: 6

        Item {
            width: parent.width
            height: 22

            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: 2
                spacing: 5
                StyledText {
                    text: root.locale.standaloneMonthName(root.month.getMonth(), Locale.LongFormat).toLowerCase()
                    font.pixelSize: 15
                    color: root.ink
                }
                StyledText {
                    text: root.month.getFullYear()
                    font.pixelSize: 15
                    color: Qt.alpha(root.ink, 0.5)
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [-1, 1]
                    Rectangle {
                        id: chev
                        required property int modelData
                        width: 22
                        height: 22
                        radius: 6
                        color: chevArea.containsMouse ? Qt.alpha(root.ink, 0.1) : "transparent"
                        DIcon {
                            anchors.centerIn: parent
                            name: chev.modelData < 0 ? "chevron_left" : "chevron_right"
                            size: 14
                            color: root.ink
                        }
                        MouseArea {
                            id: chevArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.stepMonth(chev.modelData)
                        }
                    }
                }
            }
        }

        Grid {
            id: daysGrid
            width: parent.width
            columns: 7
            readonly property real cell: width / 7

            // the weekdays' initials, monday first
            Repeater {
                model: 7
                StyledText {
                    required property int index
                    width: daysGrid.cell
                    height: 16
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.locale.standaloneDayName((index + 1) % 7, Locale.NarrowFormat).toLowerCase()
                    font.pixelSize: 11
                    color: Qt.alpha(root.ink, 0.45)
                }
            }

            Repeater {
                model: root.weeks * 7
                Item {
                    id: day
                    required property int index
                    readonly property date date: new Date(root.month.getFullYear(), root.month.getMonth(), 1 - root.lead + index)
                    readonly property bool inMonth: date.getMonth() === root.month.getMonth()
                    readonly property bool isToday: date.toDateString() === root.today.toDateString()
                    width: daysGrid.cell
                    height: 28

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        anchors.leftMargin: 5
                        anchors.rightMargin: 5
                        radius: 6
                        visible: day.isToday
                        color: Theme.primary
                    }
                    StyledText {
                        anchors.centerIn: parent
                        text: day.date.getDate()
                        font.pixelSize: 13
                        font.features: ({ "tnum": 1 })
                        color: day.isToday ? Theme.primaryText : Qt.alpha(root.ink, day.inMonth ? 1 : 0.3)
                    }
                }
            }
        }
    }

    // a hairline between the month and the notifications
    Rectangle {
        id: rule
        anchors.top: monthColumn.bottom
        anchors.topMargin: Theme.spacingS
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        height: 0.5
        color: Qt.alpha(root.ink, 0.1)
    }

    NotificationsTab {
        id: notes
        anchors.top: rule.bottom
        anchors.topMargin: Theme.spacingS
        anchors.left: parent.left
        anchors.right: parent.right
        height: implicitHeight
        live: root.live
        transientSurfaceTracker: root.transientSurfaceTracker
        fitList: true
    }

    // the day turns over while the page is open
    Timer {
        interval: 60000
        repeat: true
        running: root.live
        onTriggered: root.today = new Date()
    }
}
