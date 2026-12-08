local ADDON, ns = ...
local P = ns.Parser

-- Account-wide cross-character inventory memory engine (SavedVariables: BagForeverDB).
local Store = {}
ns.Store = Store

local db
local currentRealm
local currentCharKey
local currentChar
local pendingMail
local countsCache = {} -- "realm\0charKey" -> { bags = {}, bank = {}, equip = {}, mail = {} }

Store.atBank = false

-- ---------------------------------------------------------------------------------------------
-- Safe Container & Item API fallbacks (WoW Forever 1.60.x & Classic Era 1.15.x)

local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

function Store.getBagNumSlots(bag)
	local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
	if not fn then return 0 end
	local ok, n = pcall(fn, bag)
	if not ok or isSecret(n) then return 0 end
	return tonumber(n) or 0
end

function Store.getBagFreeSlots(bag)
	local fn = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
	if not fn then return 0, 0 end
	local ok, free, family = pcall(fn, bag)
	if not ok or isSecret(free) then return 0, 0 end
	return tonumber(free) or 0, tonumber(family) or 0
end

function Store.getBagName(bag)
	local fn = (C_Container and C_Container.GetBagName) or GetBagName
	if not fn then return nil end
	local ok, name = pcall(fn, bag)
	if not ok or isSecret(name) or type(name) ~= "string" or name == "" then return nil end
	return name
end

function Store.bagToInvSlot(bag)
	if type(bag) ~= "number" or bag <= 0 then return nil end
	local fn = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
	if fn then
		local ok, inv = pcall(fn, bag)
		if ok and inv and not isSecret(inv) then return inv end
	end
	if ns.isBankBag(bag) and bag ~= ns.BANK_BAG and BankButtonIDToInvSlotID then
		local ok, inv = pcall(BankButtonIDToInvSlotID, bag - ns.NUM_BAG_SLOTS, 1)
		if ok and inv and not isSecret(inv) then return inv end
	end
	return nil
end

function Store.getSlotQuestInfo(bag, slot, info, isLive)
	local isQuest, isStarter = false, false
	if isLive then
		local fn = (C_Container and C_Container.GetContainerItemQuestInfo) or GetContainerItemQuestInfo
		if fn then
			local ok, a, b, c = pcall(fn, bag, slot)
			if ok and not isSecret(a) then
				if type(a) == "table" then
					if a.questID and not a.isActive then isStarter = true end
					if a.isQuestItem or a.questID then isQuest = true end
				else
					if b and not c then isStarter = true end
					if a or b then isQuest = true end
				end
			end
		end
	end
	if not isQuest and info then
		if info.classID == 12 or info.type == "Quest" then
			isQuest = true
		end
	end
	return isQuest, isStarter
end

function Store.getBankSlotPurchaseInfo(realm, charKey)
	local live = Store.isCurrentChar(realm, charKey) and Store.atBank
	if live and GetNumBankSlots then
		local ok, numSlots, full = pcall(GetNumBankSlots)
		if ok and not isSecret(numSlots) then
			numSlots = tonumber(numSlots) or 0
			full = full and true or false
			local cost
			if not full and GetBankSlotCost then
				local okC, c = pcall(GetBankSlotCost, numSlots)
				if okC and not isSecret(c) then cost = tonumber(c) end
			end
			if currentChar then
				currentChar.bankPurchased = numSlots
				currentChar.bankFull = full
			end
			return numSlots, full, cost, true
		end
	end

	local ch = Store.getCharData(realm, charKey)
	if not ch then return nil, false, nil, false end
	local numSlots = tonumber(ch.bankPurchased)
	local full = ch.bankFull and true or false
	if numSlots == nil and type(ch.bank) == "table" then
		local highest = 0
		for bag, bagData in pairs(ch.bank) do
			if type(bag) == "number" and bag > ns.NUM_BAG_SLOTS and type(bagData) == "table" and (bagData.size or 0) > 0 then
				local idx = bag - ns.NUM_BAG_SLOTS
				if idx > highest then highest = idx end
			end
		end
		if highest > 0 then numSlots = highest end
	end
	return numSlots, full, nil, false
end

function Store.getLiveContainerItem(bag, slot)
	if C_Container and C_Container.GetContainerItemInfo then
		local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
		if ok and type(info) == "table" and not isSecret(info.itemID) then
			return info.itemID, info.stackCount or 1, info.hyperlink, info.iconFileID, info.quality, info.isLocked, info.isReadable
		end
		return nil
	end
	if GetContainerItemInfo then
		local ok, icon, count, locked, quality, readable, _, link, _, _, itemID = pcall(GetContainerItemInfo, bag, slot)
		if ok and (link or itemID) and not isSecret(link) then
			if not itemID and link then itemID = P.parseItemLink(link) end
			return itemID, count or 1, link, icon, quality, locked, readable
		end
	end
	return nil
end

function Store.getLiveItemCount(itemID, includeBank)
	local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
	if not fn then return nil end
	local ok, n = pcall(fn, itemID, includeBank and true or false)
	if not ok or isSecret(n) then return nil end
	return tonumber(n) or 0
end

-- ---------------------------------------------------------------------------------------------
-- Character & Realm identity (WoW Forever uses First + Surname and GameRules rulesets)

function Store.detectIdentity()
	local name, second
	if UnitFullName then
		local ok, a, b = pcall(UnitFullName, "player")
		if ok and type(a) == "string" and a ~= "" then name, second = a, b end
	end
	if not name and UnitName then
		local ok, a = pcall(UnitName, "player")
		if ok and type(a) == "string" and a ~= "" then name = a end
	end
	name = name or "Player"

	if ns.IS_FOREVER then
		local full = (type(second) == "string" and second ~= "") and (name .. " " .. second) or name
		local rp, hc, pvp = false, false, false
		if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
			if Enum.GameRule.RPRuleset then
				local ok, v = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.RPRuleset)
				rp = ok and v and true or false
			end
			if Enum.GameRule.HardcoreRuleset then
				local ok, v = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.HardcoreRuleset)
				hc = ok and v and true or false
			end
			if Enum.GameRule.PvPRuleset then
				local ok, v = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.PvPRuleset)
				pvp = ok and v and true or false
			end
		end
		local realm = (rp and "RP-" or "") .. (hc and "Hardcore" or (pvp and "PvP" or "PvE"))
		return full, realm
	end

	local realm
	if GetNormalizedRealmName then
		local ok, r = pcall(GetNormalizedRealmName)
		if ok and type(r) == "string" and r ~= "" then realm = r end
	end
	if not realm and GetRealmName then
		local ok, r = pcall(GetRealmName)
		if ok and type(r) == "string" and r ~= "" then realm = r end
	end
	return name, realm or "Realm"
end

local function cacheKey(realm, charKey)
	return tostring(realm) .. "\0" .. tostring(charKey)
end

local function invalidateCounts(realm, charKey)
	countsCache[cacheKey(realm, charKey)] = nil
end

-- ---------------------------------------------------------------------------------------------
-- Shared Item Catalog (enables instant offline search by name even on cold client cache)

function Store.rememberItem(itemID, link, icon, quality, name, itemType, subType, classID)
	if not db or not itemID then return end
	itemID = tonumber(itemID)
	if not itemID or itemID <= 0 then return end

	if type(db.items) ~= "table" then db.items = {} end
	local rec = db.items[itemID]
	if type(rec) ~= "table" then
		rec = {}
		db.items[itemID] = rec
	end

	if link and not name then
		local _, parsedName = P.parseItemLink(link)
		name = parsedName
	end

	local needMeta = (not name or not icon or quality == nil
		or (not itemType and not rec.type)
		or (classID == nil and rec.classID == nil))
	if needMeta and GetItemInfo then
		local ok, gName, gLink, gQual, _, _, gType, gSub, _, _, gIcon, _, gClassID = pcall(GetItemInfo, link or itemID)
		if ok and gName and not isSecret(gName) then
			name = name or gName
			link = link or gLink
			if quality == nil then quality = gQual end
			icon = icon or gIcon
			itemType = itemType or gType
			subType = subType or gSub
			if classID == nil then classID = tonumber(gClassID) end
		end
	end

	if not icon then
		local iconFn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
		if iconFn then
			local ok, tex = pcall(iconFn, itemID)
			if ok and tex and not isSecret(tex) then icon = tex end
		end
	end

	if name and name ~= "" then rec.name = name end
	if quality ~= nil then rec.quality = quality end
	if icon then rec.icon = icon end
	if itemType and itemType ~= "" then rec.type = itemType end
	if subType and subType ~= "" then rec.subType = subType end
	if classID ~= nil then rec.classID = classID end
	if type(link) == "string" and link:find("|Hitem:", 1, true) then
		rec.link = link
	end
end

function Store.getItemMeta(itemID, itemString)
	itemID = tonumber(itemID)
	local rec = db and db.items and itemID and db.items[itemID]
	local name = rec and rec.name
	local quality = rec and rec.quality
	local icon = rec and rec.icon
	local link = rec and rec.link
	local itemType = rec and rec.type
	local subType = rec and rec.subType
	local classID = rec and rec.classID

	if (not name or not icon or quality == nil or not itemType or classID == nil) and itemID and GetItemInfo then
		local ok, gName, gLink, gQual, _, _, gType, gSub, _, _, gIcon, _, gClassID = pcall(GetItemInfo, itemString or itemID)
		if ok and gName and not isSecret(gName) then
			name = name or gName
			quality = quality ~= nil and quality or gQual
			icon = icon or gIcon
			link = link or gLink
			itemType = itemType or gType
			subType = subType or gSub
			if classID == nil then classID = tonumber(gClassID) end
			Store.rememberItem(itemID, link, icon, quality, name, itemType, subType, classID)
		end
	end
	if not icon and itemID then
		local iconFn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
		if iconFn then
			local ok, tex = pcall(iconFn, itemID)
			if ok and tex and not isSecret(tex) then icon = tex end
		end
	end

	return {
		itemID = itemID,
		name = name or (itemID and ("Item #" .. tostring(itemID)) or ""),
		quality = quality ~= nil and quality or 1,
		icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
		link = link or itemString or (itemID and ("item:" .. tostring(itemID))),
		type = itemType or "",
		subType = subType or "",
		classID = classID,
	}
end

-- ---------------------------------------------------------------------------------------------
-- Initialization & Scanning

function Store.init(savedDb)
	db = savedDb
	if type(db.realms) ~= "table" then db.realms = {} end
	if type(db.items) ~= "table" then db.items = {} end
	wipe(countsCache)

	currentCharKey, currentRealm = Store.detectIdentity()
	if type(db.realms[currentRealm]) ~= "table" then db.realms[currentRealm] = {} end
	local ch = db.realms[currentRealm][currentCharKey]
	if type(ch) ~= "table" then
		ch = {}
		db.realms[currentRealm][currentCharKey] = ch
	end
	currentChar = ch

	ch.name = currentCharKey
	ch.realm = currentRealm
	ch.bags = type(ch.bags) == "table" and ch.bags or {}
	ch.bank = type(ch.bank) == "table" and ch.bank or {}
	ch.equip = type(ch.equip) == "table" and ch.equip or {}
	ch.mail = type(ch.mail) == "table" and ch.mail or {}

	if UnitClass then
		local ok, _, token = pcall(UnitClass, "player")
		if ok and type(token) == "string" then ch.class = token end
	end
	if UnitFactionGroup then
		local ok, fac = pcall(UnitFactionGroup, "player")
		if ok and type(fac) == "string" then ch.faction = fac end
	end
	if UnitLevel then
		local ok, lvl = pcall(UnitLevel, "player")
		if ok and tonumber(lvl) then ch.level = tonumber(lvl) end
	end
	ch.updated = time and time() or 0

	Store.scanMoney()
	Store.scanInventoryBags()
	Store.scanAllEquip()
	return ch
end

function Store.current()
	return currentRealm, currentCharKey, currentChar
end

function Store.isCurrentChar(realm, charKey)
	return realm == currentRealm and charKey == currentCharKey
end

function Store.scanMoney()
	if not currentChar or not GetMoney then return end
	local ok, m = pcall(GetMoney)
	if ok and tonumber(m) then
		currentChar.money = tonumber(m)
		currentChar.updated = time and time() or currentChar.updated
	end
end

function Store.scanLevel(level)
	if not currentChar then return end
	level = tonumber(level)
	if not level and UnitLevel then
		local ok, l = pcall(UnitLevel, "player")
		if ok then level = tonumber(l) end
	end
	if level and level > 0 then currentChar.level = level end
end

local function scanBagInto(containerMap, bag)
	local size = Store.getBagNumSlots(bag)
	if size <= 0 then
		containerMap[bag] = nil
		return
	end

	local _, family = Store.getBagFreeSlots(bag)
	local bagLink
	local invSlot = Store.bagToInvSlot(bag)
	if invSlot and GetInventoryItemLink then
		local ok, l = pcall(GetInventoryItemLink, "player", invSlot)
		if ok and type(l) == "string" and not isSecret(l) then
			bagLink = P.encodeSlot(l, 1)
			local bid = P.parseItemLink(l)
			if bid then Store.rememberItem(bid, l) end
		end
	end

	local items = {}
	for slot = 1, size do
		local itemID, count, link, icon, quality = Store.getLiveContainerItem(bag, slot)
		if itemID then
			local encoded = P.encodeSlot(link or itemID, count)
			if encoded then
				items[slot] = encoded
				Store.rememberItem(itemID, link, icon, quality)
			end
		end
	end

	containerMap[bag] = {
		size = size,
		family = family or 0,
		link = bagLink,
		items = items,
	}
end

function Store.scanBag(bag)
	if not currentChar then return end
	if ns.isBankBag(bag) then
		if not Store.atBank then return end
		scanBagInto(currentChar.bank, bag)
	else
		if bag == ns.KEYRING_BAG and HasKey and not HasKey() then
			currentChar.bags[bag] = nil
		else
			scanBagInto(currentChar.bags, bag)
		end
	end
	currentChar.updated = time and time() or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

function Store.scanInventoryBags()
	if not currentChar then return end
	local bags = ns.getInventoryBags(true)
	for i = 1, #bags do
		scanBagInto(currentChar.bags, bags[i])
	end
	if HasKey and not HasKey() then
		currentChar.bags[ns.KEYRING_BAG] = nil
	end
	currentChar.updated = time and time() or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

function Store.scanBank()
	if not currentChar or not Store.atBank then return end
	local bags = ns.getBankBags()
	for i = 1, #bags do
		scanBagInto(currentChar.bank, bags[i])
	end
	Store.getBankSlotPurchaseInfo(currentRealm, currentCharKey)
	currentChar.bankScannedAt = time and time() or 1
	currentChar.updated = time and time() or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

function Store.scanEquipSlot(slot)
	if not currentChar or not GetInventoryItemLink then return end
	local ok, link = pcall(GetInventoryItemLink, "player", slot)
	if ok and type(link) == "string" and not isSecret(link) then
		local count = 1
		if GetInventoryItemCount then
			local okC, c = pcall(GetInventoryItemCount, "player", slot)
			if okC and tonumber(c) and tonumber(c) > 0 then count = tonumber(c) end
		end
		local encoded = P.encodeSlot(link, count)
		currentChar.equip[slot] = encoded
		local itemID = P.parseItemLink(link)
		if itemID then Store.rememberItem(itemID, link) end
	else
		currentChar.equip[slot] = nil
	end
	invalidateCounts(currentRealm, currentCharKey)
end

function Store.scanAllEquip()
	if not currentChar then return end
	for slot = 1, ns.MAX_EQUIP_SLOT do
		Store.scanEquipSlot(slot)
	end
end

function Store.scanMail()
	if not currentChar or not GetInboxNumItems then return end
	local mail = {}
	local okNum, numItems = pcall(GetInboxNumItems)
	numItems = (okNum and tonumber(numItems)) or 0
	local maxAtt = ATTACHMENTS_MAX_RECEIVE or 12
	for i = 1, numItems do
		for j = 1, maxAtt do
			local link
			if GetInboxItemLink then
				local okL, l = pcall(GetInboxItemLink, i, j)
				if okL and type(l) == "string" and not isSecret(l) then link = l end
			end
			if link then
				local count = 1
				if GetInboxItem then
					local okI, _, _, _, c = pcall(GetInboxItem, i, j)
					if okI and tonumber(c) and tonumber(c) > 0 then count = tonumber(c) end
				end
				local idx = (i - 1) * maxAtt + j
				mail[idx] = P.encodeSlot(link, count)
				local itemID = P.parseItemLink(link)
				if itemID then Store.rememberItem(itemID, link) end
			end
		end
	end
	currentChar.mail = mail
	currentChar.updated = time and time() or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

-- Track outgoing mail to alts so their mailbox memory updates immediately upon MAIL_SEND_SUCCESS.
function Store.onSendMail(recipient)
	if type(recipient) ~= "string" or recipient == "" or isSecret(recipient) then
		pendingMail = nil
		return
	end
	local playerPart, realmPart = recipient:match("^([^%-]+)%-(.+)$")
	if not playerPart then playerPart = recipient end
	local items = {}
	local maxSend = ATTACHMENTS_MAX_SEND or 12
	for i = 1, maxSend do
		local link
		if GetSendMailItemLink then
			local okL, l = pcall(GetSendMailItemLink, i)
			if okL and type(l) == "string" and not isSecret(l) then link = l end
		end
		if link then
			local count = 1
			if GetSendMailItem then
				local okI, _, _, _, c = pcall(GetSendMailItem, i)
				if okI and tonumber(c) and tonumber(c) > 0 then count = tonumber(c) end
			end
			items[#items + 1] = { encoded = P.encodeSlot(link, count), link = link }
		end
	end
	if #items > 0 then
		pendingMail = {
			recipient = P.foldText(strtrim(playerPart)),
			realm = realmPart and strtrim(realmPart) or currentRealm,
			items = items,
		}
	else
		pendingMail = nil
	end
end

function Store.onMailSendSuccess()
	if not pendingMail or not db or type(db.realms) ~= "table" then
		pendingMail = nil
		return
	end
	local targetRealm = db.realms[pendingMail.realm]
	if type(targetRealm) == "table" then
		for cKey, ch in pairs(targetRealm) do
			local foldedKey = P.foldText(cKey)
			local firstWord = foldedKey:match("^%S+") or foldedKey
			if foldedKey == pendingMail.recipient or firstWord == pendingMail.recipient then
				if type(ch.mail) ~= "table" then ch.mail = {} end
				local maxIdx = 0
				for k in pairs(ch.mail) do
					if type(k) == "number" and k > maxIdx then maxIdx = k end
				end
				for i = 1, #pendingMail.items do
					local entry = pendingMail.items[i]
					if entry.encoded then
						maxIdx = maxIdx + 1
						ch.mail[maxIdx] = entry.encoded
						local itemID = P.parseItemLink(entry.link)
						if itemID then Store.rememberItem(itemID, entry.link) end
					end
				end
				invalidateCounts(pendingMail.realm, cKey)
				break
			end
		end
	end
	pendingMail = nil
end

function Store.onMailFailed()
	pendingMail = nil
end

-- ---------------------------------------------------------------------------------------------
-- Fast Cross-Character Query & Search Engine

local function aggregateSlotMap(out, slotMap)
	if type(slotMap) ~= "table" then return end
	for _, encoded in pairs(slotMap) do
		local id, count = P.decodeSlot(encoded)
		if id and count > 0 then
			out[id] = (out[id] or 0) + count
		end
	end
end

local function buildCharCounts(realm, charKey, ch)
	local key = cacheKey(realm, charKey)
	local cached = countsCache[key]
	if cached then return cached end

	local c = { bags = {}, bank = {}, equip = {}, mail = {} }
	if type(ch.bags) == "table" then
		for _, bagData in pairs(ch.bags) do
			if type(bagData) == "table" then aggregateSlotMap(c.bags, bagData.items) end
		end
	end
	if type(ch.bank) == "table" then
		for _, bagData in pairs(ch.bank) do
			if type(bagData) == "table" then aggregateSlotMap(c.bank, bagData.items) end
		end
	end
	aggregateSlotMap(c.equip, ch.equip)
	aggregateSlotMap(c.mail, ch.mail)

	countsCache[key] = c
	return c
end

function Store.listCharacters(opts)
	opts = opts or {}
	local sameRealm = opts.sameRealmOnly
	if sameRealm == nil then sameRealm = db and db.sameRealmOnly end
	local sameFaction = opts.sameFactionOnly
	if sameFaction == nil then sameFaction = db and db.sameFactionOnly end
	local myFaction = currentChar and currentChar.faction

	local list = {}
	if not db or type(db.realms) ~= "table" then return list end
	for realm, chars in pairs(db.realms) do
		if (not sameRealm or realm == currentRealm) and type(chars) == "table" then
			for cKey, ch in pairs(chars) do
				if type(ch) == "table" then
					if not sameFaction or not myFaction or not ch.faction or ch.faction == myFaction then
						list[#list + 1] = {
							realm = realm,
							charKey = cKey,
							name = ch.name or cKey,
							class = ch.class,
							faction = ch.faction,
							level = ch.level or 0,
							money = ch.money or 0,
							isCurrent = (realm == currentRealm and cKey == currentCharKey),
							data = ch,
						}
					end
				end
			end
		end
	end

	table.sort(list, function(a, b)
		if a.isCurrent ~= b.isCurrent then return a.isCurrent end
		if a.realm ~= b.realm then return a.realm < b.realm end
		if a.level ~= b.level then return a.level > b.level end
		return a.name < b.name
	end)
	return list
end

function Store.getCharData(realm, charKey)
	if not db or type(db.realms) ~= "table" then return nil end
	local r = db.realms[realm]
	return type(r) == "table" and r[charKey] or nil
end

function Store.deleteCharacter(realm, charKey)
	if Store.isCurrentChar(realm, charKey) then return false end
	if not db or type(db.realms) ~= "table" then return false end
	local r = db.realms[realm]
	if type(r) ~= "table" or not r[charKey] then return false end
	r[charKey] = nil
	invalidateCounts(realm, charKey)
	return true
end

function Store.getItemCounts(itemID, opts)
	itemID = tonumber(itemID)
	local result = { total = 0, entries = {} }
	if not itemID or itemID <= 0 then return result end

	local chars = Store.listCharacters(opts)
	for i = 1, #chars do
		local info = chars[i]
		local c = buildCharCounts(info.realm, info.charKey, info.data)
		local bags = c.bags[itemID] or 0
		local bank = c.bank[itemID] or 0
		local equip = c.equip[itemID] or 0
		local mail = c.mail[itemID] or 0
		local sum = bags + bank + equip + mail
		if sum > 0 then
			result.total = result.total + sum
			result.entries[#result.entries + 1] = {
				realm = info.realm,
				charKey = info.charKey,
				name = info.name,
				class = info.class,
				isCurrent = info.isCurrent,
				bags = bags,
				bank = bank,
				equip = equip,
				mail = mail,
				total = sum,
			}
		end
	end

	table.sort(result.entries, function(a, b)
		if a.isCurrent ~= b.isCurrent then return a.isCurrent end
		if a.total ~= b.total then return a.total > b.total end
		return a.name < b.name
	end)
	return result
end

-- Search across EVERY saved character's bags, bank, mail, and equipped items.
function Store.searchAllCharacters(query, opts)
	local chars = Store.listCharacters(opts)
	local byItem = {} -- itemID -> { total, entries = {} }

	for i = 1, #chars do
		local info = chars[i]
		local c = buildCharCounts(info.realm, info.charKey, info.data)
		local seen = {}
		for id in pairs(c.bags) do seen[id] = true end
		for id in pairs(c.bank) do seen[id] = true end
		for id in pairs(c.equip) do seen[id] = true end
		for id in pairs(c.mail) do seen[id] = true end

		for id in pairs(seen) do
			local bags = c.bags[id] or 0
			local bank = c.bank[id] or 0
			local equip = c.equip[id] or 0
			local mail = c.mail[id] or 0
			local sum = bags + bank + equip + mail
			if sum > 0 then
				local bucket = byItem[id]
				if not bucket then
					local meta = Store.getItemMeta(id)
					if P.matchesQuery(query, meta.name, id, (meta.type or "") .. " " .. (meta.subType or "")) then
						bucket = {
							itemID = id,
							name = meta.name,
							quality = meta.quality,
							icon = meta.icon,
							link = meta.link,
							total = 0,
							entries = {},
						}
						byItem[id] = bucket
					else
						byItem[id] = false
					end
				end
				if bucket then
					bucket.total = bucket.total + sum
					bucket.entries[#bucket.entries + 1] = {
						realm = info.realm,
						charKey = info.charKey,
						name = info.name,
						class = info.class,
						isCurrent = info.isCurrent,
						bags = bags,
						bank = bank,
						equip = equip,
						mail = mail,
						total = sum,
					}
				end
			end
		end
	end

	local results = {}
	for _, bucket in pairs(byItem) do
		if bucket then
			table.sort(bucket.entries, function(a, b)
				if a.isCurrent ~= b.isCurrent then return a.isCurrent end
				if a.total ~= b.total then return a.total > b.total end
				return a.name < b.name
			end)
			results[#results + 1] = bucket
		end
	end

	table.sort(results, function(a, b)
		if a.total ~= b.total then return a.total > b.total end
		return a.name < b.name
	end)
	return results
end

function Store.getAllMoney(opts)
	local chars = Store.listCharacters(opts)
	local total = 0
	local entries = {}
	for i = 1, #chars do
		local info = chars[i]
		local m = info.money or 0
		total = total + m
		entries[#entries + 1] = {
			realm = info.realm,
			charKey = info.charKey,
			name = info.name,
			class = info.class,
			isCurrent = info.isCurrent,
			money = m,
		}
	end
	return { total = total, entries = entries }
end

-- Unified slot reader for UI (live container API or offline SavedVariables).
function Store.getSlotInfo(realm, charKey, isBank, bag, slot)
	local live = Store.isCurrentChar(realm, charKey) and (not isBank or Store.atBank)
	if live then
		local itemID, count, link, icon, quality, locked, readable = Store.getLiveContainerItem(bag, slot)
		if not itemID then return nil end
		local meta = Store.getItemMeta(itemID, link)
		local info = {
			itemID = itemID,
			count = count or 1,
			link = link or meta.link,
			icon = icon or meta.icon,
			quality = quality ~= nil and quality or meta.quality,
			name = meta.name,
			type = meta.type,
			subType = meta.subType,
			classID = meta.classID,
			isLocked = locked and true or false,
			isReadable = readable and true or false,
			cached = false,
		}
		info.isQuest, info.isStarter = Store.getSlotQuestInfo(bag, slot, info, true)
		return info
	end

	local ch = Store.getCharData(realm, charKey)
	local map = ch and (isBank and ch.bank or ch.bags)
	local bagData = map and map[bag]
	local encoded = bagData and bagData.items and bagData.items[slot]
	if not encoded then return nil end
	local itemID, count, itemStr = P.decodeSlot(encoded)
	if not itemID then return nil end
	local meta = Store.getItemMeta(itemID, itemStr)
	local info = {
		itemID = itemID,
		count = count,
		link = meta.link or itemStr,
		icon = meta.icon,
		quality = meta.quality,
		name = meta.name,
		type = meta.type,
		subType = meta.subType,
		classID = meta.classID,
		isLocked = false,
		isReadable = false,
		cached = true,
	}
	info.isQuest, info.isStarter = Store.getSlotQuestInfo(bag, slot, info, false)
	return info
end

function Store.getBagMeta(realm, charKey, isBank, bag)
	local live = Store.isCurrentChar(realm, charKey) and (not isBank or Store.atBank)
	if live then
		local size = Store.getBagNumSlots(bag)
		local free, family = Store.getBagFreeSlots(bag)
		local icon
		local invSlot = Store.bagToInvSlot(bag)
		if invSlot and GetInventoryItemTexture then
			local ok, tex = pcall(GetInventoryItemTexture, "player", invSlot)
			if ok and tex then icon = tex end
		end
		return size, free, family, icon
	end

	local ch = Store.getCharData(realm, charKey)
	local map = ch and (isBank and ch.bank or ch.bags)
	local bagData = map and map[bag]
	if not bagData or not bagData.size or bagData.size <= 0 then
		return 0, 0, 0, nil
	end
	local used = 0
	if type(bagData.items) == "table" then
		for _ in pairs(bagData.items) do used = used + 1 end
	end
	local icon
	if bagData.link then
		local bid = P.decodeSlot(bagData.link)
		if bid then
			local meta = Store.getItemMeta(bid)
			icon = meta.icon
		end
	end
	return bagData.size, math.max(0, bagData.size - used), bagData.family or 0, icon
end
