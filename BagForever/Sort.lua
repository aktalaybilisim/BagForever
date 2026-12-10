local ADDON, ns = ...
local L = ns.L
local P = ns.Parser
local Store = ns.Store

-- Zero-lag sorting (native C_Container.SortBags / fast stack-merge fallback + instant visual type grouping),
-- smart vendor-price loot filter, hardware-safe one-click cheap junk deletion, and optional vendor auto-sell.
local Sort = {}
ns.Sort = Sort

local db
local merging = false
local mergeMoves = 0
local attemptedPairs = {}
local lastLootSkipStamp = -100
local lootSessionSeq = 0

local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

local function inCombat()
	return InCombatLockdown and InCombatLockdown()
end

local function pickupItem(bag, slot)
	local fn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
	if not fn then return false end
	local ok = pcall(fn, bag, slot)
	return ok
end

local function useItem(bag, slot)
	local fn = (C_Container and C_Container.UseContainerItem) or UseContainerItem
	if not fn then return false end
	local ok = pcall(fn, bag, slot)
	return ok
end

local function getItemDetails(linkOrID, fallbackQuality, fallbackName)
	local itemID, parsedName = P.parseItemLink(linkOrID)
	local name, quality, itemType, subType, maxStack, sellPrice, classID, subClassID
	local infoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if infoFn then
		local ok, gName, _, gQual, _, _, gType, gSub, gStack, _, _, gPrice, gClass, gSubClass = pcall(infoFn, linkOrID)
		if ok and gName and not isSecret(gName) then
			name, quality, itemType, subType = gName, gQual, gType, gSub
			maxStack, sellPrice, classID, subClassID = gStack, gPrice, gClass, gSubClass
		end
	end
	if not name then
		local meta = itemID and Store.getItemMeta(itemID)
		name = parsedName or (meta and meta.name) or fallbackName or ""
		if quality == nil then quality = meta and meta.quality end
		if not itemType then itemType = meta and meta.type end
		if not subType then subType = meta and meta.subType end
	end
	if quality == nil then quality = fallbackQuality or 1 end
	return {
		itemID = itemID,
		name = name or "",
		quality = tonumber(quality) or 1,
		itemType = itemType or "",
		subType = subType or "",
		maxStack = tonumber(maxStack) or 1,
		sellPrice = tonumber(sellPrice),
		classID = tonumber(classID),
		subClassID = tonumber(subClassID),
	}
end

local function isQuestSlot(bag, slot, details)
	if details and (details.classID == 12 or details.itemType == "Quest") then return true end
	local fn = (C_Container and C_Container.GetContainerItemQuestInfo) or GetContainerItemQuestInfo
	if fn then
		local ok, a, b = pcall(fn, bag, slot)
		if ok then
			if type(a) == "table" then
				return (a.isQuestItem or a.questID) and true or false
			elseif a or b then
				return true
			end
		end
	end
	return false
end

function Sort.init(savedDb)
	db = savedDb
	Sort.syncAutoLoot()
end

function Sort.isSorting()
	return merging
end

function Sort.stop()
	merging = false
end

-- Build a lightweight sort descriptor for instant visual type grouping in UI.lua (zero server moves).
function Sort.classifyItem(bag, slot, info, isLive)
	if not info or not info.itemID then return nil end
	local d = getItemDetails(info.link or info.itemID, info.quality, info.name)
	local qFlag = info.isQuest
	if qFlag == nil then
		qFlag = isLive and isQuestSlot(bag, slot, d) or (d.classID == 12 or d.itemType == "Quest")
	end
	return {
		itemID = info.itemID,
		count = info.count or 1,
		quality = d.quality,
		name = d.name,
		classID = d.classID,
		subClassID = d.subClassID,
		sellPrice = d.sellPrice or 0,
		group = P.sortGroup(info.itemID, d.quality, d.classID, d.itemType, qFlag),
	}
end

-- Lightweight stack merger: ONLY merges partial stacks of the same item inside the same bag kind
-- (never shuffles non-stack slots, never triggers Blizzard's slow/stalling C_Container.SortBags).
local function stepMergeStacks(isBank)
	if not merging or inCombat() then
		merging = false
		return
	end
	if isBank and not Store.atBank then
		merging = false
		return
	end
	if CursorHasItem and CursorHasItem() then
		merging = false
		return
	end

	local bags = isBank and ns.getBankBags() or ns.getInventoryBags(false)
	local partials = {}
	for i = 1, #bags do
		local bag = bags[i]
		local size = Store.getBagNumSlots(bag)
		local _, family = Store.getBagFreeSlots(bag)
		local kind = ns.getBagKind(bag, family)
		if size > 0 and kind ~= "key" then
			for slot = 1, size do
				local itemID, count, link, _, quality, locked = Store.getLiveContainerItem(bag, slot)
				if itemID and not locked then
					local d = getItemDetails(link or itemID, quality)
					local qty = tonumber(count) or 1
					if d.maxStack > 1 and qty < d.maxStack then
						local key = kind .. ":" .. tostring(family or 0) .. ":" .. tostring(itemID)
						local prev = partials[key]
						if prev then
							local src, dst = { bag = bag, slot = slot, count = qty }, prev
							if qty > prev.count then
								src, dst = prev, { bag = bag, slot = slot, count = qty }
							end
							local pairKey = src.bag .. ":" .. src.slot .. ">" .. dst.bag .. ":" .. dst.slot
							if not attemptedPairs[pairKey] then
								attemptedPairs[pairKey] = true
								mergeMoves = mergeMoves + 1
								pickupItem(src.bag, src.slot)
								-- Only drop when the pickup worked, or the second click would pick up dst instead.
								if not CursorHasItem or CursorHasItem() then
									pickupItem(dst.bag, dst.slot)
								end
								if CursorHasItem and CursorHasItem() and ClearCursor then pcall(ClearCursor) end
								if mergeMoves < 20 and C_Timer and C_Timer.After then
									C_Timer.After(0.12, function() stepMergeStacks(isBank) end)
								else
									merging = false
									if ns.UI and ns.UI.refreshAll then ns.UI.refreshAll() end
								end
								return
							end
						else
							partials[key] = { bag = bag, slot = slot, count = qty }
						end
					end
				end
			end
		end
	end

	merging = false
	if mergeMoves > 0 and ns.UI then
		local finish = function()
			if ns.UI.resortWindow then
				ns.UI.resortWindow(isBank)
			elseif ns.UI.refreshAll then
				ns.UI.refreshAll()
			end
		end
		if C_Timer and C_Timer.After then
			C_Timer.After(0.25, finish)
		else
			finish()
		end
	end
end

-- Instant zero-lag sort: computes a fresh visual type grouping snapshot (0 ms, junk separated to bottom,
-- while still letting the user freely drag/move items manually afterwards!) and combines ONLY partial stacks.
function Sort.run(isBank, useNative)
	if inCombat() then
		if ns.Print then ns.Print(L("Savaş sırasında çanta düzenlenemez.", "Cannot sort bags during combat.")) end
		return
	end
	if CursorHasItem and CursorHasItem() then
		if ns.Print then ns.Print(L("Önce imleçteki eşyayı bırakın.", "Drop the item on your cursor first.")) end
		return
	end
	if isBank and not Store.atBank then
		if ns.Print then ns.Print(L("Bankayı düzenlemek için bankacıda olmalısınız.", "You must be at a banker to sort the bank.")) end
		return
	end

	if db then db.visualSort = true end

	if useNative then
		local nativeFn = isBank
			and ((C_Container and C_Container.SortBankBags) or SortBankBags)
			or ((C_Container and C_Container.SortBags) or SortBags)
		if nativeFn then
			if ns.Core and ns.Core.markSortBurst then ns.Core.markSortBurst() end
			if ns.Core and ns.Core.log then ns.Core.log("Sort.native(bank=" .. tostring(isBank and true or false) .. ")") end
			pcall(nativeFn)
			return
		end
	end

	-- Instant visual relayout snapshot (0 ms, zero server traffic)
	if ns.Core and ns.Core.log then ns.Core.log("Sort.instant(bank=" .. tostring(isBank and true or false) .. ")") end
	if ns.UI then
		if ns.UI.resortWindow then
			ns.UI.resortWindow(isBank and true or false)
		elseif isBank and ns.UI.refreshBank then
			ns.UI.refreshBank(true)
		elseif not isBank and ns.UI.refreshBags then
			ns.UI.refreshBags(true)
		end
	end

	-- Merge ONLY partial stacks if any exist (0 server moves if none)
	if not merging then
		wipe(attemptedPairs)
		merging = true
		mergeMoves = 0
		stepMergeStacks(isBank and true or false)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Smart Vendor-Price Loot Filter (skips cheap junk below db.lootMinPrice during LOOT_READY)

function Sort.syncAutoLoot()
	if not db or inCombat() or not GetCVar or not SetCVar then return end
	if db.lootFilterEnabled then
		local ok, cur = pcall(GetCVar, "autoLootDefault")
		if ok and tostring(cur) == "1" then
			db.lootAutoLootRestore = "1"
			pcall(SetCVar, "autoLootDefault", "0")
		end
	elseif db.lootAutoLootRestore == "1" then
		pcall(SetCVar, "autoLootDefault", "1")
		db.lootAutoLootRestore = nil
	end
end

function Sort.shouldLootSlot(slotType, quality, sellPrice, quantity, isQuest, itemType, classID)
	local itemTypeEnum = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
	if slotType ~= nil and slotType ~= itemTypeEnum then
		return true
	end
	if isQuest or classID == 12 or itemType == "Quest" then
		return true
	end

	quality = tonumber(quality)
	if quality == nil or quality >= 2 then
		return true
	end

	local minPrice = (db and tonumber(db.lootMinPrice)) or 50
	if minPrice <= 0 then return true end
	quantity = math.max(1, tonumber(quantity) or 1)

	if quality == 1 then
		if not (db and db.lootFilterIncludeCommon) then
			return true
		end
		if classID == 5 or classID == 7 or classID == 9 or itemType == "Trade Goods" or itemType == "Reagent" or itemType == "Recipe" then
			return true
		end
		if type(sellPrice) ~= "number" or sellPrice <= 0 then
			return true
		end
		return (sellPrice * quantity) >= minPrice
	end

	if type(sellPrice) ~= "number" then
		return true
	end
	return (sellPrice * quantity) >= minPrice
end

local function isMasterLoot()
	if GetLootMethod then
		local ok, method = pcall(GetLootMethod)
		if ok and method == "master" then return true end
	end
	if C_PartyInfo and C_PartyInfo.GetLootMethod then
		local ok, method = pcall(C_PartyInfo.GetLootMethod)
		if ok and (method == "master" or (Enum and Enum.LootMethod and method == Enum.LootMethod.Masterlooter)) then
			return true
		end
	end
	return false
end

function Sort.onLootClosed()
	lootSessionSeq = lootSessionSeq + 1
end

function Sort.onLootOpened()
	lootSessionSeq = lootSessionSeq + 1
	local mySeq = lootSessionSeq
	if not db or not db.lootFilterEnabled then return end
	if not (GetNumLootItems and GetLootSlotInfo and LootSlot) then return end
	-- Holding Shift (or configured AUTOLOOTTOGGLE key) bypasses Smart Loot so the loot window opens normally.
	if (IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE")) or (IsShiftKeyDown and IsShiftKeyDown()) then
		return
	end
	-- Master loot: leave the window to Blizzard. Looting a master-loot slot from code opens the
	-- master looter list without the quality Blizzard's own loot buttons set, which errors on Classic Era.
	if isMasterLoot() then
		return
	end

	local okN, numSlots = pcall(GetNumLootItems)
	numSlots = (okN and tonumber(numSlots)) or 0

	local lootedCount = 0
	local skippedSlots = {}
	local skippedNames = {}
	for slot = numSlots, 1, -1 do
		local slotType = GetLootSlotType and select(2, pcall(GetLootSlotType, slot)) or 1
		local okI, icon, name, qty, _, quality, locked, isQuest = pcall(GetLootSlotInfo, slot)
		if okI and (icon or name) and not locked and not isSecret(name) then
			local link = GetLootSlotLink and select(2, pcall(GetLootSlotLink, slot)) or nil
			local d = link and getItemDetails(link, quality, name) or { quality = quality, name = name }
			local qFlag = isQuest or (d.classID == 12) or (d.itemType == "Quest")
			if Sort.shouldLootSlot(slotType, d.quality, d.sellPrice, qty, qFlag, d.itemType, d.classID) then
				local okL, errL = pcall(LootSlot, slot)
				if okL then
					lootedCount = lootedCount + 1
				elseif ns.Core and ns.Core.log then
					ns.Core.log("LootSlot err(" .. tostring(slot) .. "): " .. tostring(errL))
				end
			else
				skippedSlots[slot] = true
				local val = (d.sellPrice or 0) * math.max(1, tonumber(qty) or 1)
				skippedNames[#skippedNames + 1] = (d.name or tostring(name)) .. " (" .. P.formatMoney(val, false) .. ")"
			end
		end
	end

	if ns.Core and ns.Core.log then
		ns.Core.log("LOOT_OPENED n=" .. tostring(numSlots) .. " looted=" .. tostring(lootedCount) .. " skipped=" .. tostring(#skippedNames))
	end

	if #skippedNames > 0 then
		local t = GetTime and GetTime() or 0
		if t - lastLootSkipStamp > 1.0 then
			lastLootSkipStamp = t
			if ns.Print then
				ns.Print(L("Ucuz çöp atlandı: ", "Skipped cheap junk: ") .. table.concat(skippedNames, ", "))
			end
		end
	end

	-- Auto-close empty or skipped-junk-only loot windows after 2 seconds (never closes if a wanted item remains
	-- or if the player already closed / opened a new loot window).
	if db.lootCloseSkipped and CloseLoot then
		local closeIfDone = function()
			if mySeq ~= lootSessionSeq then return end
			local okRem, rem = pcall(GetNumLootItems)
			rem = (okRem and tonumber(rem)) or 0
			for s = 1, rem do
				local okS, icon = pcall(GetLootSlotInfo, s)
				if okS and icon and not skippedSlots[s] then
					return
				end
			end
			pcall(CloseLoot)
		end
		if C_Timer and C_Timer.After then
			C_Timer.After(1.0, closeIfDone)
		else
			closeIfDone()
		end
	end
end
Sort.onLootReady = Sort.onLootOpened

-- ---------------------------------------------------------------------------------------------
-- Cheap Junk Detection & Hardware-Safe One-Click Delete (never triggers ADDON_ACTION_BLOCKED)

function Sort.listCheapJunk()
	local list = {}
	if not db then return list end
	local minPrice = tonumber(db.lootMinPrice) or 50
	if minPrice <= 0 then return list end

	for bag = ns.BACKPACK_BAG, ns.REGULAR_BAG_SLOTS do
		local size = Store.getBagNumSlots(bag)
		for slot = 1, size do
			local itemID, count, link, _, quality, locked = Store.getLiveContainerItem(bag, slot)
			if itemID and not locked then
				local d = getItemDetails(link or itemID, quality)
				if d.quality == 0 and not isQuestSlot(bag, slot, d) and type(d.sellPrice) == "number" and d.sellPrice > 0 then
					local totalPrice = d.sellPrice * math.max(1, count or 1)
					if totalPrice < minPrice then
						list[#list + 1] = {
							bag = bag,
							slot = slot,
							itemID = itemID,
							name = d.name,
							link = link,
							count = count or 1,
							totalPrice = totalPrice,
						}
					end
				end
			end
		end
	end

	table.sort(list, function(a, b)
		if a.totalPrice ~= b.totalPrice then return a.totalPrice < b.totalPrice end
		return a.name < b.name
	end)
	return list
end

function Sort.deleteNextCheapJunk()
	if inCombat() then
		if ns.Print then ns.Print(L("Savaş sırasında eşya silinemez.", "Cannot delete items during combat.")) end
		return false
	end
	if CursorHasItem and CursorHasItem() then
		if ns.Print then ns.Print(L("Önce imleçteki eşyayı bırakın.", "Drop the item on your cursor first.")) end
		return false
	end
	if not DeleteCursorItem then return false end

	local list = Sort.listCheapJunk()
	if #list == 0 then
		if ns.Print then
			ns.Print(L("Eşik altında ucuz çöp bulunamadı.", "No cheap junk found below price limit."))
		end
		return false
	end

	local item = list[1]
	if ns.Core and ns.Core.log then
		ns.Core.log("DeleteCheapJunk: " .. item.name .. " x" .. item.count .. " (" .. item.totalPrice .. "c)")
	end
	pickupItem(item.bag, item.slot)
	-- Delete only what we meant to: the cursor must hold exactly this item.
	local held = CursorHasItem and CursorHasItem()
	if held and GetCursorInfo then
		local okC, kind, cursorID = pcall(GetCursorInfo)
		if not okC or kind ~= "item" or tonumber(cursorID) ~= tonumber(item.itemID) then held = false end
	end
	if not held then
		if CursorHasItem and CursorHasItem() and ClearCursor then pcall(ClearCursor) end
		return false
	end
	local ok = pcall(DeleteCursorItem)
	if ok then
		if ns.Print then
			ns.Print(string.format(L("Ucuz çöp silindi: %s x%d (%s)", "Deleted cheap junk: %s x%d (%s)"),
				item.link or item.name, item.count, P.formatMoney(item.totalPrice, false)))
		end
		return true, item
	end
	return false
end

function Sort.sellAllJunk()
	if inCombat() then return 0, 0 end
	local countSold, copperEarned = 0, 0
	for bag = ns.BACKPACK_BAG, ns.REGULAR_BAG_SLOTS do
		local size = Store.getBagNumSlots(bag)
		for slot = 1, size do
			local itemID, count, link, _, quality, locked = Store.getLiveContainerItem(bag, slot)
			if itemID and not locked then
				local d = getItemDetails(link or itemID, quality)
				if d.quality == 0 and not isQuestSlot(bag, slot, d) and type(d.sellPrice) == "number" and d.sellPrice > 0 then
					if useItem(bag, slot) then
						countSold = countSold + 1
						copperEarned = copperEarned + d.sellPrice * math.max(1, count or 1)
					end
				end
			end
		end
	end
	if countSold > 0 and ns.Print then
		ns.Print(string.format(L("Satılan gri çöpler: %d eşya (%s)", "Sold gray junk: %d item(s) (%s)"),
			countSold, P.formatMoney(copperEarned, true)))
	end
	return countSold, copperEarned
end

function Sort.repairAll()
	if inCombat() then return false, 0 end
	if not (CanMerchantRepair and GetRepairAllCost and RepairAllItems) then return false, 0 end
	local okCan, canMerchant = pcall(CanMerchantRepair)
	if not okCan or not canMerchant then return false, 0 end
	local okCost, cost, canRepair = pcall(GetRepairAllCost)
	if not okCost or isSecret(cost) or not canRepair or type(cost) ~= "number" or cost <= 0 then
		return false, 0
	end
	local money = (GetMoney and GetMoney()) or 0
	if money < cost then
		if ns.Print then
			ns.Print(string.format(L("Onarım için yeterli altın yok (gerekli: %s).", "Not enough gold to repair (needed: %s)."),
				P.formatMoney(cost, true)))
		end
		return false, cost
	end
	local okRep = pcall(RepairAllItems)
	if okRep then
		if ns.Core and ns.Core.log then ns.Core.log("AutoRepair: " .. tostring(cost) .. "c") end
		if ns.Print then
			ns.Print(string.format(L("Ekipman onarıldı: %s", "Repaired all items: %s"), P.formatMoney(cost, true)))
		end
		return true, cost
	end
	return false, 0
end
