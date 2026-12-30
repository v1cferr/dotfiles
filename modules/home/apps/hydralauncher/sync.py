"""Make Hydra's download sources and preferences match what Nix declares: docs/notes/apps/hydralauncher.md

Hydra keeps the sources in its LevelDB, under the `downloadSources` sublevel, keyed by an id it
makes up. This writes the record the app's own "add" writes, and the app downloads and matches the
source on its next refresh. The pinned preferences (the download folder, the prefixes' root,
GameMode, MangoHud, the default Proton) are keys of its `userPreferences`, what the settings page
writes; any other key there stays the app's. Declared games get their executable pinned, what the
game page's "Select executable" writes; the library entry itself is the app's (it comes from the
catalog and the account), so a game missing from it is only reported.
"""

import fcntl
import json
import sys
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path

import plyvel

PREFIX = b"!downloadSources!"  # abstract-level's sublevel encoding: !<name>!<key>
PREFERENCES = b"userPreferences"  # a root key, outside any sublevel
GAMES = b"!games!"  # one key per library entry: !games!<shop>:<objectId>
UA = "hydralauncher-sync"  # urllib's default User-Agent is refused by some CDNs


def now():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def request(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def catalog_urls(query):
    """Every page of the library.hydra.wiki catalog the query selects, NSFW always left out."""
    parts = urllib.parse.urlsplit(query)
    params = dict(urllib.parse.parse_qsl(parts.query))
    urls, page, pages = [], 1, 1
    while page <= pages:
        params["page"] = str(page)
        answer = request(parts._replace(query=urllib.parse.urlencode(params)).geturl())
        urls += [s["url"] for s in answer["sources"] if "NSFW" not in s["status"]]
        pages, page = answer["totalPages"], page + 1
    return urls


def sync_sources(db, declared):
    """Remove what is not declared, add what is missing."""
    current = {json.loads(v)["url"]: k for k, v in db.iterator(prefix=PREFIX)}

    for url, key in current.items():
        if url not in declared:
            db.delete(key)
            print(f"hydralauncher-sync: removed {url}")

    for url in declared:
        if url in current:
            continue
        source = {"id": uuid.uuid4().hex, "name": url, "url": url}
        source |= {"status": "PENDING_MATCHING", "downloadCount": 0, "createdAt": now()}
        db.put(PREFIX + source["id"].encode(), json.dumps(source).encode())
        print(f"hydralauncher-sync: added {url}")


def sync_games(db, executables):
    """Pin each declared game's executable. Returns how many are not in the library yet."""
    missing = 0
    for game_id, path in executables.items():
        raw = db.get(GAMES + game_id.encode())
        if raw is None:
            print(f"hydralauncher-sync: {game_id} is not in the library; add it in Hydra first", file=sys.stderr)
            missing += 1
            continue
        game = json.loads(raw)
        if game.get("executablePath") == path:
            continue
        game.update(executablePath=path, executablePathUpdatedAt=now())
        db.put(GAMES + game_id.encode(), json.dumps(game).encode())
        print(f"hydralauncher-sync: {game.get('title', game_id)} runs {path}")
    return missing


def open_db(path):
    """The DB, or None while the app has it open: a second launch only focuses the running window."""
    path.mkdir(parents=True, exist_ok=True)
    # Hydra 5 (rusty-leveldb) holds LOCK with flock, which plyvel's fcntl lock does NOT see: both
    # would write at once and corrupt the library. So this takes the flock too, until it exits.
    lock = open(path / "LOCK", "a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return plyvel.DB(str(path), create_if_missing=True), lock
    except (BlockingIOError, plyvel.IOError):
        return None, lock


def main():
    config_file, native, legacy = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    with open(config_file) as f:
        config = json.load(f)

    # Hydra 5 imports the 4.x data only while it has no DB of its own, so creating one here would
    # lose the library. Until that first start the 4.x DB gets the sync, and the import carries it.
    imported = (native / "CURRENT").exists() or not (legacy / "CURRENT").exists()

    # Asked BEFORE the DB: a catalog that does not answer must not read as "declare nothing" and
    # wipe the sources. It only skips them; the preferences are local and are pinned regardless.
    try:
        excluded = set(config.get("exclude", []))
        declared = [u for u in catalog_urls(config["catalog"]) if u not in excluded] + config["extra"]
    except Exception as e:
        print(f"hydralauncher-sync: the catalog did not answer, sources skipped: {e}", file=sys.stderr)
        declared = None

    db, _lock = open_db(native if imported else legacy)
    if db is None:
        print("hydralauncher-sync: Hydra is running, skipped", file=sys.stderr)
        return 0

    with db:
        prefs = json.loads(db.get(PREFERENCES) or b"{}")
        drift = {k: v for k, v in config["preferences"].items() if prefs.get(k) != v}
        if drift:
            db.put(PREFERENCES, json.dumps(prefs | drift).encode())
            for key, value in drift.items():
                print(f"hydralauncher-sync: {key} set to {value}")

        if declared is not None:
            sync_sources(db, declared)
        missing = sync_games(db, config.get("executables", {}))

    return 1 if declared is None or missing else 0


if __name__ == "__main__":
    sys.exit(main())
