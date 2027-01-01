"""Cache the icon of every game in Hydra's library for the bar: docs/notes/apps/hydralauncher.md

Hydra keeps each game's icon as a URL in its LevelDB and never installs it into the icon theme. This
writes one PNG per icon, named after its URL, plus an `index.json` mapping `<shop>:<id>` to the file,
which the shell watches (quickshell/data/GameIcons.qml). It runs at login and at every game start.
"""

import hashlib
import io
import json
import shutil
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

import plyvel
from PIL import Image

GAMES = b"!games!"  # one key per library entry: !games!<shop>:<objectId>
UA = "hydralauncher-icons"  # urllib's default User-Agent is refused by some CDNs
# The library names Steam's older CDN, which lost some icons (Clair Obscur, 404 on 01/01/2027); the
# newer host serves the same paths, all 27 games that day.
OLD_CDN = "https://cdn.cloudflare.steamstatic.com/steamcommunity/public/images/"
CDN = "https://shared.steamstatic.com/community_assets/images/"
SIZE = 64  # px: the largest the shell draws is 24, at any scale


def library(db_dir):
    """Every game by key. Read from a COPY: Hydra holds the DB, and opening it would write to it."""
    for attempt in range(5):
        with tempfile.TemporaryDirectory() as tmp:
            try:
                copy = shutil.copytree(db_dir, Path(tmp) / "db", ignore=shutil.ignore_patterns("LOCK"))
                with plyvel.DB(str(copy)) as db:
                    return {k[len(GAMES):].decode(): json.loads(v) for k, v in db.iterator(prefix=GAMES)}
            except (shutil.Error, OSError, plyvel.Error) as e:
                error = e  # copied in the middle of a compaction: the next copy is whole
        time.sleep(1)
    raise SystemExit(f"hydralauncher-icons: the library could not be read: {error}")


def fetch(url):
    if url.startswith("local:"):  # an image picked in the app
        return Path(url.removeprefix("local:")).read_bytes()
    if not url.startswith("https://"):
        raise ValueError("not an https or local: address")
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=15) as resp:
        return resp.read()


def cached(url, out):
    """The PNG of this icon, made once: a game whose icon changes has a new URL, so a new file."""
    png = out / f"{hashlib.sha256(url.encode()).hexdigest()[:16]}.png"
    if not png.exists():
        image = Image.open(io.BytesIO(fetch(url))).convert("RGBA")  # an .ico opens at its largest
        image.thumbnail((SIZE, SIZE), Image.Resampling.LANCZOS)
        partial = png.with_suffix(".part")
        image.save(partial, "PNG")
        partial.replace(png)
    return png


def main():
    db_dir, out = Path(sys.argv[1]), Path(sys.argv[2])
    if not (db_dir / "CURRENT").exists():
        return  # Hydra has never run here
    out.mkdir(parents=True, exist_ok=True)

    index = {}
    for key, game in library(db_dir).items():
        # The icon chosen in the app wins; the catalog's stands in when it cannot be read.
        catalog = (game.get("iconUrl") or "").replace(OLD_CDN, CDN)
        for url in filter(None, (game.get("customIconUrl"), catalog)):
            try:
                index[key] = str(cached(url, out))
                break
            except Exception as e:  # one bad icon must not cost the others; the next run retries
                print(f"hydralauncher-icons: {game.get('title', key)}: {e}", file=sys.stderr)

    partial = out / "index.part"
    partial.write_text(json.dumps(index, indent=2, sort_keys=True))
    partial.replace(out / "index.json")
    for png in out.glob("*.png"):
        if str(png) not in index.values():
            png.unlink()


if __name__ == "__main__":
    main()
