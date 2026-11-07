-- fixture.lua: synthetic MuseState SavedVariables for read_state.py's self-test.
-- Exercises escaped strings, nested tables, numbers, booleans, sparse arrays,
-- implicit sequence entries, trailing commas, semicolons and comments.
MuseState4DB = {
	["version"] = 1,
	["lastKey"] = "Bri'Ann - Forever Realm",
	["updatedAt"] = 1762360496,
	["playtime"] = {
		["totalSec"] = 1053006,
		["levelSec"] = 3723,
		["capturedAt"] = 1762360490,
	},
	["session"] = { ["loginAt"] = 1762359000; },
	["characters"] = {
		["Bri'Ann - Forever Realm"] = {
			["collectedAt"] = 1762360496,
			["collectedAtText"] = "2026-11-05 12:34:56",
			["character"] = {
				["name"] = "Bri'Ann",
				["realm"] = "Forever Realm",
				["class"] = "Priest",
				["classFile"] = "PRIEST",
				["race"] = "Night Elf",
				["faction"] = "Alliance",
				["level"] = 60,
				["xp"] = 123456,
				["xpMax"] = 250000,
				["restedXP"] = 42000,
				["money"] = 1234567,
				["bindLocation"] = "Stormwind\\ City\nDock\tBay",
				["isPVP"] = false,
				["guild"] = {
					["name"] = "The \"Quoted\" Guild",
					["rankName"] = "Officer",
					["rankIndex"] = 2,
				},
			},
			["location"] = {
				["zone"] = "Elwynn Forest",
				["subZone"] = "Goldshire",
				["realZone"] = "Elwynn Forest",
				["mapID"] = 1414,
				["mapName"] = "Elwynn Forest",
				["x"] = 42.31,
				["y"] = 67.02,
			},
			["skills"] = {
				[1] = { ["name"] = "Swords", ["rank"] = 225, ["maxRank"] = 225, ["modifier"] = 0, ["source"] = "skillLines" }, -- [1]
				[3] = { ["name"] = "First Aid", ["rank"] = 150, ["maxRank"] = 225, ["modifier"] = 0, ["source"] = "skillLines" }, -- [3]
				[7] = { ["name"] = "Cooking", ["rank"] = 75, ["maxRank"] = 150, ["source"] = "skillLines" }, -- [7]
			},
			["questLog"] = {
				[1] = { ["title"] = "The \"Lost\" Ring", ["id"] = 123, ["level"] = 12, ["complete"] = 0 },
				[2] = { ["title"] = "Call to Arms (Elwynn)", ["id"] = 456, ["level"] = 14, ["complete"] = 1 },
				[4] = { ["title"] = "A \\ Simple Task", ["id"] = 789, ["level"] = 9, ["complete"] = -1 },
			},
			["inventory"] = {
				[1] = { ["bag"] = 0, ["slot"] = 1, ["itemID"] = 6948, ["count"] = 1, ["link"] = "|cffffffff|Hitem:6948::::|h[Hearthstone]|h|r" },
				[2] = { ["bag"] = 0, ["slot"] = 2, ["itemID"] = 6948, ["count"] = 1, ["link"] = "|cffffffff|Hitem:6948::::|h[Hearthstone]|h|r" },
				[5] = { ["bag"] = 1, ["slot"] = 3, ["itemID"] = 2589, ["count"] = 20, ["link"] = "|cffffffff|Hitem:2589::::|h[Linen Cloth]|h|r" },
				{ ["bag"] = 2, ["slot"] = 1, ["itemID"] = 1181, ["count"] = 3 }, -- implicit sequence entry
			},
			["equipment"] = {
				[1] = { ["slot"] = 0, ["itemID"] = 111 },
				[2] = { ["slot"] = 3, ["itemID"] = 222 },
				[4] = { ["slot"] = 15, ["itemID"] = 333 },
			},
			["buffs"] = {
				[1] = { ["name"] = "Power Word: Fortitude", ["count"] = 1, ["duration"] = 3600, ["remainingSec"] = 1200 },
				[3] = { ["name"] = "Mark of the Wild\195\164", ["count"] = 3, ["duration"] = 1800 },
			},
			["debuffs"] = {},
			["knownSpellIDs"] = { [139] = "Renew", [17] = "Power Word: Shield"; },
			["apiProbe"] = {
				["C_Container"] = true,
				["C_QuestLog"] = true,
				["GetNumSkillLines"] = false,
			},
			["spellbook"] = {
				[1] = { ["name"] = "Frostbolt", ["subName"] = "Rank 1", ["tab"] = "Frost", ["id"] = 116, ["type"] = 1 },
				[2] = { ["name"] = "Arcane Intellect", ["tab"] = "Arcane", ["id"] = 1459, ["type"] = 1 },
			},
			["currencies"] = { [1] = { ["name"] = "Honor", ["quantity"] = 250, ["id"] = 1901 } },
			["reputations"] = { [1] = { ["name"] = "Stormwind", ["standing"] = 5, ["value"] = 1200, ["min"] = 0, ["max"] = 3000 } },
			["keptFromPrevious"] = { "spellbook" },
			["diag"] = {
				["spellbook"] = { ["_ok"] = true, ["items"] = "ok=2 nil=0 err=0" },
				["buffs"] = { ["_ok"] = false, ["_error"] = "boom" },
			},
			["bankCaptured"] = true,
			["questsCompletedCount"] = 137,
		},
	},
	["flags"] = {
		["neg"] = -12.5,
		["sci"] = 1.5e3,
		["hex"] = 0x2A,
		["ok"] = true,
		["no"] = false,
		["empty"] = {},
		["sparse"] = { [2] = "two", [8] = "eight" },
		["seq"] = { "alpha", "beta", "gamma" },
		["nilVal"] = nil,
	},
}
