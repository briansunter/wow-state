"""Tests for wow_state.archive."""

from __future__ import annotations

import json
import os
from pathlib import Path

import pytest

from wow_state.archive import HASH_NAME, archive_snapshot, main
from wow_state.parser import LuaSyntaxError


def test_archive_creates_sidecar_and_skips_unchanged(tmp_path: Path) -> None:
    src = tmp_path / "WoWState.lua"
    dest = tmp_path / "history"
    src.write_text('WoWStateDB = { version = 1, lastKey = "Lyra - Azeroth" }\n', encoding="utf-8")
    os.utime(src, (1794100000, 1794100000))

    assert archive_snapshot(src, dest) == 0
    lua_files = list(dest.glob("WoWState-*.lua"))
    json_files = list(dest.glob("WoWState-*.json"))
    assert len(lua_files) == 1
    assert len(json_files) == 1
    assert (dest / HASH_NAME).is_file()

    parsed = json.loads(json_files[0].read_text(encoding="utf-8"))
    assert parsed["WoWStateDB"]["lastKey"] == "Lyra - Azeroth"

    # Re-running with identical data skips archiving
    assert archive_snapshot(src, dest) == 0
    assert len(list(dest.glob("WoWState-*.lua"))) == 1


def test_archive_ignores_bootstrap_carrier_in_hash_and_output(tmp_path: Path) -> None:
    src = tmp_path / "WoWState.lua"
    dest = tmp_path / "history"
    base_data = 'WoWStateDB = { version = 1, characters = { ["Lyra - Azeroth"] = { level = 13 } } }\n'
    src.write_text(base_data, encoding="utf-8")
    assert archive_snapshot(src, dest) == 0

    # Appending WOWSTATE_BOOTSTRAP_V1 must NOT change the content hash or create a second archive.
    src.write_text(
        base_data + "\n\n-- WOWSTATE_BOOTSTRAP_V1\npcall(function() local x = 1 end)\n",
        encoding="utf-8",
    )
    assert archive_snapshot(src, dest) == 0
    lua_files = list(dest.glob("WoWState-*.lua"))
    assert len(lua_files) == 1
    assert "WOWSTATE_BOOTSTRAP_V1" not in lua_files[0].read_text(encoding="utf-8")


def test_archive_same_second_collision_suffix(tmp_path: Path) -> None:
    src = tmp_path / "WoWState.lua"
    dest = tmp_path / "history"
    src.write_text("WoWStateDB = { version = 1 }\n", encoding="utf-8")
    os.utime(src, (1794100000, 1794100000))
    assert archive_snapshot(src, dest) == 0

    # Different content with the exact same mtime second gets -2 suffix
    src.write_text("WoWStateDB = { version = 2 }\n", encoding="utf-8")
    os.utime(src, (1794100000, 1794100000))
    assert archive_snapshot(src, dest) == 0

    names = {p.name for p in dest.glob("WoWState-*.lua")}
    assert len(names) == 2
    assert any(n.endswith("-2.lua") for n in names)


def test_archive_broken_lua_does_not_write_last_hash(tmp_path: Path) -> None:
    src = tmp_path / "WoWState.lua"
    dest = tmp_path / "history"
    src.write_text("WoWStateDB = { broken = ", encoding="utf-8")

    with pytest.raises(LuaSyntaxError):
        archive_snapshot(src, dest)

    assert not (dest / HASH_NAME).exists()
    assert not list(dest.glob("WoWState-*.lua"))


def test_archive_cli_missing_source_succeeds_quietly(tmp_path: Path) -> None:
    missing = tmp_path / "WoWState.lua"
    dest = tmp_path / "history"
    assert main(["--source", str(missing), "--dest", str(dest)]) == 0
    assert not dest.exists()
