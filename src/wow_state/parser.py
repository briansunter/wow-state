"""Recursive-descent parser for World of Warcraft SavedVariables Lua files."""

from __future__ import annotations

import math
import re
from pathlib import Path
from typing import Any

DB_GLOBAL_NAMES = ("WoWStateDB",)

BOOTSTRAP_MARKER_RE = re.compile(
    r"(?:^|(?:\r?\n)+)[ \t]*--[ \t]*WOWSTATE_BOOTSTRAP_V\d+\b"
)

_IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_NUMBER_RE = re.compile(
    r"[+-]?(?:0[xX][0-9a-fA-F]+|"
    r"(?:[0-9]+\.[0-9]*|\.[0-9]+|[0-9]+)(?:[eE][+-]?[0-9]+)?)"
)
_LONG_OPEN_RE = re.compile(r"\[(=*)\[")
# Windows CRT spellings of non-finite floats: "nan(ind)", "1.#INF", "-1.#IND".
_NAN_SUFFIX_RE = re.compile(r"\([A-Za-z0-9_]*\)")
_MSVC_SPECIAL_RE = re.compile(r"#([A-Za-z]+)")


class SVError(Exception):
    """An expected, user-facing failure (reported without a traceback)."""


class LuaSyntaxError(SVError):
    """The SavedVariables file is not valid Lua table syntax."""


def strip_bootstrap(text: str) -> str:
    """Strip UTF-8 BOM and any appended SavedVariables bootstrap carrier block."""
    text = text.lstrip("\ufeff")
    match = BOOTSTRAP_MARKER_RE.search(text)
    if match:
        prefix = text[:match.start()].rstrip("\r\n")
        text = f"{prefix}\n" if prefix else ""
    return text


class LuaTableParser:
    """Recursive-descent parser for the Lua subset WoW uses in SavedVariables.

    Handles: global assignments, ["key"] / [n] / bare-name keys, implicit
    sequence entries, nested tables, quoted strings (with Lua escapes including
    decimal \\ddd byte escapes WoW uses for UTF-8), long strings [[...]],
    decimal/hex/float numbers, inf/nan literals, booleans, nil, trailing
    commas/semicolons, and -- / --[[ ]] comments.
    """

    def __init__(self, text: str) -> None:
        self.text = text
        self.n = len(text)
        self.i = 0

    def error(self, msg: str) -> LuaSyntaxError:
        line = self.text.count("\n", 0, self.i) + 1
        last_nl = self.text.rfind("\n", 0, self.i)
        col = self.i - (last_nl + 1) + 1
        return LuaSyntaxError(f"line {line}, col {col}: {msg}")

    def peek(self) -> str:
        return self.text[self.i] if self.i < self.n else ""

    def skip(self) -> None:
        """Skip whitespace and Lua comments."""
        while self.i < self.n:
            ch = self.text[self.i]
            if ch.isspace():
                self.i += 1
                continue
            if self.text.startswith("--", self.i):
                self.i += 2
                long_open = _LONG_OPEN_RE.match(self.text, self.i)
                if long_open:
                    close = "]" + long_open.group(1) + "]"
                    start = long_open.end()
                    end = self.text.find(close, start)
                    if end == -1:
                        raise self.error("unterminated long comment")
                    self.i = end + len(close)
                else:
                    end = self.text.find("\n", self.i)
                    self.i = self.n if end == -1 else end
                continue
            break

    def parse_document(self) -> dict[str, Any]:
        doc: dict[str, Any] = {}
        while True:
            self.skip()
            if self.i >= self.n:
                break
            m = _IDENT_RE.match(self.text, self.i)
            if not m:
                raise self.error("expected a global variable name")
            name = m.group(0)
            self.i = m.end()
            self.skip()
            if self.peek() != "=":
                raise self.error(f"expected '=' after global {name!r}")
            self.i += 1
            self.skip()
            doc[name] = self.parse_value()
            self.skip()
            if self.peek() == ";":
                self.i += 1
        return doc

    def parse_value(self) -> Any:
        self.skip()
        ch = self.peek()
        if ch == "":
            raise self.error("unexpected end of file while expecting a value")
        if ch == "{":
            return self.parse_table()
        if ch in "\"'":
            return self.parse_string()
        if ch == "[":
            long_open = _LONG_OPEN_RE.match(self.text, self.i)
            if long_open:
                return self.parse_long_string(long_open)
        if ch in "+-":
            next_ch = self.text[self.i + 1 : self.i + 2]
            if next_ch and (next_ch.isdigit() or next_ch == "."):
                return self.parse_number()
            if self.text[self.i : self.i + 4].lower() in ("+inf", "-inf", "+nan", "-nan"):
                return self.parse_special_float()
        if ch in ".0123456789":
            return self.parse_number()
        m = _IDENT_RE.match(self.text, self.i)
        if m:
            word = m.group(0)
            self.i = m.end()
            if word == "true":
                return True
            if word == "false":
                return False
            if word == "nil":
                return None
            low = word.lower()
            if low == "inf":
                return math.inf
            if low == "nan":
                self._skip_nan_suffix()
                return math.nan
            raise self.error(f"unexpected identifier {word!r} where a value was expected")
        raise self.error(f"unexpected character {ch!r}")

    def parse_special_float(self) -> float:
        sign = -1.0 if self.text[self.i] == "-" else 1.0
        self.i += 1
        m = _IDENT_RE.match(self.text, self.i)
        if not m:
            raise self.error("malformed float literal")
        word = m.group(0).lower()
        self.i = m.end()
        if word == "inf":
            return math.copysign(math.inf, sign)
        if word == "nan":
            self._skip_nan_suffix()
            return math.nan
        raise self.error(f"unexpected identifier {word!r}")

    def _skip_nan_suffix(self) -> None:
        m = _NAN_SUFFIX_RE.match(self.text, self.i)
        if m:
            self.i = m.end()

    def parse_long_string(self, long_open: re.Match[str]) -> str:
        close = "]" + long_open.group(1) + "]"
        start = long_open.end()
        # Lua 5.1 strips one immediate newline right after the opening bracket.
        if self.text.startswith("\r\n", start):
            start += 2
        elif self.text.startswith("\n", start):
            start += 1
        end = self.text.find(close, start)
        if end == -1:
            raise self.error("unterminated long string")
        self.i = end + len(close)
        return self.text[start:end]

    def parse_number(self) -> Any:
        m = _NUMBER_RE.match(self.text, self.i)
        if not m:
            raise self.error("malformed number")
        token = m.group(0)
        self.i = m.end()
        special = _MSVC_SPECIAL_RE.match(self.text, self.i)
        if special:
            self.i = special.end()
            if special.group(1).upper() == "INF":
                return -math.inf if token.startswith("-") else math.inf
            return math.nan
        low = token.lower()
        if low.startswith(("0x", "+0x", "-0x")):
            return int(token, 16)
        if any(c in token for c in ".eE"):
            return float(token)
        return int(token)

    def parse_string(self) -> str:
        quote = self.peek()
        self.i += 1
        # Accumulate bytes so that the \ddd escapes WoW emits for UTF-8
        # multi-byte characters can be decoded correctly at the end.
        buf = bytearray()
        while self.i < self.n:
            ch = self.text[self.i]
            if ch == quote:
                self.i += 1
                return buf.decode("utf-8", errors="replace")
            if ch == "\\":
                self.i += 1
                if self.i >= self.n:
                    raise self.error("unterminated escape sequence")
                esc = self.text[self.i]
                self.i += 1
                self._append_escape(buf, esc)
            else:
                buf.extend(ch.encode("utf-8"))
                self.i += 1
        raise self.error("unterminated string")

    def _append_escape(self, buf: bytearray, esc: str) -> None:
        simple = {
            "a": b"\a", "b": b"\b", "f": b"\f", "n": b"\n", "r": b"\r",
            "t": b"\t", "v": b"\v", "\\": b"\\", '"': b'"', "'": b"'",
        }
        if esc in simple:
            buf.extend(simple[esc])
            return
        if esc == "\n":
            buf.extend(b"\n")
            return
        if esc == "\r":
            buf.extend(b"\n")
            if self.peek() == "\n":
                self.i += 1
            return
        if esc == "x":
            m = re.match(r"[0-9a-fA-F]{2}", self.text[self.i : self.i + 2])
            if m:
                buf.append(int(m.group(0), 16))
                self.i += 2
                return
        if esc == "u" and self.peek() == "{":
            end = self.text.find("}", self.i)
            if end != -1:
                try:
                    buf.extend(chr(int(self.text[self.i + 1 : end], 16)).encode("utf-8"))
                except (ValueError, OverflowError):
                    pass
                self.i = end + 1
                return
        if esc in "0123456789":  # \ddd decimal byte escape (Lua 5.1 / WoW)
            digits = esc
            while len(digits) < 3 and self.i < self.n and self.text[self.i] in "0123456789":
                digits += self.text[self.i]
                self.i += 1
            buf.append(int(digits) % 256)
            return
        if esc == "z":  # Lua 5.2+: skip following whitespace
            while self.peek().isspace():
                self.i += 1
            return
        buf.extend(esc.encode("utf-8"))

    def parse_table(self) -> dict[Any, Any]:
        self.i += 1  # consume '{'
        table: dict[Any, Any] = {}
        seq = 1
        while True:
            self.skip()
            ch = self.peek()
            if ch == "":
                raise self.error("unterminated table")
            if ch == "}":
                self.i += 1
                return table

            explicit = False
            if ch == "[":
                self.i += 1
                self.skip()
                key = self.parse_value()
                if isinstance(key, dict) or key is None:
                    raise self.error("table keys must be strings, numbers, or booleans")
                self.skip()
                if self.peek() != "]":
                    raise self.error("expected ']' after table key")
                self.i += 1
                self.skip()
                if self.peek() != "=":
                    raise self.error("expected '=' after table key")
                self.i += 1
                self.skip()
                value = self.parse_value()
                explicit = True
            else:
                m = _IDENT_RE.match(self.text, self.i)
                if m:
                    k = m.end()
                    while k < self.n and self.text[k].isspace():
                        k += 1
                    if k < self.n and self.text[k] == "=":
                        key = m.group(0)
                        self.i = k + 1
                        self.skip()
                        value = self.parse_value()
                        explicit = True
                if not explicit:
                    while seq in table:
                        seq += 1
                    key = seq
                    seq += 1
                    value = self.parse_value()

            table[key] = value
            self.skip()
            sep = self.peek()
            if sep in (",", ";"):
                self.i += 1
            elif sep == "}":
                self.i += 1
                return table
            elif sep == "":
                raise self.error("unterminated table")
            else:
                raise self.error(f"expected ',' or '}}' after table entry, got {sep!r}")


def normalize_arrays(value: Any) -> Any:
    """Recursively convert contiguous 1-based Lua integer dicts into Python lists."""
    if isinstance(value, list):
        return [normalize_arrays(v) for v in value]
    if not isinstance(value, dict):
        return value
    if not value:
        return {}
    keys = list(value.keys())
    if all(isinstance(k, int) and not isinstance(k, bool) for k in keys):
        n = len(keys)
        if set(keys) == set(range(1, n + 1)):
            return [normalize_arrays(value[i]) for i in range(1, n + 1)]
    return {k: normalize_arrays(v) for k, v in value.items()}


def sanitize_for_json(value: Any) -> Any:
    """Replace non-finite floats (inf/-inf/nan) with None for strict RFC 8259 JSON."""
    if isinstance(value, float):
        return value if math.isfinite(value) else None
    if isinstance(value, list):
        return [sanitize_for_json(v) for v in value]
    if isinstance(value, dict):
        return {k: sanitize_for_json(v) for k, v in value.items()}
    return value


def find_db_table(doc: dict[str, Any]) -> tuple[str | None, dict[str, Any] | None]:
    """Return (global_name, db_table) for WoWStateDB if present."""
    for name in DB_GLOBAL_NAMES:
        value = doc.get(name)
        if isinstance(value, dict):
            return name, value
    return None, None


def read_sv(path: str | Path) -> dict[str, Any]:
    """Read and parse a SavedVariables file, raising SVError on expected failures."""
    path_str = str(path)
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except FileNotFoundError:
        raise SVError(f"SavedVariables file not found: {path_str}")
    except IsADirectoryError:
        raise SVError(f"Expected a file but found a directory: {path_str}")
    except OSError as exc:
        raise SVError(f"Cannot read SavedVariables file {path_str}: {exc}")

    text = strip_bootstrap(text)
    if not text.strip():
        raise SVError(f"SavedVariables file is empty: {path_str}")

    doc = LuaTableParser(text).parse_document()
    if not doc:
        raise SVError(f"SavedVariables file contains no Lua assignments: {path_str}")
    return doc
