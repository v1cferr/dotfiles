pragma Singleton
// The app vault's prompt state: which hidden apps the password card is asking for. The hiding
// lives in hypr/lua/vault.lua; this side only asks and, on success, calls back
// `vault.release(app)` there. IPC: `qs ipc call vault ask <app> | hidden | cancel | lock`.
// Approval is the gate: `vault-approve` asks the phone/watch (ntfy) and only a tap releases. A
// right password does NOT release on its own, it re-asks flagged "Password OK" (2FA). No network,
// no release: the apps stay hidden. With localUnlock (a host with neither) the password or a finger
// releases on its own instead.
// The window is vault/VaultPrompt.qml. docs/notes/desktop/vault.md
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var apps: [] // the apps the open card unlocks, in the order they asked
    readonly property bool active: root.apps.length > 0
    property string watch: "" // "waiting" | "password" | "expired" | "": the approval's state, for the card
    property bool passwordOk: false // the vault password was typed right for this card
    property bool restarting: false // the approver was stopped to ask again for a longer list

    // The host's mode, from Nix (my.vault.localUnlock): the LOGIN password, or a finger, releases on
    // its own, with no phone/watch approval. For a machine with no vault password and no ntfy.
    readonly property bool localUnlock: mode.localUnlock
    readonly property bool fingerprint: mode.fingerprint
    FileView {
        path: Quickshell.env("HOME") + "/.config/theme/vault.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        JsonAdapter {
            id: mode
            property bool localUnlock: false
            property bool fingerprint: false
        }
    }

    readonly property var names: ({
            discord: "Discord",
            zapfast: "WhatsApp",
            telegram: "Telegram",
            chatgpt: "ChatGPT",
            obsidian: "Obsidian",
            zen: "Zen"
        })
    readonly property var icons: ({
            discord: "forum",
            zapfast: "chat",
            telegram: "send",
            chatgpt: "smart_toy",
            obsidian: "description",
            zen: "public"
        })

    // The names go into a Lua string, so only the vault.lua keys' shape gets through.
    function ask(list) {
        const add = list.filter(a => /^[a-z]+$/.test(a) && root.apps.indexOf(a) < 0);
        if (add.length) {
            root.apps = root.apps.concat(add);
            if (!root.localUnlock)
                root.approve();
        }
    }
    function cancel() {
        root.stopApproval();
        root.passwordOk = false;
        root.apps = [];
    }
    function release() {
        root.stopApproval();
        root.passwordOk = false;
        for (const a of root.apps)
            Quickshell.execDetached(["hyprctl", "eval", `vault.release("${a}")`]);
        root.apps = [];
    }

    // The password's half of the 2FA: it only re-asks, flagged, and the tap still decides.
    function password() {
        if (root.localUnlock) {
            root.release();
            return;
        }
        root.passwordOk = true;
        root.approve();
    }

    // One request in flight, always covering the whole card: a new app, a right password or Enter
    // after an expiry means a new nonce.
    function approve() {
        if (approver.running) {
            root.restarting = true;
            approver.running = false; // onExited starts the next one
        } else {
            root.startApproval();
        }
    }
    function startApproval() {
        // Through sh so a missing vault-approve is a plain exit 1, never a card stuck on "waiting".
        approver.command = ["sh", "-c", 'command -v vault-approve >/dev/null || exit 1; exec vault-approve "$@"', "vault-approve"].concat(root.passwordOk ? ["-p"] : [], root.apps.map(a => root.names[a] || a));
        root.watch = root.passwordOk ? "password" : "waiting";
        approver.running = true;
    }
    function stopApproval() {
        root.restarting = false;
        root.watch = "";
        approver.running = false;
    }

    // Exit 0 approved, 2 denied, anything else expired or no network (the apps stay hidden).
    Process {
        id: approver
        onExited: code => {
            if (root.restarting) {
                root.restarting = false;
                if (root.active)
                    root.startApproval();
                return;
            }
            if (!root.active)
                return;
            if (code === 0)
                root.release();
            else if (code === 2)
                root.cancel();
            else
                root.watch = "expired";
        }
    }

    // SUPER+SHIFT+V: ask for everything vault.lua holds right now.
    Process {
        id: hiddenReader
        command: ["hyprctl", "repl", 'return "[" .. vault.hidden() .. "]"']
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/\[(.*)\]/);
                if (m && m[1] !== "")
                    root.ask(m[1].split(" "));
            }
        }
    }

    IpcHandler {
        target: "vault"
        function ask(app: string): void {
            root.ask([app]);
        }
        function hidden(): void {
            hiddenReader.running = true;
        }
        function cancel(): void {
            root.cancel();
        }
        function lock(): void {
            root.cancel();
            Quickshell.execDetached(["hyprctl", "eval", "vault.lock_all()"]);
        }
    }
}
