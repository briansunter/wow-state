"""Discover World of Warcraft SavedVariables files across standard platforms."""

from __future__ import annotations

import glob
import os
import sys
from pathlib import Path

from .parser import SVError

SV_FILENAMES = (
    "WoWState.lua",
    "MuseState6.lua",
    "MuseState5.lua",
    "MuseState4.lua",
    "MuseState3.lua",
    "MuseState2.lua",
    "MuseState.lua",
)

WOW_FLAVORS = (
    "_retail_",
    "_classic_",
    "_classic_era_",
    "_classic_ptr_",
    "_forever_",
    "_ptr_",
    "_beta_",
)


def _candidate_wow_roots(extra_roots: list[Path] | None = None) -> list[Path]:
    roots: list[Path] = []
    env_wow = os.environ.get("WOW_DIR")
    if env_wow:
        roots.append(Path(env_wow).expanduser())
    if extra_roots:
        roots.extend(p.expanduser() for p in extra_roots)

    home = Path.home()
    roots.extend([
        Path("/Applications/World of Warcraft"),
        home / "Applications" / "World of Warcraft",
        home / "Games" / "World of Warcraft",
        home / "Games" / "battlenet" / "drive_c" / "Program Files (x86)" / "World of Warcraft",
        Path("C:/Program Files (x86)/World of Warcraft"),
        Path("C:/Program Files/World of Warcraft"),
    ])

    for pattern in (
        "/Volumes/*/Games/World of Warcraft",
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


def discover_sv_files(extra_roots: list[Path] | None = None) -> list[Path]:
    """Find WoWState (or legacy MuseState*) SavedVariables files, newest first."""
    found: list[tuple[float, Path]] = []
    seen: set[Path] = set()

    for root in _candidate_wow_roots(extra_roots):
        try:
            if not root.is_dir():
                continue
        except OSError:
            continue

        for flavor in WOW_FLAVORS:
            acct_dir = root / flavor / "WTF" / "Account"
            try:
                if not acct_dir.is_dir():
                    continue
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


def resolve_sv_path(explicit: str | None = None) -> Path:
    """Resolve the SavedVariables file path from CLI arg, env vars, or discovery."""
    if explicit:
        return Path(explicit).expanduser()

    for env_name in ("WOW_STATE_SV", "MUSESTATE_SV"):
        val = os.environ.get(env_name)
        if val:
            return Path(val).expanduser()

    discovered = discover_sv_files()
    if discovered:
        if len(discovered) > 1:
            print(
                f"Note: multiple SavedVariables found; using newest: {discovered[0]}",
                file=sys.stderr,
            )
        return discovered[0]

    raise SVError(
        "No WoWState SavedVariables file found. Pass a file path, set "
        "WOW_STATE_SV, or log out / /reload in-game so WoW writes WoWState.lua."
    )
