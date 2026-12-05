"""Stdlib-only parser, reader, discovery, and archiver for WoWState SavedVariables."""

from __future__ import annotations

__version__ = "1.1.2"

from .discovery import discover_sv_files, resolve_sv_path
from .parser import (
    DB_GLOBAL_NAMES,
    LuaSyntaxError,
    LuaTableParser,
    SVError,
    find_db_table,
    normalize_arrays,
    read_sv,
    sanitize_for_json,
    strip_bootstrap,
)
from .reader import (
    AI_SECTIONS,
    build_ai_snapshot,
    format_summary,
    select_character,
)

__all__ = [
    "AI_SECTIONS",
    "DB_GLOBAL_NAMES",
    "LuaSyntaxError",
    "LuaTableParser",
    "SVError",
    "__version__",
    "build_ai_snapshot",
    "discover_sv_files",
    "find_db_table",
    "format_summary",
    "normalize_arrays",
    "read_sv",
    "resolve_sv_path",
    "sanitize_for_json",
    "select_character",
    "strip_bootstrap",
]
