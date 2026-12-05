"""CLI reader and human-readable summarizer for WoWState SavedVariables."""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import re
import sys
from typing import Any

from . import __version__
from .discovery import discover_sv_files, resolve_sv_path
from .parser import (
    SVError,
    find_db_table,
    normalize_arrays,
    read_sv,
    sanitize_for_json,
)

ATTR_ORDER: tuple[str, ...] = ("strength", "agility", "stamina", "intellect", "spirit")
ATTR_SHORT: dict[str, str] = {
    "strength": "Str", "agility": "Agi", "stamina": "Sta",
    "intellect": "Int", "spirit": "Spi",
}
_RANK_RE = re.compile(r"^Rank\s+(\d+)$", re.IGNORECASE)

# Retail-era or situational stats that are pure noise when zero.
_DROP_WHEN_ZERO: frozenset[str] = frozenset({
    "leech", "avoidance", "speed", "mastery", "masteryBonus", "haste",
    "spellPenetration", "armorPenetration",
    "block", "parry", "hitModifier", "spellHitModifier", "manaRegenCasting",
})
_DROP_WHEN_ALL_ZERO: frozenset[str] = frozenset({"versatility"})
_DROP_ZERO_SUBFIELDS: frozenset[str] = frozenset({"posBuff", "negBuff", "pos", "neg", "bonus", "minus"})
_PVP_KEEP_ZERO: frozenset[str] = frozenset({"honorableKills", "honorLevel"})
AI_SECTIONS: tuple[str, ...] = (
    "character", "location", "stats", "talents", "equipment", "inventory",
    "bank", "reagentBank", "warbandBank", "skills", "recipes", "quests",
    "spellbook", "actionBars", "macros", "buffs", "debuffs", "reputations",
    "currencies", "collections", "pvp", "endgame", "pet",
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


def _fmt_gold_compact(copper: Any) -> str | None:
    c = _num(copper)
    if c is None:
        return None
    c = int(c)
    sign = "-" if c < 0 else ""
    gold, rem = divmod(abs(c), 10000)
    silver, coins = divmod(rem, 100)
    return f"{sign}{gold}g {silver}s {coins}c"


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
            labels[iid] = item.get("name") or ""
    return totals, labels, stacks


def _round_floats(obj: Any, digits: int = 2) -> Any:
    if isinstance(obj, bool):
        return obj
    if isinstance(obj, float):
        return round(obj, digits)
    if isinstance(obj, list):
        return [_round_floats(v, digits) for v in obj]
    if isinstance(obj, dict):
        return {k: _round_floats(v, digits) for k, v in obj.items()}
    return obj


def _compact_dict(d: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in d.items() if v is not None and v != "" and v != {} and v != []}


def _playtime_for_char(db: dict[str, Any], key: str, snap: dict[str, Any]) -> dict[str, Any]:
    char = snap.get("character") if isinstance(snap.get("character"), dict) else {}
    if isinstance(char.get("playtime"), dict):
        return char["playtime"]
    by_char = db.get("playtimeByChar")
    if isinstance(by_char, dict) and isinstance(by_char.get(key), dict):
        return by_char[key]
    return {}


def _collapse_spellbook(spells: Any) -> dict[str, list[str]]:
    by_tab: dict[str, list[dict[str, Any]]] = {}
    for sp in _entries(spells):
        if not isinstance(sp, dict):
            continue
        name = sp.get("name")
        if not isinstance(name, str) or not name:
            continue
        tab = sp.get("tab") if isinstance(sp.get("tab"), str) and sp.get("tab") else "General"
        by_tab.setdefault(tab, []).append(sp)

    out: dict[str, list[str]] = {}
    for tab, items in by_tab.items():
        ranks: dict[str, int] = {}
        plain: set[str] = set()
        for sp in items:
            name = sp["name"]
            sub = sp.get("subName") if isinstance(sp.get("subName"), str) else ""
            m = _RANK_RE.match(sub.strip())
            if m:
                r = int(m.group(1))
                if r > ranks.get(name, 0):
                    ranks[name] = r
            else:
                label = f"{name} ({sub})" if sub else name
                plain.add(label)
        merged = [f"{n} (Rank {r})" for n, r in ranks.items()]
        for label in plain:
            # Drop unranked duplicate if a ranked version with identical base name exists.
            if label not in ranks:
                merged.append(label)
        out[tab] = sorted(set(merged), key=str.lower)
    return out


def _compact_inventory(items: Any) -> list[dict[str, Any]]:
    grouped: dict[tuple[Any, str], int] = {}
    for item in _entries(items):
        if not isinstance(item, dict):
            continue
        iid = item.get("itemID")
        name = item.get("name") or "Unknown"
        count = _num(item.get("count"), 1)
        if count is None:
            count = 1
        key = (iid, name)
        grouped[key] = grouped.get(key, 0) + int(count)
    rows = [
        _compact_dict({"itemID": iid, "name": name, "count": cnt})
        for (iid, name), cnt in grouped.items()
    ]
    rows.sort(key=lambda r: (str(r.get("name", "")).lower(), _sort_key(r.get("itemID"))))
    return rows


def _extract_recipes_for_char(db: dict[str, Any], key: str) -> dict[str, dict[str, Any]]:
    by_char = db.get("recipesByChar")
    profs = by_char.get(key) if isinstance(by_char, dict) else None
    if not isinstance(profs, dict):
        return {}

    out: dict[str, dict[str, Any]] = {}
    for prof_name, pdata in sorted(profs.items(), key=lambda kv: str(kv[0]).lower()):
        if not isinstance(pdata, dict):
            continue
        names = sorted(
            {r["name"] for r in _entries(pdata.get("recipes")) if isinstance(r, dict) and r.get("name")},
            key=str.lower,
        )
        out[str(prof_name)] = _compact_dict({
            "learnedCount": _num(pdata.get("learnedCount"), len(names)),
            "totalAvailable": _num(pdata.get("totalAvailable")),
            "recipes": names,
        })
    return out


def _is_zero_num(v: Any) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v == 0


def _fmt_epoch(ts: Any) -> str | None:
    val = _num(ts)
    if val is None or val <= 0:
        return None
    return _dt.datetime.fromtimestamp(val).strftime("%Y-%m-%d %H:%M:%S")


def _strip_zero_subfields(d: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in d.items() if not (k in _DROP_ZERO_SUBFIELDS and _is_zero_num(v))}


def _normalize_stats_for_ai(stats: Any) -> dict[str, Any]:
    if not isinstance(stats, dict):
        return {}
    rounded = _round_floats(stats, 2)
    out: dict[str, Any] = {}
    has_power_token = bool(rounded.get("powerToken"))
    for k, v in rounded.items():
        if k == "powerType" and has_power_token:
            continue
        if k in _DROP_WHEN_ZERO and _is_zero_num(v):
            continue
        if k in _DROP_WHEN_ALL_ZERO and isinstance(v, dict) and all(_is_zero_num(x) for x in v.values()):
            continue
        if k == "attributes" and isinstance(v, dict):
            attrs = {
                n: _strip_zero_subfields(v[n])
                for n in ATTR_ORDER
                if n in v and isinstance(v[n], dict)
            }
            if attrs:
                out[k] = attrs
        elif k == "resistances" and isinstance(v, dict):
            res = {
                rk: _strip_zero_subfields(rv)
                for rk, rv in v.items()
                if isinstance(rv, dict) and not _is_zero_num(rv.get("total", 0))
            }
            if res:
                out[k] = res
        elif k == "secondaryPowers" and isinstance(v, dict):
            sp = {
                pk: {sk: sv for sk, sv in pv.items() if sk != "powerType"}
                for pk, pv in v.items()
                if isinstance(pv, dict)
            }
            if sp:
                out[k] = sp
        elif k == "meleeDamage" and isinstance(v, dict):
            md = _strip_zero_subfields(v)
            if _is_zero_num(md.get("offHandMin", 0)) and _is_zero_num(md.get("offHandMax", 0)):
                md.pop("offHandMin", None)
                md.pop("offHandMax", None)
            if md:
                out[k] = md
        elif k == "movementSpeed" and isinstance(v, dict):
            ms = {mk: mv for mk, mv in v.items() if not (mk == "flight" and _is_zero_num(mv))}
            if ms:
                out[k] = ms
        elif k == "expertise" and isinstance(v, dict):
            exp = {ek: ev for ek, ev in v.items() if not _is_zero_num(ev)}
            if exp:
                out[k] = exp
        elif k == "combatRatings" and isinstance(v, dict):
            cr = {}
            for rk, rv in v.items():
                if isinstance(rv, dict):
                    entry = {sk: sv for sk, sv in rv.items() if not (sk == "rating" and _is_zero_num(sv))}
                    if entry:
                        cr[rk] = entry
            if cr:
                out[k] = cr
        elif k in ("armorParts", "attackPowerParts", "rangedAttackPowerParts", "rangedDamage") and isinstance(v, dict):
            cleaned = _strip_zero_subfields(v)
            if cleaned:
                out[k] = cleaned
        elif isinstance(v, dict):
            if v:
                out[k] = v
        elif v is not None:
            out[k] = v
    return out


def _parse_only_sections(only: str | None) -> list[str] | None:
    if only is None:
        return None
    parts = [p.strip() for p in only.split(",") if p.strip()]
    if not parts:
        raise SVError(f"--only requires at least one section name. Valid: {', '.join(AI_SECTIONS)}")
    invalid = [p for p in parts if p not in AI_SECTIONS and p != "snapshot"]
    if invalid:
        raise SVError(
            f"Unknown --only section(s): {', '.join(invalid)}. Valid: {', '.join(AI_SECTIONS)}"
        )
    return parts


def build_ai_snapshot(
    db: dict[str, Any],
    key: str,
    snap: dict[str, Any],
    only: list[str] | None = None,
) -> dict[str, Any]:
    """Build a compact, token-efficient, self-describing snapshot dict for AI consumption."""
    char = snap.get("character") if isinstance(snap.get("character"), dict) else {}
    loc = snap.get("location") if isinstance(snap.get("location"), dict) else {}
    playtime = _playtime_for_char(db, key, snap)
    talents = snap.get("talents") if isinstance(snap.get("talents"), dict) else {}

    client = snap.get("client") if isinstance(snap.get("client"), dict) else {}
    captured_at = snap.get("collectedAtText")
    data_at = snap.get("dataAtText")
    meta: dict[str, Any] = {
        "key": key,
        "wowVersion": client.get("version"),
        "wowInterface": _num(client.get("interface")),
        "capturedAt": captured_at,
    }
    if data_at and data_at != captured_at:
        meta["dataAt"] = data_at
    if snap.get("degraded"):
        meta["degraded"] = True
    if snap.get("partial"):
        meta["partial"] = True
    for ts_field in ("bankCapturedAt", "reagentBankCapturedAt", "warbandBankCapturedAt"):
        formatted = _fmt_epoch(snap.get(ts_field))
        if formatted:
            meta[ts_field] = formatted

    char_out = _compact_dict({
        "name": char.get("name"),
        "realm": char.get("realm"),
        "class": char.get("class"),
        "race": char.get("race"),
        "faction": char.get("faction"),
        "level": char.get("level"),
        "xp": char.get("xp"),
        "xpMax": char.get("xpMax"),
        "restedXP": char.get("restedXP"),
        "gold": _fmt_gold_compact(char.get("money")),
        "goldCopper": _num(char.get("money")),
        "bindLocation": char.get("bindLocation"),
        "guild": char.get("guild"),
        "isPVP": char.get("isPVP"),
        "playtime": _compact_dict({
            "total": _fmt_duration(playtime.get("totalSec")) if playtime.get("totalSec") is not None else None,
            "level": _fmt_duration(playtime.get("levelSec")) if playtime.get("levelSec") is not None else None,
            "totalSec": _num(playtime.get("totalSec")),
            "levelSec": _num(playtime.get("levelSec")),
        }),
    })

    loc_out = _compact_dict({
        "zone": loc.get("zone"),
        "subZone": loc.get("subZone"),
        "mapName": loc.get("mapName"),
        "continent": loc.get("continent"),
        "x": _round_floats(loc.get("x")),
        "y": _round_floats(loc.get("y")),
        "instance": loc.get("instance"),
    })

    nodes_out = []
    for node in _entries(talents.get("nodes")):
        if isinstance(node, dict):
            nodes_out.append(_compact_dict({
                "name": node.get("name"),
                "rank": node.get("rank"),
                "maxRanks": node.get("maxRanks"),
                "spellID": node.get("spellID"),
            }))
    tabs_out = normalize_arrays(_entries(talents.get("tabs")))
    talents_out = _compact_dict({
        "specialization": talents.get("specialization"),
        "loadoutName": talents.get("loadoutName"),
        "loadoutString": talents.get("loadoutString"),
        "heroSpecID": talents.get("heroSpecID"),
        "tabs": tabs_out if tabs_out else None,
        "nodes": nodes_out if nodes_out else None,
        "unspentPoints": talents.get("unspentPoints") if (_num(talents.get("unspentPoints"), 0) or 0) > 0 else None,
    })

    eq_out = []
    for item in _entries(snap.get("equipment")):
        if not isinstance(item, dict):
            continue
        eq_out.append(_compact_dict({
            "slot": item.get("slot"),
            "slotName": item.get("slotName"),
            "name": item.get("name"),
            "itemID": item.get("itemID"),
            "itemLevel": item.get("itemLevel"),
            "quality": item.get("quality"),
            "durability": item.get("durability"),
            "durabilityMax": item.get("durabilityMax"),
        }))

    inv_items = _compact_inventory(snap.get("inventory"))
    bags_out = [
        _compact_dict({"bagID": bag.get("bagID"), "name": bag.get("name"), "itemID": bag.get("itemID")})
        for bag in _entries(snap.get("equippedBags"))
        if isinstance(bag, dict)
    ]
    inv_out: dict[str, Any] = {
        "totalItems": sum(int(i["count"]) for i in inv_items),
        "distinctItems": len(inv_items),
        "items": inv_items,
    }
    if bags_out:
        inv_out["bags"] = bags_out

    skills_out = []
    for sk in _entries(snap.get("skills")):
        if isinstance(sk, dict):
            mod = _num(sk.get("modifier"))
            skills_out.append(_compact_dict({
                "name": sk.get("name"),
                "rank": sk.get("rank"),
                "maxRank": sk.get("maxRank"),
                "modifier": mod if mod else None,
                "isWeaponSkill": True if sk.get("isWeaponSkill") is True else None,
            }))

    quests_active = []
    incomplete_count = 0
    for q in _entries(snap.get("questLog")):
        if not isinstance(q, dict):
            continue
        is_comp = q.get("complete") is True
        if not is_comp:
            incomplete_count += 1
        quests_active.append(_compact_dict({
            "title": q.get("title"),
            "id": q.get("id"),
            "level": q.get("level"),
            "complete": is_comp,
            "failed": q.get("failed"),
        }))
    quests_out = _compact_dict({
        "active": quests_active,
        "activeCount": len(quests_active),
        "incompleteCount": incomplete_count,
        "completedCount": _num(snap.get("questsCompletedCount")),
    })

    # Item names may be uncached in-game when the action bar is scanned; fall back to carried items.
    item_names: dict[Any, str] = {}
    for src in ("equipment", "inventory", "bank", "reagentBank", "warbandBank"):
        for it in _entries(snap.get(src)):
            if isinstance(it, dict) and it.get("itemID") is not None and it.get("name"):
                item_names.setdefault(it["itemID"], it["name"])
    actions_out = []
    for act in _entries(snap.get("actionBars")):
        if not isinstance(act, dict):
            continue
        aid = act.get("id")
        aname = act.get("name")
        if not aname and act.get("type") == "item":
            aname = item_names.get(aid)
        actions_out.append(_compact_dict({
            "slot": act.get("slot"),
            "type": act.get("type"),
            "name": aname,
            "id": aid,
        }))

    macros_out = []
    for mac in _entries(snap.get("macros")):
        if isinstance(mac, dict) and mac.get("name"):
            macros_out.append(_compact_dict({
                "name": mac.get("name"),
                "body": mac.get("body"),
            }))

    def _compact_auras(raw: Any) -> list[dict[str, Any]]:
        res = []
        for a in _entries(raw):
            if isinstance(a, dict) and isinstance(a.get("name"), str):
                res.append(_compact_dict({
                    "name": a["name"],
                    "count": a.get("count") if (_num(a.get("count"), 0) or 0) > 1 else None,
                    "remainingSec": a.get("remainingSec"),
                }))
        return res

    reps_out = []
    for r in _entries(snap.get("reputations")):
        if not isinstance(r, dict) or r.get("isHeader"):
            continue
        val_n = _num(r.get("value"))
        min_n = _num(r.get("min"))
        max_n = _num(r.get("max"))
        rep_entry: dict[str, Any] = {
            "name": r.get("name"),
            "standing": r.get("standingName") or r.get("standing"),
        }
        if val_n is not None and min_n is not None and max_n is not None and max_n > min_n:
            rep_entry["bar"] = int(val_n - min_n)
            rep_entry["barMax"] = int(max_n - min_n)
        elif val_n is not None:
            rep_entry["value"] = int(val_n)
        reps_out.append(_compact_dict(rep_entry))

    cur_out = []
    for c in _entries(snap.get("currencies")):
        if isinstance(c, dict):
            max_q = _num(c.get("maxQuantity"))
            cur_out.append(_compact_dict({
                "name": c.get("name"),
                "quantity": c.get("quantity"),
                "maxQuantity": max_q if max_q else None,
            }))

    result: dict[str, Any] = {"snapshot": _compact_dict(meta)}
    if char_out:
        result["character"] = char_out
    if loc_out:
        result["location"] = loc_out
    stats_out = _normalize_stats_for_ai(snap.get("stats"))
    if stats_out:
        result["stats"] = stats_out
    if talents_out:
        result["talents"] = talents_out
    if eq_out:
        result["equipment"] = eq_out
    result["inventory"] = inv_out

    for bank_key in ("bank", "reagentBank", "warbandBank"):
        if snap.get(bank_key) is not None:
            b_items = _compact_inventory(snap.get(bank_key))
            result[bank_key] = {
                "totalItems": sum(int(i["count"]) for i in b_items),
                "distinctItems": len(b_items),
                "items": b_items,
            }

    if skills_out:
        result["skills"] = skills_out
    recipes_out = _extract_recipes_for_char(db, key)
    if recipes_out:
        result["recipes"] = recipes_out
    result["quests"] = quests_out
    spellbook_out = _collapse_spellbook(snap.get("spellbook"))
    if spellbook_out:
        result["spellbook"] = spellbook_out
    if actions_out:
        result["actionBars"] = actions_out
    if macros_out:
        result["macros"] = macros_out
    buffs_out = _compact_auras(snap.get("buffs"))
    if buffs_out:
        result["buffs"] = buffs_out
    debuffs_out = _compact_auras(snap.get("debuffs"))
    if debuffs_out:
        result["debuffs"] = debuffs_out
    if reps_out:
        result["reputations"] = reps_out
    if cur_out:
        result["currencies"] = cur_out

    col = snap.get("collections") if isinstance(snap.get("collections"), dict) else {}
    if col:
        ach = _num(col.get("achievementPoints"))
        col_out = _compact_dict({
            "mountCount": col.get("mountCount"),
            "mounts": _entries(col.get("mounts")) or None,
            "achievementPoints": ach if ach and ach > 0 else None,
        })
        if col_out:
            result["collections"] = col_out
    for extra in ("pvp", "endgame", "pet"):
        val = snap.get(extra)
        if not isinstance(val, dict) or not val:
            continue
        val = normalize_arrays(_round_floats(val, 2))
        if extra == "pvp":
            val = {k: v for k, v in val.items() if k in _PVP_KEEP_ZERO or not _is_zero_num(v)}
        elif extra == "pet":
            if _is_zero_num(val.get("loyaltyRate")):
                val.pop("loyaltyRate", None)
            if isinstance(val.get("attackPowerParts"), dict):
                val["attackPowerParts"] = _strip_zero_subfields(val["attackPowerParts"])
        if val:
            result[extra] = val
    if only is not None:
        filtered: dict[str, Any] = {"snapshot": result["snapshot"]}
        for sec in only:
            if sec != "snapshot" and sec in result:
                filtered[sec] = result[sec]
        return filtered
    return result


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
    playtime = _playtime_for_char(db, key, snap)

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
    loadout_name = talents.get("loadoutName") if isinstance(talents.get("loadoutName"), str) else None
    loadout_str = talents.get("loadoutString") if isinstance(talents.get("loadoutString"), str) else None
    if loadout_name or loadout_str:
        l_parts = []
        if loadout_name:
            l_parts.append(loadout_name)
        if loadout_str:
            l_parts.append(loadout_str[:24] + "..." if len(loadout_str) > 24 else loadout_str)
        lines.append(f"Loadout     : {' | '.join(l_parts)}")

    stats = snap.get("stats") if isinstance(snap.get("stats"), dict) else {}
    ilvl = stats.get("itemLevel") if isinstance(stats.get("itemLevel"), dict) else {}
    eq_ilvl = _num(ilvl.get("equipped"))
    ov_ilvl = _num(ilvl.get("overall"))
    if eq_ilvl is not None or ov_ilvl is not None:
        ilvl_parts = []
        if eq_ilvl is not None:
            ilvl_parts.append(f"{eq_ilvl:.2f} equipped")
        if ov_ilvl is not None:
            ilvl_parts.append(f"{ov_ilvl:.2f} overall")
        lines.append(f"Item level  : {' / '.join(ilvl_parts)}")

    stat_parts = []
    hp = _num(stats.get("healthMax")) or _num(stats.get("health"))
    if hp is not None:
        stat_parts.append(f"HP {int(hp)}")
    armor = _num(stats.get("armor"))
    if armor is not None:
        stat_parts.append(f"Armor {int(armor)}")
    crit = _num(stats.get("critChance"))
    spell_crit = _num(stats.get("spellCrit"))
    if crit is not None and spell_crit is not None and abs(spell_crit - crit) >= 0.05:
        stat_parts.append(f"Crit {crit:.2f}% / Spell {spell_crit:.2f}%")
    elif crit is not None:
        stat_parts.append(f"Crit {crit:.2f}%")
    elif spell_crit is not None:
        stat_parts.append(f"Spell Crit {spell_crit:.2f}%")

    haste = None
    for hkey in ("haste", "spellHaste", "meleeHaste", "rangedHaste"):
        hv = _num(stats.get(hkey))
        if hv is not None and hv > 0:
            haste = hv
            break
    if haste is None:
        haste = _num(stats.get("haste"))
        if haste is None:
            haste = _num(stats.get("meleeHaste"))
    if haste is not None:
        stat_parts.append(f"Haste {haste:.2f}%")
    mastery = _num(stats.get("mastery"))
    if mastery is not None:
        stat_parts.append(f"Mastery {mastery:.2f}%")
    vers = stats.get("versatility") if isinstance(stats.get("versatility"), dict) else {}
    v_dmg = _num(vers.get("damageDone"))
    if v_dmg is not None:
        stat_parts.append(f"Vers {v_dmg:.2f}%")
    if stat_parts:
        lines.append(f"Stats       : {' | '.join(stat_parts)}")

    raw_attrs = stats.get("attributes")
    if isinstance(raw_attrs, dict) and raw_attrs:
        attr_parts = []
        for akey in ATTR_ORDER:
            ad = raw_attrs.get(akey)
            if isinstance(ad, dict):
                val = _num(ad.get("effective"))
                if val is None:
                    val = _num(ad.get("base"))
                if val is not None:
                    attr_parts.append(f"{ATTR_SHORT[akey]} {int(val)}")
        if attr_parts:
            lines.append(f"Attributes  : {' | '.join(attr_parts)}")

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
        if isinstance(q, dict) and q.get("complete") is not True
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

    for sec_key, sec_label in (
        ("bank", "Bank        "),
        ("reagentBank", "Reagent bank"),
        ("warbandBank", "Warband bank"),
    ):
        if snap.get(sec_key) is not None:
            b_totals, _, b_stacks = _aggregate_inventory(snap.get(sec_key))
            b_total = sum(b_totals.values())
            lines.append(
                f"{sec_label}: {b_stacks} stacks -> {len(b_totals)} distinct itemIDs, "
                f"{b_total} items total"
            )

    eq_items = [x for x in _entries(snap.get("equipment")) if isinstance(x, dict)]
    slots = _equipment_slots(eq_items)
    detail = f" (slots {', '.join(map(str, slots))})" if slots else ""
    lines.append(f"Equipment   : {len(slots)}/20 slots filled{detail}")
    for item in eq_items:
        name = item.get("name") or item.get("itemID", "?")
        ilvl_v = _num(item.get("itemLevel"))
        ilvl_txt = f" (iLvl {int(ilvl_v)})" if ilvl_v is not None else ""
        lines.append(f"  - {item.get('slotName', item.get('slot', '?'))}: {name}{ilvl_txt}")

    bags = [b for b in _entries(snap.get("equippedBags")) if isinstance(b, dict)]
    lines.append(f"Equipped bags: {len(bags)}")
    for bag in bags:
        lines.append(
            f"  - bag {bag.get('bagID', '?')} -> inv slot "
            f"{bag.get('invSlot', '?')}: {bag.get('name') or bag.get('itemID', '?')}"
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

    pvp = snap.get("pvp") if isinstance(snap.get("pvp"), dict) else {}
    pvp_parts = []
    hk = _num(pvp.get("honorableKills"))
    if hk is not None:
        pvp_parts.append(f"{int(hk)} HKs")
    hlvl = _num(pvp.get("honorLevel"))
    if hlvl is not None:
        pvp_parts.append(f"Honor level {int(hlvl)}")
    if isinstance(pvp.get("rankName"), str) and pvp["rankName"]:
        pvp_parts.append(pvp["rankName"])
    brackets = _entries(pvp.get("ratedBrackets"))
    if brackets:
        best_r = max((_num(b.get("rating"), 0) or 0 for b in brackets if isinstance(b, dict)), default=0)
        pvp_parts.append(f"{len(brackets)} rated bracket(s), top {int(best_r)}")
    if pvp_parts:
        lines.append(f"PvP         : {' | '.join(pvp_parts)}")

    endgame = snap.get("endgame") if isinstance(snap.get("endgame"), dict) else {}
    eg_parts = []
    mp = endgame.get("mythicPlus") if isinstance(endgame.get("mythicPlus"), dict) else {}
    mp_score = _num(mp.get("overallScore"))
    if mp_score is not None:
        eg_parts.append(f"M+ {int(mp_score)}")
    ks = mp.get("keystone") if isinstance(mp.get("keystone"), dict) else {}
    if ks.get("name") or _num(ks.get("level")) is not None:
        ks_lvl = _num(ks.get("level"))
        ks_lbl = ks.get("name") or f"map {ks.get('mapID', '?')}"
        eg_parts.append(f"Key +{int(ks_lvl)} {ks_lbl}" if ks_lvl is not None else f"Key {ks_lbl}")
    lockouts = _entries(endgame.get("lockouts"))
    if lockouts:
        eg_parts.append(f"{len(lockouts)} lockout(s)")
    gv = endgame.get("greatVault") if isinstance(endgame.get("greatVault"), dict) else {}
    gv_acts = _entries(gv.get("activities"))
    if gv_acts:
        ready = sum(
            1 for a in gv_acts
            if isinstance(a, dict) and (_num(a.get("progress"), 0) or 0) >= (_num(a.get("threshold"), 1) or 1)
        )
        eg_parts.append(f"Vault {ready}/{len(gv_acts)}")
    if eg_parts:
        lines.append(f"Endgame     : {' | '.join(eg_parts)}")

    pet = snap.get("pet") if isinstance(snap.get("pet"), dict) else {}
    if isinstance(pet.get("name"), str) and pet["name"]:
        meta = []
        if isinstance(pet.get("family"), str) and pet["family"]:
            meta.append(pet["family"])
        p_lvl = _num(pet.get("level"))
        if p_lvl is not None:
            meta.append(f"level {int(p_lvl)}")
        suffix = f" ({', '.join(meta)})" if meta else ""
        lines.append(f"Pet         : {pet['name']}{suffix}")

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

    char_recipes = _extract_recipes_for_char(db, key)
    if char_recipes:
        prof_labels = [f"{p} ({d['learnedCount']})" for p, d in sorted(char_recipes.items(), key=lambda kv: kv[0].lower())]
        lines.append(f"Recipes     : {', '.join(prof_labels)}")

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
    if indent <= 0:
        return json.dumps(
            data,
            separators=(",", ":"),
            ensure_ascii=False,
            allow_nan=False,
        )
    return json.dumps(
        data,
        indent=indent,
        ensure_ascii=False,
        allow_nan=False,
    )


def main(argv: list[str] | None = None) -> int:
    epilog = (
        "Valid --only sections:\n"
        f"  {', '.join(AI_SECTIONS)}\n\n"
        "Examples:\n"
        "  wow-state                                # compact AI JSON for latest character\n"
        "  wow-state --only character,stats,equipment\n"
        "  wow-state --character Lyra --indent 2\n"
        "  wow-state --summary                      # human-readable digest\n"
        "  wow-state --list                         # list characters in SavedVariables\n"
        "  wow-state --section equipment            # raw section as JSON array\n"
        "  wow-state --raw                          # full parsed SavedVariables JSON"
    )
    ap = argparse.ArgumentParser(
        prog="wow-state",
        description="Read, summarize, and query World of Warcraft WoWState SavedVariables.",
        epilog=epilog,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument(
        "-V", "--version", action="version", version=f"%(prog)s {__version__}",
    )
    ap.add_argument(
        "path", nargs="?", default=None,
        help="SavedVariables .lua file (optional; auto-discovers if omitted)",
    )
    ap.add_argument(
        "--only", default=None,
        help="comma-separated sections to include in AI JSON, e.g. character,stats,equipment",
    )
    ap.add_argument(
        "--ai", action="store_true",
        help="explicitly request compact AI JSON (now the default output mode)",
    )
    ap.add_argument(
        "--summary", action="store_true",
        help="print a compact human-readable text digest",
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
        help="include every character in the file",
    )
    ap.add_argument(
        "--section", default=None,
        help="print a raw section of the selected snapshot (or 'debug' / 'recipesByChar') as JSON",
    )
    ap.add_argument(
        "--raw", action="store_true",
        help="dump the entire raw parsed SavedVariables file as JSON",
    )
    ap.add_argument(
        "--arrays", action="store_true", default=None,
        help="normalize contiguous 1-based Lua tables into JSON arrays (default for --section)",
    )
    ap.add_argument(
        "--no-arrays", dest="arrays", action="store_false",
        help="preserve raw 1-based Lua integer keys when using --section or --raw",
    )
    ap.add_argument(
        "--discover", action="store_true",
        help="list discovered WoWState SavedVariables files and exit",
    )
    ap.add_argument(
        "--indent", type=int, default=None,
        help="JSON indentation (default: 0 for AI JSON, 2 for --section/--raw)",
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

        if args.raw:
            indent = args.indent if args.indent is not None else 2
            use_arrays = bool(args.arrays)
            if db is None:
                print(
                    f"Warning: no WoWStateDB table in {sv_path}; showing all parsed globals.",
                    file=sys.stderr,
                )
            print(_dump_json(doc, indent, use_arrays))
            return 0

        if args.section:
            if db is None:
                raise SVError(f"No WoWStateDB table found in {sv_path}.")
            indent = args.indent if args.indent is not None else 2
            use_arrays = True if args.arrays is None else bool(args.arrays)
            if args.section in ("debug", "recipesByChar", "session", "playtimeByChar") and args.section in db:
                print(_dump_json(db[args.section], indent, use_arrays))
                return 0
            key, snap = select_character(db, args.character)
            if not isinstance(snap, dict):
                raise SVError(f"No character snapshot found in {sv_path}.")
            if args.section not in snap:
                available = ", ".join(sorted(map(str, snap.keys())))
                raise SVError(
                    f"Section {args.section!r} not in snapshot for {key}. Available: {available}"
                )
            print(_dump_json(snap[args.section], indent, use_arrays))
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

        # Default mode: compact AI-ready JSON digest
        if db is None:
            raise SVError(f"No WoWStateDB table found in {sv_path}.")
        indent = args.indent if args.indent is not None else 0
        only_sections = _parse_only_sections(args.only)
        if args.all:
            chars = db.get("characters")
            if not isinstance(chars, dict) or not chars:
                print(_dump_json({}, indent, False))
                return 0
            payload = {
                str(k): build_ai_snapshot(db, str(k), v, only=only_sections)
                for k, v in sorted(chars.items(), key=lambda item: _snapshot_stamp(item[1]), reverse=True)
                if isinstance(v, dict)
            }
            print(_dump_json(payload, indent, False))
            return 0
        key, snap = select_character(db, args.character)
        if not isinstance(snap, dict):
            raise SVError(f"No character snapshot found in {sv_path}.")
        print(_dump_json(build_ai_snapshot(db, str(key), snap, only=only_sections), indent, False))
        return 0
    except SVError as exc:
        print(f"wow-state: {exc}", file=sys.stderr)
        return 1
    except (ValueError, RecursionError) as exc:
        print(f"wow-state: could not process SavedVariables: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
