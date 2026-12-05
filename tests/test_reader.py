"""Tests for wow_state.reader and wow_state.discovery."""

from __future__ import annotations

import json
import os
from pathlib import Path

import pytest

from wow_state.discovery import discover_sv_files
from wow_state.parser import SVError
from wow_state.reader import _fmt_gold, format_summary, main, select_character

FIXTURES = Path(__file__).resolve().parent / "fixtures"
SAMPLE_SV = FIXTURES / "wowstate_sample.lua"


def test_fmt_gold_positive_zero_and_negative() -> None:
    assert _fmt_gold(8834) == "0g 88s 34c"
    assert _fmt_gold(0) == "0g 0s 0c"
    assert _fmt_gold(-12345) == "-1g 23s 45c"
    assert _fmt_gold(None) is None


def test_cli_summary_sample(capsys: pytest.CaptureFixture[str]) -> None:
    rc = main(["--summary", str(SAMPLE_SV)])
    assert rc == 0
    out = capsys.readouterr().out
    assert "=== WoWStateDB snapshot: Lyra - Azeroth ===" in out
    assert "Spec        : Frost (DAMAGER)" in out
    assert "Loadout     : Raid Frost" in out
    assert "Item level  : 612.50 equipped / 615.00 overall" in out
    assert "Stats       : HP 252 | Armor 232 | Crit 3.09% / Spell 4.70% | Haste 7.25% | Mastery 18.40% | Vers 3.70%" in out
    assert "Attributes  : Str 25 | Agi 33 | Sta 30 | Int 50 | Spi 40" in out
    assert "  - Chest: Patchwork Armor (iLvl 18)" in out
    assert "Bank        : 1 stacks -> 1 distinct itemIDs, 20 items total" in out
    assert "Reagent bank: 1 stacks -> 1 distinct itemIDs, 10 items total" in out
    assert "Warband bank: 1 stacks -> 1 distinct itemIDs, 5 items total" in out
    assert "PvP         : 1234 HKs | Honor level 22 | 1 rated bracket(s), top 1840" in out
    assert "Endgame     : M+ 2450 | Key +10 Mists of Tirna Scithe | 1 lockout(s) | Vault 1/2" in out
    assert "Pet         : Water Elemental (Elemental, level 13)" in out
    assert "Playtime    : total 12h 59m 54s | this level 1h 10m 47s" in out
    assert "Recipes     : Tailoring (3)" in out


def test_cli_list_section_and_arrays(capsys: pytest.CaptureFixture[str]) -> None:
    assert main(["--list", str(SAMPLE_SV)]) == 0
    list_out = capsys.readouterr().out
    assert "Lyra - Azeroth *" in list_out

    # --section normalizes 1-based Lua tables to JSON arrays by default
    assert main(["--section", "skills", str(SAMPLE_SV)]) == 0
    skills = json.loads(capsys.readouterr().out)
    assert isinstance(skills, list)
    names = {s["name"]: s for s in skills}
    assert names["Wands"]["isWeaponSkill"] is True
    assert names["Tailoring"]["isWeaponSkill"] is False

    # --no-arrays preserves Lua integer keys
    assert main(["--section", "skills", "--no-arrays", str(SAMPLE_SV)]) == 0
    skills_raw = json.loads(capsys.readouterr().out)
    assert isinstance(skills_raw, dict) and "1" in skills_raw

    assert main(["--section", "stats", str(SAMPLE_SV)]) == 0
    stats = json.loads(capsys.readouterr().out)
    assert stats["itemLevel"]["equipped"] == 612.5
    assert stats["versatility"]["rating"] == 120

    assert main(["--section", "pvp", str(SAMPLE_SV)]) == 0
    pvp = json.loads(capsys.readouterr().out)
    assert pvp["honorableKills"] == 1234
    assert pvp["ratedBrackets"][0]["rating"] == 1840

    assert main(["--section", "endgame", str(SAMPLE_SV)]) == 0
    endgame = json.loads(capsys.readouterr().out)
    assert endgame["mythicPlus"]["keystone"]["level"] == 10
    assert len(endgame["greatVault"]["activities"]) == 2

    assert main(["--section", "pet", str(SAMPLE_SV)]) == 0
    pet = json.loads(capsys.readouterr().out)
    assert pet["name"] == "Water Elemental"
    assert pet["attackPower"] == 50

    assert main(["--section", "recipes", str(SAMPLE_SV)]) == 0
    recipes = json.loads(capsys.readouterr().out)
    assert "Tailoring" in recipes
    assert recipes["Tailoring"]["learnedCount"] == 3

    assert main(["--raw", str(SAMPLE_SV)]) == 0
    raw_doc = json.loads(capsys.readouterr().out)
    assert "WoWStateDB" in raw_doc and "debug" in raw_doc["WoWStateDB"]
    # --raw normalizes Lua sequences to JSON arrays by default, like --section
    assert isinstance(raw_doc["WoWStateDB"]["characters"]["Lyra - Azeroth"]["skills"], list)


def test_cli_mode_conflicts_and_case_insensitive_only(capsys: pytest.CaptureFixture[str]) -> None:
    with pytest.raises(SystemExit):
        main(["--summary", "--raw", str(SAMPLE_SV)])
    with pytest.raises(SystemExit):
        main(["--summary", "--only", "stats", str(SAMPLE_SV)])
    capsys.readouterr()

    assert main(["--only", "ActionBars, STATS", str(SAMPLE_SV)]) == 0
    data = json.loads(capsys.readouterr().out)
    assert set(data) == {"snapshot", "actionBars", "stats"}


def test_cli_accepts_directory_and_reports_empty_db(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    sv_dir = tmp_path / "World of Warcraft" / "_retail_" / "WTF" / "Account" / "ACCT" / "SavedVariables"
    sv_dir.mkdir(parents=True)
    (sv_dir / "WoWState.lua").write_text(SAMPLE_SV.read_text(encoding="utf-8"), encoding="utf-8")
    for folder in (sv_dir, sv_dir.parent, sv_dir.parent.parent, tmp_path / "World of Warcraft"):
        assert main(["--only", "character", str(folder)]) == 0
        assert json.loads(capsys.readouterr().out)["character"]["name"] == "Lyra"

    assert main([str(tmp_path / "nothing-here")]) == 1
    assert "not found" in capsys.readouterr().err

    empty = tmp_path / "empty.lua"
    empty.write_text("WoWStateDB = { characters = {} }", encoding="utf-8")
    for args in ([str(empty)], ["--summary", str(empty)], ["--all", str(empty)]):
        assert main(args) == 1
        assert "No character snapshot" in capsys.readouterr().err


def test_cli_ai_output(capsys: pytest.CaptureFixture[str]) -> None:
    # Default invocation (no --ai flag required) outputs compact single-line AI JSON
    assert main([str(SAMPLE_SV)]) == 0
    raw = capsys.readouterr().out.strip()
    assert "\n" not in raw
    assert "|Hitem:" not in raw
    data = json.loads(raw)
    for noise_key in ("diag", "diagSummary", "apiProbe", "debug", "questsCompleted"):
        assert noise_key not in data
    assert data["snapshot"]["key"] == "Lyra - Azeroth"
    assert data["snapshot"]["wowVersion"] == "1.15.7"
    assert data["snapshot"]["wowInterface"] == 11507
    assert "dataAt" not in data["snapshot"]
    assert isinstance(data["snapshot"]["bankCapturedAt"], str) and "-" in data["snapshot"]["bankCapturedAt"]
    assert data["character"]["gold"] == "0g 88s 34c"
    assert data["character"]["goldCopper"] == 8834
    assert data["stats"]["attributes"]["strength"]["posBuff"] == 4
    assert "negBuff" not in data["stats"]["attributes"]["strength"]
    assert "manaRegenCasting" not in data["stats"]
    assert "flight" not in data["stats"]["movementSpeed"]
    assert "offHand" not in data["stats"]["expertise"]
    assert "rating" not in data["stats"]["combatRatings"]["versatilityDamageTaken"]
    assert "powerType" not in data["stats"]
    assert "powerType" not in data["stats"]["secondaryPowers"]["arcaneCharges"]
    assert "offHandMin" not in data["stats"]["meleeDamage"]
    assert isinstance(data["talents"]["tabs"][0]["talents"], list)
    assert data["equipment"][0]["slotName"] == "Shirt"
    assert data["equipment"][0]["name"] == "Apprentice Shirt"
    assert data["equipment"][0]["quality"] == "Common"
    assert len(data["inventory"]["items"]) >= 2
    assert "Frost" in data["spellbook"]
    assert data["recipes"]["Tailoring"]["learnedCount"] == 3
    assert data["recipes"]["Tailoring"]["totalAvailable"] == 4
    assert isinstance(data["recipes"]["Tailoring"]["capturedAt"], str)
    assert len(data["recipes"]["Tailoring"]["recipes"]) == 3
    assert len(data["reputations"]) == 3
    assert data["reputations"][0]["standing"] == "Friendly"
    assert data["reputations"][0]["bar"] == 100
    assert data["reputations"][0]["barMax"] == 6000
    assert "achievementPoints" not in data["collections"]
    assert data["pvp"]["ratedBrackets"][0]["bracketName"] == "Battleground Blitz"
    assert data["endgame"]["lockouts"][0]["numEncounters"] == 8
    assert data["endgame"]["lockouts"][0]["encounterProgress"] == 5
    assert data["endgame"]["greatVault"]["activities"][0]["typeName"] == "Activities"

    # Explicit --ai flag remains a supported alias
    assert main(["--ai", "--indent", "2", str(SAMPLE_SV)]) == 0
    pretty = capsys.readouterr().out
    assert "\n  " in pretty

    assert main(["--only", "character,stats,equipment", str(SAMPLE_SV)]) == 0
    sliced = json.loads(capsys.readouterr().out)
    assert set(sliced.keys()) == {"snapshot", "character", "stats", "equipment"}

    assert main(["--only", "nonexistent", str(SAMPLE_SV)]) == 1
    assert "Unknown --only section" in capsys.readouterr().err

    assert main(["--all", str(SAMPLE_SV)]) == 0
    all_data = json.loads(capsys.readouterr().out)
    assert "Lyra - Azeroth" in all_data


def test_ai_snapshot_drops_noise() -> None:
    from wow_state.reader import build_ai_snapshot

    snap = {
        "client": {"version": "1.60.1", "interface": 16001},
        "degraded": True,
        "partial": True,
        "keptFromPrevious": {1: "equipment"},
        "diagSummary": {"failedSections": {1: "pet"}},
        "character": {"name": "Aria", "classFile": "MAGE"},
        "location": {"zone": "Stormwind City", "continent": "Eastern Kingdoms"},
        "stats": {
            "haste": 0, "leech": 0, "manaRegenCasting": 0.001, "manaRegenBase": 0,
            "blockValue": 0, "spellBonusHealing": 0, "spellHaste": 0, "rangedHaste": 0,
            "meleeHaste": 17.333,
            "versatility": {"damageDone": 0, "damageTaken": 0, "rating": 0},
            "spellBonusDamage": {"holy": 0, "fire": 0, "frost": 0},
            "combatRatings": {
                "hasteMelee": {"rating": 0, "bonus": 0},
                "critSpell": {"rating": 0, "bonus": 0.001},
                "hitSpell": {"rating": 12, "bonus": 1.0},
            },
            "expertise": {"mainHand": 0, "offHand": 0, "ranged": 0},
            "attributes": {"intellect": {"base": 89, "effective": 89}, "strength": {"base": 24, "effective": 24}},
        },
        "skills": {1: {"name": "Tailoring", "rank": 100, "maxRank": 150, "modifier": 0, "isWeaponSkill": False}},
        "currencies": {1: {"name": "Honor", "quantity": 500, "maxQuantity": 0}},
        "macros": {1: {"index": 1, "name": "Poly", "body": "/cast Polymorph"}},
        "inventory": {1: {"itemID": 159, "name": "Refreshing Spring Water", "count": 3}},
        "knownSpellIDs": {116: "Frostbolt"},
        "actionBars": {
            1: {"slot": 1, "type": "spell", "id": 116},
            2: {"slot": 11, "type": "item", "id": 159},
        },
        "questLog": {1: {"title": "A", "complete": True}, 2: {"title": "B", "complete": False}},
        "pvp": {"honorableKills": 6, "sessionHK": 0, "yesterdayDK": 0},
        "endgame": {
            "greatVault": {"hasAvailableRewards": False},
            "mythicPlus": {"overallScore": 0, "weeklyRuns": 0},
        },
    }
    db = {
        "characters": {
            "Aria": snap,
            "Alt - Realm": {"collectedAt": 50, "character": {"name": "Alt"}},
        }
    }
    ai = build_ai_snapshot(db, "Aria", snap)
    assert ai["snapshot"]["wowVersion"] == "1.60.1"
    assert ai["snapshot"]["keptFromPrevious"] == ["equipment"]
    assert ai["snapshot"]["failedSections"] == ["pet"]
    assert ai["snapshot"]["otherCharacters"] == ["Alt - Realm"]
    assert ai["location"]["continent"] == "Eastern Kingdoms"
    for dropped in ("haste", "leech", "manaRegenCasting", "manaRegenBase", "blockValue", "spellBonusHealing", "spellHaste", "rangedHaste", "versatility", "spellBonusDamage", "expertise"):
        assert dropped not in ai["stats"]
    assert ai["stats"]["combatRatings"] == {"hitSpell": {"rating": 12, "bonus": 1.0}}
    assert ai["stats"]["meleeHaste"] == 17.33
    assert list(ai["stats"]["attributes"]) == ["strength", "intellect"]
    assert ai["skills"] == [{"name": "Tailoring", "rank": 100, "maxRank": 150}]
    assert ai["currencies"] == [{"name": "Honor", "quantity": 500}]
    assert ai["macros"] == [{"name": "Poly", "body": "/cast Polymorph"}]
    assert ai["actionBars"][0]["name"] == "Frostbolt"
    assert ai["actionBars"][1]["name"] == "Refreshing Spring Water"
    assert ai["quests"]["incompleteCount"] == 1
    assert ai["pvp"] == {"honorableKills": 6}
    assert "endgame" not in ai

    ai_no_others = build_ai_snapshot(db, "Aria", snap, include_other_chars=False)
    assert "otherCharacters" not in ai_no_others["snapshot"]


def test_select_character_matching_and_errors(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    db = {
        "lastKey": "Lyra - Azeroth",
        "characters": {
            "Lyra - Azeroth": {"collectedAt": 200, "character": {"name": "Lyra", "level": 13, "class": "Mage"}},
            "Thorin - Ironforge": {"collectedAt": 100, "character": {"name": "Thorin", "level": 25, "class": "Warrior"}},
        },
    }
    key, _ = select_character(db, "lyra")
    assert key == "Lyra - Azeroth"
    key2, _ = select_character(db, "Thorin - Ironforge")
    assert key2 == "Thorin - Ironforge"

    with pytest.raises(SVError, match="not found"):
        select_character(db, "NoSuchChar")

    # Same name on two realms is ambiguous by name but resolvable by full key
    db["characters"]["Lyra - Silvermoon"] = {"collectedAt": 300, "character": {"name": "Lyra"}}
    with pytest.raises(SVError, match="multiple"):
        select_character(db, "lyra")
    assert select_character(db, "lyra - silvermoon")[0] == "Lyra - Silvermoon"
    # Latest by collectedAt when lastKey is missing
    db["lastKey"] = "Gone - Realm"
    assert select_character(db)[0] == "Lyra - Silvermoon"

    multi_sv = tmp_path / "multi.lua"
    multi_sv.write_text(
        'WoWStateDB = { lastKey = "Lyra - Azeroth", characters = {'
        '["Lyra - Azeroth"] = { collectedAt = 200, character = { name = "Lyra", level = 13, class = "Mage" } },'
        '["Thorin - Ironforge"] = { collectedAt = 100, character = { name = "Thorin", level = 25, class = "Warrior" } }'
        "} }",
        encoding="utf-8",
    )
    assert main(["--summary", "--all", str(multi_sv)]) == 0
    all_out = capsys.readouterr().out
    assert "Lyra - Azeroth" in all_out
    assert "Thorin - Ironforge" in all_out


def test_degraded_summary_has_no_duplicate_kept_line() -> None:
    db = {
        "characters": {
            "Lyra - Azeroth": {
                "collectedAtText": "2026-11-08 12:00:00",
                "dataAtText": "2026-11-08 11:00:00",
                "degraded": True,
                "liveSignals": 2,
                "liveSignalsMax": 6,
                "keptFromPrevious": {1: "equipment", 2: "inventory"},
                "character": {"name": "Lyra", "level": 13},
                "diag": {"identity": {"_ok": True}},
            }
        }
    }
    summary = format_summary(db, "test.lua", "Lyra - Azeroth", db["characters"]["Lyra - Azeroth"])
    assert summary.count("kept") == 1
    assert "Quality     : DEGRADED (2/6 live signals); kept 2 sections: equipment, inventory" in summary
    assert "Data at     : 2026-11-08 11:00:00 (last good data)" in summary


def test_discover_sv_files_and_env_override(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    wow_root = tmp_path / "World of Warcraft"
    sv_old = wow_root / "_classic_" / "WTF" / "Account" / "ACCT1" / "SavedVariables" / "WoWState.lua"
    sv_new = wow_root / "_anniversary_" / "WTF" / "Account" / "ACCT2" / "SavedVariables" / "WoWState.lua"
    sv_direct = tmp_path / "CustomWoW" / "WTF" / "Account" / "ACCT3" / "SavedVariables" / "WoWState.lua"
    for p in (sv_old, sv_new, sv_direct):
        p.parent.mkdir(parents=True)
        p.write_text("WoWStateDB = {}", encoding="utf-8")
    os.utime(sv_old, (1000, 1000))
    os.utime(sv_new, (2000, 2000))
    os.utime(sv_direct, (3000, 3000))

    found = [p for p in discover_sv_files(extra_roots=[wow_root, tmp_path / "CustomWoW"]) if tmp_path in p.parents]
    assert found == [sv_direct, sv_new, sv_old]

    monkeypatch.setenv("WOW_STATE_SV", str(SAMPLE_SV))
    assert main(["--summary"]) == 0
    assert "Lyra - Azeroth" in capsys.readouterr().out
