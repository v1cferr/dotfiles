pragma Singleton
// Icons for games, whose window class says nothing ("hl", "steam_app_466560", "victoria3"). Steam sets
// SteamAppId and installs steam_icon_<id>; Hydra records each running game's process, and its icons are
// cached by apps/hydralauncher/icons.py. A pid is read once, and only when no .desktop entry answered.
// docs/notes/desktop/bar.md
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: games

    property var procs: ({}) // pid -> { app: its SteamAppId or "", chain: itself and its ancestors }
    property var queued: ({})
    property var hydraIcons: ({}) // "steam:529340" -> the cached PNG
    property var hydraRoots: ({}) // pid of a game Hydra started -> its key, "steam:529340"

    function parsed(text, empty) {
        try {
            return JSON.parse(text);
        } catch (e) {
            return empty; // missing, or caught half written: the next change reads it whole
        }
    }
    function hydraIcon(key) {
        return games.hydraIcons[key] ? "file://" + games.hydraIcons[key] : "";
    }
    // A Hydra game under Proton carries the Steam id too, with no icon from Steam in the theme.
    function icon(id) {
        if (!id)
            return "";
        return Quickshell.hasThemeIcon("steam_icon_" + id) ? Quickshell.iconPath("steam_icon_" + id) : games.hydraIcon("steam:" + id);
    }
    function path(name, pid) {
        const m = /^steam_app_(\d+)$/.exec("" + name);
        if (m)
            return games.icon(m[1]);
        if (!(pid > 0))
            return "";
        const p = games.procs[pid];
        if (p === undefined) {
            games.queued[pid] = true;
            Qt.callLater(games.read);
            return "";
        }
        // The window belongs to a child of the process Hydra started (a wrapper, a sandbox).
        const root = p.chain.find(a => games.hydraRoots[a] !== undefined);
        return games.icon(p.app) || (root ? games.hydraIcon(games.hydraRoots[root]) : "");
    }
    function read() {
        const pids = Object.keys(games.queued);
        if (reader.running || pids.length === 0)
            return;
        games.queued = {};
        reader.command = ["sh", "-c", "for p; do printf '%s\\t%s\\t' \"$p\" \"$(tr '\\0' '\\n' < /proc/\"$p\"/environ 2>/dev/null | sed -n 's/^SteamAppId=//p' | head -n 1)\"; while [ \"${p:-0}\" -gt 1 ]; do printf '%s ' \"$p\"; p=$(sed -n 's/^PPid:[[:space:]]*//p' /proc/\"$p\"/status 2>/dev/null); done; echo; done", "_"].concat(pids);
        reader.running = true;
    }

    Process {
        id: reader
        stdout: StdioCollector {
            onStreamFinished: {
                const next = Object.assign({}, games.procs);
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f.length === 3 && f[0] !== "")
                        next[f[0]] = {
                            app: f[1].trim(),
                            chain: f[2].trim().split(" ")
                        };
                }
                games.procs = next;
            }
        }
        onExited: Qt.callLater(games.read) // pids that arrived while it ran
    }

    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/hydralauncher-icons/index.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: games.hydraIcons = games.parsed(text(), {})
    }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/hydralauncher-native/overlay-sessions.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const next = {};
            for (const s of games.parsed(text(), []))
                for (const r of (s.anchor && s.anchor.roots || []))
                    next[r.pid] = s.key;
            games.hydraRoots = next;
        }
    }
}
