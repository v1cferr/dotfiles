pragma Singleton
// The notification service: Quickshell IS the org.freedesktop.Notifications daemon (it replaced
// swaync). IPC: `qs ipc call notif toggle|dnd|clear`. The UI: docs/notes/desktop/nixos-center.md
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import QtQuick

Singleton {
    id: root

    // ===== State =====
    // DND survives a restart of the shell: a two-key file in Quickshell's own state dir, no daemon.
    readonly property bool dnd: saved.dnd
    // The NixOS Center is open (bound by the Bar's coordinator): no toast competes with it.
    property bool centerOpen: false
    // The toasts on screen, newest last. Three at most: an older one leaves the screen, never the history.
    readonly property int maxToasts: 3
    property var popups: []
    // How many notifications to keep; past it the oldest go, but never a critical or resident one.
    readonly property int historyLimit: 100
    // A new notification that is the ISLAND's to show: every one, while the island is up. With
    // it covered or off a toast shows it instead, and never both.
    signal arrived(var n)
    // One that left (dismissed, expired, closed by its app): whatever shows it lets it go.
    signal gone(int id)
    // Arrived while the Center was closed, and not seen yet: the dot on the logo, and the count on the bar's bell.
    property int unseen: 0
    property bool unseenCritical: false
    // The ones behind that count, newest last, and the apps they came from, newest first: the
    // island rests their icons beside the logo and a hover on it lists them.
    property var unseenList: []
    readonly property var unseenApps: {
        const out = [];
        const at = {};
        for (let i = root.unseenList.length - 1; i >= 0; i--) {
            const n = root.unseenList[i];
            const key = n.desktopEntry || n.appName || "";
            if (at[key] === undefined) {
                at[key] = out.length;
                out.push({
                    name: key,
                    label: n.appName || key,
                    icon: "",
                    count: 0
                });
            }
            out[at[key]].count++;
            if (out[at[key]].icon === "")
                out[at[key]].icon = root.appIconOf(n);
        }
        return out;
    }

    // The theme icon a notification names: its image when that is an icon, else its app icon.
    function iconName(n) {
        if (!n)
            return "";
        const m = (n.image || "").match(/^image:\/\/icon\/([^\/].*)$/);
        if (m)
            return m[1];
        const ai = n.appIcon || "";
        return (ai !== "" && !ai.startsWith("/") && ai.indexOf("://") < 0) ? ai : "";
    }
    // The sender's .desktop entry icon, by its desktop-entry hint or its name: for an app that sends
    // no icon at all, as Electron's do (Orca, 07/12/2026). Entries load async, hence the length read.
    function entryIconOf(n) {
        if (!n || DesktopEntries.applications.values.length === 0)
            return "";
        const e = DesktopEntries.heuristicLookup(n.desktopEntry || n.appName || "");
        if (e && e.icon && e.icon.startsWith("/"))
            return "file://" + e.icon;
        return e && e.icon && Quickshell.hasThemeIcon(e.icon) ? Quickshell.iconPath(e.icon) : "";
    }
    // The APP's icon as the notification itself gives it, for an app no .desktop entry answers
    // for. Never a chat message's picture (a contact's photo): that is not who sent it.
    function appIconOf(n) {
        if (!n)
            return "";
        const ai = n.appIcon || "";
        if (ai.startsWith("/"))
            return "file://" + ai;
        if (ai.startsWith("file://"))
            return ai;
        const name = root.iconName(n);
        if (name !== "")
            return Quickshell.hasThemeIcon(name) ? Quickshell.iconPath(name) : root.entryIconOf(n);
        // An image with no name to it (a file's path, or a browser's own mark as data) is the last
        // thing to try. Quickshell hands a bare path over as an icon name, image://icon//home/...
        const img = n.image || "";
        if (img === "" || (n.hints && ("" + (n.hints.category || "")).startsWith("im.")))
            return root.entryIconOf(n);
        const bare = img.match(/^(?:image:\/\/icon\/)?(\/.+)$/);
        return bare ? "file://" + bare[1] : img;
    }

    // When each one arrived (ms, by notification id): the server keeps no time. One handed over by a
    // hot reload gets the reload's time, the closest the shell can know.
    property var arrivedAt: ({})
    function ageOf(n) {
        const t = n ? root.arrivedAt[n.id] : undefined;
        return t === undefined ? -1 : Date.now() - t;
    }
    // "now", "3 min", "2 h", "4 d": the same words as the band's.
    function agoText(n) {
        const ms = root.ageOf(n);
        if (ms < 0)
            return "";
        const s = ms / 1000;
        return s < 60 ? "now" : (s < 3600 ? Math.floor(s / 60) + " min" : (s < 86400 ? Math.floor(s / 3600) + " h" : Math.floor(s / 86400) + " d"));
    }
    // The history = the notifications tracked by the server (an UntypedObjectModel).
    readonly property var history: server.trackedNotifications
    readonly property int count: server.trackedNotifications ? server.trackedNotifications.values.length : 0
    onCountChanged: {
        if (root.unseen > root.count)
            root.unseen = root.count;
        // One that was dismissed or expired is not waiting to be seen any more.
        const here = server.trackedNotifications.values;
        const still = root.unseenList.filter(n => here.indexOf(n) >= 0);
        if (still.length !== root.unseenList.length)
            root.unseenList = still;
        // Forget the times of what left the history, so the map never outgrows it.
        const live = ({});
        for (const n of server.trackedNotifications.values)
            if (root.arrivedAt[n.id] !== undefined)
                live[n.id] = root.arrivedAt[n.id];
        if (Object.keys(live).length !== Object.keys(root.arrivedAt).length)
            root.arrivedAt = live;
    }

    // The Bar asks for this to open or close the Center (the IPC toggle comes through here too).
    signal centerToggleRequested
    // Open or fold every group in the Center's history (IPC `expand`/`collapse`): a test needs no mouse.
    signal groupsRequested(bool open)

    function removePopup(n) {
        root.popups = root.popups.filter(x => x !== n);
    }
    function dismiss(n) {
        root.removePopup(n);
        if (n)
            n.dismiss();
    }
    // Go to what a notification is about, as its card's arrow does: its own default action when
    // it has one, else its app's window. False when there is neither, so the caller can do better.
    function find(id) {
        return server.trackedNotifications ? (server.trackedNotifications.values.find(x => x.id === id) || null) : null;
    }
    // What a notification carries past its title: a body, buttons of its own, or the urgency that
    // must be answered. The island shows such a one as a card, not in the capsule alone.
    function hasContent(n) {
        return !!n && (n.urgency === NotificationUrgency.Critical || (n.body || "") !== "" || (n.actions || []).some(a => a.identifier !== "default"));
    }
    function open(id) {
        const n = root.find(id);
        if (!n)
            return false;
        const act = (n.actions || []).find(a => a.identifier === "default");
        const w = act ? null : Windows.find([n.desktopEntry, n.appName], "");
        if (act)
            act.invoke();
        else if (w)
            w.activate();
        else
            return false;
        root.dismiss(n);
        return true;
    }
    function clearAll() {
        const vals = server.trackedNotifications.values.slice();
        for (let i = 0; i < vals.length; i++)
            vals[i].dismiss();
        root.popups = [];
        root.markSeen();
    }
    function markSeen() {
        root.unseen = 0;
        root.unseenCritical = false;
        root.unseenList = [];
    }
    onCenterOpenChanged: if (root.centerOpen) {
        root.markSeen();
        root.popups = []; // what the Center shows needs no toast on top of it
    }
    function toggleCenter() {
        root.centerToggleRequested();
    }
    function toggleDnd() {
        saved.dnd = !saved.dnd;
    }
    // The oldest go first; critical and resident ones stay until they are dealt with.
    function trimHistory() {
        const vals = server.trackedNotifications.values;
        let over = vals.length - root.historyLimit;
        for (let i = 0; i < vals.length && over > 0; i++) {
            const n = vals[i];
            if (n.urgency === NotificationUrgency.Critical || n.resident)
                continue;
            n.dismiss();
            over--;
        }
    }

    FileView {
        path: Quickshell.statePath("notifs.json")
        blockLoading: true // the saved DND is in force before the first notification can arrive
        watchChanges: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                writeAdapter();
        }
        JsonAdapter {
            id: saved
            property bool dnd: false
        }
    }

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        actionsSupported: true
        actionIconsSupported: true
        persistenceSupported: true

        onNotification: function (n) {
            // tracked = true keeps the object alive and puts it in the history.
            n.tracked = true;
            if (root.arrivedAt[n.id] === undefined) {
                const m = Object.assign({}, root.arrivedAt);
                m[n.id] = Date.now();
                root.arrivedAt = m;
            }
            const id = n.id;
            n.closed.connect(() => root.gone(id));
            // keepOnReload hands the old ones over again on a hot reload: history, not news.
            if (n.lastGeneration)
                return;
            const critical = n.urgency === NotificationUrgency.Critical;
            if (!root.centerOpen) {
                root.unseen++;
                root.unseenCritical = root.unseenCritical || critical;
                root.unseenList = root.unseenList.concat([n]);
            }
            // Shown only with DND off and the Center closed; Critical pierces all.
            // Every one goes to the island when it is up (a card when it carries more than a title);
            // a toast only where the island cannot be seen.
            if (critical || (!root.dnd && !root.centerOpen)) {
                if (Island.live)
                    root.arrived(n);
                else
                    root.popups = root.popups.concat([n]).slice(-root.maxToasts);
            }
            if (root.count > root.historyLimit)
                root.trimHistory();
        }
    }

    IpcHandler {
        target: "notif"
        function toggle(): void {
            root.toggleCenter();
        }
        function dnd(): void {
            root.toggleDnd();
        }
        function clear(): void {
            root.clearAll();
        }
        function expand(): void {
            root.groupsRequested(true);
        }
        function collapse(): void {
            root.groupsRequested(false);
        }
    }
}
