import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

PanelWindow {
    id: bar

    property var sink: Pipewire.defaultAudioSink
    property var source: Pipewire.defaultAudioSource
    property var battery: UPower.displayDevice
    property var hardware
    property var notifications
    property bool showNotificationToasts: false
    property bool isWayland: Quickshell.env("XDG_SESSION_TYPE") === "wayland"
        || (!Quickshell.env("XDG_SESSION_TYPE") && !!Quickshell.env("WAYLAND_DISPLAY"))

    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    color: Theme.background

    PwObjectTracker {
        objects: [bar.sink, bar.source]
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    DetailPopup {
        id: detailsPopup
        hardware: bar.hardware
        sink: bar.sink
        source: bar.source
        battery: bar.battery
        clock: clock
        notifications: bar.notifications
    }

    NotificationToast {
        id: notificationToast
        service: bar.notifications
        anchor.item: notificationBlock
    }

    Connections {
        target: bar.notifications
        function onNotificationArrived(item) {
            if (bar.showNotificationToasts && !detailsPopup.visible)
                notificationToast.showNotification(item);
        }
    }

    Connections {
        target: detailsPopup
        function onVisibleChanged() {
            if (detailsPopup.visible)
                notificationToast.visible = false;
        }
    }

    Row {
        id: leftModules
        anchors {
            left: parent.left
            verticalCenter: parent.verticalCenter
        }
        height: Theme.blockHeight
        spacing: Theme.moduleSpacing

        Loader {
            height: parent.height
            source: bar.isWayland ? "Workspaces.qml" : "I3Workspaces.qml"
        }
    }

    Loader {
        anchors.centerIn: parent
        width: Math.max(0, Math.min(implicitWidth,
            parent.width - leftModules.width - rightModules.width - Theme.blockHeight))
        source: bar.isWayland ? "HyprlandTitle.qml" : "I3Title.qml"
    }

    Row {
        id: rightModules
        anchors {
            right: parent.right
            verticalCenter: parent.verticalCenter
            rightMargin: Theme.moduleSpacing / 2
        }
        spacing: Theme.moduleSpacing

        AudioBlock {
            sink: bar.sink
            source: bar.source
            onDetailsRequested: anchorItem => detailsPopup.toggle("audio", anchorItem)
        }

        Network {
            service: bar.hardware
            onDetailsRequested: anchorItem => detailsPopup.toggle("network", anchorItem)
        }
        Backlight { service: bar.hardware }

        BatteryBlock {
            battery: bar.battery
            onDetailsRequested: anchorItem => detailsPopup.toggle("battery", anchorItem)
        }

        Tray { barWindow: bar }

        Block {
            id: notificationBlock
            visible: bar.notifications.available
            interactive: true
            text: "\uf0f3"
            secondaryText: bar.notifications.items.length ? String(bar.notifications.items.length) : ""
            blockColor: bar.notifications.items.some(item => item.critical) ? Theme.urgent : Theme.primary
            Accessible.name: "Notifications: " + bar.notifications.items.length + " active"
            Accessible.role: Accessible.Button
            onClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    detailsPopup.toggle("notifications", notificationBlock);
            }
        }

        ClockBlock {
            clock: clock
            onDetailsRequested: anchorItem => detailsPopup.toggle("clock", anchorItem)
        }
    }
}
