#!/usr/bin/env python3
"""Read a World of Warcraft SavedVariables file containing MuseStateDB.

Accepts MuseState6DB (current), MuseState5DB, MuseState4DB, MuseState3DB, MuseState2DB and the
original MuseStateDB. Standard library only. WoW writes SavedVariables as Lua
table constructors; this module parses that subset of Lua 5.1 and either emits
JSON (default) or, with --summary, prints a compact human digest of the latest
character snapshot.

Usage:
    python3 read_state.py [PATH]            # dump the parsed file as JSON
    python3 read_state.py --summary [PATH]  # compact character digest
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from typing import Any

DEFAULT_SV_PATH = (
    "/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/"
    "315367748#1/SavedVariables/MuseState6.lua"
)

# Newest first. Every MuseState generation is still readable.
DB_GLOBAL_NAMES = (
    "MuseState6DB",
    "MuseState5DB",
    "MuseState4DB",
    "MuseState3DB",
    "MuseState2DB",
    "MuseStateDB",
)

_IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_NUMBER_RE = re.compile(
    r"[+-]?(?:0[xX][0-9a-fA-F]+|"
    r"(?:[0-9]+\.[0-9]*|\.[0-9]+|[0-9]+)(?:[eE][+-]?[0-9]+)?)"
)


class SVError(Exception):
    """An expected, user-facing failure (reported without a traceback)."""


class LuaSyntaxError(SVError):
    """The SavedVariables file is not valid Lua table syntax."""


# --------------------------------------------------------------------------- #
# Lua SavedVariables parser
# --------------------------------------------------------------------------- #
class LuaTableParser:
    """Recursive-descent parser for the Lua subset WoW uses in SavedVariables.

    Handles: global assignments, ["key"] / [n] / bare-name keys, implicit
    sequence entries, nested tables, strings (with Lua escapes including the
    decimal \\ddd byte escapes WoW uses for UTF-8), decimal/hex/float numbers,
    booleans, nil, trailing commas / semicolons, and -- / --[[ ]] comments.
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
                long_open = re.match(r"\[(=*)\[", self.text[self.i:])
                if long_open:
                    close = "]" + long_open.group(1) + "]"
                    start = self.i + long_open.end()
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
        if ch in "+-.0123456789":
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
            raise self.error(f"unexpected identifier {word!r} where a value was expected")
        raise self.error(f"unexpected character {ch!r}")

    def parse_number(self) -> Any:
        m = _NUMBER_RE.match(self.text, self.i)
        if not m:
            raise self.error("malformed number")
        token = m.group(0)
        self.i = m.end()
        low = token.lower()
        if low.startswith("0x") or low.startswith("+0x") or low.startswith("-0x"):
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
            m = re.match(r"[0-9a-fA-F]{2}", self.text[self.i:self.i + 2])
            if m:
                buf.append(int(m.group(0), 16))
                self.i += 2
                return
        if esc == "u" and self.peek() == "{":
            end = self.text.find("}", self.i)
            if end != -1:
                try:
                    buf.extend(chr(int(self.text[self.i + 1:end], 16)).encode("utf-8"))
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
        buf.extend(esc.encode("utf-8"))  # unknown escape: keep the character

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
                    # Implicit sequence entry: { val1, val2, ... }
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


def read_sv(path: str) -> dict[str, Any]:
    """Read and parse a SavedVariables file, raising SVError on expected failures."""
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except FileNotFoundError:
        raise SVError(f"SavedVariables file not found: {path}")
    except IsADirectoryError:
        raise SVError(f"Expected a file but found a directory: {path}")
    except OSError as exc:
        raise SVError(f"Cannot read SavedVariables file {path}: {exc}")

    text = text.lstrip("\ufeff")
    # The client executes the SavedVariables file as Lua, and MuseState uses
    # that to keep collecting after the client pins the addon: sv_bootstrap.sh
    # appends a Lua block after the data. Only the data part is parsed here.
    marker = text.find("-- MUSE_BOOTSTRAP_V1")
    if marker >= 0:
        text = text[:marker]
    if not text.strip():
        raise SVError(f"SavedVariables file is empty: {path}")

    doc = LuaTableParser(text).parse_document()
    if not doc:
        raise SVError(f"SavedVariables file contains no Lua assignments: {path}")
    return doc


# --------------------------------------------------------------------------- #
# Summary helpers
# --------------------------------------------------------------------------- #
def _sort_key(k: Any) -> tuple[int, Any]:
    if isinstance(k, bool):
        return (1, str(k))
    if isinstance(k, (int, float)):
        return (0, k)
    return (1, str(k))


def _entries(table: Any) -> list[Any]:
    """Values of a Lua table in stable key order."""
    if not isinstance(table, dict):
        return []
    return [table[k] for k in sorted(table, key=_sort_key)]


def _num(value: Any, default: Any = None) -> Any:
    if isinstance(value, bool):
        return default
    if isinstance(value, (int, float)):
        return value
    return default


def _fmt_duration(seconds: Any) -> str:
    s = _num(seconds)
    if s is None or s < 0:
        return "n/a"
    s = int(s)
    days, rem = divmod(s, 86400)
    hours, rem = divmod(rem, 3600)
    mins, secs = divmod(rem, 60)
    parts = []
    if days:
        parts.append(f"{days}d")
    if hours:
        parts.append(f"{hours}h")
    if mins:
        parts.append(f"{mins}m")
    if secs or not parts:
        parts.append(f"{secs}s")
    return " ".join(parts)


def _fmt_gold(copper: Any) -> str:
    c = _num(copper)
    if c is None:
        return "n/a"
    c = int(c)
    gold, rem = divmod(c, 10000)
    silver, coins = divmod(rem, 100)
    return f"{c / 10000:.4f}g ({gold}g {silver}s {coins}c)"


def _item_label(link: Any) -> str:
    if not isinstance(link, str):
        return ""
    m = re.search(r"\[([^\]]*)\]", link)
    return m.group(1) if m else ""


def _quest_complete(quest: Any) -> bool:
    if not isinstance(quest, dict):
        return False
    value = quest.get("complete", quest.get("isComplete"))
    return value == 1 or value is True or value == "1"


def _db_table(doc: dict) -> dict | None:
    """Return the first MuseState DB table found in a parsed SV document."""
    for name in DB_GLOBAL_NAMES:
        value = doc.get(name)
        if isinstance(value, dict):
            return value
    return None


def _snapshot_stamp(value: Any) -> float:
    """Freshness of a snapshot: dataAt (State5) falls back to collectedAt."""
    if not isinstance(value, dict):
        return -1.0
    for field in ("dataAt", "collectedAt"):
        stamp = _num(value.get(field))
        if stamp is not None:
            return float(stamp)
    return -1.0


def _latest_snapshot(db: dict) -> tuple[Any, Any]:
    chars = db.get("characters")
    if not isinstance(chars, dict) or not chars:
        return None, None
    key = db.get("lastKey")
    if not isinstance(key, str) or key not in chars:
        key = max(chars.items(), key=lambda item: _snapshot_stamp(item[1]))[0]
    return key, chars.get(key)


def _aggregate_inventory(inv: Any) -> tuple[dict[Any, int], dict[Any, str], int]:
    totals: dict[Any, int] = {}
    labels: dict[Any, str] = {}
    stacks = 0
    for item in _entries(inv):
        if not isinstance(item, dict):
            continue
        stacks += 1
        iid = item.get("itemID")
        if iid is None:
            iid = "unknown"
        count = _num(item.get("count"), 1)
        if count is None:
            count = 1
        totals[iid] = totals.get(iid, 0) + int(count)
        if iid not in labels:
            labels[iid] = _item_label(item.get("link"))
    return totals, labels, stacks


def _equipment_slots(eq: Any) -> list[int]:
    slots = set()
    for item in _entries(eq):
        if isinstance(item, dict):
            slot = _num(item.get("slot"))
            if slot is not None:
                slots.add(int(slot))
    return sorted(slots)


def _buff_names(buffs: Any) -> list[str]:
    out = []
    for buff in _entries(buffs):
        if isinstance(buff, dict) and isinstance(buff.get("name"), str):
            name = buff["name"]
            count = _num(buff.get("count"), 0)
            if count and count > 1:
                name += f" x{int(count)}"
            out.append(name)
    return out


def print_summary(db: dict, path: str) -> int:
    key, snap = _latest_snapshot(db)
    if not isinstance(snap, dict):
        print(f"MuseStateDB found in {path}, but no character snapshot has been "
              f"written yet.")
        print("Snapshots are saved on logout or /reload in-game; log in once and "
              "try again.")
        return 0

    char = snap.get("character") if isinstance(snap.get("character"), dict) else {}
    loc = snap.get("location") if isinstance(snap.get("location"), dict) else {}
    playtime = db.get("playtime")
    if not isinstance(playtime, dict):
        playtime = char.get("playtime") if isinstance(char.get("playtime"), dict) else {}

    lines = [f"=== MuseState snapshot: {key} ==="]
    if snap.get("collectedAtText"):
        lines.append(f"Captured    : {snap['collectedAtText']}")
    if snap.get("dataAtText") and snap.get("dataAtText") != snap.get("collectedAtText"):
        lines.append(f"Data at     : {snap['dataAtText']} (last good data)")
    kept = _entries(snap.get("keptFromPrevious"))
    if snap.get("degraded") or kept:
        quality = "DEGRADED" if snap.get("degraded") else "PARTIAL"
        detail = ""
        if snap.get("liveSignals") is not None:
            detail = (f" ({snap.get('liveSignals')}/{snap.get('liveSignalsMax')}"
                      f" live signals)")
        kept_txt = f"; kept {len(kept)} sections: {', '.join(map(str, kept))}" if kept else ""
        lines.append(f"Quality     : {quality}{detail}{kept_txt}")

    lines.append(
        f"Character   : {char.get('name', 'n/a')} | {char.get('class', 'n/a')}"
        f" ({char.get('classFile', 'n/a')}) | {char.get('race', 'n/a')}"
        f" | level {char.get('level', 'n/a')}"
    )
    lines.append(
        f"XP          : {char.get('xp', 'n/a')} / {char.get('xpMax', 'n/a')}"
        f"  (rested: {char.get('restedXP', 'n/a')})"
    )

    zone = " / ".join(str(x) for x in (loc.get("zone"), loc.get("subZone")) if x) or "n/a"
    coords = ""
    if loc.get("x") is not None and loc.get("y") is not None:
        coords = f" @ {loc['x']}, {loc['y']}%"
    lines.append(f"Location    : {zone}{coords}")
    lines.append(f"Gold        : {_fmt_gold(char.get('money'))}")
    lines.append(
        f"Playtime    : total {_fmt_duration(playtime.get('totalSec'))}"
        f" | this level {_fmt_duration(playtime.get('levelSec'))}"
    )

    skills = _entries(snap.get("skills"))
    lines.append(f"Skills ({len(skills)}):")
    for skill in skills:
        if isinstance(skill, dict):
            lines.append(
                f"  - {skill.get('name', '?')} "
                f"{skill.get('rank', '?')}/{skill.get('maxRank', '?')}"
            )
    if not skills:
        lines.append("  (none)")

    quests = _entries(snap.get("questLog"))
    incomplete = [
        q.get("title", "?") for q in quests
        if isinstance(q, dict) and not _quest_complete(q)
    ]
    lines.append(f"Quest log   : {len(quests)} quests, {len(incomplete)} incomplete")
    for title in incomplete:
        lines.append(f"  - {title}")

    totals, labels, stacks = _aggregate_inventory(snap.get("inventory"))
    total_items = sum(totals.values())
    lines.append(
        f"Inventory   : {stacks} stacks -> {len(totals)} distinct itemIDs, "
        f"{total_items} items total"
    )
    for iid in sorted(totals, key=_sort_key):
        label = labels.get(iid)
        suffix = f' "{label}"' if label else ""
        lines.append(f"  - {iid}{suffix} x{totals[iid]}")

    slots = _equipment_slots(snap.get("equipment"))
    detail = f" (slots {', '.join(map(str, slots))})" if slots else ""
    lines.append(f"Equipment   : {len(slots)}/20 slots filled{detail}")

    bags = _entries(snap.get("equippedBags"))
    bag_count = _num(snap.get("equippedBagCount"))
    if bag_count is None:
        bag_count = len(bags) if bags else 0
    lines.append(f"Equipped bags: {int(bag_count)}")
    for bag in bags:
        if isinstance(bag, dict):
            label = _item_label(bag.get("link"))
            lines.append(
                f"  - bag {bag.get('bagID', '?')} -> inv slot "
                f"{bag.get('invSlot', '?')}: {label or bag.get('itemID', '?')}"
            )

    completed = _num(snap.get("questsCompletedCount"))
    if completed is not None:
        source = snap.get("questsCompletedSource") or "?"
        truncated = " (truncated)" if snap.get("questsCompletedTruncated") else ""
        lines.append(f"Completed   : {int(completed)} quest IDs{truncated} via {source}")

    buffs = _buff_names(snap.get("buffs"))
    lines.append(f"Buffs       : {len(buffs)} -> " + (", ".join(buffs) if buffs else "none"))

    spells = [x for x in _entries(snap.get("spellbook")) if isinstance(x, dict)]
    lines.append(f"Spellbook   : {len(spells)} spells")
    for sp in spells:
        sub = f" ({sp['subName']})" if sp.get("subName") else ""
        lines.append(f"  - {sp.get('name', '?')}{sub} [id {sp.get('id', '?')}]")

    curs = [x for x in _entries(snap.get("currencies")) if isinstance(x, dict)]
    lines.append(f"Currencies  : {len(curs)}")
    for c in curs:
        lines.append(f"  - {c.get('name', '?')} x{c.get('quantity', '?')}")

    reps = [x for x in _entries(snap.get("reputations")) if isinstance(x, dict)]
    lines.append(f"Reputations : {len(reps)}")
    for r in reps:
        lines.append(f"  - {r.get('name', '?')} standing {r.get('standing', '?')} ({r.get('value', '?')})")

    debug = db.get("debug")
    if isinstance(debug, dict):
        attempts = len(_entries(debug.get("attempts")))
        lines.append(
            f"Collects    : {debug.get('collects', '?')} total, "
            f"{debug.get('collectsFailed', 0)} failed, "
            f"{attempts} recent attempt(s) recorded"
        )
        if debug.get("lastCollectAtText"):
            lines.append(f"Last collect: {debug['lastCollectAtText']}"
                         f" ({debug.get('lastReason', '?')})")
        if debug.get("lastLoadAtText"):
            lines.append(f"Addon loads : {debug.get('loads', '?')}"
                         f" (last {debug['lastLoadAtText']})")

    recipes = db.get("recipes")
    if isinstance(recipes, dict) and isinstance(recipes.get("professions"), dict):
        profs = [k for k, v in recipes["professions"].items()
                 if isinstance(v, dict) and _entries(v.get("recipes"))]
        if profs:
            lines.append(f"Recipes     : {', '.join(sorted(map(str, profs)))}")

    diag = snap.get("diag")
    if isinstance(diag, dict):
        bad = [k for k, v in diag.items() if isinstance(v, dict) and v.get("_ok") is False]
        lines.append(f"Diagnostics : {len(diag)} sections, {len(bad)} errored"
                     + (f" ({', '.join(sorted(bad))})" if bad else ""))
        kept = _entries(snap.get("keptFromPrevious"))
        if kept:
            lines.append(f"  kept from previous collect: {', '.join(map(str, kept))}")

    print("\n".join(lines))
    return 0


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Parse a WoW SavedVariables file (MuseStateDB) to JSON, "
                    "or print a compact character snapshot summary."
    )
    ap.add_argument(
        "path", nargs="?", default=DEFAULT_SV_PATH,
        help=f"SavedVariables .lua file (default: {DEFAULT_SV_PATH})",
    )
    ap.add_argument(
        "--summary", action="store_true",
        help="print a compact human digest of the latest character snapshot",
    )
    ap.add_argument(
        "--indent", type=int, default=2,
        help="JSON indentation (default: 2; use 0 for compact output)",
    )
    args = ap.parse_args(argv)

    try:
        doc = read_sv(args.path)
        if args.summary:
            db = _db_table(doc)
            if db is None:
                print(f"No MuseStateDB table found in {args.path}; nothing to summarize.")
                return 1
            return print_summary(db, args.path)

        if _db_table(doc) is None:
            print(
                f"Warning: no MuseStateDB table in {args.path}; "
                "showing all parsed globals.",
                file=sys.stderr,
            )
        print(json.dumps(
            doc,
            indent=args.indent if args.indent > 0 else None,
            ensure_ascii=False,
        ))
        return 0
    except SVError as exc:
        print(f"MuseState reader: {exc}", file=sys.stderr)
        return 1
    except (ValueError, RecursionError) as exc:
        print(f"MuseState reader: could not process {args.path}: {exc}",
              file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
