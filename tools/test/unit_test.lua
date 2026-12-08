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

print(bad == 0 and "ALL UNIT CASES PASS" or (bad .. " UNIT CASE(S) FAILED"))
if bad > 0 then error("unit cases failed") end
