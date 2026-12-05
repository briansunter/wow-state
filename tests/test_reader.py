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
LEGACY_SV = FIXTURES / "legacy_musestate.lua"


def test_fmt_gold_positive_zero_and_negative() -> None:
    assert _fmt_gold(8834) == "0.8834g (0g 88s 34c)"
    assert _fmt_gold(0) == "0.0000g (0g 0s 0c)"
    assert _fmt_gold(-12345) == "-1.2345g (-1g 23s 45c)"
    assert _fmt_gold(None) == "n/a"


def test_cli_summary_sample_and_legacy(capsys: pytest.CaptureFixture[str]) -> None:
    rc = main(["--summary", str(SAMPLE_SV)])
    assert rc == 0
    out = capsys.readouterr().out
    assert "=== WoWStateDB snapshot: Lyra - Azeroth ===" in out
    assert "Spec        : Frost (DAMAGER)" in out
    assert "Bank        : 1 stacks -> 1 distinct itemIDs, 20 items total" in out
    assert "Playtime    : total 12h 59m 54s | this level 1h 10m 47s" in out
    assert "Recipes     : Tailoring" in out

    rc_leg = main(["--summary", str(LEGACY_SV)])
    assert rc_leg == 0
    out_leg = capsys.readouterr().out
    assert "=== MuseState6DB snapshot: Thorin - Ironforge ===" in out_leg
    assert "12.3456g (12g 34s 56c)" in out_leg


def test_cli_list_section_and_arrays(capsys: pytest.CaptureFixture[str]) -> None:
    assert main(["--list", str(SAMPLE_SV)]) == 0
    list_out = capsys.readouterr().out
    assert "Lyra - Azeroth *" in list_out

    assert main(["--section", "skills", "--arrays", str(SAMPLE_SV)]) == 0
    skills = json.loads(capsys.readouterr().out)
    assert isinstance(skills, list)
    names = {s["name"]: s for s in skills}
    assert names["Wands"]["isWeaponSkill"] is True
    assert names["Tailoring"]["isWeaponSkill"] is False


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
    sv_old = wow_root / "_classic_" / "WTF" / "Account" / "ACCT1" / "SavedVariables" / "MuseState6.lua"
    sv_new = wow_root / "_retail_" / "WTF" / "Account" / "ACCT2" / "SavedVariables" / "WoWState.lua"
    sv_old.parent.mkdir(parents=True)
    sv_new.parent.mkdir(parents=True)
    sv_old.write_text("MuseState6DB = {}", encoding="utf-8")
    sv_new.write_text("WoWStateDB = {}", encoding="utf-8")
    os.utime(sv_old, (1000, 1000))
    os.utime(sv_new, (2000, 2000))

    found = [p for p in discover_sv_files(extra_roots=[wow_root]) if wow_root in p.parents]
    assert found == [sv_new, sv_old]

    monkeypatch.setenv("WOW_STATE_SV", str(SAMPLE_SV))
    assert main(["--summary"]) == 0
    assert "Lyra - Azeroth" in capsys.readouterr().out
