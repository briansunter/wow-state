"""Archive changed WoWState SavedVariables snapshots with JSON sidecars."""

from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import sys
from pathlib import Path

from . import __version__
from .discovery import resolve_sv_path
from .parser import (
    LuaTableParser,
    SVError,
    normalize_arrays,
    sanitize_for_json,
    strip_bootstrap,
)

HASH_NAME = ".last_hash"


def _log(msg: str) -> None:
    stamp = _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    print(f"[{stamp}] {msg}", flush=True)


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _tmp_for(path: Path) -> Path:
    return path.with_name(f".{path.name}.{os.getpid()}.tmp")


def _atomic_write_bytes(path: Path, data: bytes, mtime: float | None = None) -> None:
    tmp = _tmp_for(path)
    try:
        with open(tmp, "wb") as fh:
            fh.write(data)
            fh.flush()
            os.fsync(fh.fileno())
        if mtime is not None:
            os.utime(tmp, (mtime, mtime))
        os.replace(tmp, path)
    finally:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass


def _render_json_sidecar(clean_text: str, arrays: bool = False) -> str:
    doc = LuaTableParser(clean_text).parse_document()
    if not doc:
        raise SVError("SavedVariables file contains no Lua assignments")
    payload = normalize_arrays(doc) if arrays else doc
    payload = sanitize_for_json(payload)
    return json.dumps(payload, indent=2, ensure_ascii=False, allow_nan=False) + "\n"


def archive_snapshot(
    source: Path,
    dest: Path,
    prefix: str = "WoWState",
    arrays: bool = False,
) -> int:
    """Archive a changed SavedVariables snapshot into dest with a JSON sidecar."""
    if not source.is_file():
        _log(
            f"no snapshot yet: {source} not found "
            "(waiting for the first in-game flush)"
        )
        return 0

    raw_text = source.read_text(encoding="utf-8", errors="replace")
    clean_text = strip_bootstrap(raw_text)
    if not clean_text.strip():
        raise SVError(f"SavedVariables file is empty: {source}")

    clean_bytes = clean_text.encode("utf-8")
    digest = _sha256_bytes(clean_bytes)
    hash_path = dest / HASH_NAME
    if hash_path.is_file():
        try:
            prior = hash_path.read_text(encoding="utf-8").strip()
        except OSError:
            prior = None
        if prior == digest:
            _log(f"unchanged: {source} (sha256 {digest}) already archived")
            return 0

    # Parse before creating any output file so broken input never touches history.
    json_payload = _render_json_sidecar(clean_text, arrays=arrays)

    dest.mkdir(parents=True, exist_ok=True)
    mtime = source.stat().st_mtime
    stamp = _dt.datetime.fromtimestamp(mtime).strftime("%Y%m%d-%H%M%S")
    stamp_text = _dt.datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M:%S")

    candidate = dest / f"{prefix}-{stamp}.lua"
    n = 1
    while candidate.exists():
        if _sha256_bytes(candidate.read_bytes()) == digest:
            break
        n += 1
        candidate = dest / f"{prefix}-{stamp}-{n}.lua"
    archive = candidate

    created = not archive.exists()
    if created:
        _atomic_write_bytes(archive, clean_bytes, mtime=mtime)

    json_path = archive.with_suffix(".json")
    _atomic_write_bytes(json_path, json_payload.encode("utf-8"))

    # Write .last_hash LAST so partial failures never mark unarchived state as seen.
    _atomic_write_bytes(hash_path, (digest + "\n").encode("ascii"))

    verb = "archived" if created else "reused"
    _log(
        f"{verb} {archive.name} + {json_path.name} "
        f"(sha256 {digest}, source mtime {stamp_text})"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    default_dest = os.environ.get("WOW_STATE_HISTORY_DIR", "history")
    ap = argparse.ArgumentParser(
        prog="wow-state-archive",
        description="Archive changed WoWState SavedVariables snapshots + JSON sidecars.",
    )
    ap.add_argument(
        "-V", "--version", action="version", version=f"%(prog)s {__version__}",
    )
    ap.add_argument(
        "--source", default=None,
        help="SavedVariables .lua file (default: WOW_STATE_SV or auto-discover)",
    )
    ap.add_argument(
        "--dest", default=default_dest,
        help=f"history folder (default: {default_dest})",
    )
    ap.add_argument(
        "--prefix", default="WoWState",
        help="archive filename prefix (default: WoWState)",
    )
    ap.add_argument(
        "--arrays", action="store_true",
        help="normalize contiguous 1-based Lua tables into JSON arrays in sidecars",
    )
    args = ap.parse_args(argv)

    try:
        source = resolve_sv_path(args.source)
        dest = Path(args.dest).expanduser()
        return archive_snapshot(source, dest, prefix=args.prefix, arrays=args.arrays)
    except (OSError, SVError, ValueError, RecursionError) as exc:
        print(f"wow-state-archive: {exc}", file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    sys.exit(main())
