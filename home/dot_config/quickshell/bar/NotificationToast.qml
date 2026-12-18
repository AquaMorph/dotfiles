import QtQuick
import QtQuick.Controls
import Quickshell

PopupWindow {
    id: root

    required property var service
    property var notification: null

    function showNotification(item) {
        notification = item;
        anchor.updateAnchor();
        visible = true;
        hideTimer.restart();
    }

    visible: false
    implicitWidth: Theme.popupWidth
    implicitHeight: details.implicitHeight + Theme.popupPadding * 2
    color: "transparent"

    anchor {
        edges: Edges.Bottom | Edges.Right
        gravity: Edges.Bottom | Edges.Left
        margins.top: 4
    }

    Timer {
        id: hideTimer
        interval: 5000
        onTriggered: root.visible = false
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.popupBackground

        Button {
            id: openButton
            anchors.fill: parent
            visible: root.notification?.hasDefaultAction ?? false
            Accessible.name: qsTr("Open notification: %1").arg(summary.text || appName.text)
            background: Rectangle {
                color: openButton.down || openButton.hovered ? Theme.track : "transparent"
            }
            onClicked: {
                root.visible = false;
                root.service.open(root.notification);
            }
        }

        Rectangle {
            width: Theme.activeLineWidth
            height: parent.height
            color: root.notification?.critical ? Theme.urgent : Theme.primary
        }

        Column {
            id: details
            x: Theme.popupPadding
            y: Theme.popupPadding
            width: parent.width - x * 2
            spacing: 4

            Text {
                id: appName
                width: parent.width
                text: root.notification?.app || root.notification?.desktopEntry || qsTr("Notification")
                textFormat: Text.PlainText
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                elide: Text.ElideRight
            }

            Text {
                id: summary
                width: parent.width
                visible: text !== ""
                text: root.notification?.summary ?? ""
                textFormat: Text.PlainText
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.bold: true
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                visible: text !== ""
                text: root.notification?.body ?? ""
                textFormat: Text.PlainText
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
    }
}
