"""CLI reader and human-readable summarizer for WoWState SavedVariables."""

from __future__ import annotations

import argparse
import json
import re
import sys
from typing import Any

from .discovery import discover_sv_files, resolve_sv_path
from .parser import (
    SVError,
    find_db_table,
    normalize_arrays,
    read_sv,
    sanitize_for_json,
)


def _sort_key(k: Any) -> tuple[int, Any]:
    if isinstance(k, bool):
        return (1, str(k))
    if isinstance(k, (int, float)):
        return (0, k)
    return (1, str(k))


def _entries(table: Any) -> list[Any]:
    """Values of a Lua table (or Python list) in stable key order."""
    if isinstance(table, list):
        return list(table)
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
    sign = "-" if c < 0 else ""
    mag = abs(c)
    gold, rem = divmod(mag, 10000)
    silver, coins = divmod(rem, 100)
    return f"{sign}{mag / 10000:.4f}g ({sign}{gold}g {silver}s {coins}c)"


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


def _snapshot_stamp(value: Any) -> float:
    if not isinstance(value, dict):
        return -1.0
    for field in ("dataAt", "collectedAt"):
        stamp = _num(value.get(field))
        if stamp is not None:
            return float(stamp)
    return -1.0


def select_character(db: dict[str, Any], character: str | None = None) -> tuple[Any, Any]:
    """Pick a character snapshot from db['characters'] by exact/partial match or latest."""
    chars = db.get("characters")
    if not isinstance(chars, dict) or not chars:
        return None, None

    if character is None:
        key = db.get("lastKey")
        if not isinstance(key, str) or key not in chars:
            key = max(chars.items(), key=lambda item: _snapshot_stamp(item[1]))[0]
        return key, chars.get(key)

    if character in chars:
        return character, chars[character]

    needle = character.strip().lower()
    exact_ci = [k for k in chars if isinstance(k, str) and k.lower() == needle]
    if len(exact_ci) == 1:
        return exact_ci[0], chars[exact_ci[0]]

    # Match character name alone ("Lyra" matching "Lyra - Azeroth")
    name_matches = []
    for k, snap in chars.items():
        if not isinstance(k, str):
            continue
        char_name = ""
        if isinstance(snap, dict) and isinstance(snap.get("character"), dict):
            n = snap["character"].get("name")
            if isinstance(n, str):
                char_name = n
        if char_name.lower() == needle or k.split(" - ", 1)[0].strip().lower() == needle:
            name_matches.append(k)
    if len(name_matches) == 1:
        return name_matches[0], chars[name_matches[0]]

    substr = [k for k in chars if isinstance(k, str) and needle in k.lower()]
    if len(substr) == 1:
        return substr[0], chars[substr[0]]
    if len(substr) > 1 or len(name_matches) > 1:
        candidates = sorted(set(name_matches or substr))
        raise SVError(
            f"Character {character!r} matched multiple snapshots: {', '.join(candidates)}"
        )
    raise SVError(
        f"Character {character!r} not found. Available: {', '.join(sorted(map(str, chars)))}"
    )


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


def format_character_list(db: dict[str, Any], path: str) -> str:
    chars = db.get("characters")
    if not isinstance(chars, dict) or not chars:
        return f"No character snapshots recorded in {path}."
    lines = [f"Characters in {path}:"]
    ordered = sorted(chars.items(), key=lambda item: _snapshot_stamp(item[1]), reverse=True)
    for key, snap in ordered:
        if not isinstance(snap, dict):
            continue
        char = snap.get("character") if isinstance(snap.get("character"), dict) else {}
        loc = snap.get("location") if isinstance(snap.get("location"), dict) else {}
        lvl = char.get("level", "?")
        cls = char.get("class", "?")
        zone = loc.get("zone") or "n/a"
        when = snap.get("collectedAtText") or "n/a"
        marker = " *" if key == db.get("lastKey") else ""
        lines.append(f"  - {key}{marker}: level {lvl} {cls} | {zone} | {when}")
    return "\n".join(lines)


def format_summary(
    db: dict[str, Any],
    path: str,
    key: str,
    snap: dict[str, Any],
    db_name: str = "WoWStateDB",
) -> str:
    char = snap.get("character") if isinstance(snap.get("character"), dict) else {}
    loc = snap.get("location") if isinstance(snap.get("location"), dict) else {}

    playtime_by_char = db.get("playtimeByChar")
    playtime = char.get("playtime") if isinstance(char.get("playtime"), dict) else None
    if not playtime and isinstance(playtime_by_char, dict):
        candidate = playtime_by_char.get(key)
        if isinstance(candidate, dict):
            playtime = candidate
    if not playtime and isinstance(db.get("playtime"), dict):
        playtime = db["playtime"]
    if not isinstance(playtime, dict):
        playtime = {}

    lines = [f"=== {db_name} snapshot: {key} ==="]
    if snap.get("collectedAtText"):
        lines.append(f"Captured    : {snap['collectedAtText']}")
    if snap.get("dataAtText") and snap.get("dataAtText") != snap.get("collectedAtText"):
        lines.append(f"Data at     : {snap['dataAtText']} (last good data)")
    kept = _entries(snap.get("keptFromPrevious"))
    if snap.get("degraded") or kept:
        quality = "DEGRADED" if snap.get("degraded") else "PARTIAL"
        detail = ""
        if snap.get("liveSignals") is not None:
            detail = (
                f" ({snap.get('liveSignals')}/{snap.get('liveSignalsMax')}"
                f" live signals)"
            )
        kept_txt = f"; kept {len(kept)} sections: {', '.join(map(str, kept))}" if kept else ""
        lines.append(f"Quality     : {quality}{detail}{kept_txt}")

    lines.append(
        f"Character   : {char.get('name', 'n/a')} | {char.get('class', 'n/a')}"
        f" ({char.get('classFile', 'n/a')}) | {char.get('race', 'n/a')}"
        f" | level {char.get('level', 'n/a')}"
    )

    talents = snap.get("talents") if isinstance(snap.get("talents"), dict) else {}
    spec = talents.get("specialization") if isinstance(talents.get("specialization"), dict) else None
    if spec and spec.get("name"):
        role = f" ({spec['role']})" if spec.get("role") else ""
        lines.append(f"Spec        : {spec['name']}{role}")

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

    if snap.get("bank") is not None:
        b_totals, _, b_stacks = _aggregate_inventory(snap.get("bank"))
        b_total = sum(b_totals.values())
        lines.append(
            f"Bank        : {b_stacks} stacks -> {len(b_totals)} distinct itemIDs, "
            f"{b_total} items total"
        )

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
        lines.append(
            f"  - {r.get('name', '?')} standing {r.get('standing', '?')} ({r.get('value', '?')})"
        )

    debug = db.get("debug")
    if isinstance(debug, dict):
        attempts = len(_entries(debug.get("attempts")))
        lines.append(
            f"Collects    : {debug.get('collects', '?')} total, "
            f"{debug.get('collectsFailed', 0)} failed, "
            f"{attempts} recent attempt(s) recorded"
        )
        if debug.get("lastCollectAtText"):
            lines.append(
                f"Last collect: {debug['lastCollectAtText']}"
                f" ({debug.get('lastReason', '?')})"
            )
        if debug.get("lastLoadAtText"):
            lines.append(
                f"Addon loads : {debug.get('loads', '?')}"
                f" (last {debug['lastLoadAtText']})"
            )

    recipes = db.get("recipes")
    if isinstance(recipes, dict) and isinstance(recipes.get("professions"), dict):
        profs = [
            k for k, v in recipes["professions"].items()
            if isinstance(v, dict) and _entries(v.get("recipes"))
        ]
        if profs:
            lines.append(f"Recipes     : {', '.join(sorted(map(str, profs)))}")

    diag = snap.get("diag")
    if isinstance(diag, dict):
        bad = [k for k, v in diag.items() if isinstance(v, dict) and v.get("_ok") is False]
        lines.append(
            f"Diagnostics : {len(diag)} sections, {len(bad)} errored"
            + (f" ({', '.join(sorted(bad))})" if bad else "")
        )

    return "\n".join(lines)


def _dump_json(payload: Any, indent: int, arrays: bool) -> str:
    data = normalize_arrays(payload) if arrays else payload
    data = sanitize_for_json(data)
    return json.dumps(
        data,
        indent=indent if indent > 0 else None,
        ensure_ascii=False,
        allow_nan=False,
    )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        prog="wow-state",
        description="Read, summarize, and query World of Warcraft WoWState SavedVariables.",
    )
    ap.add_argument(
        "path", nargs="?", default=None,
        help="SavedVariables .lua file (optional; auto-discovers if omitted)",
    )
    ap.add_argument(
        "--summary", action="store_true",
        help="print a compact human digest of the selected character snapshot",
    )
    ap.add_argument(
        "--list", action="store_true",
        help="list characters present in the SavedVariables file",
    )
    ap.add_argument(
        "--character", default=None,
        help="select a specific character (full key 'Name - Realm' or name)",
    )
    ap.add_argument(
        "--all", action="store_true",
        help="with --summary, summarize every character in the file",
    )
    ap.add_argument(
        "--section", default=None,
        help="print a single section of the selected snapshot (or 'debug' / 'recipes') as JSON",
    )
    ap.add_argument(
        "--arrays", action="store_true",
        help="normalize contiguous 1-based Lua tables into JSON arrays",
    )
    ap.add_argument(
        "--discover", action="store_true",
        help="list discovered WoWState/MuseState SavedVariables files and exit",
    )
    ap.add_argument(
        "--indent", type=int, default=2,
        help="JSON indentation (default: 2; use 0 for compact output)",
    )
    args = ap.parse_args(argv)

    try:
        if args.discover:
            files = discover_sv_files()
            if not files:
                print("No WoWState SavedVariables files discovered.")
                return 1
            for f in files:
                print(str(f))
            return 0

        sv_path = resolve_sv_path(args.path)
        doc = read_sv(sv_path)
        db_name, db = find_db_table(doc)

        if args.list:
            if db is None:
                print(f"No WoWStateDB table found in {sv_path}.")
                return 1
            print(format_character_list(db, str(sv_path)))
            return 0

        if args.section:
            if db is None:
                raise SVError(f"No WoWStateDB table found in {sv_path}.")
            if args.section in ("debug", "recipes", "session", "playtime", "playtimeByChar") and args.section in db:
                print(_dump_json(db[args.section], args.indent, args.arrays))
                return 0
            key, snap = select_character(db, args.character)
            if not isinstance(snap, dict):
                raise SVError(f"No character snapshot found in {sv_path}.")
            if args.section not in snap:
                available = ", ".join(sorted(map(str, snap.keys())))
                raise SVError(
                    f"Section {args.section!r} not in snapshot for {key}. Available: {available}"
                )
            print(_dump_json(snap[args.section], args.indent, args.arrays))
            return 0

        if args.summary:
            if db is None:
                print(f"No WoWStateDB table found in {sv_path}; nothing to summarize.")
                return 1
            if args.all:
                chars = db.get("characters")
                if not isinstance(chars, dict) or not chars:
                    print(f"WoWStateDB found in {sv_path}, but no character snapshot has been written yet.")
                    return 0
                blocks = [
                    format_summary(db, str(sv_path), str(k), v, db_name=db_name or "WoWStateDB")
                    for k, v in sorted(chars.items(), key=lambda item: _snapshot_stamp(item[1]), reverse=True)
                    if isinstance(v, dict)
                ]
                print("\n\n".join(blocks))
                return 0
            key, snap = select_character(db, args.character)
            if not isinstance(snap, dict):
                print(f"{db_name} found in {sv_path}, but no character snapshot has been written yet.")
                print("Snapshots are saved on logout or /reload in-game; log in once and try again.")
                return 0
            print(format_summary(db, str(sv_path), str(key), snap, db_name=db_name or "WoWStateDB"))
            return 0

        if db is None:
            print(
                f"Warning: no WoWStateDB table in {sv_path}; showing all parsed globals.",
                file=sys.stderr,
            )
        print(_dump_json(doc, args.indent, args.arrays))
        return 0
    except SVError as exc:
        print(f"wow-state: {exc}", file=sys.stderr)
        return 1
    except (ValueError, RecursionError) as exc:
        print(f"wow-state: could not process SavedVariables: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
