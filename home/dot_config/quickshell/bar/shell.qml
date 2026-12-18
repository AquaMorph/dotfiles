import Quickshell

ShellRoot {
    id: root

    readonly property string barScreen: Quickshell.env("QUICKSHELL_BAR_SCREEN")

    HardwareService {
        id: hardwareService
    }

    NotificationService {
        id: notificationService
    }

    Variants {
        model: Quickshell.screens

        Bar {
            required property var modelData
            screen: modelData
            visible: !root.barScreen || modelData.name === root.barScreen
            showNotificationToasts: root.barScreen ? visible : modelData === Quickshell.screens[0]
            hardware: hardwareService
            notifications: notificationService
        }
    }
}
