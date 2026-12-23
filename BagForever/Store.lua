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
local newItemTrackingReady = false
local newSlots = {} -- "bag:slot" -> itemID (live newly acquired inventory slots)
local bagSnap = {}  -- bag -> { [slot] = { id = itemID, count = count } }

Store.atBank = false
Store.atMail = false
Store.mailInboxReady = false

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

-- Returns isQuest, isStarter and what the game itself says about the slot: isQuestItem, questID (or nil), isActive.
function Store.getSlotQuestInfo(bag, slot, info, isLive)
	local nativeItem, nativeID, nativeActive = false, nil, false
	local fn = isLive and ((C_Container and C_Container.GetContainerItemQuestInfo) or GetContainerItemQuestInfo)
	if fn then
		local ok, a, b, c = pcall(fn, bag, slot)
		if ok and not isSecret(a) then
			if type(a) == "table" then a, b, c = a.isQuestItem, a.questID, a.isActive end
			nativeItem = a and true or false
			local qid = (not isSecret(b)) and tonumber(b) or nil
			if qid and qid > 0 then nativeID = qid end
			nativeActive = (not isSecret(c)) and c and true or false
		end
	end
	local isQuest = nativeItem or nativeID ~= nil
	if not isQuest and info then
		if info.classID == 12 or info.type == "Quest" then
			isQuest = true
		end
	end
	return isQuest, nativeID ~= nil and not nativeActive, nativeItem, nativeID, nativeActive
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

	-- WoW Forever (1.60.x) & modern clients use C_Bank instead of legacy GetNumBankSlots / GetBankSlotCost.
	local bankType = Enum and Enum.BankType and Enum.BankType.Character
	if live and C_Bank and bankType ~= nil and (C_Bank.FetchPurchasedBankTabData or C_Bank.FetchNumPurchasedBankTabs) then
		local numSlots
		if C_Bank.FetchPurchasedBankTabData then
			local okD, list = pcall(C_Bank.FetchPurchasedBankTabData, bankType)
			if okD and type(list) == "table" then
				local highestIdx = 0
				for i = 1, #list do
					local tid = type(list[i]) == "table" and tonumber(list[i].ID) or nil
					if tid and tid > ns.NUM_BAG_SLOTS then
						local idx = tid - ns.NUM_BAG_SLOTS
						if idx > highestIdx then highestIdx = idx end
					end
				end
				numSlots = math.max(#list, highestIdx)
			end
		end
		if numSlots == nil and C_Bank.FetchNumPurchasedBankTabs then
			local okN, n = pcall(C_Bank.FetchNumPurchasedBankTabs, bankType)
			if okN and not isSecret(n) and tonumber(n) then numSlots = tonumber(n) end
		end
		if numSlots ~= nil then
			local full = false
			if C_Bank.HasMaxBankTabs then
				local okM, m = pcall(C_Bank.HasMaxBankTabs, bankType)
				if okM and not isSecret(m) then full = m and true or false end
			end
			local cost
			if not full and C_Bank.FetchNextPurchasableBankTabData then
				local okT, data = pcall(C_Bank.FetchNextPurchasableBankTabData, bankType)
				if okT and type(data) == "table" then
					local c = data.tabCost or data.cost
					if c ~= nil and not isSecret(c) then cost = tonumber(c) end
				elseif okT and data == nil and not C_Bank.HasMaxBankTabs then
					full = true
				end
			end
			if not full and cost == nil and GetBankSlotCost then
				local okC, c = pcall(GetBankSlotCost, numSlots)
				if okC and not isSecret(c) then cost = tonumber(c) end
			end
			if not full and cost == nil and C_Bank.CanPurchaseBankTab then
				local okCan, canBuy = pcall(C_Bank.CanPurchaseBankTab, bankType)
				if okCan and not isSecret(canBuy) and canBuy == false then
					full = true
				end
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
			local isBound = (not isSecret(info.isBound) and type(info.isBound) == "boolean") and info.isBound or nil
			return info.itemID, info.stackCount or 1, info.hyperlink, info.iconFileID, info.quality, info.isLocked, info.isReadable, isBound
		end
		return nil
	end
	if GetContainerItemInfo then
		local ok, icon, count, locked, quality, readable, _, link, _, _, itemID, _, isBound = pcall(GetContainerItemInfo, bag, slot)
		if ok and (link or itemID) and not isSecret(link) then
			if not itemID and link then itemID = P.parseItemLink(link) end
			local boundFlag = (not isSecret(isBound) and type(isBound) == "boolean") and isBound or nil
			return itemID, count or 1, link, icon, quality, locked, readable, boundFlag
		end
	end
	return nil
end

function Store.isSlotBound(bag, slot, liveBound)
	if type(liveBound) == "boolean" then return liveBound end
	if C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
		local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
		if okLoc and loc then
			local okB, b = pcall(C_Item.IsBound, loc)
			if okB and not isSecret(b) and type(b) == "boolean" then return b end
		end
	end
	return nil
end

function Store.getSlotBindInfo(bag, slot, bindType, liveBound, isLive)
	local isBound = isLive and Store.isSlotBound(bag, slot, liveBound) or nil
	if isBound == nil then
		isBound = (bindType == 1)
	end
	local isBoE = (bindType == 2) and (not isBound)
	local isBoU = (bindType == 3) and (not isBound)
	return isBound, isBoE, isBoU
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

-- WoW Forever has no global GetItemInfo, and Classic Era only with the old-API setting on.
local function queryItemInfo(item)
	local infoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not infoFn then return false end
	return pcall(infoFn, item)
end

function Store.rememberItem(itemID, link, icon, quality, name, itemType, subType, classID, sellPrice, bindType)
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

	local needMeta = (not (name or rec.name) or not (icon or rec.icon)
		or (quality == nil and rec.quality == nil)
		or (not itemType and not rec.type)
		or (classID == nil and rec.classID == nil)
		or (sellPrice == nil and rec.sellPrice == nil)
		or (bindType == nil and rec.bindType == nil))
	if needMeta then
		local ok, gName, gLink, gQual, _, _, gType, gSub, _, _, gIcon, gPrice, gClassID, _, gBindType = queryItemInfo(link or itemID)
		if ok and gName and not isSecret(gName) then
			name = name or gName
			link = link or gLink
			if quality == nil then quality = gQual end
			icon = icon or gIcon
			itemType = itemType or gType
			subType = subType or gSub
			if classID == nil then classID = tonumber(gClassID) end
			if sellPrice == nil and gPrice ~= nil then sellPrice = tonumber(gPrice) end
			if bindType == nil and gBindType ~= nil then bindType = tonumber(gBindType) end
		end
	end

	if not (icon or rec.icon) then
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
	if sellPrice ~= nil then rec.sellPrice = sellPrice end
	if bindType ~= nil then rec.bindType = bindType end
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
	local sellPrice = rec and rec.sellPrice
	local bindType = rec and rec.bindType

	if (not name or not icon or quality == nil or not itemType or classID == nil or sellPrice == nil or bindType == nil) and itemID then
		local ok, gName, gLink, gQual, _, _, gType, gSub, _, _, gIcon, gPrice, gClassID, _, gBindType = queryItemInfo(itemString or itemID)
		if ok and gName and not isSecret(gName) then
			name = name or gName
			quality = quality ~= nil and quality or gQual
			icon = icon or gIcon
			link = link or gLink
			itemType = itemType or gType
			subType = subType or gSub
			if classID == nil then classID = tonumber(gClassID) end
			if sellPrice == nil and gPrice ~= nil then sellPrice = tonumber(gPrice) end
			if bindType == nil and gBindType ~= nil then bindType = tonumber(gBindType) end
			Store.rememberItem(itemID, link, icon, quality, name, itemType, subType, classID, sellPrice, bindType)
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
		unnamed = name == nil, -- the client has not loaded the item yet
		quality = quality ~= nil and quality or 1,
		icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
		link = link or itemString or (itemID and ("item:" .. tostring(itemID))),
		type = itemType or "",
		subType = subType or "",
		classID = classID,
		sellPrice = sellPrice,
		bindType = bindType,
	}
end

-- Drop the records of items no saved character has any more, so the saved file does not only grow.
local function pruneItems()
	local keep = {}
	local function keepItem(raw)
		local id = P.decodeSlot(type(raw) == "table" and raw.s or raw)
		if id then keep[id] = true end
	end
	local function keepAll(slotMap)
		if type(slotMap) ~= "table" then return end
		for _, raw in pairs(slotMap) do keepItem(raw) end
	end
	local function keepBags(bagMap)
		if type(bagMap) ~= "table" then return end
		for _, bagData in pairs(bagMap) do
			if type(bagData) == "table" then
				keepItem(bagData.link)
				keepAll(bagData.items)
			end
		end
	end
	for _, chars in pairs(db.realms) do
		for _, ch in pairs(type(chars) == "table" and chars or {}) do
			if type(ch) == "table" then
				keepBags(ch.bags)
				keepBags(ch.bank)
				keepAll(ch.equip)
				keepAll(ch.mail)
				for _, loan in pairs(type(ch.reservedLoan) == "table" and ch.reservedLoan or {}) do
					if type(loan) == "table" and tonumber(loan.id) then keep[tonumber(loan.id)] = true end
				end
			end
		end
	end
	for id in pairs(db.items) do
		if not keep[id] then db.items[id] = nil end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Initialization & Scanning

-- The saved table of the character being played.
function Store.openCharacter(savedDb)
	currentCharKey, currentRealm = Store.detectIdentity()
	if type(savedDb.realms) ~= "table" then savedDb.realms = {} end
	local chars = savedDb.realms[currentRealm]
	if type(chars) ~= "table" then
		chars = {}
		savedDb.realms[currentRealm] = chars
	end
	if type(chars[currentCharKey]) ~= "table" then chars[currentCharKey] = {} end
	currentChar = chars[currentCharKey]
	return currentChar
end

function Store.init(savedDb)
	db = savedDb
	if type(db.items) ~= "table" then db.items = {} end
	pruneItems() -- before the scans: the current character's own items are still known from last time
	wipe(countsCache)
	wipe(newSlots)
	wipe(bagSnap)
	newItemTrackingReady = false

	local ch = currentChar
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

local function slotKey(bag, slot)
	return tostring(bag) .. ":" .. tostring(slot)
end

local function isNewTrackableBag(bag)
	return type(bag) == "number" and (not ns.isBankBag(bag)) and (bag ~= ns.KEYRING_BAG)
end

local function sumSnapTotals()
	local totals = {}
	for _, slots in pairs(bagSnap) do
		for _, rec in pairs(slots) do
			totals[rec.id] = (totals[rec.id] or 0) + (rec.count or 1)
		end
	end
	return totals
end

function Store.enableNewItemTracking()
	newItemTrackingReady = true
end

function Store.isNewSlot(bag, slot)
	return newSlots[slotKey(bag, slot)] ~= nil
end

function Store.clearNewSlot(bag, slot)
	newSlots[slotKey(bag, slot)] = nil
	if C_NewItems and C_NewItems.RemoveNewItem then
		pcall(C_NewItems.RemoveNewItem, bag, slot)
	end
end

function Store.clearAllNewItems()
	wipe(newSlots)
	if C_NewItems and C_NewItems.ClearAll then
		pcall(C_NewItems.ClearAll)
	end
end

local function scanBagInto(containerMap, bag, trackChanges, changedSlots)
	local size = Store.getBagNumSlots(bag)
	local trackInv = isNewTrackableBag(bag)
	local prevSnap = trackInv and bagSnap[bag] or nil
	if size <= 0 then
		containerMap[bag] = nil
		if trackInv then
			if prevSnap then
				for s in pairs(prevSnap) do newSlots[slotKey(bag, s)] = nil end
			end
			bagSnap[bag] = nil
		end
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
	local nextSnap = trackInv and {} or nil
	for slot = 1, size do
		local itemID, count, link, icon, quality = Store.getLiveContainerItem(bag, slot)
		if itemID then
			local qty = tonumber(count) or 1
			local encoded = P.encodeSlot(link or itemID, qty)
			if encoded then
				items[slot] = encoded
				Store.rememberItem(itemID, link, icon, quality)
			end
			if nextSnap then
				nextSnap[slot] = { id = itemID, count = qty }
				local sk = slotKey(bag, slot)
				if newSlots[sk] and newSlots[sk] ~= itemID then
					newSlots[sk] = nil
				end
				if trackChanges and changedSlots then
					local prev = prevSnap and prevSnap[slot]
					if (not prev) or prev.id ~= itemID or qty > (prev.count or 0) then
						changedSlots[#changedSlots + 1] = { bag = bag, slot = slot, id = itemID }
					end
				end
			end
		elseif trackInv then
			newSlots[slotKey(bag, slot)] = nil
		end
	end
	if trackInv then
		if prevSnap then
			for s in pairs(prevSnap) do
				if s > size then newSlots[slotKey(bag, s)] = nil end
			end
		end
		bagSnap[bag] = nextSnap
	end

	containerMap[bag] = {
		size = size,
		family = family or 0,
		link = bagLink,
		items = items,
	}
end

-- Scan a batch of dirty bags together so dragging/swapping/merging items across bags in one tick
-- never falsely flags moved items as "new" — only items whose total inventory count actually grew.
function Store.scanBagsBatch(bagList)
	if not currentChar or type(bagList) ~= "table" or #bagList == 0 then return end
	local track = newItemTrackingReady and (not db or db.highlightNewItems ~= false)
	local prevTotals = track and sumSnapTotals() or nil
	local candidates = track and {} or nil

	for i = 1, #bagList do
		local bag = bagList[i]
		if ns.isBankBag(bag) then
			if Store.atBank then
				scanBagInto(currentChar.bank, bag, false, nil)
			end
		elseif bag == ns.KEYRING_BAG and HasKey and not HasKey() then
			currentChar.bags[bag] = nil
		else
			scanBagInto(currentChar.bags, bag, track, candidates)
		end
	end

	if track and candidates and #candidates > 0 then
		local afterTotals = sumSnapTotals()
		for i = 1, #candidates do
			local c = candidates[i]
			if (afterTotals[c.id] or 0) > (prevTotals[c.id] or 0) then
				newSlots[slotKey(c.bag, c.slot)] = c.id
			end
		end
	end

	currentChar.updated = time and time() or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

function Store.scanBag(bag)
	Store.scanBagsBatch({ bag })
end

function Store.scanInventoryBags()
	if not currentChar then return end
	local bags = ns.getInventoryBags(true)
	for i = 1, #bags do
		scanBagInto(currentChar.bags, bags[i], false, nil)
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
	local mailGold = {}
	local mailMoney = 0
	local nowTs = (time and time()) or 0
	local okNum, numItems = pcall(GetInboxNumItems)
	numItems = (okNum and tonumber(numItems)) or 0
	local maxAtt = ATTACHMENTS_MAX_RECEIVE or 12
	for i = 1, numItems do
		local sender, subject, money, cod, daysLeft, wasReturned
		if GetInboxHeaderInfo then
			local okH, _, _, hSender, hSub, hMoney, hCod, hDays, _, _, hRet = pcall(GetInboxHeaderInfo, i)
			if okH then
				if type(hSender) == "string" and not isSecret(hSender) then sender = hSender end
				if type(hSub) == "string" and not isSecret(hSub) then subject = hSub end
				if not isSecret(hMoney) then money = tonumber(hMoney) or 0 end
				if not isSecret(hCod) then cod = tonumber(hCod) or 0 end
				if not isSecret(hDays) then daysLeft = tonumber(hDays) end
				if not isSecret(hRet) then wasReturned = hRet and true or false end
			end
		end
		-- When mail runs out the game returns it to the sender, unless it can only be deleted (mail from
		-- the auction house or an NPC, or mail that was already returned once): that is deleted.
		-- Blizzard's inbox uses the same call for its "Time until deleted / returned" tooltip.
		local willDelete = wasReturned or false
		if InboxItemCanDelete then
			local okD, d = pcall(InboxItemCanDelete, i)
			if okD and not isSecret(d) then willDelete = d and true or false end
		end
		local exp = (type(daysLeft) == "number" and nowTs > 0) and math.floor(nowTs + daysLeft * 86400) or nil
		if money and money > 0 and (cod or 0) <= 0 then
			mailMoney = mailMoney + money
			mailGold[#mailGold + 1] = {
				amount = money,
				exp = exp,
				del = willDelete or nil,
				from = sender,
				sub = subject,
				ret = wasReturned or nil,
			}
		end
		for j = 1, maxAtt do
			local link
			if GetInboxItemLink then
				local okL, l = pcall(GetInboxItemLink, i, j)
				if okL and type(l) == "string" and not isSecret(l) then link = l end
			end
			local gName, gItemID, gIcon, count, gQual
			if GetInboxItem then
				local okI, n1, a2, a3, a4, a5 = pcall(GetInboxItem, i, j)
				if okI and n1 and not isSecret(n1) then
					gName = type(n1) == "string" and n1 or nil
					-- Classic 1.15 / Forever 1.60 returns (name, itemID, texture, count, quality, canUse);
					-- older Vanilla returned (name, texture, count, quality, canUse).
					if type(a2) == "number" and type(a4) == "number" then
						gItemID, gIcon, count, gQual = a2, a3, a4, a5
					elseif type(a3) == "number" then
						gIcon, count, gQual = a2, a3, a4
					end
				end
			end
			if link or gItemID then
				count = (tonumber(count) and tonumber(count) > 0) and tonumber(count) or 1
				local encoded = P.encodeSlot(link or gItemID, count)
				if encoded then
					mail[#mail + 1] = {
						s = encoded,
						exp = exp,
						del = willDelete or nil,
						from = sender,
						sub = subject,
						cod = (cod and cod > 0) and cod or nil,
						ret = wasReturned or nil,
					}
					local itemID = (link and P.parseItemLink(link)) or gItemID
					if itemID then
						Store.rememberItem(itemID, link, not isSecret(gIcon) and gIcon or nil, not isSecret(gQual) and gQual or nil, gName)
					end
				end
			end
		end
	end
	currentChar.mail = mail
	currentChar.mailGold = mailGold
	currentChar.mailMoney = mailMoney
	currentChar.mailScannedAt = nowTs > 0 and nowTs or 1
	currentChar.updated = nowTs > 0 and nowTs or currentChar.updated
	invalidateCounts(currentRealm, currentCharKey)
end

-- Track outgoing mail to alts so their mailbox memory updates immediately upon MAIL_SEND_SUCCESS.
function Store.onSendMail(recipient, subject)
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
	local money = 0
	if GetSendMailMoney then
		local okM, m = pcall(GetSendMailMoney)
		if okM and not isSecret(m) then money = tonumber(m) or 0 end
	end
	local cod = 0
	if GetSendMailCOD then
		local okC, c = pcall(GetSendMailCOD)
		if okC and not isSecret(c) then cod = tonumber(c) or 0 end
	end
	if #items > 0 or (money > 0 and cod <= 0) then
		pendingMail = {
			recipient = P.foldText(strtrim(playerPart)),
			realm = realmPart and strtrim(realmPart) or currentRealm,
			items = items,
			money = (cod <= 0) and money or 0,
			cod = cod > 0 and cod or nil,
			from = currentCharKey,
			sub = (type(subject) == "string" and subject ~= "" and not isSecret(subject)) and subject or nil,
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
	local nowTs = (time and time()) or 0
	-- The game keeps mail for 30 days but returns unpaid COD mail after 3 days.
	local keepDays = pendingMail.cod and 3 or 30
	local exp = nowTs > 0 and (nowTs + keepDays * 86400) or nil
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
						ch.mail[maxIdx] = {
							s = entry.encoded,
							exp = exp,
							from = pendingMail.from,
							sub = pendingMail.sub,
							cod = pendingMail.cod,
						}
						local itemID = P.parseItemLink(entry.link)
						if itemID then Store.rememberItem(itemID, entry.link) end
					end
				end
				if pendingMail.money and pendingMail.money > 0 then
					if type(ch.mailGold) ~= "table" then ch.mailGold = {} end
					ch.mailGold[#ch.mailGold + 1] = {
						amount = pendingMail.money,
						exp = exp,
						from = pendingMail.from,
						sub = pendingMail.sub,
					}
					ch.mailMoney = (tonumber(ch.mailMoney) or 0) + pendingMail.money
				end
				if not ch.mailScannedAt then ch.mailScannedAt = nowTs > 0 and nowTs or 1 end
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

-- Once mail is past its expiry the game has returned it to the sender or deleted it, so it no
-- longer counts as being in that character's mailbox.
local function mailExpired(exp, nowTs)
	return exp ~= nil and nowTs > 0 and exp <= nowTs
end

-- For mail, `c` collects per item the soonest expiry (`mailExp`) and whether that mail is then
-- deleted rather than returned (`mailDel`), plus `validUntil`: the soonest expiry of all mail counted,
-- so cached counts are rebuilt when that mail runs out.
local function aggregateSlotMap(out, slotMap, c, nowTs)
	if type(slotMap) ~= "table" then return end
	for _, raw in pairs(slotMap) do
		local encoded = type(raw) == "table" and raw.s or raw
		local exp = type(raw) == "table" and tonumber(raw.exp) or nil
		local id, count = P.decodeSlot(encoded)
		if id and count > 0 and not mailExpired(exp, nowTs or 0) then
			out[id] = (out[id] or 0) + count
			if c and exp then
				if not c.mailExp[id] or exp < c.mailExp[id] then
					c.mailExp[id] = exp
					c.mailDel[id] = raw.del and true or false
				end
				if not c.validUntil or exp < c.validUntil then
					c.validUntil = exp
				end
			end
		end
	end
end

local function buildCharCounts(realm, charKey, ch)
	local key = cacheKey(realm, charKey)
	local nowTs = (time and time()) or 0
	local cached = countsCache[key]
	if cached and not mailExpired(cached.validUntil, nowTs) then return cached end

	local c = { bags = {}, bank = {}, equip = {}, mail = {}, mailExp = {}, mailDel = {} }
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
	aggregateSlotMap(c.mail, ch.mail, c, nowTs)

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
				mailExp = c.mailExp and c.mailExp[itemID] or nil,
				mailDel = c.mailDel and c.mailDel[itemID] or nil,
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
					local searchMeta = {
						quality = meta.quality,
						classID = meta.classID,
						isQuest = (meta.classID == 12 or meta.type == "Quest"),
						isBoE = (meta.bindType == 2),
						isBoU = (meta.bindType == 3),
						isBound = (meta.bindType == 1),
						sellPrice = meta.sellPrice,
						count = sum,
					}
					if P.matchesQuery(query, meta.name, id, (meta.type or "") .. " " .. (meta.subType or ""), searchMeta) then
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
						mailExp = c.mailExp and c.mailExp[id] or nil,
						mailDel = c.mailDel and c.mailDel[id] or nil,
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

-- Gold still waiting in a character's mailbox, leaving out mail past its expiry.
local function liveMailMoney(ch, nowTs)
	if type(ch) ~= "table" then return 0 end
	if type(ch.mailGold) ~= "table" then return tonumber(ch.mailMoney) or 0 end
	local sum = 0
	for i = 1, #ch.mailGold do
		local g = ch.mailGold[i]
		if type(g) == "table" and not mailExpired(tonumber(g.exp), nowTs) then
			sum = sum + (tonumber(g.amount) or 0)
		end
	end
	return sum
end

function Store.getAllMoney(opts)
	local chars = Store.listCharacters(opts)
	local nowTs = (time and time()) or 0
	local total = 0
	local totalMail = 0
	local entries = {}
	for i = 1, #chars do
		local info = chars[i]
		local m = info.money or 0
		local mm = liveMailMoney(info.data, nowTs)
		total = total + m
		totalMail = totalMail + mm
		entries[#entries + 1] = {
			realm = info.realm,
			charKey = info.charKey,
			name = info.name,
			class = info.class,
			isCurrent = info.isCurrent,
			money = m,
			mailMoney = mm,
		}
	end
	return { total = total, totalMail = totalMail, entries = entries }
end

-- List cached mailbox items & attached gold for one character or across all characters,
-- sorted by soonest expiration first (live countdown computed from expiresAt - time()).
function Store.getMailEntries(opts)
	opts = opts or {}
	local nowTs = (time and time()) or 0
	local query = opts.query or ""
	local chars
	if opts.allChars then
		chars = Store.listCharacters(opts)
	else
		local r = opts.realm or currentRealm
		local k = opts.charKey or currentCharKey
		local ch = Store.getCharData(r, k)
		if ch then
			chars = { {
				realm = r,
				charKey = k,
				name = ch.name or k,
				class = ch.class,
				isCurrent = (r == currentRealm and k == currentCharKey),
				data = ch,
			} }
		else
			chars = {}
		end
	end

	local entries = {}
	local totalItems, totalGold = 0, 0
	local scannedAny = false
	local soonestExp

	for ci = 1, #chars do
		local info = chars[ci]
		local ch = info.data
		if ch then
			if ch.mailScannedAt then scannedAny = true end
			if type(ch.mail) == "table" then
				for _, raw in pairs(ch.mail) do
					local encoded = type(raw) == "table" and raw.s or raw
					local exp = type(raw) == "table" and tonumber(raw.exp) or nil
					local from = type(raw) == "table" and raw.from or nil
					local sub = type(raw) == "table" and raw.sub or nil
					local cod = type(raw) == "table" and tonumber(raw.cod) or nil
					local ret = type(raw) == "table" and raw.ret or nil
					local del = type(raw) == "table" and raw.del and true or false
					local itemID, count, itemStr = P.decodeSlot(encoded)
					if itemID and count > 0 and not mailExpired(exp, nowTs) then
						local meta = Store.getItemMeta(itemID, itemStr)
						local extra = (from or "") .. " " .. (sub or "") .. " " .. (info.name or "")
						if P.matchesQuery(query, meta.name, itemID, extra) then
							totalItems = totalItems + count
							if exp and (not soonestExp or exp < soonestExp) then soonestExp = exp end
							entries[#entries + 1] = {
								kind = "item",
								itemID = itemID,
								count = count,
								name = meta.name,
								quality = meta.quality,
								icon = meta.icon,
								link = meta.link or itemStr,
								from = from,
								sub = sub,
								cod = cod,
								ret = ret,
								del = del,
								exp = exp,
								secondsLeft = (exp and nowTs > 0) and (exp - nowTs) or nil,
								realm = info.realm,
								charKey = info.charKey,
								charName = info.name,
								class = info.class,
								isCurrent = info.isCurrent,
							}
						end
					end
				end
			end
			if type(ch.mailGold) == "table" then
				for i = 1, #ch.mailGold do
					local g = ch.mailGold[i]
					local exp = type(g) == "table" and tonumber(g.exp) or nil
					if type(g) == "table" and (tonumber(g.amount) or 0) > 0 and not mailExpired(exp, nowTs) then
						local extra = (g.from or "") .. " " .. (g.sub or "") .. " " .. (info.name or "") .. " gold altin para"
						if P.matchesQuery(query, "Gold", nil, extra) then
							totalGold = totalGold + g.amount
							if exp and (not soonestExp or exp < soonestExp) then soonestExp = exp end
							entries[#entries + 1] = {
								kind = "gold",
								amount = g.amount,
								name = g.sub or g.from or "Gold",
								icon = "Interface\\Icons\\INV_Misc_Coin_01",
								from = g.from,
								sub = g.sub,
								ret = g.ret,
								del = g.del and true or false,
								exp = exp,
								secondsLeft = (exp and nowTs > 0) and (exp - nowTs) or nil,
								realm = info.realm,
								charKey = info.charKey,
								charName = info.name,
								class = info.class,
								isCurrent = info.isCurrent,
							}
						end
					end
				end
			end
		end
	end

	table.sort(entries, function(a, b)
		local ea = a.exp or 9e15
		local eb = b.exp or 9e15
		if ea ~= eb then return ea < eb end
		if a.kind ~= b.kind then return a.kind == "item" end
		return (a.name or "") < (b.name or "")
	end)

	return {
		entries = entries,
		totalItems = totalItems,
		totalGold = totalGold,
		scanned = scannedAny,
		soonestExp = soonestExp,
		soonestSeconds = (soonestExp and nowTs > 0) and (soonestExp - nowTs) or nil,
	}
end

-- Summarize characters that have mail expiring within `withinDays` (default 3 days). Mail already
-- past its expiry is gone from the mailbox, so it is not reported.
function Store.getExpiringMailSummary(withinDays, opts)
	local nowTs = (time and time()) or 0
	local limitSec = (withinDays or 3) * 86400
	local result = { count = 0, chars = {}, soonestSeconds = nil }
	if nowTs <= 0 then return result end

	local chars = Store.listCharacters(opts)
	for i = 1, #chars do
		local info = chars[i]
		local ch = info.data
		local cCount = 0
		local minSec
		local function checkExp(exp)
			exp = tonumber(exp)
			if not exp then return end
			local left = exp - nowTs
			if left > 0 and left <= limitSec then
				cCount = cCount + 1
				if not minSec or left < minSec then minSec = left end
			end
		end
		if ch and type(ch.mail) == "table" then
			for _, raw in pairs(ch.mail) do
				if type(raw) == "table" then checkExp(raw.exp) end
			end
		end
		if ch and type(ch.mailGold) == "table" then
			for j = 1, #ch.mailGold do
				local g = ch.mailGold[j]
				if type(g) == "table" then checkExp(g.exp) end
			end
		end
		if cCount > 0 then
			result.count = result.count + cCount
			if not result.soonestSeconds or minSec < result.soonestSeconds then
				result.soonestSeconds = minSec
			end
			result.chars[#result.chars + 1] = {
				realm = info.realm,
				charKey = info.charKey,
				name = info.name,
				class = info.class,
				count = cCount,
				minSecondsLeft = minSec,
			}
		end
	end

	table.sort(result.chars, function(a, b)
		return (a.minSecondsLeft or 0) < (b.minSecondsLeft or 0)
	end)
	return result
end

-- Unified slot reader for UI (live container API or offline SavedVariables).
function Store.getSlotInfo(realm, charKey, isBank, bag, slot)
	local live = Store.isCurrentChar(realm, charKey) and (not isBank or Store.atBank)
	if live then
		local itemID, count, link, icon, quality, locked, readable, liveBound = Store.getLiveContainerItem(bag, slot)
		if not itemID then return nil end
		local meta = Store.getItemMeta(itemID, link)
		local isBound, isBoE, isBoU = Store.getSlotBindInfo(bag, slot, meta.bindType, liveBound, true)
		local info = {
			itemID = itemID,
			count = count or 1,
			link = link or meta.link,
			icon = icon or meta.icon,
			quality = quality ~= nil and quality or meta.quality,
			name = meta.name,
			unnamed = meta.unnamed,
			type = meta.type,
			subType = meta.subType,
			classID = meta.classID,
			sellPrice = meta.sellPrice,
			bindType = meta.bindType,
			isBound = isBound,
			isBoE = isBoE,
			isBoU = isBoU,
			isNew = (not isBank) and Store.isNewSlot(bag, slot) or false,
			isLocked = locked and true or false,
			isReadable = readable and true or false,
			cached = false,
		}
		local nativeItem, nativeID, nativeActive
		info.isQuest, info.isStarter, nativeItem, nativeID, nativeActive = Store.getSlotQuestInfo(bag, slot, info, true)
		if ns.QuestClean and ns.QuestClean.analyzeSlot then
			local qa = ns.QuestClean.analyzeSlot(bag, slot, info, nativeItem, nativeID, nativeActive)
			if qa then
				info.isQuest = true
				if qa.status == "starter" then
					info.isStarter = true
				elseif qa.stale or qa.status == "reserved" then
					info.isStarter = false
				end
				info.questStatus = qa.status
				info.questStale = qa.stale
				info.questCertain = qa.certain
				info.questID = qa.questID
				info.questName = qa.questName
				info.questReasonTr = qa.reasonTr
				info.questReasonEn = qa.reasonEn
			end
		end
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
	local isBound, isBoE, isBoU = Store.getSlotBindInfo(bag, slot, meta.bindType, nil, false)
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
		sellPrice = meta.sellPrice,
		bindType = meta.bindType,
		isBound = isBound,
		isBoE = isBoE,
		isBoU = isBoU,
		isNew = false,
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
		local icon, bagName
		local invSlot = Store.bagToInvSlot(bag)
		if invSlot and GetInventoryItemTexture then
			local ok, tex = pcall(GetInventoryItemTexture, "player", invSlot)
			if ok and tex then icon = tex end
		end
		bagName = Store.getBagName(bag)
		if not bagName and invSlot and GetInventoryItemLink then
			local ok, l = pcall(GetInventoryItemLink, "player", invSlot)
			if ok and type(l) == "string" and not isSecret(l) then
				local _, parsedName = P.parseItemLink(l)
				bagName = parsedName
			end
		end
		return size, free, family, icon, bagName
	end

	local ch = Store.getCharData(realm, charKey)
	local map = ch and (isBank and ch.bank or ch.bags)
	local bagData = map and map[bag]
	if not bagData or not bagData.size or bagData.size <= 0 then
		return 0, 0, 0, nil, nil
	end
	local used = 0
	if type(bagData.items) == "table" then
		for _ in pairs(bagData.items) do used = used + 1 end
	end
	local icon, bagName
	if bagData.link then
		local bid = P.decodeSlot(bagData.link)
		if bid then
			local meta = Store.getItemMeta(bid)
			icon = meta.icon
			bagName = meta.name
		end
	end
	return bagData.size, math.max(0, bagData.size - used), bagData.family or 0, icon, bagName
end
