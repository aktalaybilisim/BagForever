local ADDON, ns = ...
local L = ns.L
local Store = ns.Store

-- Reserved slots: items in the bag slots the player marks can't be sold, disenchanted or put in the bank
-- from the bag window.
--
-- Blizzard's item buttons do all three in one OnClick, which also drinks potions and equips gear. Replacing
-- that script would taint those protected actions, so it is never touched. A plain button covers a reserved
-- slot instead, and only while one of the three can happen; the rest of the time the slot works as usual.
local Reserve = {}
ns.Reserve = Reserve

Reserve.atMerchant = false
Reserve.atAuction = false

local db
local win              -- the bag window
local toggleBtn        -- its padlock button
local hoverBtn         -- the live slot the mouse entered last
local markCover        -- takes the Alt + click that marks a slot
local junkCover        -- covers Blizzard's "sell all junk" button
local activeReason

local DISENCHANT_SPELL = 13262
-- Closed padlocks while protection is on, open ones while it is off.
local BUTTON_ON = "Interface\\AddOns\\BagForever\\Media\\Reserve"
local BUTTON_OFF = "Interface\\AddOns\\BagForever\\Media\\ReserveOff"
local BADGE_ON = "Interface\\AddOns\\BagForever\\Media\\Lock"
local BADGE_OFF = "Interface\\AddOns\\BagForever\\Media\\LockOpen"

local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

local playSound = ns.playSound

-- ---------------------------------------------------------------------------------------------
-- Saved slots, per character. reserved: the slots the player marked ([bag * 1000 + slot] = the item last seen in it,
-- { id = itemID, guid = GUID }, or true while it is empty), see "Marked slots" below.
-- reservedLoan: slots marked by themselves for one item ([code] = { id = itemID, guid = GUID }), see "Off-hand" below.

local function savedSlots(create, field)
	field = field or "reserved"
	local _, _, ch = Store.current()
	if not ch then return nil end
	if type(ch[field]) ~= "table" then
		if not create then return nil end
		ch[field] = {}
	end
	return ch[field]
end

local function isLoan(code)
	local loans = savedSlots(false, "reservedLoan")
	return loans ~= nil and loans[code] ~= nil
end

function Reserve.isReserved(bag, slot)
	local code = bag * 1000 + slot
	local t = savedSlots(false)
	return (t ~= nil and t[code] ~= nil) or isLoan(code)
end

-- True while the switch on the bag window is on and the slot is reserved.
function Reserve.protects(bag, slot)
	return db ~= nil and db.reserveEnabled ~= false and Reserve.isReserved(bag, slot)
end

local function eachReserved(fn)
	local t = savedSlots(false)
	if t then
		for code in pairs(t) do
			if fn(math.floor(code / 1000), code % 1000) then return true end
		end
	end
	local loans = savedSlots(false, "reservedLoan")
	if loans then
		for code in pairs(loans) do
			if not (t and t[code]) and fn(math.floor(code / 1000), code % 1000) then return true end
		end
	end
end

function Reserve.count()
	local n = 0
	eachReserved(function() n = n + 1 end)
	return n
end

function Reserve.hasProtectedItems()
	if not db or db.reserveEnabled == false then return false end
	return eachReserved(function(bag, slot)
		return Store.getLiveContainerItem(bag, slot) ~= nil
	end) or false
end

-- ---------------------------------------------------------------------------------------------
-- Off-hand: a two-hander (a fishing pole, a staff) put on from a reserved slot trades places with the main hand,
-- but the game drops the off-hand into any free slot. That slot is reserved for the off-hand by itself, follows it
-- when it is moved, and is free again once the off-hand is worn or gone.

local MAIN_HAND, OFF_HAND = 16, 17
local LOAN_WINDOW = 3          -- seconds between the main hand and the off-hand changing that still count as one swap
local worn                     -- inventory slot -> item, as of the last look
local held = {}                -- items in reserved slots, as of the last look
local mainAt, offAt, offItem   -- when the main hand came out of a reserved slot; when and which off-hand came off
local checkPending = false

local function guidAt(create, ...)
	if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation[create]) then return nil end
	local ok, loc = pcall(ItemLocation[create], ItemLocation, ...)
	if not ok or not loc then return nil end
	local okG, guid = pcall(C_Item.GetItemGUID, loc)
	return okG and type(guid) == "string" and not isSecret(guid) and guid or nil
end

local function bagItem(bag, slot)
	local id = Store.getLiveContainerItem(bag, slot)
	return id and { id = id, guid = guidAt("CreateFromBagAndSlot", bag, slot) } or nil
end

local function wornItem(inv)
	if not GetInventoryItemLink then return nil end
	local ok, link = pcall(GetInventoryItemLink, "player", inv)
	if not ok or type(link) ~= "string" or isSecret(link) then return nil end
	local id = ns.Parser.parseItemLink(link)
	return id and { id = id, guid = guidAt("CreateFromEquipmentSlot", inv) } or nil
end

local function same(a, b)
	if not a or not b then return false end
	if a.guid and b.guid then return a.guid == b.guid end
	return a.id == b.id
end

local function isIn(list, item)
	for _, it in pairs(list) do
		if same(it, item) then return true end
	end
	return false
end

local function findInBags(item)
	local bags = ns.getInventoryBags(false)
	for i = 1, #bags do
		for slot = 1, Store.getBagNumSlots(bags[i]) do
			if same(bagItem(bags[i], slot), item) then return bags[i] * 1000 + slot end
		end
	end
end

-- Loans whose item left their slot: follow it, hand the slot on to the gear that took its place, or end.
local function updateLoans(wasWorn, sorting)
	local loans = savedSlots(false, "reservedLoan")
	if not loans then return false end
	local moved = {}
	for code, item in pairs(loans) do
		local bag, slot = math.floor(code / 1000), code % 1000
		local now = bagItem(bag, slot)
		if not same(now, item) and Store.getBagNumSlots(bag) > 0 then
			local to = findInBags(item)
			if to or not sorting or isIn(worn, item) then moved[#moved + 1] = { code = code, to = to, item = item, now = now } end
		end
	end
	for i = 1, #moved do loans[moved[i].code] = nil end
	for i = 1, #moved do
		local m = moved[i]
		if m.to then
			loans[m.to] = m.item
		elseif m.now and isIn(wasWorn, m.now) then
			loans[m.code] = m.now
		end
	end
	return #moved > 0
end

-- ---------------------------------------------------------------------------------------------
-- Marked slots: while the item is still in the bags the padlock goes with it, whoever moved it: the player by hand, the
-- game's own bag sort (which any addon can start) or bags that changed places. If it stayed, it would protect whatever
-- landed there. The slot keeps its padlock when the item left the bags: worn (for the gear that came off), used up,
-- put in the bank.

local HAND_WINDOW = 3          -- seconds in which a slot's change still counts as the player's own move
local SORT_WINDOW = 4          -- seconds the game's bag sort may take until every item has its new slot
local byHand = {}              -- slots the player took an item from or put one in: [code] = { at = when, to = code }
local cursorFrom               -- the slot the item on the cursor came from
local sortEnds

local function isInventoryBag(bag)
	for _, b in ipairs(ns.getInventoryBags(false)) do
		if b == bag then return true end
	end
	return false
end

local function onPickup(bag, slot)
	if type(bag) ~= "number" or type(slot) ~= "number" then return end
	local code = bag * 1000 + slot
	if CursorHasItem and CursorHasItem() then
		cursorFrom = code
		return
	end
	local t = GetTime()
	byHand[code] = { at = t }
	if cursorFrom then byHand[cursorFrom] = { at = t, to = isInventoryBag(bag) and code or nil } end
	cursorFrom = nil
end

-- Where a marked slot's item is now. to: the slot the player dropped it on, if it was moved by hand.
local function findMoved(item, to, sorted)
	local there = to and bagItem(math.floor(to / 1000), to % 1000)
	if same(there, item) then return to end
	local code = findInBags(item)
	if code then return code end
	-- It may have been put into another stack of the same item, by hand or by the sort.
	if there and there.id == item.id then return to end
	return sorted and findInBags({ id = item.id }) or nil
end

local function updateMarks(sorting, sorted)
	local marks = savedSlots(false)
	if not marks then return false end
	local t, moved, changed = GetTime(), {}, false
	for code, item in pairs(marks) do
		local bag, slot = math.floor(code / 1000), code % 1000
		local now = bagItem(bag, slot)
		local hand = byHand[code]
		if hand and t - hand.at > HAND_WINDOW then hand = nil end
		if item == true then
			if now and not hand and (sorting or sorted) then
				-- An empty marked slot that the sort filled: this is not an item the player put there.
				marks[code] = nil
				changed = true
			elseif now then
				marks[code] = now
			end
		elseif not same(now, item) and Store.getBagNumSlots(bag) > 0 then
			local isWorn = isIn(worn, item)
			local to = not isWorn and findMoved(item, hand and hand.to, sorted) or nil
			if to then
				moved[#moved + 1] = { code = code, to = to, item = item, now = now, hand = hand }
			elseif isWorn or hand or not sorting then
				marks[code] = now or true
			end
		end
	end
	for i = 1, #moved do marks[moved[i].code] = nil end
	local kept = {}
	for i = 1, #moved do
		local m = moved[i]
		-- Dragged from one reserved slot into another: both were chosen by the player, so both stay reserved.
		if m.hand and marks[m.to] ~= nil then kept[#kept + 1] = m end
		marks[m.to] = bagItem(math.floor(m.to / 1000), m.to % 1000) or m.item
	end
	for i = 1, #kept do
		if marks[kept[i].code] == nil then marks[kept[i].code] = kept[i].now or true end
	end
	return changed or #moved > 0
end

local function checkItems()
	checkPending = false
	if not db then return end
	local was, wasHeld = worn, held
	worn, held = {}, {}
	for inv = 1, ns.MAX_EQUIP_SLOT do worn[inv] = wornItem(inv) end
	local t = GetTime()
	local sorting, sorted = false, false
	if sortEnds then
		sorting, sorted = t < sortEnds, t >= sortEnds
		if sorted then sortEnds = nil end
	end
	local changed = updateMarks(sorting, sorted)
	if was then
		if worn[MAIN_HAND] and not same(worn[MAIN_HAND], was[MAIN_HAND]) then
			mainAt = isIn(wasHeld, worn[MAIN_HAND]) and t or nil
		end
		if worn[OFF_HAND] then
			offItem = nil
		elseif was[OFF_HAND] then
			offAt, offItem = t, was[OFF_HAND]
		end
		changed = updateLoans(was, sorting) or changed
		if offItem and t - offAt > LOAN_WINDOW then offItem = nil end
		if offItem and mainAt and math.abs(mainAt - offAt) <= LOAN_WINDOW then
			local code = findInBags(offItem)
			if code then
				if not Reserve.isReserved(math.floor(code / 1000), code % 1000) then
					savedSlots(true, "reservedLoan")[code] = offItem
					changed = true
				end
				offItem = nil
			end
		end
	end
	eachReserved(function(bag, slot) held[#held + 1] = bagItem(bag, slot) end)
	if changed then Reserve.refresh() end
end

-- Core calls this when the bags or the worn gear change. A swap sends several events; one look after them is enough.
function Reserve.onItemsChanged()
	if checkPending then return end
	checkPending = true
	if C_Timer and C_Timer.After then C_Timer.After(0.1, checkItems) else checkItems() end
end

-- The game sorts the bags. The call only asks the server, so the items are still in their old slots here.
local function onGameSort()
	if not db then return end
	checkItems()
	wipe(byHand)
	sortEnds = GetTime() + SORT_WINDOW
	C_Timer.After(SORT_WINDOW + 0.1, Reserve.onItemsChanged)
	-- Which addon or button it was; other bag addons can sort without the player asking.
	local ok, stack
	if debugstack then ok, stack = pcall(debugstack, 2, 6, 0) end
	ns.Core.log("Game bag sort, called from: " .. (ok and type(stack) == "string" and stack:gsub("\n", " / ") or "?"))
end

-- ---------------------------------------------------------------------------------------------
-- What could happen to an item on a click right now

local function isDisenchanting()
	local fn = (C_Spell and C_Spell.IsCurrentSpell) or IsCurrentSpell
	if not fn then return false end
	local ok, on = pcall(fn, DISENCHANT_SPELL)
	if ok and not isSecret(on) and on then return true end
	-- Same name, in case this client gives the spell another ID.
	local nameFn = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	if not nameFn then return false end
	local okN, name = pcall(nameFn, DISENCHANT_SPELL)
	if okN and type(name) == "string" and not isSecret(name) and name ~= "" then
		ok, on = pcall(fn, name)
		if ok and not isSecret(on) and on then return true end
	end
	return false
end

function Reserve.reason()
	if not db or db.reserveEnabled == false then return nil end
	if SpellIsTargeting and SpellIsTargeting() then
		-- The click goes to the spell, so nothing is sold or banked. Enchants and oils stay allowed.
		return db.reserveDisenchant ~= false and isDisenchanting() and "disenchant" or nil
	end
	if db.reserveSell ~= false and (Reserve.atMerchant or Reserve.atAuction) then return "sell" end
	if db.reserveBank ~= false and Store.atBank then return "bank" end
	return nil
end

local function reasonText(reason)
	if reason == "disenchant" then
		return L("Rezerve slot: %s disenchant edilemez.", "Reserved slot: %s can't be disenchanted.")
	elseif reason == "bank" then
		return L("Rezerve slot: %s bankaya konamaz.", "Reserved slot: %s can't be put in the bank.")
	end
	return L("Rezerve slot: %s satılamaz.", "Reserved slot: %s can't be sold.")
end

local function showError(text)
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage(ns.T(text), 1, 0.25, 0.2)
	elseif ns.Print then
		ns.Print(text)
	end
	playSound("IG_PLAYER_INVITE_DECLINE")
end

local function warn(btn, reason)
	local info = btn._info
	local name = info and info.name
	if not name or name == "" then name = L("bu eşya", "this item") end
	showError(string.format(reasonText(reason), name))
end

-- ---------------------------------------------------------------------------------------------
-- Covers

local function createGuardCover(btn)
	local c = CreateFrame("Button", nil, btn)
	c:SetAllPoints(btn)
	c:SetFrameLevel((btn:GetFrameLevel() or 1) + 5)
	c:RegisterForClicks("AnyUp")
	c:RegisterForDrag("LeftButton")
	c:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

	local function showTip(self)
		hoverBtn = btn
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		if GameTooltip.SetBagItem then pcall(GameTooltip.SetBagItem, GameTooltip, btn._bag, btn._slot) end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(ns.T(string.format(reasonText(activeReason), L("bu eşya", "this item"))), 1, 0.35, 0.3, true)
		GameTooltip:AddLine(ns.T(L("Alt + tık: rezervi kaldır", "Alt + click: free this slot")), 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end
	c:SetScript("OnEnter", showTip)
	c:SetScript("OnLeave", function()
		if GameTooltip then GameTooltip:Hide() end
	end)
	c:SetScript("OnClick", function(_, button)
		local info = btn._info
		-- The merchant's "repair one item" cursor repairs whatever is picked up, so let that through.
		if button == "LeftButton" and activeReason == "sell" and InRepairMode and InRepairMode() then
			local pickup = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
			if pickup then pcall(pickup, btn._bag, btn._slot) end
			return
		end
		-- Shift + click still links the item in chat, Ctrl + click still opens the dressing room.
		if info and info.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
			local ok, handled = pcall(HandleModifiedItemClick, info.link)
			if ok and handled then return end
		end
		warn(btn, activeReason)
	end)
	c:SetScript("OnDragStart", function() warn(btn, activeReason) end)
	c:SetScript("OnReceiveDrag", function() warn(btn, activeReason) end)
	btn._reserveCover = c
	return c
end

local function updateGuardCover(btn)
	local want = activeReason and btn.hasItem and not btn._cached and Reserve.isReserved(btn._bag, btn._slot)
	local c = btn._reserveCover
	if want then
		c = c or createGuardCover(btn)
		c:Show()
	elseif c then
		c:Hide()
	end
end

-- Blizzard's own "sell all junk" button (WoW Forever) would sell gray items in reserved slots too.
local function updateJunkCover()
	local target = MerchantSellAllJunkButton
	local want = false
	if target and activeReason == "sell" and Reserve.atMerchant then
		want = eachReserved(function(bag, slot)
			local itemID, _, _, _, quality = Store.getLiveContainerItem(bag, slot)
			return itemID and quality == 0
		end) or false
	end
	if want and not junkCover then
		junkCover = CreateFrame("Button", nil, target)
		junkCover:SetAllPoints(target)
		junkCover:SetFrameLevel((target:GetFrameLevel() or 1) + 5)
		junkCover:RegisterForClicks("AnyUp")
		local function text()
			return L("Rezerve bir slotta çöp eşya var, toplu satış onu da satardı.",
				"A reserved slot holds a junk item; selling all junk would sell it too.")
		end
		junkCover:SetScript("OnClick", function() showError(text()) end)
		junkCover:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(ns.T(text()), 1, 0.35, 0.3, true)
			GameTooltip:Show()
		end)
		junkCover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	end
	if junkCover then junkCover:SetShown(want) end
end

-- An item picked up from a reserved slot just before the merchant or bank opened goes back to its slot.
local function dropReservedCursorItem()
	if not (CursorHasItem and CursorHasItem() and ClearCursor and C_Cursor and C_Cursor.GetCursorItem) then return end
	local ok, loc = pcall(C_Cursor.GetCursorItem)
	if not ok or not loc or not loc.GetBagAndSlot then return end
	local okB, bag, slot = pcall(loc.GetBagAndSlot, loc)
	if okB and bag and slot and Reserve.protects(bag, slot) then pcall(ClearCursor) end
end

local function updateCovers()
	if win and win._slotsByBag then
		for _, map in pairs(win._slotsByBag) do
			for _, btn in pairs(map) do updateGuardCover(btn) end
		end
	end
	updateJunkCover()
end

-- Works out again whether reserved slots need their covers. Runs on every frame while the bags are open, so
-- a click can never come between "the spell cursor is up" and the cover.
function Reserve.update(force)
	local reason = Reserve.reason()
	if reason == activeReason and not force then return end
	local started = reason and reason ~= activeReason and reason ~= "disenchant"
	activeReason = reason
	if started then dropReservedCursorItem() end
	updateCovers()
end

-- ---------------------------------------------------------------------------------------------
-- Alt + click marks a slot

local function canMark(btn)
	if not btn or btn._cached or not btn:IsVisible() then return false end
	local _, family = Store.getBagFreeSlots(btn._bag)
	return ns.getBagKind(btn._bag, family) ~= "key"
end

function Reserve.toggleSlot(bag, slot)
	local t = savedSlots(true)
	if not t then return end
	local code = bag * 1000 + slot
	if isLoan(code) then
		savedSlots(false, "reservedLoan")[code] = nil
		t[code] = nil
	else
		t[code] = not t[code] and (bagItem(bag, slot) or true) or nil
	end
	Reserve.onItemsChanged()
	playSound(t[code] and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
	Reserve.update(true)
	if ns.UI and ns.UI.refreshBags then ns.UI.refreshBags(false) end
end

local function showMarkTip(self)
	local btn = self._target
	if not btn then return end
	local on = Reserve.isReserved(btn._bag, btn._slot)
	if self._tint then
		if on then self._tint:SetColorTexture(1, 0.3, 0.2, 0.30) else self._tint:SetColorTexture(0.3, 1, 0.4, 0.30) end
	end
	if not GameTooltip then return end
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine(ns.T(on and L("Tıkla: rezervi kaldır", "Click: free this slot")
		or L("Tıkla: bu slotu rezerve et", "Click: reserve this slot")), 1, 0.82, 0)
	if on and isLoan(btn._bag * 1000 + btn._slot) then
		GameTooltip:AddLine(ns.T(L("Off-hand'in için kendiliğinden rezerve edildi. Off-hand'i takınca slot boşa çıkar.",
			"Reserved by itself for your off-hand. Wearing the off-hand again frees the slot.")), 0.6, 0.6, 0.6, true)
	end
	GameTooltip:Show()
end

local function ensureMarkCover()
	if markCover then return markCover end
	markCover = CreateFrame("Button", nil, win)
	markCover:RegisterForClicks("AnyUp")
	local tint = markCover:CreateTexture(nil, "OVERLAY")
	tint:SetAllPoints()
	markCover._tint = tint
	markCover:SetScript("OnShow", showMarkTip)
	markCover:SetScript("OnEnter", showMarkTip)
	markCover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	markCover:SetScript("OnHide", function(self) self._target = nil end)
	markCover:SetScript("OnClick", function(self)
		local btn = self._target
		if not btn then return end
		Reserve.toggleSlot(btn._bag, btn._slot)
		showMarkTip(self)
	end)
	markCover:Hide()
	return markCover
end

local function updateMarkCover()
	local alt = IsAltKeyDown and IsAltKeyDown() and not (CursorHasItem and CursorHasItem())
	if markCover and markCover:IsShown() then
		if not alt or not markCover:IsMouseOver() then markCover:Hide() end
	elseif alt and hoverBtn and hoverBtn:IsMouseOver() and canMark(hoverBtn) then
		local c = ensureMarkCover()
		c._target = hoverBtn
		c:SetParent(hoverBtn)
		c:ClearAllPoints()
		c:SetAllPoints(hoverBtn)
		c:SetFrameLevel((hoverBtn:GetFrameLevel() or 1) + 8)
		c:Show()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Called by the bag window

function Reserve.onSlotEnter(btn)
	-- The bank window shares the slot buttons' code, but only bag slots can be reserved.
	local map = win and win._slotsByBag and win._slotsByBag[btn._bag]
	if map and map[btn._slot] == btn then hoverBtn = btn end
end

function Reserve.onBagsRefreshed()
	Reserve.updateButton()
	if activeReason or junkCover then updateJunkCover() end
end

-- Padlock badge and cover of one slot; runs whenever the bag window refreshes the slot.
function Reserve.updateSlot(btn)
	local reserved = (not btn._cached) and Reserve.isReserved(btn._bag, btn._slot)
	local badge = btn._reserveBadge
	if reserved and not badge then
		badge = btn:CreateTexture(nil, "ARTWORK", nil, 4)
		badge:SetSize(18, 18)
		badge:SetPoint("TOPRIGHT", 0, 0)
		btn._reserveBadge = badge
	end
	if badge then
		badge:SetShown(reserved)
		if reserved then
			local on = db and db.reserveEnabled ~= false
			badge:SetTexture(on and BADGE_ON or BADGE_OFF)
		end
	end
	if btn._reserveCover or (reserved and activeReason) then updateGuardCover(btn) end
end

function Reserve.updateButton()
	if not toggleBtn then return end
	local on = db and db.reserveEnabled ~= false
	if toggleBtn._tex then
		toggleBtn._tex:SetTexture(on and BUTTON_ON or BUTTON_OFF)
	end
	if toggleBtn._border then
		if on and Reserve.count() > 0 then
			toggleBtn._border:SetVertexColor(1.0, 0.85, 0.35)
		else
			toggleBtn._border:SetVertexColor(1, 1, 1)
		end
	end
end

local function howToMark()
	return L("Alt tuşuna basılı tutup bir slota tıkla: rezerve et / kaldır", "Hold Alt and click a slot: reserve or free it")
end

function Reserve.tooltip()
	local on = db and db.reserveEnabled ~= false
	local blocked = {}
	if db and db.reserveSell ~= false then blocked[#blocked + 1] = L("satılamaz", "sold") end
	if db and db.reserveDisenchant ~= false then blocked[#blocked + 1] = L("disenchant edilemez", "disenchanted") end
	if db and db.reserveBank ~= false then blocked[#blocked + 1] = L("bankaya konamaz", "put in the bank") end
	local what
	if #blocked == 0 then
		what = L("Ayarlarda hiçbir koruma seçili değil.", "No protection is chosen in Settings.")
	else
		what = L("Rezerve slottaki eşya: ", "Items in reserved slots can't be: ") .. table.concat(blocked, ", ")
	end
	local state = on and ("|cff55ff77" .. L("Açık", "On") .. "|r") or ("|cffff6655" .. L("Kapalı", "Off") .. "|r")
	return what .. "\n" .. howToMark() .. "\n"
		.. string.format(L("Tıkla: korumayı aç / kapat (Şu an: %s, %d slot)", "Click: turn protection on / off (Now: %s, %d slots)"),
			state, Reserve.count())
end

function Reserve.setEnabled(on)
	if not db then return end
	db.reserveEnabled = on and true or false
	playSound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
	if ns.Print then
		ns.Print(L("Rezerve slot koruması: ", "Reserved slot protection: ")
			.. (on and L("Açık", "On") or L("Kapalı", "Off"))
			.. ((on and Reserve.count() == 0) and (". " .. howToMark()) or ""))
	end
	Reserve.refresh()
end

-- The padlock button. With no slot reserved yet there is nothing to switch off, so it explains how to start.
function Reserve.onToggleClick()
	if not db then return end
	Reserve.setEnabled(Reserve.count() == 0 or db.reserveEnabled == false)
end

function Reserve.refresh()
	Reserve.update(true)
	Reserve.updateButton()
	if ns.UI and ns.UI.refreshBags then ns.UI.refreshBags(false) end
end

-- While the mouse is over the padlock button, the reserved slots light up like a bag's slots do from the bag bar.
local function lightReserved(on)
	eachReserved(function(bag, slot)
		local btn = win._slotsByBag and win._slotsByBag[bag] and win._slotsByBag[bag][slot]
		if btn and btn._focusTex then
			btn._focusTex:SetShown(not btn._cached and (on or win._focusedBag == bag))
		end
	end)
end

function Reserve.attach(bagWin, btn)
	win, toggleBtn = bagWin, btn
	btn:HookScript("OnEnter", function() lightReserved(true) end)
	btn:HookScript("OnLeave", function() lightReserved(false) end)
	-- Child of the window: it only runs while the bags are open.
	local watcher = CreateFrame("Frame", nil, bagWin)
	watcher:SetScript("OnUpdate", function()
		Reserve.update(false)
		updateMarkCover()
	end)
	watcher:SetScript("OnHide", function()
		if markCover then markCover:Hide() end
		hoverBtn = nil
	end)
	Reserve._watcher = watcher
end

-- Core tells when a merchant or the auction house opens and closes (one handler per event lives there).
function Reserve.setOpen(field, open)
	Reserve[field] = open and true or false
	Reserve.update(false)
end

function Reserve.init(savedDb)
	db = savedDb
	if hooksecurefunc and C_Container then
		if C_Container.PickupContainerItem then hooksecurefunc(C_Container, "PickupContainerItem", onPickup) end
		if C_Container.SortBags then hooksecurefunc(C_Container, "SortBags", onGameSort) end
	end
	Reserve.onItemsChanged()
end
