import QtQuick
import QtQuick.Controls

Column {
    id: root

    required property var service

    signal closeRequested()

    spacing: Theme.moduleSpacing

    component NotificationButton: Button {
        id: button
        implicitHeight: 28
        padding: 5
        leftPadding: Theme.contentPadding
        rightPadding: Theme.contentPadding
        background: Rectangle {
            color: button.down || button.hovered || button.visualFocus ? Theme.secondary : Theme.track
        }
        contentItem: Text {
            text: button.text
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    PopupHeader {
        width: parent.width
        text: "Notifications"

        NotificationButton {
            anchors {
                right: parent.right
                rightMargin: 2
                verticalCenter: parent.verticalCenter
            }
            visible: root.service.items.length > 0
            text: "Clear all"
            onClicked: {
                root.service.dismiss();
                root.closeRequested();
            }
        }
    }

    Text {
        width: parent.width
        visible: root.service.error !== "" || root.service.items.length === 0
        text: root.service.error || (root.service.available
            ? "No active notifications" : "Notifications unavailable")
        color: Theme.accent
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
        horizontalAlignment: Text.AlignHCenter
        topPadding: 6
        bottomPadding: 6
    }

    Flickable {
        width: parent.width
        height: Math.min(360, cards.height)
        visible: height > 0
        contentWidth: width
        contentHeight: cards.height
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
            id: cards
            width: parent.width - Theme.moduleSpacing
            spacing: Theme.moduleSpacing

            Repeater {
                model: root.service.items

                Rectangle {
                    id: card
                    required property var modelData
                    width: parent.width
                    height: details.implicitHeight + Theme.contentPadding * 2
                    color: Theme.track

                    Button {
                        id: openButton
                        anchors.fill: parent
                        visible: card.modelData.hasDefaultAction
                        Accessible.name: qsTr("Open notification: %1").arg(
                            card.modelData.summary || card.modelData.app || qsTr("Notification"))
                        background: Rectangle {
                            color: openButton.down || openButton.hovered || openButton.visualFocus
                                ? Theme.secondary : "transparent"
                        }
                        onClicked: root.service.open(card.modelData)
                    }

                    Rectangle {
                        width: Theme.activeLineWidth
                        height: parent.height
                        color: card.modelData.critical ? Theme.urgent : Theme.primary
                    }

                    Column {
                        id: details
                        x: Theme.contentPadding + Theme.activeLineWidth
                        y: Theme.contentPadding
                        width: parent.width - x - Theme.contentPadding
                        spacing: 4

                        Item {
                            width: parent.width
                            height: dismissButton.height

                            Text {
                                anchors {
                                    left: parent.left
                                    right: dismissButton.left
                                    rightMargin: Theme.moduleSpacing
                                    verticalCenter: parent.verticalCenter
                                }
                                text: card.modelData.app || "Notification"
                                textFormat: Text.PlainText
                                color: Theme.accent
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                elide: Text.ElideRight
                            }

                            NotificationButton {
                                id: dismissButton
                                anchors.right: parent.right
                                text: "Dismiss"
                                onClicked: root.service.dismiss(card.modelData.id)
                            }
                        }

                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: card.modelData.summary
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: Theme.foreground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.bold: true
                        }

                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: card.modelData.body
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: Theme.foreground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                }
            }
        }
    }
}
