"""Make Hydra's download sources and preferences match what Nix declares: docs/notes/apps/hydralauncher.md

Hydra keeps the sources in its LevelDB, under the `downloadSources` sublevel, keyed by the id its API
hands out for each URL. This does what the app's own add/remove events do (the API call, then the
put or del), so the app sees a source it could have added itself. The pinned preferences (the
download folder, GameMode, MangoHud, the default Proton) are keys of its `userPreferences`, what
the settings page writes; any other key there stays the app's. Declared games get their
executable pinned, what the game page's "Select executable" writes; the library entry itself is the
app's (it comes from the catalog and the account), so a game missing from it is only reported.
"""

import json
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timezone

import plyvel

# The API the app itself talks to, read from the build (MAIN_VITE_API_URL); unauthenticated here.
API = "https://hydra-api-us-east-1.losbroxas.org"
PREFIX = b"!downloadSources!"  # abstract-level's sublevel encoding: !<name>!<key>
PREFERENCES = b"userPreferences"  # a root key, outside any sublevel
GAMES = b"!games!"  # one key per library entry: !games!<shop>:<objectId>
UA = "hydralauncher-sync"  # urllib's default User-Agent is refused by some CDNs


def request(url, body=None):
    req = urllib.request.Request(
        url,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "User-Agent": UA},
        method="GET" if body is None else "POST",
    )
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
    """Remove what is not declared, register and add what is missing. Returns how many failed."""
    current = {json.loads(v)["url"]: k for k, v in db.iterator(prefix=PREFIX)}

    for url, key in current.items():
        if url not in declared:
            db.delete(key)
            print(f"hydralauncher-sync: removed {url}")

    failed = 0
    for url in declared:
        if url in current:
            continue
        try:
            source = request(f"{API}/download-sources", {"url": url})
        except Exception as e:  # one dead source must not keep the others out
            print(f"hydralauncher-sync: {url}: {e}", file=sys.stderr)
            failed += 1
            continue
        source.update(isRemote=True, createdAt=datetime.now(timezone.utc).isoformat())
        db.put(PREFIX + str(source["id"]).encode(), json.dumps(source).encode())
        print(f"hydralauncher-sync: added {url}")
    return failed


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
        stamp = datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
        game.update(executablePath=path, executablePathUpdatedAt=stamp)
        db.put(GAMES + game_id.encode(), json.dumps(game).encode())
        print(f"hydralauncher-sync: {game.get('title', game_id)} runs {path}")
    return missing


def main():
    db_path, config_file = sys.argv[1], sys.argv[2]
    with open(config_file) as f:
        config = json.load(f)

    # Asked BEFORE the DB: a catalog that does not answer must not read as "declare nothing" and
    # wipe the sources. It only skips them; the preferences are local and are pinned regardless.
    try:
        excluded = set(config.get("exclude", []))
        declared = [u for u in catalog_urls(config["catalog"]) if u not in excluded] + config["extra"]
    except Exception as e:
        print(f"hydralauncher-sync: the catalog did not answer, sources skipped: {e}", file=sys.stderr)
        declared = None

    try:
        db = plyvel.DB(db_path, create_if_missing=True)
    except plyvel.IOError:
        # LevelDB's LOCK: the app is open, and a second launch only focuses it. Next launch, then.
        print("hydralauncher-sync: Hydra is running, skipped", file=sys.stderr)
        return 0

    with db:
        prefs = json.loads(db.get(PREFERENCES) or b"{}")
        drift = {k: v for k, v in config["preferences"].items() if prefs.get(k) != v}
        if drift:
            db.put(PREFERENCES, json.dumps(prefs | drift).encode())
            for key, value in drift.items():
                print(f"hydralauncher-sync: {key} set to {value}")

        failed = 1 if declared is None else sync_sources(db, declared)
        failed += sync_games(db, config.get("executables", {}))

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
