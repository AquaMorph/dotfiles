import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property var items: []
    property bool available: false
    property string error: ""
    property bool refreshPending: false

    signal notificationArrived(var item)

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

    function open(item) {
        if (invocation.running || clientQuery.running || windowFocus.running)
            return;

        error = "";
        const appId = item.desktopEntry.replace(/\.desktop$/, "").toLowerCase();
        if (appId && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")) {
            clientQuery.appId = appId;
            clientQuery.running = true;
        } else if (appId) {
            const windows = ToplevelManager.toplevels.values;
            const window = windows.find(w => w.appId.toLowerCase() === appId && w.activated)
                ?? windows.find(w => w.appId.toLowerCase() === appId && !w.parent);
            if (window && !window.activated)
                window.activate();
        }

        if (!item.hasDefaultAction)
            return;

        invocation.command = ["makoctl", "invoke", "-n", String(item.id)];
        invocation.running = true;
    }

    Process {
        id: clientQuery
        property string appId
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector { id: clients }
        onExited: code => {
            if (code !== 0)
                return;

            try {
                const matches = JSON.parse(clients.text).filter(client =>
                    client.mapped && /^0x[0-9a-f]+$/i.test(client.address)
                    && [client.class, client.initialClass].some(name => name?.toLowerCase() === appId));
                // Hyprland numbers its most recently focused window first.
                matches.sort((a, b) => a.focusHistoryID - b.focusHistoryID);
                if (matches.length === 0 || matches[0].focusHistoryID === 0)
                    return;

                const address = matches[0].address;
                windowFocus.command = ["hyprctl", "eval",
                    "hl.dispatch(hl.dsp.focus({ window = 'address:" + address + "' }))"];
                windowFocus.running = true;
            } catch (error) {
                console.warn("Could not read Hyprland windows:", error);
            }
        }
    }

    Process { id: windowFocus }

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
                        desktopEntry: entry["desktop-entry"]?.data ?? "",
                        hasDefaultAction: entry.actions?.data?.default !== undefined,
                        critical: entry.urgency.data === 2
                    }));
                    // The first snapshot may contain older notifications from before the bar started.
                    const knownIds = new Set(root.items.map(item => item.id));
                    const newest = root.available ? items.find(item => !knownIds.has(item.id)) : null;
                    root.available = true;
                    if (JSON.stringify(root.items) !== JSON.stringify(items))
                        root.items = items;
                    if (newest)
                        root.notificationArrived(newest);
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

    Process {
        id: invocation
        onExited: code => {
            if (code !== 0)
                root.error = "Could not open the notification.";
            root.refresh();
        }
    }
}
