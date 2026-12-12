-- Unit tests for Bag Forever's pure modules (Data.lua + Parser.lua).
local dir = "%DIR%"
local ns = {}

tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
format = string.format
strmatch, strfind, strsub, strlower, strupper = string.match, string.find, string.sub, string.lower, string.upper
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end

assert(loadfile(dir .. "/Data.lua"))("BagForever", ns)
assert(loadfile(dir .. "/Parser.lua"))("BagForever", ns)

local P = ns.Parser
local bad = 0
local function case(got, want, what)
	local ok = got == want
	if not ok then bad = bad + 1 end
	print(string.format("%s %-45s -> %s%s", ok and "ok  " or "FAIL", what, tostring(got),
		ok and "" or ("   (expected " .. tostring(want) .. ")")))
end

-- Turkish font glyph mapping
case(ns.T("Şehir ğüç ııı İpek"), "Sehir gü\195\167 iii Ipek", "ns.T maps unsupported Turkish letters")

-- Escape stripping
case(P.stripEscapes("|cffffffff|Hitem:4306::::::::60:::::::|h[Silk Cloth]|h|r"), "[Silk Cloth]", "stripEscapes keeps link label")

-- Link parsing
local id, name = P.parseItemLink("|cffffffff|Hitem:4306::::::::60:::::::|h[Silk Cloth]|h|r")
case(id, 4306, "parseItemLink extracts itemID")
case(name, "Silk Cloth", "parseItemLink extracts display name")

-- Slot encoding & decoding (plain stack)
local enc1 = P.encodeSlot("|cffffffff|Hitem:4306:0:0:0:0:0:0:0:60|h[Silk Cloth]|h|r", 20)
case(enc1, "4306;20", "encodeSlot compacts plain stack")
local decId, decCnt, decStr = P.decodeSlot(enc1)
case(decId, 4306, "decodeSlot itemID")
case(decCnt, 20, "decodeSlot count")
case(decStr, "item:4306", "decodeSlot itemString")

-- Slot encoding with enchant/suffix preserved
local enc2 = P.encodeSlot("|cff1eff00|Hitem:1234:928:0:0:0:0:555:0:60|h[Green Sword]|h|r", 1)
local e2Id, e2Cnt, e2Str = P.decodeSlot(enc2)
case(e2Id, 1234, "decodeSlot enchanted itemID")
case(e2Cnt, 1, "decodeSlot enchanted count=1")
case(e2Str:find("928", 1, true) ~= nil, true, "encodeSlot preserves enchant id")

-- Query folding & matching (Turkish & English)
case(P.foldText("İpek Kumaş Şeker"), "ipek kumas seker", "foldText folds Turkish UTF-8")
case(P.matchesQuery("silk cloth", "Silk Cloth", 4306), true, "matchesQuery multi-token")
case(P.matchesQuery("ipek kumas", "İpek Kumaş", 4306), true, "matchesQuery Turkish folded")
case(P.matchesQuery("#4306", "Silk Cloth", 4306), true, "matchesQuery exact #id")
case(P.matchesQuery("#9999", "Silk Cloth", 4306), false, "matchesQuery rejects wrong #id")
case(P.matchesQuery("wool", "Silk Cloth", 4306), false, "matchesQuery rejects non-match")

-- Money & location formatting
case(P.formatMoney(123456, false), "12g 34s 56c", "formatMoney plain")
case(P.formatMoney(50, false), "50c", "formatMoney copper only")
local tot, loc = P.formatLocations(40, 60, 0, 10, function(tr) return tr end)
case(tot, 110, "formatLocations total")
case(loc, "40 Çanta + 60 Banka + 10 Posta", "formatLocations Turkish summary")
local _, locWithMail = P.formatLocations(0, 9, 0, 80, function(_, en) return en end, "27d")
case(locWithMail, "9 Bank + 80 Mail (27d)", "formatLocations with mail countdown")

-- Mail remaining time formatting (live countdown)
local Ltr = function(tr) return tr end
local Len = function(_, en) return en end
local tExp, uExp = P.formatTimeLeft(-5, Ltr)
case(tExp .. ":" .. uExp, "Süresi doldu:expired", "formatTimeLeft expired")
local tMin, uMin = P.formatTimeLeft(1800, Len)
case(tMin .. ":" .. uMin, "30m:critical", "formatTimeLeft minutes")
local tHr, uHr = P.formatTimeLeft(5 * 3600, Ltr)
case(tHr .. ":" .. uHr, "5 sa:critical", "formatTimeLeft hours")
local tCritTr = P.formatTimeLeft(1.5 * 86400, Ltr)
case(tCritTr, "1 gün 12 sa", "formatTimeLeft Turkish days + hours")
local tCrit, uCrit = P.formatTimeLeft(1.5 * 86400, Len)
case(tCrit .. ":" .. uCrit, "1d 12h:critical", "formatTimeLeft < 3d critical")
local tWarn, uWarn = P.formatTimeLeft(5.2 * 86400, Ltr)
case(tWarn .. ":" .. uWarn, "5 gün:warn", "formatTimeLeft 3-6d warn (Turkish spells out gün, not g)")
local tOk, uOk = P.formatTimeLeft(28.4 * 86400, Len)
case(tOk .. ":" .. uOk, "28d:ok", "formatTimeLeft >= 7d ok")
local noColor = function(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
case(noColor(P.formatMailTimeLeft(27.5 * 86400, false, Ltr)), "27 gün sonra iade", "formatMailTimeLeft returned to sender")
case(noColor(P.formatMailTimeLeft(1.5 * 86400, true, Ltr)), "1 gün 12 sa sonra silinir", "formatMailTimeLeft deleted")
case(noColor(P.formatMailTimeLeft(1.5 * 86400, true, Len)), "deleted in 1d 12h", "formatMailTimeLeft deleted (English)")

-- Money input parsing
case(P.parseMoneyInput("50c"), 50, "parseMoneyInput 50c")
case(P.parseMoneyInput("1s"), 100, "parseMoneyInput 1s")
case(P.parseMoneyInput("2g 30s 5c"), 23005, "parseMoneyInput 2g 30s 5c")
case(P.parseMoneyInput("150"), 150, "parseMoneyInput plain copper")
case(P.parseMoneyInput("abc"), nil, "parseMoneyInput rejects invalid text")

-- Sort grouping (Hearthstone < Consumable < Equipment < Quest < Trade Goods < Junk=99)
case(P.sortGroup(6948, 1, 15, "Miscellaneous", false), 1, "sortGroup Hearthstone = 1")
case(P.sortGroup(118, 1, 0, "Consumable", false), 2, "sortGroup Consumable = 2")
case(P.sortGroup(10844, 3, 2, "Weapon", false), 3, "sortGroup Weapon = 3")
case(P.sortGroup(999, 1, 12, "Quest", true), 4, "sortGroup Quest = 4")
case(P.sortGroup(4306, 1, 7, "Trade Goods", false), 5, "sortGroup Trade Goods = 5")
case(P.sortGroup(2934, 0, 15, "Junk", false), 99, "sortGroup Poor/Junk = 99")

-- Specialty & profession bag classification and coloring (Classic, TBC/WotLK/MoP, and WoW Forever)
case(ns.getBagKind(0, 0), "normal", "getBagKind backpack = normal")
case(ns.getBagTone(0, 0), nil, "getBagTone normal bag = nil")
case(ns.getBagKind(4, 33554432), "special", "getBagKind Forever Skinning Satchel (0x2000000) = special")
case(ns.getBagTone(4, 33554432).key, "leather", "getBagTone Forever Skinning Satchel = leather")
case(ns.getBagTone(1, 0x0001).key, "quiver", "getBagTone Quiver (0x0001) = quiver")
case(ns.getBagTone(1, 0x0002).key, "ammo", "getBagTone Ammo Pouch (0x0002) = ammo")
case(ns.getBagTone(1, 0x0004).key, "soul", "getBagTone Soul Bag (0x0004) = soul")
case(ns.getBagTone(1, 0x0008).key, "leather", "getBagTone Leatherworking (0x0008) = leather")
case(ns.getBagTone(1, 0x0010).key, "inscription", "getBagTone Inscription (0x0010) = inscription")
case(ns.getBagTone(1, 0x0020).key, "herb", "getBagTone Herb Bag (0x0020) = herb")
case(ns.getBagTone(1, 0x0040).key, "enchant", "getBagTone Enchanting (0x0040) = enchant")
case(ns.getBagTone(1, 0x0080).key, "engineering", "getBagTone Engineering (0x0080) = engineering")
case(ns.getBagTone(1, 0x0200).key, "gem", "getBagTone Gem Bag (0x0200) = gem")
case(ns.getBagTone(1, 0x0400).key, "mining", "getBagTone Mining Bag (0x0400) = mining")
case(ns.getBagKind(1, 0x0800), "special", "getBagKind Fishing/Tackle (0x0800) is special, not reagent")
case(ns.getBagTone(1, 0x8000).key, "fishing", "getBagTone Tackle Box (0x8000) = fishing")
case(ns.getBagTone(1, 0x10000).key, "cooking", "getBagTone Cooking Bag (0x10000) = cooking")
case(ns.getBagKind(1, 0x00080000), "reagent", "getBagKind Dragonflight Reagent (0x80000) = reagent")
case(ns.getBagTone(1, 0x04000000, "Apprentice's Herb Pouch").key, "herb", "getBagTone unknown Forever bit falls back to bag name (herb)")
case(ns.getBagTone(1, 0x04000000, "Apprentice's Mining Pack").key, "mining", "getBagTone unknown Forever bit falls back to bag name (mining)")
case(ns.getBagTone(1, 0x04000000, "Mystery Satchel").key, "special", "getBagTone any unknown non-zero family gets default special tone")

-- Smart search filters (EN & TR tags, negation, price operators, combined with text)
local boeSword = { quality = 2, classID = 2, isBoE = true, isBound = false, isNew = true, sellPrice = 8500, count = 1 }
local bopStaff = { quality = 3, classID = 2, isBoE = false, isBound = true, isNew = false, sellPrice = 25000, count = 1 }
local grayJunk = { quality = 0, classID = 15, isBoE = false, isBound = false, isNew = false, sellPrice = 5, count = 3 }
local greenPage = { quality = 1, classID = 12, isQuest = true, isBoE = false, isBound = false, isNew = false, sellPrice = 0, count = 1 }
case(P.matchesQuery("boe", "Emerald Blade", 5001, "Weapon", boeSword), true, "matchesQuery tag 'boe' matches unbound BoE")
case(P.matchesQuery("boe", "Spire of Hakkar", 10844, "Weapon", bopStaff), false, "matchesQuery tag 'boe' rejects BoP")
case(P.matchesQuery("satilabilir yesil", "Emerald Blade", 5001, "Weapon", boeSword), true, "matchesQuery Turkish 'satilabilir yesil' matches green BoE")
case(P.matchesQuery("bound rare", "Spire of Hakkar", 10844, "Weapon", bopStaff), true, "matchesQuery 'bound rare' matches blue BoP")
case(P.matchesQuery("equip !bound", "Emerald Blade", 5001, "Weapon", boeSword), true, "matchesQuery negation 'equip !bound' matches unbound BoE weapon")
case(P.matchesQuery("equip !bound", "Spire of Hakkar", 10844, "Weapon", bopStaff), false, "matchesQuery negation 'equip !bound' rejects bound staff")
case(P.matchesQuery("yeni", "Emerald Blade", 5001, "Weapon", boeSword), true, "matchesQuery Turkish 'yeni' matches new item")
case(P.matchesQuery("new", "Spire of Hakkar", 10844, "Weapon", bopStaff), false, "matchesQuery 'new' rejects non-new item")
case(P.matchesQuery("green", "Green Hills of Stranglethorn", 2725, "Quest", greenPage), true, "matchesQuery 'green' still matches item name containing Green")
case(P.matchesQuery("junk <50c", "Ruined Pelt", 2934, "Junk", grayJunk), true, "matchesQuery 'junk <50c' matches 15c stack")
case(P.matchesQuery(">1g", "Spire of Hakkar", 10844, "Weapon", bopStaff), true, "matchesQuery '>1g' matches 2g 50s staff")
case(P.matchesQuery(">1g", "Emerald Blade", 5001, "Weapon", boeSword), false, "matchesQuery '>1g' rejects 85s sword")
case(P.matchesQuery("!cop", "Ruined Pelt", 2934, "Junk", grayJunk), false, "matchesQuery '!cop' excludes Turkish junk")
local staleDone = { quality = 1, classID = 12, isQuest = true, questStale = true, questStatus = "completed", sellPrice = 0, count = 1 }
local staleOrphan = { quality = 1, classID = 12, isQuest = true, questStale = true, questStatus = "abandoned", sellPrice = 0, count = 1 }
local activeQuest = { quality = 1, classID = 12, isQuest = true, questStale = false, questStatus = "active", sellPrice = 0, count = 1 }
case(P.matchesQuery("oldquest", "Old Relic", 9001, "Quest", staleDone), true, "matchesQuery 'oldquest' matches completed stale quest item")
case(P.matchesQuery("eskigorev", "Old Relic", 9002, "Quest", staleOrphan), true, "matchesQuery Turkish 'eskigorev' matches abandoned stale quest item")
case(P.matchesQuery("donequest", "Old Relic", 9001, "Quest", staleDone), true, "matchesQuery 'donequest' matches completed quest item")
case(P.matchesQuery("donequest", "Old Relic", 9002, "Quest", staleOrphan), false, "matchesQuery 'donequest' rejects non-completed abandoned item")
case(P.matchesQuery("oldquest", "Active Relic", 9003, "Quest", activeQuest), false, "matchesQuery 'oldquest' rejects active quest item")

print(bad == 0 and "ALL UNIT CASES PASS" or (bad .. " UNIT CASE(S) FAILED"))
if bad > 0 then error("unit cases failed") end
