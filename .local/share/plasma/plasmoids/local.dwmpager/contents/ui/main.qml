import QtQuick
import QtQuick.Layouts
import QtQml
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.dbus as DBus
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property int currentIndex: desktops.desktopIds.indexOf(desktops.currentDesktop)
    // Desktop id -> true, for desktops with at least one window
    property var occupied: ({})
    // Desktop id -> apps on it, most recently used first: { key, icon, count, last, titles }
    property var apps: ({})

    // Glow runs from the theme's accent to a neighbouring hue (blue -> purple by default)
    readonly property color glowStart: Kirigami.Theme.highlightColor
    readonly property color glowEnd: Qt.hsva((Math.max(0, glowStart.hsvHue) + 0.22) % 1, glowStart.hsvSaturation * 0.85, glowStart.hsvValue, 1)

    preferredRepresentation: fullRepresentation

    function switchTo(index) {
        if (index < 0 || index >= desktops.numberOfDesktops) {
            return;
        }
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin",
            path: "/KWin",
            iface: "org.kde.KWin",
            member: "setCurrentDesktop",
            arguments: [new DBus.int32(index + 1)]
        });
    }

    function updateOccupied() {
        const result = {};
        const byDesktop = {};
        for (let i = 0; i < windows.count; ++i) {
            const w = windows.objectAt(i);
            // Windows pinned to every desktop would mark them all, so skip them
            if (!w || !w.isWindow || w.onAll || w.skipPager) {
                continue;
            }
            for (const id of (w.desktopIds || [])) {
                result[id] = true;
                const list = byDesktop[id] || (byDesktop[id] = []);
                const key = w.appId || w.title;
                let app = list.find(a => a.key === key);
                if (!app) {
                    app = { key: key, icon: w.icon, count: 0, last: 0, titles: [] };
                    list.push(app);
                }
                app.count += 1;
                app.last = Math.max(app.last, w.lastUsed);
                app.titles.push(w.title);
            }
        }
        for (const id in byDesktop) {
            byDesktop[id].sort((a, b) => b.last - a.last);
        }
        occupied = result;
        apps = byDesktop;
    }

    TaskManager.VirtualDesktopInfo { id: desktops }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    Instantiator {
        id: windows
        model: tasks
        delegate: QtObject {
            readonly property bool isWindow: model.IsWindow === true
            readonly property bool onAll: model.IsOnAllVirtualDesktops === true
            readonly property bool skipPager: model.SkipPager === true
            readonly property var desktopIds: model.VirtualDesktops
            readonly property string appId: model.AppId || ""
            readonly property string title: model.display || ""
            readonly property var icon: model.decoration
            readonly property double lastUsed: model.LastActivated ? new Date(model.LastActivated).getTime() || 0 : 0
            onAppIdChanged: refresh.restart()
            onTitleChanged: refresh.restart()
            onIconChanged: refresh.restart()
            onLastUsedChanged: refresh.restart()
            onIsWindowChanged: refresh.restart()
            onOnAllChanged: refresh.restart()
            onSkipPagerChanged: refresh.restart()
            onDesktopIdsChanged: refresh.restart()
        }
        onObjectAdded: refresh.restart()
        onObjectRemoved: refresh.restart()
    }

    // Coalesces bursts of window changes into one update
    Timer {
        id: refresh
        interval: 20
        onTriggered: root.updateOccupied()
    }

    fullRepresentation: MouseArea {
        id: view

        property int wheelDelta: 0

        implicitWidth: grid.implicitWidth
        implicitHeight: grid.implicitHeight
        Layout.minimumWidth: root.vertical ? 0 : grid.implicitWidth
        Layout.preferredWidth: grid.implicitWidth
        Layout.maximumWidth: root.vertical ? Infinity : grid.implicitWidth
        Layout.minimumHeight: root.vertical ? grid.implicitHeight : 0
        Layout.preferredHeight: grid.implicitHeight
        Layout.maximumHeight: root.vertical ? grid.implicitHeight : Infinity

        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            wheelDelta += wheel.angleDelta.y || wheel.angleDelta.x;
            const steps = Math.trunc(wheelDelta / 120);
            if (steps !== 0) {
                wheelDelta -= steps * 120;
                root.switchTo(Math.max(0, Math.min(desktops.numberOfDesktops - 1, root.currentIndex - steps)));
            }
        }

        Grid {
            id: grid
            anchors.centerIn: parent
            flow: root.vertical ? Grid.TopToBottom : Grid.LeftToRight
            columns: root.vertical ? 1 : -1
            rows: root.vertical ? -1 : 1

            Repeater {
                model: desktops.desktopIds

                Item {
                    id: cell

                    required property int index
                    required property var modelData
                    readonly property bool isCurrent: index === root.currentIndex
                    readonly property bool isOccupied: root.occupied[modelData] === true
                    // 0: dots, 1: soft numbers, 2: underlined numbers, 3: app icons
                    readonly property int look: Plasmoid.configuration.look
                    readonly property int dot: 8
                    readonly property var deskApps: root.apps[modelData] || []
                    // Same icons whether current or not, so switching doesn't collapse them
                    readonly property var shownApps: look === 3 ? deskApps.slice(0, 3) : []
                    readonly property int hiddenApps: deskApps.length - shownApps.length
                    readonly property int iconsLength: (root.vertical ? icons.implicitHeight : icons.implicitWidth) + 14
                    readonly property int span: look === 3 ? (shownApps.length > 0 ? iconsLength : isCurrent ? 30 : 14)
                                              : look === 0 ? (isCurrent ? dot * 3 : dot) + 8
                                                           : Math.round(Kirigami.Units.gridUnit * 1.5)

                    visible: isCurrent || isOccupied || !Plasmoid.configuration.hideEmpty
                    width: root.vertical ? view.width : span
                    height: root.vertical ? span : view.height

                    Behavior on width { enabled: !root.vertical; NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic } }
                    Behavior on height { enabled: root.vertical; NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic } }

                    // Dots: the current desktop stretches into a pill
                    Rectangle {
                        visible: cell.look === 0
                        anchors.centerIn: parent
                        width: root.vertical ? cell.dot : cell.width - 8
                        height: root.vertical ? cell.height - 8 : cell.dot
                        radius: cell.dot / 2
                        color: cell.isCurrent ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                        opacity: cell.isCurrent ? 1 : mouse.containsMouse ? 0.9 : cell.isOccupied ? 0.65 : 0.2
                    }

                    // Soft numbers: rounded, tinted background
                    Rectangle {
                        visible: cell.look === 1 && (cell.isCurrent || mouse.containsMouse)
                        anchors.centerIn: parent
                        width: Math.min(cell.width, cell.height) - 2
                        height: width
                        radius: Kirigami.Units.cornerRadius
                        color: cell.isCurrent ? Qt.alpha(Kirigami.Theme.highlightColor, 0.35)
                                              : Qt.alpha(Kirigami.Theme.textColor, 0.1)
                    }

                    Text {
                        visible: cell.look === 1 || cell.look === 2
                        anchors.centerIn: parent
                        text: cell.index + 1
                        font.family: Kirigami.Theme.defaultFont.family
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize
                        color: Kirigami.Theme.textColor
                        opacity: cell.isCurrent || mouse.containsMouse ? 1 : cell.isOccupied ? 0.75 : 0.3

                        // Underline: accent for current, faint for occupied
                        Rectangle {
                            visible: cell.look === 2 && (cell.isCurrent || cell.isOccupied)
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.bottom
                            anchors.topMargin: 2
                            width: cell.isCurrent ? 16 : 6
                            height: 3
                            radius: 1.5
                            color: cell.isCurrent ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                        }
                    }

                    // App icons: glowing pill behind the current desktop
                    Rectangle {
                        visible: cell.look === 3 && cell.shownApps.length > 0 && opacity > 0
                        opacity: cell.isCurrent || mouse.containsMouse ? 1 : 0
                        anchors.centerIn: parent
                        width: root.vertical ? Math.min(cell.width, 34) : cell.width - 2
                        height: root.vertical ? cell.height - 2 : Math.min(cell.height, 34)
                        radius: 8
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                        gradient: cell.isCurrent ? ring : null
                        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }

                        Gradient {
                            id: ring
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: root.glowStart }
                            GradientStop { position: 1; color: root.glowEnd }
                        }

                        // Dark, softly tinted inside, leaving the gradient as a thin ring
                        Rectangle {
                            visible: cell.isCurrent
                            anchors.fill: parent
                            anchors.margins: 1.5
                            radius: parent.radius - 1.5
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(root.glowStart, 0.35)) }
                                GradientStop { position: 1; color: Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(root.glowEnd, 0.35)) }
                            }
                        }
                    }

                    // App icons: dot for an empty desktop, stretched into a pill when current
                    Rectangle {
                        visible: cell.look === 3 && cell.shownApps.length === 0
                        anchors.centerIn: parent
                        width: cell.isCurrent && !root.vertical ? cell.width - 8 : cell.isCurrent ? 8 : 6
                        height: cell.isCurrent && root.vertical ? cell.height - 8 : cell.isCurrent ? 8 : 6
                        radius: Math.min(width, height) / 2
                        color: Kirigami.Theme.textColor
                        gradient: cell.isCurrent ? pill : null
                        opacity: cell.isCurrent || mouse.containsMouse ? 1 : 0.35

                        Gradient {
                            id: pill
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: root.glowStart }
                            GradientStop { position: 1; color: root.glowEnd }
                        }
                    }

                    Grid {
                        id: icons
                        visible: cell.look === 3
                        anchors.centerIn: parent
                        flow: root.vertical ? Grid.TopToBottom : Grid.LeftToRight
                        columns: root.vertical ? 1 : -1
                        rows: root.vertical ? -1 : 1
                        spacing: 6
                        horizontalItemAlignment: Grid.AlignHCenter
                        verticalItemAlignment: Grid.AlignVCenter
                        opacity: cell.isCurrent || mouse.containsMouse ? 1 : 0.85
                        scale: cell.isCurrent ? 1 : 0.88
                        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }
                        Behavior on scale { NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutBack } }

                        Repeater {
                            model: cell.shownApps

                            Kirigami.Icon {
                                id: appIcon
                                required property var modelData
                                width: 22
                                height: 22
                                source: modelData.icon

                                // Window count, when one app has several
                                Rectangle {
                                    visible: appIcon.modelData.count > 1
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: -4
                                    width: Math.max(height, badge.implicitWidth + 4)
                                    height: 13
                                    radius: height / 2
                                    color: Kirigami.Theme.highlightColor

                                    Text {
                                        id: badge
                                        anchors.centerIn: parent
                                        text: appIcon.modelData.count
                                        font.family: Kirigami.Theme.defaultFont.family
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: Kirigami.Theme.highlightedTextColor
                                    }
                                }
                            }
                        }

                        Text {
                            visible: cell.hiddenApps > 0
                            text: "+" + cell.hiddenApps
                            font.family: Kirigami.Theme.defaultFont.family
                            font.pixelSize: 12
                            font.bold: true
                            color: Kirigami.Theme.textColor
                        }
                    }

                    PlasmaCore.ToolTipArea {
                        anchors.fill: parent
                        active: cell.look === 3 && cell.deskApps.length > 0
                        mainText: desktops.desktopNames[cell.index] || ""
                        subText: cell.deskApps.map(a => a.titles.join("\n")).join("\n")
                        textFormat: Text.PlainText

                        MouseArea {
                            id: mouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.switchTo(cell.index)
                        }
                    }
                }
            }
        }
    }
}
