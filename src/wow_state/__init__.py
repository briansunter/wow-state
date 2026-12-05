"""Stdlib-only parser, reader, discovery, and archiver for WoWState SavedVariables."""

from __future__ import annotations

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

__version__ = "1.0.0"

__all__ = [
    "__version__",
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
]
