"""Release versions must agree across the Python package and the WoW addon."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from wow_state import __version__

ROOT = Path(__file__).resolve().parent.parent


def test_versions_match_everywhere() -> None:
    toc = ROOT / "WoWState" / "WoWState.toc"
    lua = ROOT / "WoWState" / "WoWState.lua"
    if not toc.is_file() or not lua.is_file():
        pytest.skip("addon sources not present (e.g. running from an sdist)")

    pyproject = re.search(r'^version = "([^"]+)"', (ROOT / "pyproject.toml").read_text(encoding="utf-8"), re.MULTILINE)
    toc_version = re.search(r"^## Version:\s*(\S+)", toc.read_text(encoding="utf-8"), re.MULTILINE)
    lua_version = re.search(r'^local ADDON_VERSION = "([^"]+)"', lua.read_text(encoding="utf-8"), re.MULTILINE)

    assert pyproject and pyproject.group(1) == __version__
    assert toc_version and toc_version.group(1) == __version__
    assert lua_version and lua_version.group(1) == __version__
