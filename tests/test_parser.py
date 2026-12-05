"""Tests for wow_state.parser."""

from __future__ import annotations

import json
import math
from pathlib import Path

import pytest

from wow_state.parser import (
    LuaSyntaxError,
    LuaTableParser,
    SVError,
    find_db_table,
    normalize_arrays,
    read_sv,
    sanitize_for_json,
    strip_bootstrap,
)


def test_parse_basic_types_and_comments() -> None:
    src = """
    -- line comment
    --[[ block
         comment ]]
    --[=[ nested [[ long ]] comment ]=]
    WoWStateDB = {
      ["str"] = "hello\\nworld",
      ['single'] = 'ok',
      bare = true,
      flag = false,
      nothing = nil,
      int = 42,
      neg = -7,
      hex = 0x2A,
      flt = 3.14,
      sci = 1.5e2,
      "implicit1",
      "implicit2";
    };
    """
    doc = LuaTableParser(src).parse_document()
    db = doc["WoWStateDB"]
    assert db["str"] == "hello\nworld"
    assert db["single"] == "ok"
    assert db["bare"] is True
    assert db["flag"] is False
    assert db["nothing"] is None
    assert db["int"] == 42
    assert db["neg"] == -7
    assert db["hex"] == 42
    assert db["flt"] == pytest.approx(3.14)
    assert db["sci"] == pytest.approx(150.0)
    assert db[1] == "implicit1"
    assert db[2] == "implicit2"


def test_parse_lua_escapes_and_utf8_bytes() -> None:
    # "café" in UTF-8 is c3 a9 -> decimal \195\169
    src = r'''
    WoWStateDB = {
      utf = "caf\195\169",
      hex = "\x41\x42",
      unicode = "\u{1F680}",
      ws = "a\z
            b",
    }
    '''
    doc = LuaTableParser(src).parse_document()
    db = doc["WoWStateDB"]
    assert db["utf"] == "café"
    assert db["hex"] == "AB"
    assert db["unicode"] == "🚀"
    assert db["ws"] == "ab"


def test_parse_long_strings() -> None:
    src = """
    WoWStateDB = {
      a = [[
first line
second line]],
      b = [=[has [[brackets]] inside]=],
    }
    """
    doc = LuaTableParser(src).parse_document()
    assert doc["WoWStateDB"]["a"] == "first line\nsecond line"
    assert doc["WoWStateDB"]["b"] == "has [[brackets]] inside"


def test_parse_special_floats_and_sanitize() -> None:
    src = """
    WoWStateDB = {
      a = inf,
      b = -inf,
      c = nan,
      d = 1.25,
    }
    """
    doc = LuaTableParser(src).parse_document()
    db = doc["WoWStateDB"]
    assert math.isinf(db["a"]) and db["a"] > 0
    assert math.isinf(db["b"]) and db["b"] < 0
    assert math.isnan(db["c"])

    clean = sanitize_for_json(doc)
    assert clean["WoWStateDB"]["a"] is None
    assert clean["WoWStateDB"]["b"] is None
    assert clean["WoWStateDB"]["c"] is None
    assert clean["WoWStateDB"]["d"] == 1.25
    # Must serialize strictly without NaN/Infinity tokens
    json.dumps(clean, allow_nan=False)


def test_parse_windows_crt_non_finite_spellings() -> None:
    src = "WoWStateDB = { a = -nan(ind), b = nan(snan), c = 1.#INF, d = -1.#INF, e = -1.#IND, f = 2 }"
    db = LuaTableParser(src).parse_document()["WoWStateDB"]
    assert math.isnan(db["a"]) and math.isnan(db["b"]) and math.isnan(db["e"])
    assert db["c"] == math.inf and db["d"] == -math.inf
    assert db["f"] == 2


def test_table_keys_must_be_hashable_scalars() -> None:
    with pytest.raises(LuaSyntaxError, match="table keys"):
        LuaTableParser("WoWStateDB = { [{}] = 1 }").parse_document()
    with pytest.raises(LuaSyntaxError, match="table keys"):
        LuaTableParser("WoWStateDB = { [nil] = 1 }").parse_document()


def test_strip_bootstrap_markers() -> None:
    wow_carrier = "\ufeffWoWStateDB = { ok = true }\n\n-- WOWSTATE_BOOTSTRAP_V1\npcall(function() end)\n"
    assert strip_bootstrap(wow_carrier).strip() == "WoWStateDB = { ok = true }"

    v2_carrier = "WoWStateDB = { ok = true }\n-- WOWSTATE_BOOTSTRAP_V2\npcall(function() end)\n"
    assert strip_bootstrap(v2_carrier).strip() == "WoWStateDB = { ok = true }"


def test_normalize_arrays_preserves_maps_and_empty() -> None:
    data = {
        "seq": {1: "a", 2: "b", 3: "c"},
        "nested": {1: {1: 10, 2: 20}},
        "empty": {},
        "sparse": {1: "x", 3: "z"},
        "spellMap": {116: "Frostbolt", 133: "Fireball"},
        "mixed": {1: "a", "k": "v"},
    }
    norm = normalize_arrays(data)
    assert norm["seq"] == ["a", "b", "c"]
    assert norm["nested"] == [[10, 20]]
    assert norm["empty"] == {}
    assert norm["sparse"] == {1: "x", 3: "z"}
    assert norm["spellMap"] == {116: "Frostbolt", 133: "Fireball"}
    assert norm["mixed"] == {1: "a", "k": "v"}


def test_syntax_errors_include_location() -> None:
    with pytest.raises(LuaSyntaxError, match=r"line 2, col"):
        LuaTableParser("WoWStateDB = {\n  bad = ,\n}").parse_document()

    with pytest.raises(LuaSyntaxError, match="unterminated long string"):
        LuaTableParser("WoWStateDB = [[unclosed").parse_document()


def test_read_sv_errors(tmp_path: Path) -> None:
    with pytest.raises(SVError, match="not found"):
        read_sv(tmp_path / "missing.lua")

    with pytest.raises(SVError, match="directory"):
        read_sv(tmp_path)

    empty = tmp_path / "empty.lua"
    empty.write_text("-- WOWSTATE_BOOTSTRAP_V1\n", encoding="utf-8")
    with pytest.raises(SVError, match="empty"):
        read_sv(empty)


def test_find_db_table() -> None:
    name, db = find_db_table({"OtherDB": {"a": 1}, "WoWStateDB": {"b": 2}})
    assert name == "WoWStateDB"
    assert db == {"b": 2}

    name2, db2 = find_db_table({"OtherDB": {"a": 1}})
    assert name2 is None
    assert db2 is None
