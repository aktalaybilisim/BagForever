local ADDON, ns = ...

-- Pure text, item-link, slot-encoding and query-matching helpers (zero WoW API calls; unit testable).
local Parser = {}
ns.Parser = Parser

-- Strip WoW hyperlinks, textures, atlases and colour escape codes before slicing or logging.
function Parser.stripEscapes(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|H.-|h(.-)|h", "%1")
		:gsub("|A.-|a", "")
		:gsub("|T.-|t", "")
		:gsub("|c%x%x%x%x%x%x%x%x", "")
		:gsub("|r", ""))
end

-- Case-insensitive + Turkish UTF-8 folding so "İpek", "ipek", "Şeker", "seker" all match cleanly.
local FOLD_UTF8 = {
	["\196\177"] = "i", ["\196\176"] = "i", -- ı İ
	["\196\159"] = "g", ["\196\158"] = "g", -- ğ Ğ
	["\197\159"] = "s", ["\197\158"] = "s", -- ş Ş
	["\195\167"] = "c", ["\195\135"] = "c", -- ç Ç
	["\195\182"] = "o", ["\195\150"] = "o", -- ö Ö
	["\195\188"] = "u", ["\195\156"] = "u", -- ü Ü
}
function Parser.foldText(s)
	if type(s) ~= "string" then return "" end
	local folded = s:gsub("[\195\196\197][\128-\191]", FOLD_UTF8)
	return folded:lower()
end

-- Extract (itemID, displayName, itemString) from a WoW hyperlink or raw item string.
function Parser.parseItemLink(link)
	if type(link) == "number" then
		return link, nil, "item:" .. tostring(link)
	end
	if type(link) ~= "string" or link == "" then return nil, nil, nil end
	local itemStr = link:match("|H(item:[^|]+)|h") or link:match("^(item:[%d:%-]+)")
	local id = itemStr and tonumber(itemStr:match("^item:(%d+)")) or tonumber(link:match("item:(%d+)"))
	if not id or id <= 0 then return nil, nil, nil end
	local name = link:match("|h%[(.-)%]|h")
	return id, name, itemStr or ("item:" .. tostring(id))
end

-- Encode a slot as a compact SavedVariables string:
--   simple item, count=1  -> "4306"
--   simple item, count=20 -> "4306;20"
--   item with enchant/suffix -> "4306:928:0:0:0:0:1234;1" (or without ";1")
function Parser.encodeSlot(link, count)
	local id, _, itemStr = Parser.parseItemLink(link)
	if not id then return nil end
	count = math.floor(tonumber(count) or 1)
	if count < 1 then count = 1 end

	local key = tostring(id)
	if itemStr then
		local payload = itemStr:match("^item:([%d:%-]+)")
		if payload and payload:find(":", 1, true) then
			-- Keep full payload only when there is a non-zero enchant/gem/suffix field.
			local parts = {}
			local hasExtra = false
			local idx = 0
			for seg in (payload .. ":"):gmatch("([^:]*):") do
				idx = idx + 1
				parts[idx] = seg
				if idx >= 2 and idx <= 7 and seg ~= "" and seg ~= "0" then
					hasExtra = true
				end
			end
			if hasExtra then
				-- Trim trailing empty/zero tokens after field 7 to stay compact.
				while #parts > 7 and (parts[#parts] == "" or parts[#parts] == "0") do
					parts[#parts] = nil
				end
				key = table.concat(parts, ":")
			end
		end
	end

	if count > 1 then
		return key .. ";" .. tostring(count)
	end
	return key
end

-- Decode a stored slot value back into (itemID, count, itemString).
function Parser.decodeSlot(val)
	if type(val) == "number" then
		return val, 1, "item:" .. tostring(val)
	end
	if type(val) ~= "string" or val == "" then return nil, 0, nil end

	local main, cntStr = val:match("^([^;]+);(%d+)$")
	if not main then
		main = val
	end
	local id = tonumber(main:match("^(%d+)"))
	if not id or id <= 0 then return nil, 0, nil end
	local count = tonumber(cntStr) or 1
	if count < 1 then count = 1 end
	return id, count, "item:" .. main
end

-- Split a query into normalized whitespace tokens.
function Parser.tokenizeQuery(query)
	if type(query) ~= "string" then return {} end
	local clean = Parser.foldText(query):gsub("^%s+", ""):gsub("%s+$", "")
	if clean == "" then return {} end
	local tokens = {}
	for tok in clean:gmatch("%S+") do
		tokens[#tokens + 1] = tok
	end
	return tokens
end

-- Smart filter predicates for bag/bank/cross-character search (English & folded Turkish tags).
local SEARCH_TAGS = {
	boe          = function(m) return (m.isBoE or m.isBoU) and true or false end,
	boequip      = function(m) return (m.isBoE or m.isBoU) and true or false end,
	satilabilir  = function(m) return (m.isBoE or m.isBoU) and true or false end,
	bou          = function(m) return m.isBoU and true or false end,
	bop          = function(m) return m.isBound and true or false end,
	soulbound    = function(m) return m.isBound and true or false end,
	bound        = function(m) return m.isBound and true or false end,
	bagli        = function(m) return m.isBound and true or false end,
	new          = function(m) return m.isNew and true or false end,
	yeni         = function(m) return m.isNew and true or false end,
	quest        = function(m) return (m.isQuest or m.classID == 12) and true or false end,
	gorev        = function(m) return (m.isQuest or m.classID == 12) and true or false end,
	oldquest     = function(m) return m.questStale == true end,
	stalequest   = function(m) return m.questStale == true end,
	orphan       = function(m) return m.questStale == true end,
	eskigorev    = function(m) return m.questStale == true end,
	tamamlanmis  = function(m) return m.questStale == true end,
	donequest    = function(m) return m.questStatus == "completed" end,
	bitengorev   = function(m) return m.questStatus == "completed" end,
	poor         = function(m) return m.quality == 0 end,
	junk         = function(m) return m.quality == 0 end,
	gray         = function(m) return m.quality == 0 end,
	grey         = function(m) return m.quality == 0 end,
	cop          = function(m) return m.quality == 0 end,
	gri          = function(m) return m.quality == 0 end,
	common       = function(m) return m.quality == 1 end,
	white        = function(m) return m.quality == 1 end,
	beyaz        = function(m) return m.quality == 1 end,
	uncommon     = function(m) return m.quality == 2 end,
	green        = function(m) return m.quality == 2 end,
	yesil        = function(m) return m.quality == 2 end,
	rare         = function(m) return m.quality == 3 end,
	blue         = function(m) return m.quality == 3 end,
	mavi         = function(m) return m.quality == 3 end,
	epic         = function(m) return m.quality == 4 end,
	purple       = function(m) return m.quality == 4 end,
	mor          = function(m) return m.quality == 4 end,
	legendary    = function(m) return m.quality == 5 end,
	orange       = function(m) return m.quality == 5 end,
	turuncu      = function(m) return m.quality == 5 end,
	equip        = function(m) return m.classID == 2 or m.classID == 4 end,
	gear         = function(m) return m.classID == 2 or m.classID == 4 end,
	ekipman      = function(m) return m.classID == 2 or m.classID == 4 end,
	weapon       = function(m) return m.classID == 2 end,
	silah        = function(m) return m.classID == 2 end,
	armor        = function(m) return m.classID == 4 end,
	zirh         = function(m) return m.classID == 4 end,
	consumable   = function(m) return m.classID == 0 end,
	consumables  = function(m) return m.classID == 0 end,
	tuketilebilir = function(m) return m.classID == 0 end,
	iksir        = function(m) return m.classID == 0 end,
	reagent      = function(m) return m.classID == 5 or m.classID == 7 end,
	tradegoods   = function(m) return m.classID == 5 or m.classID == 7 end,
	malzeme      = function(m) return m.classID == 5 or m.classID == 7 end,
	meslek       = function(m) return m.classID == 5 or m.classID == 7 end,
	recipe       = function(m) return m.classID == 9 end,
	tarif        = function(m) return m.classID == 9 end,
	bag          = function(m) return m.classID == 1 or m.classID == 11 end,
	container    = function(m) return m.classID == 1 or m.classID == 11 end,
	canta        = function(m) return m.classID == 1 or m.classID == 11 end,
	usable       = function(m) return m.isUsable == true end,
	kullanilabilir = function(m) return m.isUsable == true end,
}

local function matchSingleToken(tok, haystack, idStr, meta)
	local exactId = tok:match("^#(%d+)$")
	if exactId then
		return idStr == exactId
	end
	if type(meta) == "table" then
		local op, rhs = tok:match("^([<>]=?)(.+)$")
		if op and rhs then
			local limit = Parser.parseMoneyInput(rhs)
			if limit ~= nil then
				if type(meta.sellPrice) ~= "number" then return false end
				local val = meta.sellPrice * math.max(1, tonumber(meta.count) or 1)
				if op == ">"  then return val > limit end
				if op == ">=" then return val >= limit end
				if op == "<"  then return val < limit end
				if op == "<=" then return val <= limit end
			end
		end
		local pred = SEARCH_TAGS[tok]
		if pred and pred(meta) then
			return true
		end
	end
	local foundName = haystack ~= "" and haystack:find(tok, 1, true) ~= nil
	local foundId = idStr ~= "" and idStr == tok
	return foundName or foundId
end

-- Returns true if every token in `query` matches item name, itemID, extra text, or smart filter tags
-- (e.g. "boe", "bound", "new", "quest", "junk", "green", "blue", "epic", "equip", "reagent", ">50s", "!junk").
function Parser.matchesQuery(query, itemName, itemID, extraText, meta)
	local tokens = Parser.tokenizeQuery(query)
	if #tokens == 0 then return true end

	local haystack = Parser.foldText(itemName or "")
	if extraText and extraText ~= "" then
		haystack = haystack .. " " .. Parser.foldText(extraText)
	end
	local idStr = itemID and tostring(itemID) or ""

	for i = 1, #tokens do
		local tok = tokens[i]
		local neg = false
		if tok:sub(1, 1) == "!" and #tok > 1 then
			neg = true
			tok = tok:sub(2)
		end
		local hit = matchSingleToken(tok, haystack, idStr, meta)
		if neg then hit = not hit end
		if not hit then return false end
	end
	return true
end

-- Format copper into "12g 34s 56c" (mode: false=plain, true=colored, "icons"=WoW coin textures).
function Parser.formatMoney(copper, mode)
	copper = math.floor(tonumber(copper) or 0)
	if copper < 0 then copper = 0 end
	local g = math.floor(copper / 10000)
	local s = math.floor(copper / 100) % 100
	local c = copper % 100
	local parts = {}
	if mode == "icons" then
		if g > 0 then parts[#parts + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t" end
		if s > 0 or g > 0 then parts[#parts + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t" end
		parts[#parts + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"
		return table.concat(parts, " ")
	end
	if g > 0 then
		parts[#parts + 1] = mode and ("|cffffd700" .. g .. "g|r") or (g .. "g")
	end
	if s > 0 or g > 0 then
		parts[#parts + 1] = mode and ("|cffc7c7cf" .. s .. "s|r") or (s .. "s")
	end
	parts[#parts + 1] = mode and ("|cffeda55f" .. c .. "c|r") or (c .. "c")
	return table.concat(parts, " ")
end

-- Format remaining mail lifetime (in seconds) into compact readable text + urgency tag:
--   urgency = "expired" (<= 0), "critical" (< 3d), "warn" (< 7d), "ok" (>= 7d)
function Parser.formatTimeLeft(seconds, L)
	if type(seconds) ~= "number" then return "", "ok" end
	if seconds <= 0 then
		return L("Süresi doldu", "Expired"), "expired"
	end
	-- Turkish spells out "gün": a bare "g" reads as gold next to the addon's "12g 34s" money text.
	if seconds < 3600 then
		local mins = math.max(1, math.floor(seconds / 60))
		return string.format(L("%d dk", "%dm"), mins), "critical"
	end
	if seconds < 86400 then
		local hrs = math.max(1, math.floor(seconds / 3600))
		return string.format(L("%d sa", "%dh"), hrs), "critical"
	end
	local days = math.floor(seconds / 86400)
	if days < 3 then
		local hrs = math.floor((seconds % 86400) / 3600)
		if hrs > 0 then
			return string.format(L("%d gün %d sa", "%dd %dh"), days, hrs), "critical"
		end
		return string.format(L("%d gün", "%dd"), days), "critical"
	end
	local text = string.format(L("%d gün", "%dd"), days)
	return text, (days < 7) and "warn" or "ok"
end

function Parser.formatTimeLeftColored(seconds, L)
	local text, urgency = Parser.formatTimeLeft(seconds, L)
	if text == "" then return "", urgency end
	if urgency == "expired" then
		return "|cffff3333" .. text .. "|r", urgency
	elseif urgency == "critical" then
		return "|cffff5555" .. text .. "|r", urgency
	elseif urgency == "warn" then
		return "|cffffb833" .. text .. "|r", urgency
	end
	return "|cff88ddaa" .. text .. "|r", urgency
end

-- What the game does when mail runs out: returns it to the sender, or deletes it.
function Parser.mailFate(willDelete, L)
	if willDelete then
		return "|cffff7777" .. L("sonra silinir", "then deleted") .. "|r"
	end
	return L("sonra iade", "then returned")
end

-- Time left on mail with what happens then, e.g. "27 gün sonra iade" / "returns in 27d".
function Parser.formatMailTimeLeft(seconds, willDelete, L)
	local text, urgency = Parser.formatTimeLeftColored(seconds, L)
	if text == "" then return "", urgency end
	if willDelete then
		return string.format(L("%s sonra |cffff7777silinir|r", "|cffff7777deleted|r in %s"), text), urgency
	end
	return string.format(L("%s sonra iade", "returned in %s"), text), urgency
end

-- Format location counts into a compact summary string and return (total, summary).
function Parser.formatLocations(bags, bank, equip, mail, L, mailTimeText)
	bags = bags or 0
	bank = bank or 0
	equip = equip or 0
	mail = mail or 0
	local total = bags + bank + equip + mail
	if total <= 0 then return 0, "" end

	local parts = {}
	if bags > 0 then parts[#parts + 1] = bags .. " " .. L("Çanta", "Bag") end
	if bank > 0 then parts[#parts + 1] = bank .. " " .. L("Banka", "Bank") end
	if mail > 0 then
		local mStr = mail .. " " .. L("Posta", "Mail")
		if type(mailTimeText) == "string" and mailTimeText ~= "" then
			mStr = mStr .. " (" .. mailTimeText .. ")"
		end
		parts[#parts + 1] = mStr
	end
	if equip > 0 then parts[#parts + 1] = equip .. " " .. L("Üstünde", "Equipped") end
	return total, table.concat(parts, " + ")
end

-- Parse user money input like "50c", "2s", "1g 50s", "150" into copper (or nil if invalid).
function Parser.parseMoneyInput(raw)
	if type(raw) == "number" then
		return raw >= 0 and math.floor(raw) or nil
	end
	if type(raw) ~= "string" then return nil end
	local s = raw:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if s == "" then return nil end
	local plain = tonumber(s)
	if plain then
		return plain >= 0 and math.floor(plain) or nil
	end
	local total = 0
	local matched = false
	for num, unit in s:gmatch("(%d+)%s*([gsc])") do
		matched = true
		local n = tonumber(num) or 0
		if unit == "g" then
			total = total + n * 10000
		elseif unit == "s" then
			total = total + n * 100
		else
			total = total + n
		end
	end
	if not matched then return nil end
	return total
end

-- Classify an item into a deterministic sort priority group:
--   1 = Hearthstone / Tools
--   2 = Consumables (potions, food, drink, scrolls, bandages)
--   3 = Equipment (weapons & armor)
--   4 = Quest items
--   5 = Trade goods / Reagents / Recipes / Gems
--   6 = Containers / Keys / Miscellaneous (non-junk)
--   99 = Junk (Poor / gray quality == 0) -> placed separately at the bottom end of regular bags
function Parser.sortGroup(itemID, quality, classID, itemType, isQuest)
	quality = tonumber(quality) or 1
	if quality == 0 and not isQuest then
		return 99
	end
	if itemID == 6948 then
		return 1
	end
	if isQuest or classID == 12 or itemType == "Quest" then
		return 4
	end
	if classID == 0 or itemType == "Consumable" then
		return 2
	end
	if classID == 2 or classID == 4 or itemType == "Weapon" or itemType == "Armor" then
		return 3
	end
	if classID == 5 or classID == 7 or classID == 9 or classID == 3
		or itemType == "Trade Goods" or itemType == "Reagent" or itemType == "Recipe" or itemType == "Gem" then
		return 5
	end
	return 6
end

-- Comparator for two item descriptors: { group, classID, subClassID, quality, name, itemID, count }.
function Parser.compareSortItems(a, b)
	if a.group ~= b.group then return a.group < b.group end
	local ca, cb = a.classID or 99, b.classID or 99
	if ca ~= cb then return ca < cb end
	local sa, sb = a.subClassID or 99, b.subClassID or 99
	if sa ~= sb then return sa < sb end
	local qa, qb = a.quality or 1, b.quality or 1
	if qa ~= qb then return qa > qb end
	local na, nb = a.name or "", b.name or ""
	if na ~= nb then return na < nb end
	if (a.itemID or 0) ~= (b.itemID or 0) then return (a.itemID or 0) < (b.itemID or 0) end
	return (a.count or 1) > (b.count or 1)
end

