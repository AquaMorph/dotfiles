import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property var items: []
    property bool available: false
    property string error: ""
    property bool refreshPending: false

    function refresh() {
        if (query.running) {
            refreshPending = true;
        } else {
            query.running = true;
        }
    }

    function dismiss(id) {
        if (dismissal.running)
            return;

        error = "";
        dismissal.command = id === undefined ? ["makoctl", "dismiss", "--all"]
            : ["makoctl", "dismiss", "-n", String(id)];
        dismissal.running = true;
    }

    Process {
        id: query
        command: ["busctl", "--user", "--auto-start=no", "--timeout=2s", "--json=short",
            "get-property", "org.freedesktop.Notifications", "/fr/emersion/Mako",
            "fr.emersion.Mako", "Notifications"]

        stdout: StdioCollector { id: result }
        stderr: StdioCollector {}

        onExited: code => {
            if (code === 0) {
                try {
                    const items = JSON.parse(result.text).data.map(entry => ({
                        id: entry.id.data,
                        app: entry["app-name"].data,
                        summary: entry.summary.data,
                        body: entry.body.data,
                        critical: entry.urgency.data === 2
                    }));
                    root.available = true;
                    if (JSON.stringify(root.items) !== JSON.stringify(items))
                        root.items = items;
                } catch (error) {
                    root.available = false;
                    root.items = [];
                }
            } else {
                root.available = false;
                root.items = [];
            }
            if (root.refreshPending) {
                root.refreshPending = false;
                refreshDelay.restart();
            }
        }
    }

    // Mako invalidates the list on changes. Watch name ownership too so we
    // recover when the notification daemon starts or restarts.
    Process {
        id: monitor
        command: ["stdbuf", "-oL", "gdbus", "monitor", "--session", "--dest",
            "org.freedesktop.Notifications", "--object-path", "/fr/emersion/Mako"]
        running: true

        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("The name ") || line.includes("PropertiesChanged"))
                    refreshDelay.restart();
            }
        }

        onExited: monitorRestart.restart()
    }

    Timer {
        id: refreshDelay
        interval: 50
        onTriggered: root.refresh()
    }

    Timer {
        id: monitorRestart
        interval: 5000
        onTriggered: monitor.running = true
    }

    Process {
        id: dismissal
        onExited: code => {
            if (code !== 0)
                root.error = "Could not dismiss notifications.";
            root.refresh();
        }
    }
}
