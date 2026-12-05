"""Discover World of Warcraft SavedVariables files across standard platforms."""

from __future__ import annotations

import glob
import os
import sys
from pathlib import Path

from .parser import SVError

SV_FILENAMES = ("WoWState.lua",)


def _candidate_wow_roots(extra_roots: list[Path] | None = None, defaults: bool = True) -> list[Path]:
    roots: list[Path] = []
    if extra_roots:
        roots.extend(p.expanduser() for p in extra_roots)
    if not defaults:
        return roots
    env_wow = os.environ.get("WOW_DIR")
    if env_wow:
        roots.append(Path(env_wow).expanduser())

    home = Path.home()
    roots.extend([
        Path("/Applications/World of Warcraft"),
        home / "Applications" / "World of Warcraft",
        home / "Games" / "World of Warcraft",
        home / "Games" / "battlenet" / "drive_c" / "Program Files (x86)" / "World of Warcraft",
        home / ".wine" / "drive_c" / "Program Files (x86)" / "World of Warcraft",
        Path("C:/Program Files (x86)/World of Warcraft"),
        Path("C:/Program Files/World of Warcraft"),
        Path("D:/Program Files (x86)/World of Warcraft"),
        Path("D:/Games/World of Warcraft"),
    ])

    for pattern in (
        "/Volumes/*/Games/World of Warcraft",
        "/Volumes/*/World of Warcraft",
        str(home / ".local/share/Steam/steamapps/compatdata/*/pfx/drive_c/Program Files (x86)/World of Warcraft"),
    ):
        for match in sorted(glob.glob(pattern)):
            roots.append(Path(match))

    # Deduplicate while preserving priority order.
    unique: list[Path] = []
    seen: set[str] = set()
    for root in roots:
        key = str(root)
        if key not in seen:
            seen.add(key)
            unique.append(root)
    return unique


def _account_dirs(root: Path) -> list[Path]:
    """Return WTF/Account directories directly under root or under any flavor subfolder."""
    dirs: list[Path] = []
    direct = root / "WTF" / "Account"
    try:
        if direct.is_dir():
            dirs.append(direct)
    except OSError:
        pass

    try:
        children = sorted(root.iterdir())
    except OSError:
        children = []

    for child in children:
        try:
            if not child.is_dir():
                continue
            acct_dir = child / "WTF" / "Account"
            if acct_dir.is_dir():
                dirs.append(acct_dir)
        except OSError:
            continue
    return dirs


def discover_sv_files(extra_roots: list[Path] | None = None, defaults: bool = True) -> list[Path]:
    """Find WoWState SavedVariables files, newest first."""
    found: list[tuple[float, Path]] = []
    seen: set[Path] = set()

    for root in _candidate_wow_roots(extra_roots, defaults=defaults):
        try:
            if not root.is_dir():
                continue
        except OSError:
            continue

        for acct_dir in _account_dirs(root):
            try:
                accounts = list(acct_dir.iterdir())
            except OSError:
                continue

            for acct in accounts:
                try:
                    if not acct.is_dir():
                        continue
                except OSError:
                    continue
                sv_dir = acct / "SavedVariables"
                for filename in SV_FILENAMES:
                    candidate = sv_dir / filename
                    try:
                        if candidate.is_file():
                            resolved = candidate.resolve()
                            if resolved not in seen:
                                seen.add(resolved)
                                found.append((candidate.stat().st_mtime, candidate))
                    except OSError:
                        continue

    found.sort(key=lambda item: item[0], reverse=True)
    return [item[1] for item in found]


def _pick_newest(found: list[Path]) -> Path:
    if len(found) > 1:
        print(f"Note: multiple SavedVariables found; using newest: {found[0]}", file=sys.stderr)
    return found[0]


def _resolve_dir(directory: Path) -> Path:
    """Find WoWState.lua inside a SavedVariables, account, flavor, or WoW root folder."""
    for candidate in (directory / SV_FILENAMES[0], directory / "SavedVariables" / SV_FILENAMES[0]):
        if candidate.is_file():
            return candidate
    found = discover_sv_files(extra_roots=[directory], defaults=False)
    if not found:
        # Account folder: <dir>/<account>/SavedVariables/WoWState.lua
        found = sorted(
            (p for p in directory.glob(f"*/SavedVariables/{SV_FILENAMES[0]}") if p.is_file()),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
    if not found:
        raise SVError(f"No {SV_FILENAMES[0]} found under directory: {directory}")
    return _pick_newest(found)


def resolve_sv_path(explicit: str | None = None) -> Path:
    """Resolve the SavedVariables file from a CLI path (file or folder), WOW_STATE_SV, or discovery."""
    chosen = explicit or os.environ.get("WOW_STATE_SV")
    if chosen:
        path = Path(chosen).expanduser()
        return _resolve_dir(path) if path.is_dir() else path

    discovered = discover_sv_files()
    if discovered:
        return _pick_newest(discovered)

    raise SVError(
        "No WoWState SavedVariables file found. Pass a file or WoW folder path, set "
        "WOW_STATE_SV, or log out / /reload in-game so WoW writes WoWState.lua."
    )
