#!/usr/bin/env python3
import hashlib
import os
import shutil
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit


def snapshot(cache, destination, urls, manifest):
    cache, destination = Path(cache), Path(destination)
    destination.mkdir(parents=True, exist_ok=True)
    names = set()
    for line in Path(urls).read_text().splitlines():
        if not line.startswith(("https://", "http://", "file://")):
            raise ValueError(f"unexpected pacman URL: {line}")
        name = unquote(Path(urlsplit(line).path).name)
        if not name.endswith(".pkg.tar.zst") or "/" in name or name in (".", ".."):
            raise ValueError(f"unexpected package filename: {name}")
        names.add(name)
    if not names:
        raise ValueError("pacman resolved no packages")
    for stale in destination.glob("*.pkg.tar.*"):
        if stale.name not in names:
            stale.unlink()
    rows = []
    for name in sorted(names):
        source, target = cache / name, destination / name
        if not source.is_file():
            raise ValueError(f"pacman did not download {name}")
        if not target.exists() or source.stat().st_mtime_ns != target.stat().st_mtime_ns:
            if target.exists():
                target.unlink()
            try:
                os.link(source, target)
            except OSError:
                shutil.copy2(source, target)
        with target.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        rows.append(f"{digest}  {name}")
    Path(manifest).write_text("\n".join(rows) + "\n")
    print(f"Bundled {len(rows)} package archives.")


def verify(resolved, *explicit):
    packages = set(Path(resolved).read_text().splitlines())
    missing = set(explicit) - packages
    if missing:
        raise ValueError("offline repository is missing: " + ", ".join(sorted(missing)))
    print(f"Verified {len(packages)} packages in the offline target closure.")


if __name__ == "__main__":
    if sys.argv[1:] and sys.argv[1] == "snapshot":
        snapshot(*sys.argv[2:])
    elif sys.argv[1:] and sys.argv[1] == "verify":
        verify(*sys.argv[2:])
    else:
        raise SystemExit("usage: repo.py snapshot|verify ...")
