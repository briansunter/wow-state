#!/usr/bin/env python3
"""Keep MuseState SavedVariables snapshot history outside the game.

World of Warcraft rewrites SavedVariables/MuseState6.lua on every flush
(logout / reload), so the previous snapshot is lost. This script copies each
*changed* version into a history folder before the next flush overwrites it,
and writes a parsed JSON sidecar next to it using read_state.py.

Standard library only, safe to run repeatedly (launchd-friendly) and
idempotent: a sha256 of the source is compared with history/.last_hash and
unchanged input is skipped. The hash file is written LAST, so a crash part-way
through archiving can never mark unarchived content as already seen.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

DEFAULT_SOURCE = (
    "/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/"
    "315367748#1/SavedVariables/MuseState6.lua"
)
_HERE = Path(__file__).resolve().parent
DEFAULT_DEST = str(_HERE / "history")
READ_STATE = _HERE / "read_state.py"
HASH_NAME = ".last_hash"
_CHUNK = 65536


def _log(msg: str) -> None:
    stamp = _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    print(f"[{stamp}] {msg}", flush=True)


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(_CHUNK), b""):
            h.update(chunk)
    return h.hexdigest()


def _tmp_for(path: Path) -> Path:
    return path.with_name(f".{path.name}.{os.getpid()}.tmp")


def _atomic_write_bytes(path: Path, data: bytes) -> None:
    tmp = _tmp_for(path)
    try:
        with open(tmp, "wb") as fh:
            fh.write(data)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp, path)
    finally:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass


def _atomic_copy(src: Path, dst: Path) -> None:
    tmp = _tmp_for(dst)
    try:
        shutil.copy2(src, tmp)  # preserves the source mtime
        os.replace(tmp, dst)
    finally:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass


def _parse_json_sidecar(archive: Path) -> str:
    """Run read_state.py on the archived copy and return valid JSON text."""
    if not READ_STATE.is_file():
        raise RuntimeError(f"read_state.py not found next to this script: {READ_STATE}")
    env = dict(os.environ, PYTHONIOENCODING="utf-8")
    proc = subprocess.run(
        [sys.executable, str(READ_STATE), str(archive)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=env,
    )
    if proc.returncode != 0:
        detail = (proc.stderr or "").strip() or "no stderr"
        raise RuntimeError(f"read_state.py failed ({proc.returncode}): {detail}")
    try:
        json.loads(proc.stdout)  # never write a broken sidecar
    except ValueError as exc:
        raise RuntimeError(f"read_state.py produced invalid JSON: {exc}")
    return proc.stdout


def _archive(source: Path, dest: Path, digest: str) -> int:
    dest.mkdir(parents=True, exist_ok=True)
    mtime = source.stat().st_mtime
    stamp = _dt.datetime.fromtimestamp(mtime).strftime("%Y%m%d-%H%M%S")
    stamp_text = _dt.datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M:%S")

    # Pick a filename. Reuse an existing archive holding identical bytes (this
    # is a retry after a crash); otherwise use the first free -N suffixed name
    # so two flushes inside the same second do not clobber each other.
    candidate = dest / f"MuseState-{stamp}.lua"
    n = 1
    while candidate.exists():
        if _sha256(candidate) == digest:
            break
        n += 1
        candidate = dest / f"MuseState-{stamp}-{n}.lua"
    archive = candidate

    created = not archive.exists()
    if created:
        _atomic_copy(source, archive)

    json_path = archive.with_suffix(".json")
    payload = _parse_json_sidecar(archive)
    _atomic_write_bytes(json_path, payload.encode("utf-8"))

    # LAST write: until .last_hash is updated, a re-run will redo (or reuse)
    # this archive instead of silently skipping the content.
    _atomic_write_bytes(dest / HASH_NAME, (digest + "\n").encode("ascii"))

    verb = "archived" if created else "reused"
    _log(
        f"{verb} {archive.name} + {json_path.name} "
        f"(sha256 {digest}, source mtime {stamp_text})"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Archive changed MuseState SavedVariables snapshots + JSON sidecars."
    )
    ap.add_argument(
        "--source", default=DEFAULT_SOURCE,
        help=f"SavedVariables MuseState.lua (default: {DEFAULT_SOURCE})",
    )
    ap.add_argument(
        "--dest", default=DEFAULT_DEST,
        help=f"history folder (default: {DEFAULT_DEST})",
    )
    args = ap.parse_args(argv)
    source = Path(args.source).expanduser()
    dest = Path(args.dest).expanduser()

    try:
        if not source.is_file():
            _log(
                f"no snapshot yet: {source} not found "
                "(waiting for the first in-game flush)"
            )
            return 0

        digest = _sha256(source)
        hash_path = dest / HASH_NAME
        if hash_path.is_file():
            try:
                prior = hash_path.read_text(encoding="utf-8").strip()
            except OSError:
                prior = None
            if prior == digest:
                _log(f"unchanged: {source} (sha256 {digest}) already archived")
                return 0

        return _archive(source, dest, digest)
    except (OSError, RuntimeError) as exc:
        print(f"archive_history: {exc}", file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    sys.exit(main())
