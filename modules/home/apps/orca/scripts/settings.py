"""Make Orca's settings match what Nix declares: docs/notes/apps/orca.md

Two routes, because Orca keeps two kinds of settings:

- RUNTIME settings (the permission mode, the default agent, the terminal themes, the quick
  commands) go through the calls the `orca` CLI itself makes over the runtime's local socket, so
  Orca validates and stores them. They apply only while Orca runs.
- APP settings (the app theme, "Open in") are the Electron app's, and the runtime refuses them.
  They are written into the `settings` document of the profile database, and ONLY while Orca is
  closed: the same transaction the app makes (payload, its sha256, the next global revision).

Usage: settings.py <declared.json> <orca-cli> {prelaunch|apply|check}
  prelaunch  before the app starts: app settings into the database (Orca closed only)
  apply      Orca running: plugins and runtime settings; reports drift in app settings
  check      report any drift and exit 1 on it, change nothing
"""

import hashlib
import json
import os
import socket
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "orca"
META = CONFIG / "orca-runtime.json"
# The profile format this was read against (Orca 1.4.291); anything else is left alone.
SCHEMA_VERSION = "1"
DOMAIN_VERSION = 1


def log(msg):
    print(f"orca-settings: {msg}", flush=True)


# --- runtime -------------------------------------------------------------------------------


class Runtime:
    """One connection to the running Orca. The token is read here, never passed on argv."""

    def __init__(self, meta):
        self.token = meta["authToken"]
        endpoint = next(t["endpoint"] for t in meta["transports"] if t["kind"] == "unix")
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(15)
        self.sock.connect(endpoint)
        self.buf = b""
        self.n = 0

    def call(self, method, params=None):
        self.n += 1
        rid = f"nix-{self.n}"
        req = {"id": rid, "authToken": self.token, "method": method}
        if params is not None:
            req["params"] = params
        self.sock.sendall(json.dumps(req).encode() + b"\n")
        while True:
            while b"\n" not in self.buf:
                chunk = self.sock.recv(1 << 16)
                if not chunk:
                    raise ConnectionError(f"{method}: Orca closed the connection")
                self.buf += chunk
            line, self.buf = self.buf.split(b"\n", 1)
            reply = json.loads(line)
            if reply.get("id") != rid:
                continue  # not ours
            if not reply.get("ok"):
                raise RuntimeError(f"{method} refused: {reply.get('error')}")
            return reply["result"]


def connect(wait):
    """The running Orca, or None. On a start Orca writes the metadata before it listens."""
    for _ in range(wait + 1):
        try:
            return Runtime(json.loads(META.read_text()))
        except (OSError, ValueError, KeyError, StopIteration):
            if wait:
                time.sleep(1)
    return None


def orca_running():
    """Closed means no runtime answers AND Chromium's singleton lock names no live process."""
    if connect(0):
        return True
    try:
        pid = int(os.readlink(CONFIG / "SingletonLock").rsplit("-", 1)[1])
        os.kill(pid, 0)
        return True
    except (OSError, ValueError, IndexError):
        return False


def runtime_drift(rt, want):
    have = rt.call("settings.get")["settings"]
    keys = {k: v for k, v in want["settings"].items() if have.get(k) != v}
    perm = rt.call("settings.getAgentLaunch")["settings"]["agentPermission"]["default"]
    return keys, (perm != want["permissions"]) and perm


def quick_command_drift(rt, declared):
    """The upserts and deletes that make Nix's quick commands (ids `nix-*`) match the
    declaration; commands added in the UI carry other ids and are never touched."""
    have = {c["id"]: c for c in rt.call("settings.getTerminalQuickCommands")["terminalQuickCommands"]}
    ops = []
    for c in declared:
        want = {
            "id": c["id"],
            "label": c["label"],
            "scope": {"type": "global"},
            "action": "terminal-command",
            "command": c["command"],
            "appendEnter": True,
        }
        current = have.get(c["id"])
        if not current or any(current.get(k) != v for k, v in want.items()):
            ops.append({"type": "upsert", "command": want})
    wanted = {c["id"] for c in declared}
    ops += [{"type": "delete", "id": i} for i in have if i.startswith("nix-") and i not in wanted]
    return ops


def jira_drift(rt, jira):
    """True when the declared Jira site is not among Orca's connections."""
    if not jira:
        return False
    host = jira["siteUrl"].split("://", 1)[-1].rstrip("/")
    return host not in json.dumps(rt.call("jira.status").get("sites", []))


def apply_jira(rt, jira):
    """Connect the declared site through Orca's own jira.connect, which keeps the credential in
    its keyring. The e-mail and the token are read from /run/secrets here, at runtime, and only
    travel over the local socket: never argv, the store, a log or this script's output."""
    if not jira_drift(rt, jira):
        return
    email = Path(jira["emailFile"]).read_text().strip()
    token = Path(jira["tokenFile"]).read_text().strip()
    rt.call("jira.connect", {"siteUrl": jira["siteUrl"], "email": email, "apiToken": token, "authType": "cloud"})
    log(f"connected Jira {jira['siteUrl']}")


def apply_automations(cli, automations, off):
    """Create each declared automation that is missing, by name, and hold its on/off state to the
    declaration. It is always created disabled, then switched on only when Nix says so. A name in
    `off` belongs to another host: never created here, and any copy found is switched off."""
    def orca(*args):
        # `local` even under ORCA_ENVIRONMENT: a paired computer's automations are not this host's.
        cmd = [cli, "automations", *args, "--environment", "local"]
        return subprocess.run(cmd, capture_output=True, check=True).stdout

    def fetch():
        return json.loads(orca("list", "--json"))["result"]["automations"]

    def listed():
        return {a.get("name"): a for a in fetch()}

    for auto in fetch() if off else []:
        if auto.get("name") in off and auto.get("enabled"):
            orca("edit", auto["id"], "--disabled")
            log(f"automation {auto['name']}: disabled (it runs on another host)")
    if not automations:
        return
    have = listed()
    for auto in automations:
        if auto["name"] not in have:
            orca("create", "--name", auto["name"], *auto["args"], "--disabled")
            log(f"created automation {auto['name']} (disabled)")
            have = listed()
        current = have[auto["name"]]
        if bool(current.get("enabled")) != auto["enabled"]:
            flag = "--enabled" if auto["enabled"] else "--disabled"
            orca("edit", current["id"], flag)
            log(f"automation {auto['name']}: {flag.lstrip('-')}")


def install_plugins(cli, plugins, local):
    """Install what is missing. One refused plugin (its code changed since the approval) is
    reported and skipped, then fails the step at the end, so it never holds back the others."""
    listed = subprocess.run([cli, "plugin", "list", "--json"], capture_output=True, check=True)
    have = {p["pluginKey"]: p for p in json.loads(listed.stdout)["result"]["plugins"]}
    refused = []

    def install(key, source, approve):
        args = [cli, "plugin", "install", source] + (["--approve", approve] if approve else [])
        if subprocess.run(args).returncode:
            refused.append(key)
        else:
            log(f"installed plugin {key}")

    for plugin in plugins:
        # A bare id is content only and installs without approval (one asking for more FAILS
        # here); `{id, approve}` carries the fingerprint Orca printed for that exact release.
        key, approve = (plugin, None) if isinstance(plugin, str) else (plugin["id"], plugin["approve"])
        if key not in have:
            install(key, key, approve)
    for plugin in local:
        # The repo's own plugins, from the store. The approval is the one Orca printed for exactly
        # these files and this access, pinned in Nix: changed code means a new fingerprint, a
        # refused install here, and a commit to approve it again.
        current = have.get(plugin["key"])
        if current and plugin["path"] in json.dumps(current.get("source")):
            continue
        install(plugin["key"], plugin["path"], plugin["approve"])
    if refused:
        raise RuntimeError(f"Orca refused {', '.join(refused)}")


# --- profile database ----------------------------------------------------------------------


def database():
    index = json.loads((CONFIG / "orca-profile-index.json").read_text())
    return CONFIG / "profiles" / index["activeProfileId"] / "profile-state.db"


def read_settings(db):
    row = db.execute(
        "SELECT payload, domain_version FROM profile_state_documents WHERE domain = 'settings'"
    ).fetchone()
    schema = db.execute(
        "SELECT payload FROM profile_state_documents WHERE domain = 'schemaVersion'"
    ).fetchone()
    if not row or not schema or schema[0] != SCHEMA_VERSION or row[1] != DOMAIN_VERSION:
        raise RuntimeError("the profile database is not the format this script knows; left alone")
    return json.loads(row[0])


def app_drift(app):
    db = sqlite3.connect(f"file:{database()}?mode=ro", uri=True)
    try:
        have = read_settings(db)
    finally:
        db.close()
    return {k: v for k, v in app.items() if have.get(k) != v}


def write_app(app):
    db = sqlite3.connect(database(), timeout=5, isolation_level=None)
    try:
        db.execute("BEGIN IMMEDIATE")
        settings = read_settings(db)
        drift = {k: v for k, v in app.items() if settings.get(k) != v}
        if not drift:
            db.execute("ROLLBACK")
            return {}
        settings.update(drift)
        payload = json.dumps(settings, separators=(",", ":"), ensure_ascii=False)
        (rev,) = db.execute("SELECT value FROM profile_state_meta WHERE key = 'revision'").fetchone()
        rev = int(rev) + 1
        db.execute(
            "UPDATE profile_state_documents SET payload = ?, content_hash = ?, revision = ?,"
            " updated_at = ? WHERE domain = 'settings'",
            (payload, hashlib.sha256(payload.encode()).hexdigest(), rev, int(time.time() * 1000)),
        )
        db.execute("UPDATE profile_state_meta SET value = ? WHERE key = 'revision'", (str(rev),))
        db.execute("COMMIT")
        return drift
    except BaseException:
        if db.in_transaction:
            db.execute("ROLLBACK")
        raise
    finally:
        db.close()


# --- Chromium preferences ------------------------------------------------------------------


def spellcheck_drift(langs):
    """The declared spellcheck languages when Chromium's Preferences hold others, else None."""
    if not langs:
        return None
    try:
        have = json.loads((CONFIG / "Preferences").read_text()).get("spellcheck", {}).get("dictionaries")
    except (OSError, ValueError):
        have = None
    return None if have == langs else langs


def write_spellcheck(langs):
    """Only while Orca is closed: Chromium rewrites the whole file on exit."""
    if not spellcheck_drift(langs):
        return False
    path = CONFIG / "Preferences"
    try:
        prefs = json.loads(path.read_text())
    except (OSError, ValueError):
        prefs = {}
    prefs.setdefault("spellcheck", {})["dictionaries"] = langs
    tmp = path.with_suffix(".nix-tmp")
    tmp.write_text(json.dumps(prefs, separators=(",", ":")))
    tmp.replace(path)
    return True


# --- modes ---------------------------------------------------------------------------------


def prelaunch(want):
    if orca_running():
        return 0  # a second window: the running app owns the database
    written = write_app(want["app"])
    if written:
        log(f"restored app settings: {', '.join(sorted(written))}")
    if write_spellcheck(want.get("spellcheck")):
        log(f"spellcheck languages: {', '.join(want['spellcheck'])}")
    return 0


def apply_permissions(rt, want):
    _, perm = runtime_drift(rt, want)
    if perm:
        rt.call("settings.mutateAgentLaunch", {"type": "permissions", "mode": want["permissions"]})
        log(f"restored the permission mode ({perm} -> {want['permissions']})")


def apply_runtime(rt, want):
    keys, _ = runtime_drift(rt, want)
    if keys:
        rt.call("settings.update", keys)
        log(f"restored runtime settings: {', '.join(sorted(keys))}")


def apply_quick_commands(rt, declared):
    for op in quick_command_drift(rt, declared):
        rt.call("settings.updateTerminalQuickCommands", {"mutation": op})
        log(f"quick command {op['type']}: {op.get('id') or op['command']['id']}")


def apply(want, cli, wait):
    """Every step runs even when another fails, and any failure still exits 1. The permission mode
    goes first because it is the security one; the themes need the plugins that carry them."""
    rt = connect(wait)
    if rt is None:
        log("Orca is not running; its next start applies the settings")
        return 0
    runtime = want["runtime"]
    steps = [
        ("permissions", lambda: apply_permissions(rt, runtime)),
        ("plugins", lambda: install_plugins(cli, want["plugins"], want.get("localPlugins", []))),
        ("runtime settings", lambda: apply_runtime(rt, runtime)),
        ("quick commands", lambda: apply_quick_commands(rt, runtime.get("quickCommands", []))),
        ("automations", lambda: apply_automations(cli, want["automations"], want["automationsOff"])),
        ("jira", lambda: apply_jira(rt, want.get("jira"))),
    ]
    failed = []
    for name, step in steps:
        try:
            step()
        except Exception as err:  # reported here and in the exit code, never swallowed
            log(f"{name} failed: {err}")
            failed.append(name)
    drift = app_drift(want["app"])
    if drift:
        # The app owns its database while it runs: these come back at its next start.
        log(f"app settings changed in the UI, restored at the next start: {', '.join(sorted(drift))}")
    return 1 if failed else 0


def check(want):
    rt = connect(0)
    drift = sorted(app_drift(want["app"]))
    if spellcheck_drift(want.get("spellcheck")):
        drift.append("spellcheck")
    if rt:
        keys, perm = runtime_drift(rt, want["runtime"])
        drift += sorted(keys) + (["permissions"] if perm else [])
        if quick_command_drift(rt, want["runtime"].get("quickCommands", [])):
            drift.append("quickCommands")
        if jira_drift(rt, want.get("jira")):
            drift.append("jira")
    if drift:
        log(f"drift: {', '.join(drift)}")
        return 1
    log("no drift" + ("" if rt else " in app settings (Orca is not running)"))
    return 0


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    want = json.loads(Path(sys.argv[1]).read_text())
    cli, mode = sys.argv[2], sys.argv[3]
    if mode == "prelaunch":
        return prelaunch(want)
    if mode == "apply":
        return apply(want, cli, wait=15 if "--wait" in sys.argv else 0)
    if mode == "check":
        return check(want)
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main())
