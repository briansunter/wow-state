"""Stdlib-only parser, reader, discovery, and archiver for WoWState SavedVariables."""

from __future__ import annotations

__version__ = "1.1.0"

from .discovery import discover_sv_files, resolve_sv_path  # noqa: E402
from .parser import (  # noqa: E402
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
from .reader import (  # noqa: E402
    AI_SECTIONS,
    build_ai_snapshot,
    format_summary,
    select_character,
)

__all__ = [
    "__version__",
    "AI_SECTIONS",
    "DB_GLOBAL_NAMES",
    "SVError",
    "LuaSyntaxError",
    "LuaTableParser",
    "read_sv",
    "strip_bootstrap",
    "normalize_arrays",
    "sanitize_for_json",
    "find_db_table",
    "discover_sv_files",
    "resolve_sv_path",
    "build_ai_snapshot",
    "format_summary",
    "select_character",
]
