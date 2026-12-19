#!/usr/bin/env python3
"""Generates dub-sources.json (flatpak-builder sources) from ../dub.selections.json.

flatpak-builder builds without network access, so every dub dependency is fetched
as an archive beforehand and registered with `dub add-local` during the build.
Run again whenever dub.selections.json changes:  ./generate-dub-sources.py
"""
import hashlib, json, pathlib, urllib.parse, urllib.request

HERE = pathlib.Path(__file__).resolve().parent
selections = json.loads((HERE.parent / "dub.selections.json").read_text())["versions"]

sources, commands = [], []
for name, version in sorted(selections.items()):
    if isinstance(version, dict):
        raise SystemExit(f"{name}: path/repository selections are not supported")
    url = f"https://code.dlang.org/packages/{name}/{urllib.parse.quote(version, safe='')}.zip"
    print("fetching", url)
    req = urllib.request.Request(url, headers={"User-Agent": "flatpak-dub-sources/1.0"})
    with urllib.request.urlopen(req) as r:
        sha = hashlib.sha256(r.read()).hexdigest()
    dest = f"dub-packages/{name}-{version}"
    sources.append({"type": "archive", "url": url, "sha256": sha, "dest": dest, "archive-type": "zip"})
    commands.append(f"dub add-local {dest} {version}")

sources.append({"type": "script", "dest-filename": "dub-add-local.sh", "commands": commands})
(HERE / "dub-sources.json").write_text(json.dumps(sources, indent=2) + "\n")
print(f"wrote dub-sources.json ({len(selections)} packages)")
