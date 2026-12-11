// The session actions and their state machine, as pure functions: no Quickshell imports, so
// qmltestrunner can test them. Power.qml runs it. docs/notes/desktop/nixos-center.md
import QtQml

QtObject {
    // The six actions, commands unchanged from the old footer. `confirm` asks first; `ends` means
    // success hands the screen to the OS, so there is nothing left to report back.
    readonly property var actions: [
        {
            key: "lock",
            icon: "󰌾",
            label: "Lock",
            // `session-lock` is the HOST's (the lock on the desk, the greeter on the laptop); the rest
            // is the fallback for a profile from before it existed.
            cmd: ["sh", "-c", "command -v session-lock >/dev/null && exec session-lock; systemctl --user start lockscreen.service; loginctl lock-session"]
        },
        {
            key: "logout",
            icon: "󰗽",
            label: "Log out",
            // `session-logout` is the HOST's (the desk restarts greetd, so its autologin brings the
            // session back locked); the rest ends the session, since greetd launches a bare Hyprland.
            cmd: ["sh", "-c", "command -v session-logout >/dev/null && exec session-logout; loginctl terminate-user \"$USER\""],
            confirm: true,
            ends: true,
            going: "Logging out"
        },
        {
            key: "suspend",
            icon: "󰒲",
            label: "Suspend",
            cmd: ["systemctl", "suspend"]
        },
        {
            key: "reboot",
            icon: "󰜉",
            label: "Reboot",
            cmd: ["systemctl", "reboot"],
            confirm: true,
            ends: true,
            going: "Restarting"
        },
        {
            key: "poweroff",
            icon: "󰐥",
            label: "Shut down",
            cmd: ["systemctl", "poweroff"],
            confirm: true,
            ends: true,
            going: "Shutting down"
        }
    ]

    function action(key) {
        return actions.find(a => a.key === key) || null;
    }

    readonly property var idle: ({
            phase: "idle",
            key: "",
            error: ""
        })

    // One event in, the next state out. phase: idle | confirm | busy | handoff | error. `run` tells
    // the caller to start the command NOW, and it is true exactly once per accepted request.
    function step(s, ev) {
        const a = action(ev.key !== undefined ? ev.key : s.key);
        const st = (phase, extra) => Object.assign({
                phase: phase,
                key: a ? a.key : "",
                error: "",
                run: false
            }, extra || {});
        switch (ev.type) {
        case "request":
            if (!a || s.phase === "busy" || s.phase === "handoff")
                return Object.assign({}, s, {
                    run: false
                }); // one request at a time: a double click never runs twice
            // Asked again while it asks: that is the answer. Another one asked moves the question.
            if (s.phase === "confirm" && a.key === s.key)
                return st("busy", {
                    run: true
                });
            return a.confirm ? st("confirm") : st("busy", {
                run: true
            });
        case "confirm":
            return s.phase === "confirm" ? st("busy", {
                run: true
            }) : Object.assign({}, s, {
                run: false
            });
        case "cancel":
            return s.phase === "confirm" || s.phase === "error" ? Object.assign({}, idle, {
                run: false
            }) : Object.assign({}, s, {
                run: false
            });
        case "exited":
            if (s.phase !== "busy")
                return Object.assign({}, s, {
                    run: false
                });
            if (ev.code === 0)
                return a && a.ends ? st("handoff") : Object.assign({}, idle, {
                    run: false
                });
            return st("error", {
                error: errorText(a, ev.code, ev.stderr)
            });
        case "stalled":
            return s.phase === "handoff" ? st("error", {
                error: "The system accepted the request but has not gone down. See `systemctl list-jobs`."
            }) : Object.assign({}, s, {
                run: false
            });
        }
        return Object.assign({}, s, {
            run: false
        });
    }

    // The command's own words when it said something (logind names the inhibitor), else the code.
    function errorText(a, code, stderr) {
        const said = (stderr || "").trim().split("\n").filter(l => l.trim() !== "").pop();
        const what = a ? a.label : "The action";
        return said ? what + " failed: " + said : what + " failed (exit " + code + ").";
    }
}
