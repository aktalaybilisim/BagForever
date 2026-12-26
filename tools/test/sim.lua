-- Fake-game simulation for Bag Forever: tests WoW Forever identity, bag/bank/equip/mail scanning,
-- outgoing mail alt sync, cross-character counts & search, tooltip injection, UI and combat lockdown safety.
local dir, files, ADDON = "%DIR%", %FILES%, "%ADDON%"
local clock = 1000
local frames, sent, timers, combatCalls = {}, {}, {}, {}

local function expect(ok, what)
	if not ok then error("FAILED: " .. what, 2) end
	print("  ok  " .. what)
end

local GUARDED = {
	Show = true, Hide = true, SetShown = true, SetPoint = true, ClearAllPoints = true, SetSize = true,
	SetWidth = true, SetHeight = true, SetScale = true, SetAttribute = true, SetParent = true, SetAllPoints = true,
	StartMoving = true, StopMovingOrSizing = true, EnableMouse = true, SetFrameLevel = true, SetFrameStrata = true,
	RegisterForClicks = true, SetAlpha = true,
}
local function guard(self, k)
	if GUARDED[k] and rawget(self, "_protected") and InCombatLockdown and InCombatLockdown() then
		combatCalls[#combatCalls + 1] = (rawget(self, "_name") or "frame") .. ":" .. k .. "\n" .. debug.traceback("", 3)
	end
end

local function expectNoCombatViolations(what)
	if #combatCalls > 0 then
		error("FAILED: " .. (what or "combat lockdown violation") .. "\n" .. table.concat(combatCalls, "\n"), 2)
	end
	print("  ok  " .. (what or "no combat lockdown violations"))
end

local FIELDS = {
	Text = true, TabSystem = true, NineSlice = true, Bg = true, TitleText = true, CloseButton = true,
	icon = true, Count = true, Cooldown = true, Instructions = true, NewItemTexture = true,
	BattlepayItemTexture = true, JunkIcon = true, IconQuestTexture = true, UpgradeIcon = true,
	IconOverlay = true, IconBorder = true,
}
local frameStub
local function frameMethod(k)
	if k == "SetScript" then return function(self, ev, fn) self["_" .. ev] = fn end end
	if k == "GetScript" then return function(self, ev) return self["_" .. ev] end end
	if k == "HookScript" then return function(self, ev, fn)
		local old = self["_" .. ev]
		self["_" .. ev] = function(...) if old then old(...) end fn(...) end
	end end
	if k == "RegisterEvent" then return function(self, ev)
		if ev == "BANK_BAG_SLOT_FLAGS_UPDATED" then error("Attempt to register unknown event '" .. tostring(ev) .. "'") end
		self._events = self._events or {}; self._events[ev] = true
	end end
	if k == "UnregisterEvent" then return function(self, ev) if self._events then self._events[ev] = nil end end end
	if k == "CreateTexture" or k == "CreateFontString" or k == "CreateAnimationGroup" then return function() return frameStub() end end
	if k == "SetText" then return function(self, s) self._text = s; self._cursor = #(s or ""); if self._OnTextChanged then self._OnTextChanged(self) end end end
	if k == "GetText" then return function(self) return self._text or "" end end
	if k == "GetCursorPosition" then return function(self) return self._cursor or #(self._text or "") end end
	if k == "SetCursorPosition" then return function(self, p) self._cursor = p end end
	if k == "SetChecked" then return function(self, v) self._checked = v and true or false end end
	if k == "GetChecked" then return function(self) return self._checked end end
	if k == "SetID" then return function(self, id) self._id = id end end
	if k == "GetID" then return function(self) return self._id or 0 end end
	if k == "SetAttribute" then return function(self, a, v) self["@" .. a] = v end end
	if k == "GetAttribute" then return function(self, a) return self["@" .. a] end end
	if k == "SetPoint" then return function(self, ...) self._pt = { ... } end end
	if k == "GetPoint" then return function(self)
		if self._pt then return unpack(self._pt) end
		return "CENTER", nil, "CENTER", 0, 0
	end end
	if k == "GetParent" then return function(self) return rawget(self, "_parent") end end
	if k == "SetParent" then return function(self, p) self._parent = p end end
	if k == "SetMouseClickEnabled" then return function(self, v) self._clickEnabled = v and true or false end end
	if k == "GetFrameLevel" then return function() return 1 end end
	if k == "SetSize" then return function(self, w, h) self._w, self._h = w, h end end
	if k == "SetWidth" then return function(self, w) self._w = w end end
	if k == "SetHeight" then return function(self, h) self._h = h end end
	if k == "GetWidth" then return function(self) return self._w or 100 end end
	if k == "GetHeight" then return function(self) return self._h or 100 end end
	if k == "SetAlpha" then return function(self, a) self._alpha = a end end
	if k == "GetAlpha" then return function(self) return self._alpha or 1 end end
	if k == "IsShown" or k == "IsVisible" then return function(self) return self._shown ~= false end end
	if k == "Show" then return function(self)
		local was = self._shown ~= false
		self._shown = true
		if not was and self._OnShow then self._OnShow(self) end
	end end
	if k == "Hide" then return function(self)
		local was = self._shown ~= false
		self._shown = false
		if was and self._OnHide then self._OnHide(self) end
	end end
	if k == "SetShown" then return function(self, v) if v then self:Show() else self:Hide() end end end
	if k == "GetName" then return function(self) return self._name end end
	if k == "GetCenter" then return function() return 100, 100 end end
	if k == "GetEffectiveScale" then return function() return 1 end end
	if FIELDS[k] or not k:match("^%u") then return nil end
	return function() end
end

frameStub = function(name, parent)
	local f = { _name = name, _parent = parent, _shown = true }
	frames[#frames + 1] = f
	return setmetatable(f, { __index = function(_, k)
		local fn = frameMethod(k)
		if type(fn) ~= "function" or not GUARDED[k] then return fn end
		return function(self, ...) guard(self, k) return fn(self, ...) end
	end })
end

local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[event] and f._OnEvent then f._OnEvent(f, event, ...) end
	end
end

local function runTimers(rounds)
	for _ = 1, rounds or 5 do
		local now = timers
		timers = {}
		if #now == 0 then return end
		for _, item in ipairs(now) do
			if not item._cancelled then
				local ok, err = pcall(item.fn, item)
				if not ok then error("timer error: " .. tostring(err), 2) end
			end
		end
	end
end

-- WoW 5.1 globals
tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
format = string.format
strmatch, strfind, strsub, strlower, strupper = string.match, string.find, string.sub, string.lower, string.upper
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end

-- ---------------------------------------------------------------------------------------------
-- Fake WoW Forever (1.60.1) environment

WOW_PROJECT_ID = 18
BACKPACK_CONTAINER, KEYRING_CONTAINER, BANK_CONTAINER = 0, -1, nil
NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS, NUM_BANKBAGSLOTS, NUM_CONTAINER_FRAMES = 4, 5, 6, 13
INVSLOT_LAST_EQUIPPED, HEARTHSTONE_ITEM_ID = 19, 6948
ATTACHMENTS_MAX_RECEIVE, ATTACHMENTS_MAX_SEND = 12, 12

Enum = {
	GameRule = { RPRuleset = 1, HardcoreRuleset = 2, PvPRuleset = 3 },
	LootSlotType = { None = 0, Item = 1, Money = 2, Currency = 3 },
}
C_GameRules = { IsGameRuleActive = function(rule) return rule == 3 end } -- PvP ruleset

GetTime = function() return clock end
time, date = os.time, os.date
UIParent, Minimap = frameStub("UIParent"), frameStub("Minimap")
UISpecialFrames, StaticPopupDialogs, SlashCmdList = {}, {}, {}
BackdropTemplateMixin = {}
InCombatLockdown = function() return false end
issecretvalue = function() return false end
HasKey = function() return true end

-- Tooltip stub recording lines for verification
local tipLines = {}
GameTooltip = frameStub("GameTooltip")
GameTooltip.AddLine = function(_, text) tipLines[#tipLines + 1] = tostring(text) end
GameTooltip.AddDoubleLine = function(_, l, r) tipLines[#tipLines + 1] = tostring(l) .. " :: " .. tostring(r) end
GameTooltip.SetOwner = function() end
GameTooltip.SetHyperlink = function() end
GameTooltip.ClearLines = function() wipe(tipLines) end

CreateFrame = function(_, name, parent, template)
	local f = frameStub(name, parent)
	if name then _G[name] = f end
	if type(template) == "string" and template:find("Secure") then
		local p = f
		while p and p ~= UIParent do rawset(p, "_protected", true); p = rawget(p, "_parent") end
	end
	-- Blizzard's bank tab button for addons: its own OnClick opens Blizzard's popup.
	if template == "BankPanelPurchaseButtonScriptTemplate" then
		f._OnClick = function(self)
			StaticPopup_Show("CONFIRM_BUY_BANK_TAB", nil, nil, { bankType = self:GetAttribute("overrideBankType") })
		end
		f._blizzardOnClick = f._OnClick
	end
	return f
end

hooksecurefunc = function(tbl, name, fn)
	if type(tbl) == "string" then name, fn, tbl = tbl, name, _G end
	local old = tbl[name]
	tbl[name] = function(...)
		local r = old and { old(...) } or {}
		fn(...)
		return unpack(r)
	end
end

C_Timer = {
	After = function(_, fn) timers[#timers + 1] = { fn = fn } end,
	NewTicker = function(_, fn) local h = { fn = fn, Cancel = function(self) self._cancelled = true end }; timers[#timers + 1] = h; return h end,
}

local chatOut = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatOut[#chatOut + 1] = m; print("  [chat] " .. m) end }
StaticPopup_Show = function(which) print("  [popup] " .. which) end

-- Fake Blizzard container frames and functions
for i = 1, NUM_CONTAINER_FRAMES do
	_G["ContainerFrame" .. i] = frameStub("ContainerFrame" .. i, UIParent)
end
BankFrame = frameStub("BankFrame", UIParent)
ContainerFrameCombinedBags = frameStub("ContainerFrameCombinedBags", UIParent) -- Forever "Use Combined Bags"
ToggleAllBags = function() end
ToggleBackpack = function() end
ToggleBag = function() end
OpenAllBags = function() end
CloseAllBags = function() end
ShowUIPanel = function() end
HideUIPanel = function() end
CloseBankFrame = function() end
SendMail = function() end

-- Fake items & bags
local SILK_LINK = "|cffffffff|Hitem:4306::::::::60:::::::|h[Silk Cloth]|h|r"
local WOOL_LINK = "|cffffffff|Hitem:2592::::::::60:::::::|h[Wool Cloth]|h|r"
local STAFF_LINK = "|cff0070dd|Hitem:10844::::::::60:::::::|h[Spire of Hakkar]|h|r"
local HEARTH_LINK = "|cffffffff|Hitem:6948::::::::60:::::::|h[Hearthstone]|h|r"
local POT_LINK = "|cffffffff|Hitem:118::::::::60:::::::|h[Minor Healing Potion]|h|r"
local JUNK_CHEAP_LINK = "|cff9d9d9d|Hitem:2934::::::::60:::::::|h[Ruined Pelt]|h|r"
local JUNK_DEAR_LINK = "|cff9d9d9d|Hitem:3670::::::::60:::::::|h[Large Slimy Bone]|h|r"
local QUEST_LINK = "|cffffffff|Hitem:99901::::::::60:::::::|h[Sealed Quest Letter]|h|r"
local NOVALUE_GRAY_LINK = "|cff9d9d9d|Hitem:99902::::::::60:::::::|h[Cracked Keepsake]|h|r"
local BOE_SWORD_LINK = "|cff1eff00|Hitem:99903::::::::60:::::::|h[Verdant Blade]|h|r"

-- GetItemInfo tuple: name, link, quality, iLvl, reqLvl, type, subType, maxStack, equipLoc, icon, sellPrice, classID, subClassID, bindType
local ITEM_DB = {
	[4306]  = { "Silk Cloth", SILK_LINK, 1, 1, 1, "Trade Goods", "Cloth", 20, "", "Interface\\Icons\\INV_Fabric_Silk_01", 150, 7, 5, 0 },
	[2592]  = { "Wool Cloth", WOOL_LINK, 1, 1, 1, "Trade Goods", "Cloth", 20, "", "Interface\\Icons\\INV_Fabric_Wool_01", 33, 7, 5, 0 },
	[10844] = { "Spire of Hakkar", STAFF_LINK, 3, 50, 45, "Weapon", "Staves", 1, "", "Interface\\Icons\\INV_Staff_32", 25000, 2, 10, 1 },
	[6948]  = { "Hearthstone", HEARTH_LINK, 1, 1, 1, "Miscellaneous", "Other", 1, "", "Interface\\Icons\\INV_Misc_Rune_01", 0, 15, 0, 1 },
	[118]   = { "Minor Healing Potion", POT_LINK, 1, 5, 1, "Consumable", "Potion", 5, "", "Interface\\Icons\\INV_Potion_49", 5, 0, 1, 0 },
	[2934]  = { "Ruined Pelt", JUNK_CHEAP_LINK, 0, 1, 1, "Miscellaneous", "Junk", 10, "", "Interface\\Icons\\INV_Misc_Pelt_Wolf_Ruin_04", 5, 15, 0, 0 },
	[3670]  = { "Large Slimy Bone", JUNK_DEAR_LINK, 0, 25, 1, "Miscellaneous", "Junk", 10, "", "Interface\\Icons\\INV_Misc_Bone_01", 120, 15, 0, 0 },
	[99902] = { "Cracked Keepsake", NOVALUE_GRAY_LINK, 0, 1, 1, "Miscellaneous", "Junk", 1, "", "Interface\\Icons\\INV_Misc_Gem_01", 0, 15, 0, 0 },
	[99901] = { "Sealed Quest Letter", QUEST_LINK, 1, 1, 1, "Quest", "Quest", 1, "", "Interface\\Icons\\INV_Letter_15", 0, 12, 0, 4 },
	[99903] = { "Verdant Blade", BOE_SWORD_LINK, 2, 35, 30, "Weapon", "Swords", 1, "INVTYPE_WEAPON", "Interface\\Icons\\INV_Sword_04", 8500, 2, 7, 2 },
}
-- Only in C_Item, as on WoW Forever: the old global must never be needed.
C_Item = {
	GetItemInfo = function(arg)
		local id = type(arg) == "number" and arg or tonumber(tostring(arg):match("item:(%d+)"))
		local d = id and ITEM_DB[id]
		if d then return unpack(d) end
	end,
}
GetItemIcon = function(id) return ITEM_DB[id] and ITEM_DB[id][10] or "Interface\\Icons\\INV_Misc_QuestionMark" end

local fakeBags
local cursorItem = nil
CursorHasItem = function() return cursorItem ~= nil end
GetCursorInfo = function()
	local it = cursorItem and fakeBags[cursorItem.bag].items[cursorItem.slot]
	if it then return "item", it.itemID, it.hyperlink end
end
ClearCursor = function() cursorItem = nil end
DeleteCursorItem = function()
	if not cursorItem then return end
	fakeBags[cursorItem.bag].items[cursorItem.slot] = nil
	cursorItem = nil
end

-- Both clients have it. Every quest has a text of its own.
GetQuestLogQuestText = function(i) return "The story of quest " .. tostring(i), "The task of quest " .. tostring(i) end
local cvars = { autoLootDefault = "1" }
GetCVar = function(k) return cvars[k] end
SetCVar = function(k, v) cvars[k] = tostring(v) end

local bankSlotsPurchased = 1
local bankSlotBoughtCount = 0
GetNumBankSlots = function() return bankSlotsPurchased, bankSlotsPurchased >= 6 end
GetBankSlotCost = function(n) return (n + 1) * 10000 end
PurchaseSlot = function()
	bankSlotBoughtCount = bankSlotBoughtCount + 1
	bankSlotsPurchased = bankSlotsPurchased + 1
	fire("PLAYERBANKBAGSLOTS_CHANGED")
end
PickupBagFromSlot = function() end
PutItemInBag = function() end

local fakeLoot, lootedSlots, lootClosed = {}, {}, false
GetNumLootItems = function() return #fakeLoot end
GetLootSlotType = function(i) return fakeLoot[i] and fakeLoot[i].slotType or 0 end
GetLootSlotInfo = function(i)
	local l = fakeLoot[i]
	if not l then return end
	return nil, l.name, l.qty, nil, l.quality, false, l.isQuest
end
GetLootSlotLink = function(i) return fakeLoot[i] and fakeLoot[i].link end
LootSlot = function(i) lootedSlots[#lootedSlots + 1] = i end
CloseLoot = function() lootClosed = true end

fakeBags = {
	[0] = { size = 20, items = {
		[1] = { itemID = 4306, stackCount = 20, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },
		[2] = { itemID = 4306, stackCount = 20, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },
	} },
	[1] = { size = 12, items = {
		[1] = { itemID = 2592, stackCount = 20, hyperlink = WOOL_LINK, iconFileID = ITEM_DB[2592][10], quality = 1 },
	} },
	[5] = { size = 8, items = {} }, -- Forever Reagent Bag
	[-1] = { size = 32, items = { [1] = { itemID = 7146, stackCount = 1, hyperlink = "|cffffffff|Hitem:7146::::::::60:::::::|h[The Scarlet Key]|h|r", iconFileID = "Interface\\Icons\\INV_Misc_Key_01", quality = 1 } } }, -- Forever Keyring (-1)
	[6] = { size = 24, items = { -- Forever Bank Tab 1
		[1] = { itemID = 4306, stackCount = 20, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },
		[2] = { itemID = 4306, stackCount = 20, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },
		[3] = { itemID = 4306, stackCount = 20, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },
	} },
}

local nativeSortCalled = 0
C_Container = {
	SortBags = function() nativeSortCalled = nativeSortCalled + 1 end,
	GetContainerNumSlots = function(b) return fakeBags[b] and fakeBags[b].size or 0 end,
	GetContainerNumFreeSlots = function(b)
		local bd = fakeBags[b]
		if not bd then return 0, 0 end
		local used = 0
		for _ in pairs(bd.items) do used = used + 1 end
		return bd.size - used, bd.family or 0
	end,
	GetBagName = function(b) return fakeBags[b] and fakeBags[b].name or nil end,
	GetContainerItemInfo = function(b, s) return fakeBags[b] and fakeBags[b].items[s] end,
	ContainerIDToInventoryID = function(b) return b > 0 and (19 + b) or nil end,
	PickupContainerItem = function(b, s)
		if not cursorItem then
			if fakeBags[b] and fakeBags[b].items[s] then
				cursorItem = { bag = b, slot = s }
			end
		else
			local sb, ss = cursorItem.bag, cursorItem.slot
			local src = fakeBags[sb].items[ss]
			local dst = fakeBags[b].items[s]
			if src and dst and src.itemID == dst.itemID then
				local maxS = ITEM_DB[src.itemID] and ITEM_DB[src.itemID][8] or 1
				local move = math.min(src.stackCount, maxS - dst.stackCount)
				if move > 0 then
					dst.stackCount = dst.stackCount + move
					src.stackCount = src.stackCount - move
					if src.stackCount <= 0 then fakeBags[sb].items[ss] = nil end
					cursorItem = nil
					return
				end
			end
			fakeBags[b].items[s] = src
			fakeBags[sb].items[ss] = dst
			cursorItem = nil
		end
	end,
}

GetInventoryItemLink = function(_, slot) if slot == 16 then return STAFF_LINK end end
GetInventoryItemCount = function(_, slot) return slot == 16 and 1 or 0 end
GetMoney = function() return 254320 end
UnitFullName = function() return "Aren", "Stormfeather" end
UnitName = function() return "Aren" end
UnitClass = function() return "Mage", "MAGE" end
UnitFactionGroup = function() return "Horde" end
UnitLevel = function() return 60 end
GetSendMailItemLink = function(i) if i == 1 then return SILK_LINK end end
GetSendMailItem = function(i) if i == 1 then return "Silk Cloth", 4306, nil, 10 end end
GetSendMailMoney = function() return 50000 end
GetSendMailCOD = function() return 0 end

local fakeInbox = {
	{ sender = "Mira Lightbrook", subject = "Silk Cloth", money = 0, cod = 0, daysLeft = 27.5, items = {
		{ link = SILK_LINK, name = "Silk Cloth", id = 4306, icon = ITEM_DB[4306][10], count = 20, quality = 1 },
		{ link = WOOL_LINK, name = "Wool Cloth", id = 2592, icon = ITEM_DB[2592][10], count = 15, quality = 1 },
	} },
	{ sender = "Auction House", subject = "Auction expired: Spire", money = 120000, cod = 0, daysLeft = 1.5, items = {
		{ link = POT_LINK, name = "Minor Healing Potion", id = 118, icon = ITEM_DB[118][10], count = 5, quality = 1 },
	} },
}
GetInboxNumItems = function() return #fakeInbox, #fakeInbox end
GetInboxHeaderInfo = function(i)
	local m = fakeInbox[i]
	if not m then return end
	return nil, nil, m.sender, m.subject, m.money, m.cod, m.daysLeft, #m.items, false, false
end
GetInboxItemLink = function(i, j)
	local m = fakeInbox[i]
	return m and m.items[j] and m.items[j].link or nil
end
GetInboxItem = function(i, j)
	local m = fakeInbox[i]
	local it = m and m.items[j]
	if not it then return end
	return it.name, it.id, it.icon, it.count, it.quality, true
end
-- Auction house mail is deleted when it runs out; a player's mail goes back to the sender.
InboxItemCanDelete = function(i)
	return fakeInbox[i] and fakeInbox[i].sender == "Auction House" or false
end

-- Pre-seed an alt character in SavedVariables to simulate multi-character shared memory
BagForeverDB = {
	lang = "tr",
	realms = {
		PvP = {
			["Demir Kaya"] = {
				name = "Demir Kaya",
				realm = "PvP",
				class = "WARRIOR",
				faction = "Horde",
				level = 58,
				money = 120000,
				bags = { [0] = { size = 16, items = { [1] = "4306;15" } } },
				bank = { [-1] = { size = 24, items = { [1] = "4306;20" } } },
				equip = {},
				mail = {},
			},
		},
	},
	items = {},
}

-- ---------------------------------------------------------------------------------------------
-- Load addon files in TOC order

local ns = {}
for _, f in ipairs(files) do
	local chunk, err = loadfile(dir .. "/" .. f)
	if not chunk then error("load " .. f .. ": " .. tostring(err)) end
	chunk(ADDON, ns)
end
fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers()

-- ---------------------------------------------------------------------------------------------
-- Scenarios

-- 1. WoW Forever identity & bag classification (Reagent = 5, Keyring = -1 last, Bank = 6+)
local realm, charKey = ns.Store.current()
expect(realm == "PvP", "WoW Forever ruleset realm detected as PvP")
expect(charKey == "Aren Stormfeather", "WoW Forever full name (First Surname) detected")
expect(ns.isReagentBag(5, 0) == true, "Bag 5 detected as Reagent bag")
expect(ns.isKeyBag(-1, 0) == true and ns.isBankBag(-1) == false, "Keyring (-1) not confused with Bank on Forever")
local invOrder = ns.getInventoryBags(true)
expect(invOrder[#invOrder] == -1 and invOrder[#invOrder - 1] == 5, "Inventory order puts Reagent then Keyring last")

-- 2. Initial bag + equip + gold scan
local c1 = ns.Store.getItemCounts(4306)
expect(c1.total == 75, "Silk Cloth initial total = 40 (Aren bags) + 35 (Demir bags+bank) = 75")

-- 3. Bank open + scan + bank close
fire("BANKFRAME_OPENED")
runTimers()
expect(ns.Store.atBank == true, "Store.atBank is true when bank opened")
fire("BANKFRAME_CLOSED")
expect(ns.Store.atBank == false, "Store.atBank is false after bank closed")
local c2 = ns.Store.getItemCounts(4306)
expect(c2.total == 135, "Silk Cloth after bank scan = 100 (Aren) + 35 (Demir) = 135")

-- 4. Outgoing mail to alt immediately updates alt's mail memory + 30d timer & gold
SendMail("Demir Kaya", "Silk", "")
fire("MAIL_SEND_SUCCESS")
local c3 = ns.Store.getItemCounts(4306)
expect(c3.total == 145, "Silk Cloth after mailing 10 to alt = 145 total")
local demirEntry
for _, e in ipairs(c3.entries) do if e.name == "Demir Kaya" then demirEntry = e end end
expect(demirEntry and demirEntry.bags == 15 and demirEntry.bank == 20 and demirEntry.mail == 10 and demirEntry.mailExp ~= nil,
	"Demir Kaya breakdown is 15 bags + 20 bank + 10 mail with 30d expiry")

-- 4b. Inbox scan reads multi-attachment mails, attached gold, and exact daysLeft countdown
fire("MAIL_SHOW")
fire("MAIL_INBOX_UPDATE")
fire("MAIL_CLOSED")
local c3b = ns.Store.getItemCounts(4306)
expect(c3b.total == 165, "Inbox scan adds 20 Silk Cloth from multi-attachment mail (165 total)")
local mailView = ns.Store.getMailEntries({ allChars = true })
expect(#mailView.entries >= 5 and mailView.entries[1].secondsLeft and mailView.entries[1].secondsLeft < 2 * 86400,
	"getMailEntries sorts soonest expiring mail (< 2d) first across all characters")
expect(mailView.totalGold == 170000, "getMailEntries tracks attached mailbox gold (120000 + 50000)")
local expSum = ns.Store.getExpiringMailSummary(3)
expect(expSum.count >= 2 and #expSum.chars == 1, "getExpiringMailSummary flags mail expiring within 3 days")

-- 5. Cross-character search engine
local res = ns.Store.searchAllCharacters("silk")
expect(#res == 1 and res[1].itemID == 4306 and res[1].total == 165, "searchAllCharacters('silk') returns 165 Silk Cloth")

-- 6. Slash command chat search & gold summary
wipe(chatOut)
SlashCmdList["BAGFOREVER"]("silk")
expect(#chatOut >= 2, "/bagf silk prints cross-character results to chat")
local goldInfo = ns.Store.getAllMoney()
expect(goldInfo.total == 374320 and goldInfo.totalMail == 170000, "getAllMoney sums character gold (374320c) and mail gold (170000c)")

-- 7. Tooltip injection (includes live mail days-left countdown)
wipe(tipLines)
ns.Tooltip.appendCounts(GameTooltip, SILK_LINK, 4306)
local tipBlob = table.concat(tipLines, "\n")
expect(#tipLines >= 5 and tipBlob:find("27 gün|r sonra iade", 1, true) ~= nil,
	"Tooltip shows how many days until mailed items go back to the sender")
wipe(tipLines)
if GameTooltip._OnTooltipCleared then GameTooltip._OnTooltipCleared(GameTooltip) end
ns.Tooltip.appendCounts(GameTooltip, POT_LINK, 118)
expect(table.concat(tipLines, "\n"):find("sonra |cffff7777silinir", 1, true) ~= nil,
	"Tooltip says auction house mail is deleted when it runs out")

-- 8. UI open bags, offline bank, offline mailbox viewer, search window, keyring collapsed by default, and combat lockdown safety
ns.UI.showBags()
expect(_G.BagForeverBagFrame:IsShown(), "Unified bag window opens")
expect(_G.BagForeverBagFrame._mailBtn and _G.BagForeverBagFrame._mailBtn._alertDot and _G.BagForeverBagFrame._mailBtn._alertDot:IsShown(),
	"Toolbar mail icon displays expiring-mail alert dot when mail expires within 3 days")
expect(ns.Core.db().showKeyring == false and _G.BagForeverBagFrame._slotsByBag[-1] == nil,
	"Keyring starts collapsed by default until clicked in the bag bar")
ns.UI.showBank()
expect(_G.BagForeverBankFrame:IsShown(), "Offline bank window opens away from banker")
ns.UI.openMail("", true)
expect(_G.BagForeverMailFrame and _G.BagForeverMailFrame:IsShown(), "Offline mailbox viewer opens with all-character expiry timers")
ns.UI.openSearch("silk")
expect(_G.BagForeverSearchFrame:IsShown(), "All-characters search window opens")

InCombatLockdown = function() return true end
fire("BAG_UPDATE", 0)
runTimers()
ns.UI.refreshBags(true)
ns.Sort.run(false)
ns.Sort.deleteNextCheapJunk()
expectNoCombatViolations("Bag update, sort and delete in combat cause zero protected calls")
InCombatLockdown = function() return false end
fire("PLAYER_REGEN_ENABLED")

-- 9. Zero-lag Sort: instant visual type grouping (0 server moves) + minimal partial-stack-only merge + free manual drag
fakeBags[0].items = {
	[1] = { itemID = 2934, stackCount = 1, hyperlink = JUNK_CHEAP_LINK, iconFileID = ITEM_DB[2934][10], quality = 0 }, -- Cheap Junk (5c)
	[3] = { itemID = 4306, stackCount = 10, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },     -- Partial stack 1
	[5] = { itemID = 6948, stackCount = 1, hyperlink = HEARTH_LINK, iconFileID = ITEM_DB[6948][10], quality = 1 },    -- Hearthstone
	[7] = { itemID = 99901, stackCount = 1, hyperlink = QUEST_LINK, iconFileID = ITEM_DB[99901][10], quality = 1 },   -- Quest starter item
}
fakeBags[1].items = {
	[1] = { itemID = 118, stackCount = 3, hyperlink = POT_LINK, iconFileID = ITEM_DB[118][10], quality = 1 },         -- Consumable
	[2] = { itemID = 4306, stackCount = 10, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 },     -- Partial stack 2
	[4] = { itemID = 3670, stackCount = 1, hyperlink = JUNK_DEAR_LINK, iconFileID = ITEM_DB[3670][10], quality = 0 }, -- Dear Junk (120c)
}
C_Container.GetContainerItemQuestInfo = function(b, s)
	local it = fakeBags[b] and fakeBags[b].items[s]
	if it and it.itemID == 99901 then return { isQuestItem = true, questID = 777, isActive = false } end
	return { isQuestItem = false }
end
-- Default instant sort merges ONLY partial stacks (never calls slow/buggy C_Container.SortBags)
ns.Sort.run(false)
runTimers(10)
expect(nativeSortCalled == 0, "Default instant sort never calls heavy C_Container.SortBags()")
expect(fakeBags[0].items[3] and fakeBags[0].items[3].itemID == 4306 and fakeBags[0].items[3].stackCount == 20, "Instant sort merges partial Silk Cloth stacks into 20")
expect(fakeBags[0].items[5] and fakeBags[0].items[5].itemID == 6948, "Instant sort does not shuffle non-stack slots")
-- Visual sort renders Junk in its own bottom section without moving physical items
ns.UI.refreshBags(true)
local junkBtn = _G.BagForeverBagFrame._slotsByBag[0][1]
local hearthBtn = _G.BagForeverBagFrame._slotsByBag[0][5]
local emptyBtnBefore = _G.BagForeverBagFrame._slotsByBag[0][12]
local questBtn = _G.BagForeverBagFrame._slotsByBag[0][7]
expect(junkBtn and hearthBtn and junkBtn._pt and hearthBtn._pt and junkBtn._pt[5] < hearthBtn._pt[5],
	"Visual type sort places Junk below Hearthstone with zero server moves")
expect(questBtn and questBtn._questBang and questBtn._questBang:IsShown() and questBtn._questMist and not questBtn._questMist:IsShown(),
	"Unread quest-starter item displays native Blizzard quest exclamation mark without washing it out")
-- Active/regular quest item (already accepted or objective drop) shows soft yellow mist and hides the exclamation mark
local origQuestInfoFn = C_Container.GetContainerItemQuestInfo
C_Container.GetContainerItemQuestInfo = function(b, s)
	local it = fakeBags[b] and fakeBags[b].items[s]
	if it and it.itemID == 99901 then return { isQuestItem = true, questID = 777, isActive = true } end
	return { isQuestItem = false }
end
ns.UI.refreshBags(false)
expect(questBtn._questMist:IsShown() and questBtn._questGlow:IsShown() and not questBtn._questBang:IsShown(),
	"Active quest item displays subtle yellow mist and hides starter exclamation mark")
C_Container.GetContainerItemQuestInfo = origQuestInfoFn
ns.UI.refreshBags(false)
-- Manual drag-and-drop: moving Hearthstone from (0,5) to empty (0,12) keeps it at (0,12)'s visual cell!
local targetX, targetY = emptyBtnBefore._pt[4], emptyBtnBefore._pt[5]
fakeBags[0].items[12] = fakeBags[0].items[5]
fakeBags[0].items[5] = nil
ns.UI.refreshBags(true)
local movedBtn = _G.BagForeverBagFrame._slotsByBag[0][12]
expect(movedBtn and movedBtn._info and movedBtn._info.itemID == 6948 and movedBtn._pt[4] == targetX and movedBtn._pt[5] == targetY,
	"Manual drag-and-drop keeps moved item in target empty slot instead of snapping back")
-- Explicit native physical sort still works if specifically requested
ns.Sort.run(false, true)
expect(nativeSortCalled == 1, "Explicit physical sort calls C_Container.SortBags() once")
clock = clock + 10
runTimers(5)

-- 9b. Bank bag slot purchase UI & PurchaseSlot flow
fire("BANKFRAME_OPENED")
runTimers()
expect(_G.BagForeverBankFrame._buySlotBtn and _G.BagForeverBankFrame._buySlotBtn:IsShown(),
	"Bank window shows Buy Slot button when live at banker with unpurchased slots")
expect(_G.BagForeverBankFrame._buySlotBtn._buyTabBtn == nil,
	"Classic Era has no Blizzard bank tab button, so Buy Slot keeps its own click")
ns.Core.askBuyBankSlot(20000)
StaticPopupDialogs["BAGFOREVER_BUY_BANK_SLOT"].OnAccept()
expect(bankSlotBoughtCount == 1 and bankSlotsPurchased == 2,
	"Confirming Buy Bank Slot popup calls PurchaseSlot() and updates purchased count")
fire("BANKFRAME_CLOSED")

-- 10. Smart Loot Filter skips cheap junk (< 50c) and loots money, expensive junk (>= 50c) and white items
local db = ns.Core.db()
db.lootMinPrice = 50
db.lootFilterEnabled = true
ns.Sort.syncAutoLoot()
expect(cvars.autoLootDefault == "0", "Smart Loot temporarily disables native autoLootDefault to filter slots")
fakeLoot = {
	{ slotType = 2, name = "12 Copper", qty = 1, quality = 1, isQuest = false },
	{ slotType = 1, name = "Ruined Pelt", qty = 1, quality = 0, link = JUNK_CHEAP_LINK, isQuest = false },
	{ slotType = 1, name = "Large Slimy Bone", qty = 1, quality = 0, link = JUNK_DEAR_LINK, isQuest = false },
	{ slotType = 1, name = "Silk Cloth", qty = 2, quality = 1, link = SILK_LINK, isQuest = false },
}
wipe(lootedSlots); lootClosed = false
fire("LOOT_CLOSED")
fire("LOOT_OPENED")
runTimers()
expect(#lootedSlots == 3 and lootedSlots[1] == 4 and lootedSlots[2] == 3 and lootedSlots[3] == 1, "Smart Loot loots slots 4, 3, 1 and skips cheap junk slot 2 on LOOT_OPENED")
expect(lootClosed == true, "Smart Loot auto-closes empty/skipped loot window after 1s by default")
-- Closing early (LOOT_CLOSED) cancels pending 1s timer so it never closes a later loot window
lootClosed = false
fire("LOOT_OPENED")
fire("LOOT_CLOSED")
runTimers()
expect(lootClosed == false, "LOOT_CLOSED cancels pending 1s close timer cleanly")
-- Empty loot window also auto-closes after 1s
local savedLoot = fakeLoot
fakeLoot = {}
lootClosed = false
fire("LOOT_OPENED")
runTimers()
expect(lootClosed == true, "Empty loot window auto-closes after 1s")
fakeLoot = savedLoot
-- Holding Shift bypasses Smart Loot so the normal Blizzard loot window opens cleanly
wipe(lootedSlots); lootClosed = false
fire("LOOT_CLOSED")
IsShiftKeyDown = function() return true end
fire("LOOT_OPENED")
runTimers()
IsShiftKeyDown = function() return false end
expect(#lootedSlots == 0 and lootClosed == false, "Holding Shift bypasses Smart Loot so loot window stays open")
-- Setting Junk limit to 0c loots EVERYTHING including 5c gray junk and lists 0 deletable cheap junk
db.lootMinPrice = 0
wipe(lootedSlots); lootClosed = false
fire("LOOT_CLOSED")
fire("LOOT_OPENED")
runTimers()
expect(#lootedSlots == 4 and #ns.Sort.listCheapJunk() == 0, "Junk limit 0c loots all items (including 5c gray) and marks nothing for Del Junk")
db.lootMinPrice = 50

-- 11. Hardware-safe cheap junk deletion removes only < 50c junk (Ruined Pelt) and keeps 120c junk
local cheapList = ns.Sort.listCheapJunk()
expect(#cheapList == 1 and cheapList[1].itemID == 2934, "listCheapJunk finds only Ruined Pelt (5c < 50c)")
local delOk = ns.Sort.deleteNextCheapJunk()
expect(delOk == true and fakeBags[0].items[1] == nil, "deleteNextCheapJunk deletes Ruined Pelt")
expect(fakeBags[1].items[4] and fakeBags[1].items[4].itemID == 3670, "deleteNextCheapJunk keeps Large Slimy Bone (120c >= 50c)")

-- 12. Review fixes
-- 12a. Only the bags we show are saved: Forever account bank tabs and other containers are ignored
expect(ns.isTrackedBag(0) and ns.isTrackedBag(5) and ns.isTrackedBag(-1) and ns.isTrackedBag(6),
	"isTrackedBag accepts backpack, reagent bag, keyring and bank tab 6")
expect(not ns.isTrackedBag(15) and not ns.isTrackedBag(-4) and not ns.isTrackedBag(nil),
	"isTrackedBag rejects account bank tab 15, container -4 and nil")

-- 12b. Forever's combined bag window is parked under the hidden parent, and again whenever it shows
local combinedParent = ContainerFrameCombinedBags:GetParent()
expect(combinedParent and combinedParent ~= UIParent and combinedParent:IsShown() == false,
	"ContainerFrameCombinedBags is moved under the hidden parent at login")
ContainerFrameCombinedBags:SetParent(UIParent)
ContainerFrameCombinedBags:Hide()
ContainerFrameCombinedBags:Show()
expect(ContainerFrameCombinedBags:GetParent() == combinedParent,
	"ContainerFrameCombinedBags OnShow moves it back under the hidden parent")

-- 12c. Offline bank: every slot, empty ones too, is covered and ignores clicks; live bank enables clicks again
ns.UI.showBank()
local offBtn = _G.BagForeverBankFrame._slotsByBag[6] and _G.BagForeverBankFrame._slotsByBag[6][4]
expect(offBtn and offBtn._info == nil and offBtn._cached == true and offBtn._clickEnabled == false,
	"Offline bank: empty slot is marked saved and its clicks are disabled")
offBtn._OnEnter(offBtn)
expect(_G.BagForeverDummySlot and _G.BagForeverDummySlot:IsShown() and _G.BagForeverDummySlot._target == offBtn,
	"Offline bank: hovering an empty saved slot puts the click cover over it")
_G.BagForeverDummySlot._OnLeave(_G.BagForeverDummySlot)
fire("BANKFRAME_OPENED")
runTimers()
expect(offBtn._cached == false and offBtn._clickEnabled == true, "Live bank: the same slot takes clicks again")

-- 12d. Without Shift the Blizzard bank is hidden; holding Shift at the banker keeps Blizzard's bank
ShowUIPanel(BankFrame)
runTimers()
expect(BankFrame:GetParent() ~= UIParent and ns.Core.bankBypass ~= true, "Without Shift, Blizzard's bank frame is moved off screen")
fire("BANKFRAME_CLOSED")
_G.BagForeverBankFrame:Hide()
IsShiftKeyDown = function() return true end
fire("BANKFRAME_OPENED")
IsShiftKeyDown = function() return false end
ShowUIPanel(BankFrame)
runTimers()
expect(ns.Core.bankBypass == true and BankFrame:GetParent() == UIParent and not _G.BagForeverBankFrame:IsShown(),
	"Shift at the banker opens Blizzard's bank and leaves ours closed")
fire("BANKFRAME_CLOSED")
expect(ns.Core.bankBypass == false, "Closing the bank ends the Shift bypass")

-- 12e. Master loot leaves the loot window to Blizzard
GetLootMethod = function() return "master" end
wipe(lootedSlots); lootClosed = false
fire("LOOT_CLOSED")
fire("LOOT_OPENED")
runTimers()
GetLootMethod = nil
expect(#lootedSlots == 0 and lootClosed == false, "Smart Loot does nothing under master loot")

-- 12f. Del Junk skips grays with no sell price and refuses to delete when the cursor holds another item
fakeBags[0].items[1] = { itemID = 2934, stackCount = 1, hyperlink = JUNK_CHEAP_LINK, iconFileID = ITEM_DB[2934][10], quality = 0 }
fakeBags[0].items[2] = { itemID = 99902, stackCount = 1, hyperlink = NOVALUE_GRAY_LINK, iconFileID = ITEM_DB[99902][10], quality = 0 }
local junkList = ns.Sort.listCheapJunk()
expect(#junkList == 1 and junkList[1].itemID == 2934, "listCheapJunk skips a gray item with no sell price")
expect(fakeBags[0].items[3] and fakeBags[0].items[3].itemID == 4306, "Silk Cloth is in backpack slot 3 for the cursor test")
local realPickup = C_Container.PickupContainerItem
C_Container.PickupContainerItem = function() realPickup(0, 3) end -- the game hands us a different item
local wrongDel = ns.Sort.deleteNextCheapJunk()
C_Container.PickupContainerItem = realPickup
expect(wrongDel == false and fakeBags[0].items[3] and fakeBags[0].items[1] and not CursorHasItem(),
	"Del Junk deletes nothing and clears the cursor when it holds a different item")
expect(ns.Sort.deleteNextCheapJunk() == true and fakeBags[0].items[1] == nil and fakeBags[0].items[2],
	"Del Junk then deletes Ruined Pelt and keeps the no-value gray")

-- 12g. "/bagf sil" is a search now, not a delete
fakeBags[0].items[1] = { itemID = 2934, stackCount = 1, hyperlink = JUNK_CHEAP_LINK, iconFileID = ITEM_DB[2934][10], quality = 0 }
SlashCmdList["BAGFOREVER"]("sil")
expect(fakeBags[0].items[1] and fakeBags[0].items[1].itemID == 2934, "/bagf sil no longer deletes junk")

-- 12h. Hovering an item nobody has does not add it to the saved item list
local NOBODY_LINK = "|cffffffff|Hitem:12345::::::::60:::::::|h[Nobody's Item]|h|r"
ns.Tooltip.appendCounts(GameTooltip, NOBODY_LINK, 12345)
fire("GET_ITEM_INFO_RECEIVED", 12345, true)
expect(ns.Core.db().items[12345] == nil, "Items nobody owns are not saved from tooltips or item info")

-- 13. Mail expiry
local function mailSilkOf(charName)
	for _, e in ipairs(ns.Store.getItemCounts(4306).entries) do
		if e.name == charName then return e.mail end
	end
	return 0
end
local realTime = time

-- 13a. COD mail to an alt gets the game's 3-day limit, not 30 days
GetSendMailCOD = function() return 5000 end
SendMail("Demir Kaya", "COD Silk", "")
fire("MAIL_SEND_SUCCESS")
GetSendMailCOD = function() return 0 end
local codLeft
for _, e in ipairs(ns.Store.getMailEntries({ realm = ns.Store.current(), charKey = "Demir Kaya" }).entries) do
	if e.cod then codLeft = e.secondsLeft end
end
expect(codLeft and codLeft > 2.9 * 86400 and codLeft <= 3 * 86400, "COD mail sent to an alt counts down from 3 days")
expect(mailSilkOf("Demir Kaya") == 20, "Demir Kaya has 10 + 10 COD Silk Cloth in the mailbox")

-- 13b. Mail past its expiry has gone back or been deleted: it leaves counts, gold, alerts and the mail list,
-- also when the counts were cached before it ran out
time = function() return realTime() + 4 * 86400 end
expect(mailSilkOf("Demir Kaya") == 10, "After 4 days the unpaid COD Silk Cloth is no longer counted")
expect(ns.Store.getExpiringMailSummary(3).count == 0, "Expired mail (the 1.5-day auction mail) raises no alert")
ns.UI.refreshMail()
expect(not _G.BagForeverBagFrame._mailBtn._alertDot:IsShown(), "Mail alert dot hides when nothing is about to expire")
time = function() return realTime() + 31 * 86400 end
expect(mailSilkOf("Demir Kaya") == 0 and mailSilkOf("Aren Stormfeather") == 0, "After 31 days no mailed Silk Cloth is counted")
expect(ns.Store.getAllMoney().totalMail == 0, "Gold in expired mail is not added to the gold total")
expect(#ns.Store.getMailEntries({ allChars = true }).entries == 0, "Expired mail is not listed in the mail window")
time = realTime

-- 13c. "/bagf posta tümü" shows every character's mail instead of searching for "tümü"
_G.BagForeverMailFrame:Hide()
_G.BagForeverMailFrame._allChars = false
SlashCmdList["BAGFOREVER"]("posta tümü")
expect(_G.BagForeverMailFrame:IsShown() and _G.BagForeverMailFrame._allChars == true
	and (_G.BagForeverMailFrame._box:GetText() or "") == "", "/bagf posta tümü opens the all-characters mail list")

-- 13d. Each mail row says whether the mail goes back to the sender or is deleted when it runs out
local function mailRowFor(test)
	for _, row in ipairs(_G.BagForeverMailFrame._rows) do
		if row._entry and row:IsShown() and test(row._entry) then return row end
	end
end
local potRow = mailRowFor(function(e) return e.itemID == 118 end)
local woolRow = mailRowFor(function(e) return e.itemID == 2592 end)
expect(potRow and potRow._fate:GetText():find("silinir", 1, true) ~= nil,
	"Mail window: auction house potion shows it is deleted when time runs out")
expect(woolRow and woolRow._fate:GetText():find("iade", 1, true) ~= nil and woolRow._timer:GetText():find("gün", 1, true) ~= nil,
	"Mail window: a player's Wool Cloth shows days left, then returned")

-- 13e. Mail saved by 0.1.0 has no time: the row shows "?" and the window says to open that mailbox once
local demirChar = ns.Store.getCharData(ns.Store.current(), "Demir Kaya")
demirChar.mail = { [13] = "4306;5" }
demirChar.mailGold = nil
ns.UI.refreshMail()
local oldRow = mailRowFor(function(e) return e.charKey == "Demir Kaya" end)
expect(oldRow and oldRow._timer:GetText():find("?", 1, true) ~= nil and oldRow._fate:GetText() == "",
	"Mail window: mail saved without a time shows ?")
expect(_G.BagForeverMailFrame._hint:GetText():find("bir kez", 1, true) ~= nil,
	"Mail window tells to open that character's mailbox once when a time is unknown")

-- 14. Specialty & profession bags (e.g. WoW Forever Apprentice's Skinning Satchel family=33554432 + Herb Bag 0x20):
-- colored empty slots, separated into own sections with dividers, migrated out of old savedOrder.normal, and separated in footer count.
fakeBags[3] = { size = 4, family = 0x0020, name = "Apprentice's Herb Pouch", items = {} }
fakeBags[4] = {
	size = 4,
	family = 33554432,
	name = "Apprentice's Skinning Satchel",
	items = { [1] = { itemID = 4306, stackCount = 1, hyperlink = SILK_LINK, iconFileID = ITEM_DB[4306][10], quality = 1 } },
}
-- Simulate an older 0.2.0 SavedVariables visualOrder that still had bag 4 slots mixed inside savedOrder.normal
local curR, curK, curCh = ns.Store.current()
curCh.visualOrder = curCh.visualOrder or {}
curCh.visualOrder.bags = curCh.visualOrder.bags or { normal = {}, junk = {}, reagent = {} }
table.insert(curCh.visualOrder.bags.normal, 4001)
table.insert(curCh.visualOrder.bags.normal, 4002)
ns.Store.scanInventoryBags()
ns.UI.refreshBags(true)

local normalSlotBtn = _G.BagForeverBagFrame._slotsByBag[0][20]
local skinEmptyBtn = _G.BagForeverBagFrame._slotsByBag[4][2]
local herbEmptyBtn = _G.BagForeverBagFrame._slotsByBag[3][1]
local reagEmptyBtn = _G.BagForeverBagFrame._slotsByBag[5][1]
expect(normalSlotBtn and normalSlotBtn._bagTint and not normalSlotBtn._bagTint:IsShown(),
	"Normal bag empty slot has no specialty tint")
expect(skinEmptyBtn and skinEmptyBtn._bagTint and skinEmptyBtn._bagTint:IsShown(),
	"Forever Skinning Satchel (family=33554432) empty slot shows saddle-leather tint")
expect(herbEmptyBtn and herbEmptyBtn._bagTint and herbEmptyBtn._bagTint:IsShown(),
	"Herb Bag (family=0x20) empty slot shows botanical green tint")
expect(skinEmptyBtn._pt and normalSlotBtn._pt and skinEmptyBtn._pt[5] < normalSlotBtn._pt[5],
	"Skinning Satchel slots migrate out of normal visualOrder into their own lower section")
expect(herbEmptyBtn._pt and skinEmptyBtn._pt and herbEmptyBtn._pt[5] ~= skinEmptyBtn._pt[5],
	"Herb Bag and Skinning Satchel render in separate profession sections")
expect(reagEmptyBtn and reagEmptyBtn._pt and skinEmptyBtn._pt and reagEmptyBtn._pt[5] < skinEmptyBtn._pt[5],
	"Reagent bag stays below profession specialty bags")
local sumTxt = _G.BagForeverBagFrame._slotSummary:GetText() or ""
expect(sumTxt:find("/ 32", 1, true) ~= nil and sumTxt:find("+4", 1, true) ~= nil and sumTxt:find("+3", 1, true) ~= nil and sumTxt:find("+8", 1, true) ~= nil,
	"Footer separates normal free/total (/ 32) from Herb (+4), Skinning (+3), and Reagent (+8)")

-- 15. New-item glow (diff-tracked), BoE badge (unbound vs bound), smart search filters, and auto-repair
ns.UI.showBags()
-- 15a. Newly looted unbound BoE sword triggers new-item glow + BoE badge; bound copy hides BoE badge
fakeBags[0].items[14] = { itemID = 99903, stackCount = 1, hyperlink = BOE_SWORD_LINK, iconFileID = ITEM_DB[99903][10], quality = 2, isBound = false }
fakeBags[0].items[15] = { itemID = 99903, stackCount = 1, hyperlink = BOE_SWORD_LINK, iconFileID = ITEM_DB[99903][10], quality = 2, isBound = true }
fire("BAG_UPDATE", 0)
runTimers()
local boeBtn = _G.BagForeverBagFrame._slotsByBag[0][14]
local boundBtn = _G.BagForeverBagFrame._slotsByBag[0][15]
expect(boeBtn and boeBtn._newGlow and boeBtn._newGlow:IsShown() and boeBtn._newSpark and boeBtn._newSpark:IsShown(),
	"Newly acquired item displays warm golden new-item glow and sparkle")
expect(boeBtn._bindTag and boeBtn._bindTag:IsShown() and boeBtn._bindTag:GetText() == "BoE",
	"Unbound BoE Uncommon gear displays crisp BoE badge")
expect(boundBtn and boundBtn._bindTag and not boundBtn._bindTag:IsShown(),
	"Already-bound copy of a BoE item hides the BoE badge")

-- 15b. Moving an existing item across bags (total count unchanged) does NOT falsely mark it as new
fakeBags[1].items[8] = fakeBags[0].items[12] -- Hearthstone moved from (0,12) to (1,8)
fakeBags[0].items[12] = nil
fire("BAG_UPDATE", 0)
fire("BAG_UPDATE", 1)
runTimers()
local movedHearthBtn = _G.BagForeverBagFrame._slotsByBag[1][8]
expect(movedHearthBtn and movedHearthBtn._newGlow and not movedHearthBtn._newGlow:IsShown(),
	"Moving an item across bags does not falsely trigger the new-item glow")

-- 15c. Smart search filters highlight exact matching slots in the bag window
_G.BagForeverBagFrame._query = "boe"
ns.UI.refreshBags(false)
expect(boeBtn:GetAlpha() == 1.0 and boundBtn:GetAlpha() < 0.5,
	"Bag search 'boe' highlights unbound BoE slot and dims bound copy")
_G.BagForeverBagFrame._query = "new"
ns.UI.refreshBags(false)
expect(boeBtn:GetAlpha() == 1.0 and movedHearthBtn:GetAlpha() < 0.5,
	"Bag search 'new' highlights only newly acquired slots")
_G.BagForeverBagFrame._query = ""
ns.UI.refreshBags(false)
-- Typing unsupported Turkish glyphs ('ş','ğ','ı') in the search EditBox normalizes them via ns.T so no missing-glyph boxes appear
_G.BagForeverSearchFrame._box:SetText("yeşil")
expect(_G.BagForeverSearchFrame._box:GetText() == "yesil" and _G.BagForeverSearchFrame._box:GetCursorPosition() == 5,
	"Search EditBox converts unsupported Turkish glyphs (ş -> s) cleanly while keeping cursor aligned")
expect(_G.BagForeverSearchFrame._results and #_G.BagForeverSearchFrame._results >= 1,
	"Search All Characters with 'yeşil' returns green Uncommon items")
_G.BagForeverSearchFrame._box:SetText("")

-- 15d. Hovering a new slot dismisses its new-item glow immediately; closing bags clears remaining new items
if boeBtn._OnEnter then boeBtn._OnEnter(boeBtn) end
expect(not boeBtn._newGlow:IsShown() and not ns.Store.isNewSlot(0, 14),
	"Hovering a newly acquired slot clears its new-item highlight immediately")
expect(ns.Store.isNewSlot(0, 15) == true, "Uninspected new slot stays marked until viewed or bags closed")
ns.UI.hideBags()
expect(ns.Store.isNewSlot(0, 15) == false, "Closing the bag window clears remaining new-item highlights")

-- 15e. Auto-repair at vendors (off by default, repairs when enabled and affordable, skips when unaffordable)
local repairCost, canRep, repairCalls = 15000, true, 0
CanMerchantRepair = function() return canRep end
GetRepairAllCost = function() return repairCost, canRep end
RepairAllItems = function() repairCalls = repairCalls + 1 end
db.autoRepair = false
fire("MERCHANT_SHOW")
expect(repairCalls == 0, "Auto-repair does nothing while disabled by default")
db.autoRepair = true
fire("MERCHANT_SHOW")
expect(repairCalls == 1, "Auto-repair calls RepairAllItems() on MERCHANT_SHOW when enabled and affordable")
repairCost = 9999999 -- more than player's 254320c
fire("MERCHANT_SHOW")
expect(repairCalls == 1, "Auto-repair skips RepairAllItems() when player lacks gold")
db.autoRepair = false
fire("MERCHANT_CLOSED")

-- 16. Minimap button radius tracks actual Minimap dimensions (198px on WoW Forever -> radius 104, never inside map)
Minimap:SetSize(198, 198)
if Minimap._OnSizeChanged then Minimap._OnSizeChanged(Minimap) end
local mmBtn = _G.BagForeverMinimapButton
local mmDist = mmBtn and mmBtn._pt and math.sqrt((mmBtn._pt[4] or 0)^2 + (mmBtn._pt[5] or 0)^2) or 0
expect(mmDist > 103.5 and mmDist < 104.5,
	"Minimap button orbits the outer ring of Forever's 198px minimap (radius = 104, matching LibDBIcon)")

-- 16b. Minimap button: what each click does, hiding it and the ways back, the tooltip, dragging
math.atan2 = math.atan2 or math.atan -- the game's Lua 5.1 has it
do
	local bags, bank, search = _G.BagForeverBagFrame, _G.BagForeverBankFrame, _G.BagForeverSearchFrame
	local box = _G.BagForeverSettingsFrame._checks.showMinimap
	local oldShift, oldCursor, oldPos = IsShiftKeyDown, GetCursorPosition, db.minimapPos
	local shift = false
	IsShiftKeyDown = function() return shift end
	local function click(button, withShift)
		shift = withShift or false
		mmBtn._OnClick(mmBtn, button)
		shift = false
	end
	local function slash(text) SlashCmdList["BAGFOREVER"](text) end
	local function open() return (bags:IsShown() and "bags " or "") .. (bank:IsShown() and "bank " or "") .. (search:IsShown() and "search" or "") end
	bags:Hide(); bank:Hide(); search:Hide()

	expect(mmBtn:GetParent() == Minimap and mmBtn:IsShown() and box:GetChecked(), "The minimap button is shown and its settings box is ticked")
	click("LeftButton")
	expect(open() == "bags ", "Left click on the minimap button opens the bags")
	click("LeftButton")
	expect(open() == "", "Left click again closes the bags")
	click("RightButton")
	expect(open() == "search", "Right click opens the search")
	click("RightButton")
	click("RightButton", true)
	expect(open() == "bank " and mmBtn:IsShown(), "Shift + right click opens the bank and leaves the button")
	click("RightButton", true)
	expect(open() == "", "Shift + right click again closes the bank")

	wipe(chatOut)
	click("LeftButton", true)
	expect(not mmBtn:IsShown() and db.showMinimap == false and open() == "", "Shift + left click hides the button and opens nothing")
	expect(#chatOut == 1 and chatOut[1]:find("/bagf minimap", 1, true) ~= nil, "One chat line says how to bring the button back")
	expect(not box:GetChecked(), "The settings box is cleared when the button is hidden by a click")
	slash("minimap")
	expect(mmBtn:IsShown() and db.showMinimap == true and box:GetChecked(), "/bagf minimap brings the button back")
	slash("minimap")
	expect(not mmBtn:IsShown() and db.showMinimap == false, "/bagf minimap again hides it")
	slash("minimap on"); slash("minimap ac")
	expect(mmBtn:IsShown(), "/bagf minimap on shows it, also when it is shown already")
	slash("minimap off"); slash("minimap kapat")
	expect(not mmBtn:IsShown(), "/bagf minimap off hides it, also when it is hidden already")
	box:SetChecked(true); box._OnClick(box)
	expect(mmBtn:IsShown() and db.showMinimap == true, "The settings box shows the button")
	box:SetChecked(false); box._OnClick(box)
	expect(not mmBtn:IsShown() and db.showMinimap == false, "The settings box hides the button")
	slash("minimap on")

	local oldLang = ns.lang
	ns.lang = "en"
	wipe(tipLines)
	mmBtn._OnEnter(mmBtn)
	local tip = table.concat(tipLines, "\n")
	for _, line in ipairs({ "Left click: Toggle bags", "Right click: Search all characters", "Shift + right click: Toggle bank",
		"Shift + left click: Hide this button", "Drag: Move it" }) do
		expect(tip:find(line, 1, true) ~= nil, "The minimap button's tooltip says: " .. line)
	end
	ns.lang = "tr"
	wipe(tipLines)
	mmBtn._OnEnter(mmBtn)
	tip = table.concat(tipLines, "\n")
	expect(tip:find("Shift + sol tik: Bu dügmeyi gizle", 1, true) ~= nil, -- ns.T: the game's font has no ı and ğ
		"The Turkish tooltip says how to hide the button")
	ns.lang = oldLang

	GetCursorPosition = function() return 100, 500 end -- straight above the minimap's center (100, 100)
	mmBtn._OnDragStart(mmBtn); mmBtn._OnUpdate(mmBtn); mmBtn._OnDragStop(mmBtn)
	local _, _, _, x, y = mmBtn:GetPoint()
	expect(math.abs(db.minimapPos - 90) < 0.01 and math.abs(x) < 0.01 and math.abs(y - 104) < 0.01 and mmBtn._OnUpdate == nil,
		"Dragging moves the button, saves its place and stops the OnUpdate")
	mmBtn._OnDragStart(mmBtn)
	mmBtn:Hide()
	expect(mmBtn._OnUpdate == nil, "Hiding the button in the middle of a drag stops the OnUpdate")
	mmBtn:Show()
	db.minimapPos = oldPos
	Minimap._OnSizeChanged(Minimap)
	IsShiftKeyDown, GetCursorPosition = oldShift, oldCursor
end

-- 17. WoW Forever C_Bank purchase info (exact tabCost, Buy Slot button) and buying through Blizzard's own button:
-- C_Bank.PurchaseBankTab is forbidden for addons
local origGetNumBank, origGetBankCost, origPurchaseSlot = GetNumBankSlots, GetBankSlotCost, PurchaseSlot
GetNumBankSlots, GetBankSlotCost, PurchaseSlot = nil, nil, nil
Enum.BankType = { Character = 0, Account = 2 }
local cBankTabs = { { ID = 6 }, { ID = 7 }, { ID = 8 }, { ID = 9 } }
local cBankBuyCalls, cBankForbidden, fromBlizzard = 0, 0, false
local cBankNextCost = GetMoney() + 250000 -- higher than player's gold
local lastPopupShown, lastPopupData = nil, nil
local origPopupShow = StaticPopup_Show
StaticPopup_Show = function(which, _, _, data) lastPopupShown, lastPopupData = which, data end
C_XMLUtil = { GetTemplateInfo = function(name)
	if name == "BankPanelPurchaseButtonScriptTemplate" then return { type = "Button", width = 0, height = 0 } end
end }
C_Bank = {
	CloseBankFrame = function() end,
	FetchPurchasedBankTabData = function() return cBankTabs end,
	HasMaxBankTabs = function() return #cBankTabs >= 9 end,
	FetchNextPurchasableBankTabData = function() return { tabCost = cBankNextCost, canAfford = (GetMoney() >= cBankNextCost) } end,
	PurchaseBankTab = function(bt)
		if not fromBlizzard then
			cBankForbidden = cBankForbidden + 1
		elseif bt == 0 then
			cBankBuyCalls = cBankBuyCalls + 1
			cBankTabs[#cBankTabs + 1] = { ID = 5 + #cBankTabs + 1 }
		end
	end,
}
fire("BANKFRAME_OPENED")
runTimers()
local pNum, pFull, pCost, pLive = ns.Store.getBankSlotPurchaseInfo(ns.Store.current())
expect(pNum == 4 and pFull == false and pCost == cBankNextCost and pLive == true,
	"WoW Forever C_Bank returns exact purchased count (4) and next slot cost")
expect(_G.BagForeverBankFrame._buySlotBtn and _G.BagForeverBankFrame._buySlotBtn:IsShown(),
	"Bank window shows Buy Slot button on WoW Forever via C_Bank even when short on gold")
do
	local win = _G.BagForeverBankFrame
	local function clickAndConfirm(btn, what)
		lastPopupShown, lastPopupData = nil, nil
		expect(btn and btn:IsShown() and btn._OnClick == btn._blizzardOnClick, what .. ": Blizzard's button lies on top, its OnClick untouched")
		btn._OnClick(btn)
		expect(lastPopupShown == "CONFIRM_BUY_BANK_TAB" and lastPopupData.bankType == 0,
			what .. " opens Blizzard's purchase popup for the character bank")
		fromBlizzard = true
		C_Bank.PurchaseBankTab(lastPopupData.bankType)
		fromBlizzard = false
		fire("BANK_TABS_CHANGED", 0)
		runTimers()
	end
	cBankNextCost = 10000
	clickAndConfirm(win._buySlotBtn._buyTabBtn, "Buy Slot")
	expect(cBankBuyCalls == 1 and #cBankTabs == 5, "The bank shows the new tab after BANK_TABS_CHANGED")

	local covered, open = 0, 0
	for _, b in ipairs(win._bagButtons) do
		if b:IsShown() then
			if b._buyTabBtn and b._buyTabBtn:IsShown() then covered = covered + 1 else open = open + 1 end
		end
	end
	expect(covered == #win._bagButtons - open and covered > 0 and open >= 5,
		"Only slots still to be bought are covered (" .. covered .. " covered, " .. open .. " free)")
	local nextBtn
	for _, b in ipairs(win._bagButtons) do
		if not nextBtn and b._buyTabBtn and b._buyTabBtn:IsShown() then nextBtn = b end
	end
	wipe(tipLines)
	nextBtn._buyTabBtn._OnEnter(nextBtn._buyTabBtn)
	expect(#tipLines > 0 and table.concat(tipLines, "\n"):find("#6", 1, true) ~= nil,
		"The covered slot still shows its own tooltip")
	nextBtn._buyTabBtn._OnLeave(nextBtn._buyTabBtn)
	clickAndConfirm(nextBtn._buyTabBtn, "The next bank slot")
	expect(#cBankTabs == 6 and not nextBtn._buyTabBtn:IsShown(), "A bought slot is clickable again as a bag slot")

	-- Without the template the click only says how to buy, it never tries the forbidden call.
	lastPopupShown = nil
	ns.Core.askBuyBankSlot(nil)
	expect(lastPopupShown == nil and chatOut[#chatOut]:find("Shift", 1, true) ~= nil and cBankForbidden == 0,
		"Bag Forever itself never calls C_Bank.PurchaseBankTab")
end
fire("BANKFRAME_CLOSED")
C_XMLUtil = nil
StaticPopup_Show = origPopupShow
GetNumBankSlots, GetBankSlotCost, PurchaseSlot = origGetNumBank, origGetBankCost, origPurchaseSlot

-- 18. 3-Layer Stale / Completed Quest Item Detector & Hardware-Safe Cleanup Window
ITEM_DB[91001] = { "Completed Starter Scroll", "|cffffffff|Hitem:91001|h[Completed Starter Scroll]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 134939, 0, 12, 0, 1 }
ITEM_DB[91002] = { "Abandoned Gnoll Ear", "|cffffffff|Hitem:91002|h[Abandoned Gnoll Ear]|h|r", 1, 1, 0, "Quest", "Quest", 20, "", 134327, 0, 12, 0, 1 }
ITEM_DB[91003] = { "Zhevra Hoof", "|cffffffff|Hitem:91003|h[Zhevra Hoof]|h|r", 1, 1, 0, "Quest", "Quest", 20, "", 134327, 0, 12, 0, 1 }
ITEM_DB[91004] = { "Repeatable Coin", "|cffffffff|Hitem:91004|h[Repeatable Coin]|h|r", 1, 1, 0, "Quest", "Quest", 20, "", 133784, 0, 12, 0, 0 }
ITEM_DB[91005] = { "Unread Forever Scroll", "|cffffffff|Hitem:91005|h[Unread Forever Scroll]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 134939, 0, 12, 0, 1 }
ITEM_DB[91006] = { "Unknown Orphan Token", "|cffffffff|Hitem:91006|h[Unknown Orphan Token]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 134419, 0, 12, 0, 1 }
ITEM_DB[17191] = { "Scepter of Celebras", "|cff0070dd|Hitem:17191|h[Scepter of Celebras]|h|r", 3, 1, 0, "Quest", "Quest", 1, "", 135145, 0, 12, 0, 1 }
ITEM_DB[9173]  = { "Goblin Transponder", "|cffffffff|Hitem:9173|h[Goblin Transponder]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 133873, 0, 12, 0, 1 }
ITEM_DB[91007] = { "Custom Forever Reward Gadget", "|cffffffff|Hitem:91007|h[Custom Forever Reward Gadget]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 133873, 0, 12, 0, 1 }
ITEM_DB[91008] = { "Ancient Teleport Beacon", "|cffffffff|Hitem:91008|h[Ancient Teleport Beacon]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 133873, 0, 12, 0, 1 }

fakeBags[0].items = {
	[1] = { itemID = 91001, stackCount = 1, hyperlink = ITEM_DB[91001][2], iconFileID = 134939, quality = 1 }, -- Layer 1: completed questID 501
	[2] = { itemID = 91002, stackCount = 4, hyperlink = ITEM_DB[91002][2], iconFileID = 134327, quality = 1 }, -- Layer 2: QuestieDB abandoned questID 502
	[3] = { itemID = 91003, stackCount = 2, hyperlink = ITEM_DB[91003][2], iconFileID = 134327, quality = 1 }, -- Layer 3: matches active objective "Zhevra Hooves: 2/4"
	[4] = { itemID = 91004, stackCount = 3, hyperlink = ITEM_DB[91004][2], iconFileID = 133784, quality = 1 }, -- Layer 2: QuestieDB repeatable quest 504 (never stale)
	[5] = { itemID = 91005, stackCount = 1, hyperlink = ITEM_DB[91005][2], iconFileID = 134939, quality = 1 }, -- Layer 2: QuestieDB startQuest 505 not done (unread starter -> "!")
	[6] = { itemID = 91006, stackCount = 1, hyperlink = ITEM_DB[91006][2], iconFileID = 134419, quality = 1 }, -- Layer 3: unmatched orphan
	[7] = { itemID = 17191, stackCount = 1, hyperlink = ITEM_DB[17191][2], iconFileID = 135145, quality = 3 }, -- Permanent whitelist (never stale)
	[8] = { itemID = 9173,  stackCount = 1, hyperlink = ITEM_DB[9173][2],  iconFileID = 133873, quality = 1 }, -- Goblin Transponder (protected by whitelist + questRewards + keyword)
	[9] = { itemID = 91007, stackCount = 1, hyperlink = ITEM_DB[91007][2], iconFileID = 133873, quality = 1 }, -- QuestieDB questRewards-only permanent reward (never stale)
	[10] = { itemID = 91008, stackCount = 1, hyperlink = ITEM_DB[91008][2], iconFileID = 133873, quality = 1 }, -- Unknown item with utility keyword ("Beacon") -> never stale
}
fakeBags[1].items = {}

local origQInfo18 = C_Container.GetContainerItemQuestInfo
C_Container.GetContainerItemQuestInfo = function(b, s)
	local it = fakeBags[b] and fakeBags[b].items[s]
	if not it or b ~= 0 then return { isQuestItem = false } end
	if it.itemID == 91001 then return { isQuestItem = true, questID = 501, isActive = false } end
	return { isQuestItem = true }
end
C_QuestLog = {
	IsQuestFlaggedCompleted = function(qid) return qid == 501 end,
	IsOnQuest = function(qid) return qid == 503 end,
	GetNumQuestLogEntries = function() return 1 end,
	GetInfo = function(idx)
		if idx == 1 then return { title = "The Zhevra", isHeader = false, questID = 503 } end
		return nil
	end,
	GetQuestObjectives = function(qid)
		if qid == 503 then return { { text = "Zhevra Hooves: 2/4" } } end
		return {}
	end,
	GetTitleForQuestID = function(qid)
		if qid == 501 then return "A Finished Task" end
		if qid == 502 then return "Gnoll Menace" end
		if qid == 505 then return "Secret Orders" end
		return nil
	end,
}
_G.GetLibQuestieDB = function(contract, addon)
	if contract ~= 6 or not addon then return nil end
	return {
		Item = {
			Get = function(id, key)
				if id == 91002 and key == "relatedQuests" then return { 502 } end
				if id == 91004 and key == "relatedQuests" then return { 504 } end
				if id == 91005 and key == "startQuest" then return 505 end
				if id == 9173 and key == "questRewards" then return { 2843 } end
				if id == 91007 and key == "questRewards" then return { 600 } end
				return nil
			end,
		},
		Quest = {
			Get = function(qid, key)
				if qid == 502 and key == "name" then return "Gnoll Menace" end
				if qid == 504 and key == "specialFlags" then return 1 end -- repeatable
				if qid == 505 and key == "name" then return "Secret Orders" end
				return nil
			end,
		},
	}
end
ns.QuestClean.resetAdapters()
ns.Store.scanInventoryBags()
ns.UI.showBags()
ns.UI.refreshBags(true)

local staleList = ns.QuestClean.listStaleItems()
expect(#staleList == 3, "Stale quest detector finds exactly 3 stale items (completed + abandoned + unmatched), excluding active, repeatable, starter & permanent")
expect(staleList[1].itemID == 91001 and staleList[1].status == "completed", "Completed quest starter is sorted first with status 'completed'")
expect(staleList[2].itemID == 91002 and staleList[2].status == "abandoned" and staleList[2].questName == "Gnoll Menace", "QuestieDB abandoned quest item reports status 'abandoned' and quest title")
expect(staleList[3].itemID == 91006 and staleList[3].status == "unmatched", "Unknown Quest-class item falls back to 'unmatched'")

local bDone = _G.BagForeverBagFrame._slotsByBag[0][1]
local bActive = _G.BagForeverBagFrame._slotsByBag[0][3]
local bStarter = _G.BagForeverBagFrame._slotsByBag[0][5]
expect(bDone._questStaleBadge:IsShown() and not bDone._questBang:IsShown(), "Completed quest item shows stale cross badge instead of starter bang")
expect(bActive._questMist:IsShown() and not bActive._questStaleBadge:IsShown(), "Objective-matched active quest item ('Zhevra Hoof' -> 'Zhevra Hooves') keeps yellow mist")
expect(bStarter._questBang:IsShown() and not bStarter._questStaleBadge:IsShown(), "QuestieDB-detected unread starter shows bold Blizzard exclamation mark")
expect(_G.BagForeverBagFrame._questCleanBtn and _G.BagForeverBagFrame._questCleanBtn:IsShown(), "Bag window shows contextual Quest (3) button when stale quest items exist")

-- Tooltip shows stale quest warning
local qcTipLines = {}
local qcTip = {
	AddLine = function(_, t) qcTipLines[#qcTipLines + 1] = tostring(t or "") end,
	AddDoubleLine = function(_, l, r) qcTipLines[#qcTipLines + 1] = tostring(l or "") .. " " .. tostring(r or "") end,
	Show = function() end,
}
ns.Tooltip.appendCounts(qcTip, ITEM_DB[91001][2], 91001)
local foundStaleTip = false
for i = 1, #qcTipLines do
	if qcTipLines[i]:find("A Finished Task", 1, true) then foundStaleTip = true end
end
expect(foundStaleTip, "Tooltip displays completed quest name and deletion hint on stale quest item")

-- Open Quest Cleanup window & test Keep + Safe 1-Click Delete + Combat guard
ns.UI.openQuestClean()
expect(_G.BagForeverQuestCleanFrame and _G.BagForeverQuestCleanFrame:IsShown(), "Quest Cleanup window opens cleanly")
ns.QuestClean.keepItem(91006)
expect(#ns.QuestClean.listStaleItems() == 2 and ns.QuestClean.keptCount() == 1, "Marking an item as Keep hides it from stale list")
ns.QuestClean.resetKept()
expect(#ns.QuestClean.listStaleItems() == 3 and ns.QuestClean.keptCount() == 0, "Reset Kept restores previously kept items")

InCombatLockdown = function() return true end
expect(ns.QuestClean.deleteSlot(0, 1, 91001) == false and fakeBags[0].items[1] ~= nil, "QuestClean refuses to delete items during combat")
InCombatLockdown = function() return false end
expect(ns.QuestClean.deleteSlot(0, 5, 91005) == false and fakeBags[0].items[5] ~= nil, "QuestClean refuses to delete unread quest starter")
local qcPopupShown = nil
local origPopup18 = StaticPopup_Show
local qcPopupData = nil
StaticPopup_Show = function(which, _, _, data) qcPopupShown, qcPopupData = which, data end
ns.Core.askDeleteQuestItem(staleList[1])
expect(qcPopupShown == "BAGFOREVER_DELETE_QUEST_ITEM" and fakeBags[0].items[1] ~= nil
	and StaticPopupDialogs["BAGFOREVER_DELETE_QUEST_ITEM"].text:find("A Finished Task", 1, true) ~= nil,
	"Clicking Delete on a quest item opens confirmation popup without deleting yet")
StaticPopupDialogs["BAGFOREVER_DELETE_QUEST_ITEM"].OnAccept(nil, qcPopupData)
expect(fakeBags[0].items[1] == nil, "Accepting quest item confirmation popup deletes verified stale quest item safely")
StaticPopup_Show = origPopup18
C_Container.GetContainerItemQuestInfo = origQInfo18
_G.GetLibQuestieDB = nil
ns.QuestClean.resetAdapters()

-- 15. Sort fills partial stacks completely, also while the server still holds slots locked after a move
do
	local function mk(id, n, q) return { itemID = id, stackCount = n, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = q or ITEM_DB[id][3] } end
	local function counts(id, bags)
		local t = {}
		for _, b in ipairs(bags) do
			for s = 1, fakeBags[b].size do
				local it = fakeBags[b].items[s]
				if it and it.itemID == id then t[#t + 1] = it.stackCount end
			end
		end
		table.sort(t, function(a, b) return a > b end)
		return table.concat(t, "+")
	end
	-- Like the game: both slots stay locked for two steps after a move.
	local plainPickup, moves = C_Container.PickupContainerItem, 0
	local lockedUntil, step = {}, 0
	local plainInfo = C_Container.GetContainerItemInfo
	C_Container.GetContainerItemInfo = function(b, s)
		local it = plainInfo(b, s)
		if it then it.isLocked = (lockedUntil[b .. ":" .. s] or 0) > step end
		return it
	end
	C_Container.PickupContainerItem = function(b, s)
		local from = cursorItem
		plainPickup(b, s)
		if from then
			moves = moves + 1
			lockedUntil[from.bag .. ":" .. from.slot], lockedUntil[b .. ":" .. s] = step + 3, step + 3
		end
	end
	local function sortAndWait(isBank)
		moves = 0
		ns.Sort.run(isBank)
		for _ = 1, 60 do step = step + 1 runTimers(1) end
	end

	for b, bd in pairs(fakeBags) do if b >= 2 and b <= 5 then bd.items = {} end end
	fakeBags[0].items = { [1] = mk(4306, 7), [4] = mk(4306, 16), [9] = mk(4306, 7) }
	fakeBags[1].items = {}
	sortAndWait(false)
	expect(counts(4306, { 0, 1 }) == "20+10", "One Sort turns 7+16+7 into 20+10 although moved slots stay locked")
	fakeBags[0].items = { [10] = mk(6948, 1), [11] = mk(2592, 10) }
	fakeBags[1].items = { [2] = mk(2592, 10), [3] = mk(118, 3), [5] = mk(118, 1) }
	sortAndWait(false)
	expect(counts(2592, { 0, 1 }) == "20" and counts(118, { 0, 1 }) == "4", "Two stacks of 10 in different bags become one of 20")
	expect(fakeBags[0].items[10].itemID == 6948 and not ns.Sort.isSorting(), "Merging leaves other items alone and finishes")
	sortAndWait(false)
	expect(moves == 0, "A second Sort has nothing left to merge")

	-- 25 different pairs of one item: no 20-move cut-off
	fakeBags[0].items = {}
	for s = 1, 20 do fakeBags[0].items[s] = mk(4306, 1) end
	fakeBags[1].items = {}
	for s = 1, 12 do fakeBags[1].items[s] = mk(4306, 1) end
	for _ = 1, 4 do sortAndWait(false) end
	expect(counts(4306, { 0, 1 }) == "20+12", "Many tiny stacks merge down to 20+12")

	-- A partial stack in a profession bag takes the one from a normal bag
	fakeBags[1].family = 0x0020
	fakeBags[0].items = { [1] = mk(4306, 15) }
	fakeBags[1].items = { [1] = mk(4306, 4) }
	sortAndWait(false)
	expect(fakeBags[0].items[1] == nil and fakeBags[1].items[1].stackCount == 19, "The stack in the profession bag is filled first")
	fakeBags[1].family = nil

	-- Reserved slot: filled up by Sort, never emptied
	fakeBags[0].items = { [1] = mk(4306, 15), [6] = mk(4306, 4) }
	fakeBags[1].items = {}
	ns.Reserve.toggleSlot(0, 6)
	sortAndWait(false)
	expect(fakeBags[0].items[6] and fakeBags[0].items[6].stackCount == 19 and not fakeBags[0].items[1], "Sort fills the stack in a reserved slot")
	fakeBags[0].items[6] = mk(4306, 4)
	fakeBags[0].items[7] = mk(4306, 12)
	ns.Reserve.toggleSlot(0, 7)
	sortAndWait(false)
	expect(moves == 0 and fakeBags[0].items[7].stackCount == 12, "Sort never takes items out of a reserved slot")
	ns.Reserve.toggleSlot(0, 6)
	ns.Reserve.toggleSlot(0, 7)
	expect(ns.Reserve.count() == 0, "Toggling again frees the slots")
	C_Container.PickupContainerItem, C_Container.GetContainerItemInfo = plainPickup, plainInfo
	for _, b in pairs(fakeBags) do for _, it in pairs(b.items) do it.isLocked = nil end end
end

-- 16. Reserved slots: no selling, disenchanting or banking from the bag window while the switch is on
do
	local function mk(id, n) return { itemID = id, stackCount = n, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = ITEM_DB[id][3] } end
	local errors, used, targeting, currentSpell, alt = {}, {}, false, nil, false
	UIErrorsFrame = { AddMessage = function(_, m) errors[#errors + 1] = m end }
	C_Container.UseContainerItem = function(b, s) used[#used + 1] = b .. ":" .. s end
	SpellIsTargeting = function() return targeting end
	C_Spell = { IsCurrentSpell = function(id) return currentSpell ~= nil and id == currentSpell end, GetSpellName = function() return "Disenchant" end }
	IsAltKeyDown = function() return alt end
	MerchantSellAllJunkButton = frameStub("MerchantSellAllJunkButton", UIParent)

	fakeBags[0].items = { [1] = mk(99903, 1), [2] = mk(99903, 1), [3] = mk(2934, 1), [4] = mk(3670, 1) }
	fakeBags[1].items = {}
	ns.Core.db().autoSellJunk = false
	ns.UI.showBags()
	ns.UI.refreshBags(true)
	local win = _G.BagForeverBagFrame
	local slots = win._slotsByBag[0]
	local function frame() ns.Reserve._watcher._OnUpdate(ns.Reserve._watcher, 0.02) end
	local function covered(s) local c = slots[s]._reserveCover return c ~= nil and c:IsShown() end

	-- Alt + click reserves a slot, again frees it
	expect(win._reserveBtn and win._reserveBtn:IsShown(), "Bag window has the reserved slots switch")
	expect(_G.BagForeverBankFrame._reserveBtn == nil, "Bank window has no reserved slots switch")
	slots[1].IsMouseOver = function() return true end
	slots[1]._OnEnter(slots[1])
	frame()
	alt = true
	frame()
	local mark
	for _, f in ipairs(frames) do if rawget(f, "_target") == slots[1] and f ~= _G.BagForeverDummySlot then mark = f end end
	expect(mark and mark:IsShown(), "Holding Alt over a slot shows the reserve cover")
	mark.IsMouseOver = function() return true end
	mark._OnClick(mark, "LeftButton")
	expect(ns.Reserve.isReserved(0, 1) and slots[1]._reserveBadge and slots[1]._reserveBadge:IsShown(), "Alt + click reserves the slot and shows its padlock")
	alt = false
	frame()
	expect(not mark:IsShown() and not covered(1), "Letting go of Alt uncovers the slot; a reserved slot works normally away from merchants")

	-- Selling
	fire("MERCHANT_SHOW")
	frame()
	expect(covered(1) and not covered(2), "At a merchant only the reserved slot is covered")
	slots[1]._reserveCover._OnClick(slots[1]._reserveCover, "RightButton")
	expect(#errors == 1 and errors[1]:find("Verdant Blade", 1, true) and errors[1]:find("satilamaz", 1, true) and #used == 0, "Right-click on it warns and sells nothing")
	slots[1]._reserveCover._OnDragStart(slots[1]._reserveCover)
	expect(#errors == 2 and not CursorHasItem(), "Dragging it to the merchant is refused too")
	InRepairMode = function() return true end
	slots[1]._reserveCover._OnClick(slots[1]._reserveCover, "LeftButton")
	expect(#errors == 2 and CursorHasItem(), "The merchant's repair cursor still reaches the reserved item")
	InRepairMode = function() return false end
	ClearCursor()
	local art = {}
	win._reserveBtn._tex.SetTexture = function(_, t) art.button = t:match("[^\\]+$") end
	slots[1]._reserveBadge.SetTexture = function(_, t) art.badge = t:match("[^\\]+$") end
	win._reserveBtn._OnClick(win._reserveBtn, "LeftButton")
	expect(ns.Core.db().reserveEnabled == false and not covered(1) and slots[1]._reserveBadge:IsShown(), "The switch turns protection off and keeps the slot marked")
	expect(art.button == "ReserveOff" and art.badge == "LockOpen", "Off: the button and the marked slots show an open padlock")
	win._reserveBtn._OnClick(win._reserveBtn, "LeftButton")
	expect(ns.Core.db().reserveEnabled == true and covered(1), "The switch turns protection on again")
	expect(art.button == "Reserve" and art.badge == "Lock", "On: both show a closed padlock")
	win._reserveBtn._OnEnter(win._reserveBtn)
	expect(slots[1]._focusTex:IsShown() and not slots[2]._focusTex:IsShown(), "Pointing at the padlock button lights up the reserved slots only")
	win._reserveBtn._OnLeave(win._reserveBtn)
	expect(not slots[1]._focusTex:IsShown(), "Their light goes out when the mouse leaves the button")
	ns.Core.db().reserveSell = false
	ns.Reserve.refresh()
	expect(not covered(1), "Selling can be allowed in Settings on its own")
	ns.Core.db().reserveSell = true
	ns.Reserve.refresh()

	-- Junk: auto-sell, Del Junk and Blizzard's "sell all junk" button
	local junkCover
	local function findJunkCover()
		for _, f in ipairs(frames) do if rawget(f, "_parent") == MerchantSellAllJunkButton then junkCover = f end end
		return junkCover ~= nil and junkCover:IsShown()
	end
	expect(not findJunkCover(), "Blizzard's sell-all-junk button stays free without reserved junk")
	ns.Reserve.toggleSlot(0, 3)
	expect(findJunkCover(), "It is covered while a reserved slot holds junk")
	ns.Sort.sellAllJunk()
	expect(#used == 1 and used[1] == "0:4", "Auto-sell skips the reserved gray item")
	expect(#ns.Sort.listCheapJunk() == 0, "Del Junk skips the reserved gray item")
	ns.Reserve.toggleSlot(0, 3)
	expect(not findJunkCover() and #ns.Sort.listCheapJunk() == 1, "Freeing the slot lifts both")
	fire("MERCHANT_CLOSED")
	ns.UI.showBags()
	frame()
	expect(not covered(1), "Leaving the merchant uncovers the slot")

	-- Disenchanting
	targeting, currentSpell = true, 7418
	frame()
	expect(not covered(1), "Another enchant can still target the reserved item")
	currentSpell = 13262
	frame()
	expect(covered(1) and not covered(2), "The Disenchant cursor covers only the reserved slot")
	errors = {}
	slots[1]._reserveCover._OnClick(slots[1]._reserveCover, "LeftButton")
	expect(#errors == 1 and errors[1]:find("disenchant edilemez", 1, true), "Disenchanting a reserved item warns instead")
	targeting, currentSpell = false, nil
	frame()
	expect(not covered(1), "Cancelling the spell uncovers the slot")

	-- Bank and auction house
	fire("BANKFRAME_OPENED")
	ns.UI.showBags()
	frame()
	errors = {}
	expect(covered(1), "At the bank the reserved slot is covered")
	slots[1]._reserveCover._OnClick(slots[1]._reserveCover, "RightButton")
	expect(#errors == 1 and errors[1]:find("bankaya konamaz", 1, true), "Putting a reserved item in the bank warns instead")
	fire("BANKFRAME_CLOSED")
	ns.UI.showBags()
	fire("AUCTION_HOUSE_SHOW")
	frame()
	expect(covered(1), "The auction house counts as selling")
	fire("AUCTION_HOUSE_CLOSED")
	frame()
	expect(not covered(1), "Closing the auction house uncovers the slot")

	ns.Core.db().columns = 6
	ns.UI.refreshBags(true)
	local narrow = win._reserveBtn._w
	ns.Core.db().columns = 10
	ns.UI.refreshBags(true)
	expect(narrow == 19 and win._reserveBtn._w == 22, "Toolbar buttons shrink in a 6-column window and grow back")

	-- Sorting keeps the reserved slot first; Blizzard's own sort is refused
	ns.Reserve.toggleSlot(0, 1)
	fakeBags[0].items = { [1] = mk(2934, 1), [2] = mk(99903, 1), [5] = mk(6948, 1) }
	ns.Reserve.toggleSlot(0, 1)
	ns.Sort.run(false)
	runTimers(5)
	expect(slots[1]._pt[4] == 0 and slots[1]._pt[5] == 0, "Sort keeps the reserved slot at the front")
	local before = nativeSortCalled
	ns.Sort.run(false, true)
	expect(nativeSortCalled == before, "Blizzard's sort is not used while reserved slots hold items")

	InCombatLockdown = function() return true end
	fire("MERCHANT_SHOW")
	alt = true
	frame()
	ns.Reserve.toggleSlot(0, 1)
	ns.Reserve.toggleSlot(0, 1)
	alt = false
	frame()
	fire("MERCHANT_CLOSED")
	expectNoCombatViolations("Reserved slot covers cause no protected calls in combat")
	InCombatLockdown = function() return false end
	fire("PLAYER_REGEN_ENABLED")
	SlashCmdList["BAGFOREVER"]("rezerv kapat")
	expect(ns.Core.db().reserveEnabled == false, "/bagf rezerv kapat turns protection off")
	SlashCmdList["BAGFOREVER"]("reserve on")
	ns.Reserve.toggleSlot(0, 1)
	expect(ns.Reserve.count() == 0 and ns.Reserve.tooltip():find("0 slot", 1, true), "Tooltip counts the reserved slots")
	ns.Reserve.onToggleClick()
	expect(ns.Core.db().reserveEnabled == true and chatOut[#chatOut]:find("Alt", 1, true), "With nothing reserved the switch explains Alt + click")
end

-- 17. A two-hander worn from a reserved slot: the off-hand it takes off is protected where it lands
for _, withGuid in ipairs({ true, false }) do
	local oldLink, oldItem, oldLoc, oldClock = GetInventoryItemLink, C_Item, ItemLocation, clock
	local how = withGuid and " (by GUID)" or " (by item ID)"
	local nextGuid = 0
	local function mk(id, name)
		nextGuid = nextGuid + 1
		return { itemID = id, stackCount = 1, hyperlink = "|cff0070dd|Hitem:" .. id .. "::::::::60:::::::|h[" .. name .. "]|h|r",
			iconFileID = 1, quality = 3, guid = "Item-1-0-" .. nextGuid }
	end
	local pole, sword, orb, staff, potion = mk(6256, "Fishing Pole"), mk(871, "Flurry Axe"), mk(1172, "Grayson's Torch"), mk(873, "Staff"), mk(118, "Potion")
	local gear = { [16] = sword, [17] = orb }
	GetInventoryItemLink = function(_, inv) return gear[inv] and gear[inv].hyperlink end
	if withGuid then
		ItemLocation = {
			CreateFromBagAndSlot = function(_, b, sl) return { item = fakeBags[b] and fakeBags[b].items[sl] } end,
			CreateFromEquipmentSlot = function(_, inv) return { item = gear[inv] } end,
		}
		C_Item = { GetItemGUID = function(loc) return loc.item.guid end, GetItemInfo = oldItem.GetItemInfo }
	end
	local bag = fakeBags[0].items
	local function settle()
		fire("BAG_UPDATE", 0)
		fire("BAG_UPDATE_DELAYED")
		runTimers(5)
	end
	local function isRes(sl) return ns.Reserve.isReserved(0, sl) end
	-- The server's swap: the bag item is worn, the main hand takes its place, the off-hand goes to a free slot.
	local function wearTwoHander(sl, offTo)
		bag[sl], gear[16] = gear[16], bag[sl]
		fire("PLAYER_EQUIPMENT_CHANGED", 16)
		bag[offTo], gear[17] = gear[17], nil
		fire("PLAYER_EQUIPMENT_CHANGED", 17)
		settle()
	end

	fakeBags[0].items = { [1] = pole, [2] = staff }
	fakeBags[1].items = {}
	bag = fakeBags[0].items
	settle()
	ns.Reserve.toggleSlot(0, 1)
	settle()
	ns.UI.showBags()
	local slots = _G.BagForeverBagFrame._slotsByBag[0]

	wearTwoHander(1, 5)
	expect(isRes(1) and isRes(5) and not isRes(2) and ns.Reserve.count() == 2, "The off-hand a fishing pole takes off is reserved where it lands" .. how)
	expect(slots[5]._reserveBadge and slots[5]._reserveBadge:IsShown(), "Its slot shows the padlock" .. how)
	fire("MERCHANT_SHOW")
	ns.Reserve.update(false)
	expect(slots[5]._reserveCover and slots[5]._reserveCover:IsShown(), "It can't be sold" .. how)
	fire("MERCHANT_CLOSED")

	bag[8], bag[5] = bag[5], nil
	settle()
	expect(isRes(8) and not isRes(5), "The padlock follows the off-hand to another slot" .. how)

	-- Back to sword and off-hand
	bag[1], gear[16] = gear[16], bag[1]
	fire("PLAYER_EQUIPMENT_CHANGED", 16)
	settle()
	expect(gear[16] == sword and isRes(1) and isRes(8), "The off-hand stays protected until it is worn again" .. how)
	gear[17], bag[8] = bag[8], nil
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()
	expect(isRes(1) and not isRes(8) and ns.Reserve.count() == 1, "Wearing it again frees that slot and keeps the marked one" .. how)

	-- The off-hand's event comes in a later batch
	bag[1], gear[16] = gear[16], bag[1]
	fire("PLAYER_EQUIPMENT_CHANGED", 16)
	settle()
	clock = clock + 1
	bag[6], gear[17] = gear[17], nil
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()
	expect(isRes(6), "An off-hand that comes off a moment later counts too" .. how)

	-- Loot that takes the freed slot is not protected
	bag[1], gear[16] = gear[16], bag[1]
	gear[17], bag[6] = bag[6], potion
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()
	expect(not isRes(6), "A new item in the freed slot is not protected" .. how)
	bag[6] = nil

	-- Alt + click frees the slot for good
	wearTwoHander(1, 7)
	expect(isRes(7), "The next swap protects it again" .. how)
	ns.Reserve.toggleSlot(0, 7)
	settle()
	expect(not isRes(7) and isRes(1), "Alt + click takes the padlock off" .. how)
	bag[1], gear[16] = gear[16], bag[1]
	gear[17], bag[7] = bag[7], nil
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()

	-- A two-hander from a plain slot, and an off-hand taken off by hand, reserve nothing
	wearTwoHander(2, 9)
	expect(not isRes(9) and not isRes(2) and ns.Reserve.count() == 1, "A two-hander from a plain slot reserves nothing" .. how)
	bag[2], gear[16] = gear[16], bag[2]
	gear[17], bag[9] = bag[9], nil
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()
	clock = clock + 60
	bag[4], gear[17] = gear[17], nil
	fire("PLAYER_EQUIPMENT_CHANGED", 17)
	settle()
	expect(not isRes(4), "An off-hand taken off by hand reserves nothing" .. how)

	ns.Reserve.toggleSlot(0, 1)
	expect(ns.Reserve.count() == 0, "Nothing stays reserved" .. how)
	fakeBags[0].items = {}
	GetInventoryItemLink, C_Item, ItemLocation, clock = oldLink, oldItem, oldLoc, oldClock
end

-- 17b. The game's own bag sort (any addon or button can start it) or the player moves the items; the padlocks go with them
do
	local oldItem, oldLoc, oldClock, oldGear = C_Item, ItemLocation, clock, GetInventoryItemLink
	local nextGuid = 0
	local function mk(id, n)
		nextGuid = nextGuid + 1
		return { itemID = id, stackCount = n or 1, hyperlink = "|cffffffff|Hitem:" .. id .. "::::::::60:::::::|h[Item " .. id .. "]|h|r",
			iconFileID = 1, quality = 1, guid = "Item-1-1-" .. nextGuid }
	end
	local gear = {}
	GetInventoryItemLink = function(_, inv) return gear[inv] and gear[inv].hyperlink end
	ItemLocation = {
		CreateFromBagAndSlot = function(_, b, sl) return { item = fakeBags[b] and fakeBags[b].items[sl] } end,
		CreateFromEquipmentSlot = function(_, inv) return { item = gear[inv] } end,
	}
	C_Item = { GetItemGUID = function(loc) return loc.item and loc.item.guid end, GetItemInfo = oldItem.GetItemInfo }
	local function settle()
		fire("BAG_UPDATE", 0)
		fire("BAG_UPDATE_DELAYED")
		runTimers(5)
	end
	local function marked()
		local list = {}
		for b = 0, 1 do for sl = 1, 16 do if ns.Reserve.isReserved(b, sl) then list[#list + 1] = b .. ":" .. sl end end end
		return table.concat(list, " ")
	end
	local function drag(b, sl, toBag, toSlot)
		C_Container.PickupContainerItem(b, sl)
		C_Container.PickupContainerItem(toBag, toSlot)
		settle()
	end
	-- The server's answer to a sort: new places, some seconds of them if it takes longer
	local function gameSort(layout)
		C_Container.SortBags()
		clock = clock + 0.3
		fakeBags[0].items = layout
		fire("BAG_UPDATE", 0)
		fire("BAG_UPDATE_DELAYED")
		runTimers(1)
	end

	local stone, rod, carrot, dew, potion, potion2 = mk(6948), mk(16207), mk(11122), mk(8766, 20), mk(118, 3), mk(118, 2)
	fakeBags[0].items = { [2] = dew, [3] = stone, [5] = rod, [7] = carrot, [9] = potion2, [10] = potion }
	fakeBags[1].items = {}
	settle()
	for _, sl in ipairs({ 3, 5, 10, 12 }) do ns.Reserve.toggleSlot(0, sl) end
	settle()
	expect(marked() == "0:3 0:5 0:10 0:12", "Four slots are reserved, the last one empty")

	gameSort({ [1] = stone, [2] = carrot, [3] = rod, [4] = potion2, [12] = dew })
	expect(ns.Reserve.isReserved(0, 1) and ns.Reserve.isReserved(0, 3), "After the game's sort the padlocks are on the same items")
	expect(not ns.Reserve.isReserved(0, 2) and not ns.Reserve.isReserved(0, 5) and not ns.Reserve.isReserved(0, 12), "Not on what landed in their old slots, nor in an empty reserved slot")
	potion2.stackCount = 5
	clock = clock + 10
	runTimers(5)
	settle()
	expect(marked() == "0:1 0:3 0:4", "A reserved part stack that was put into another one keeps its padlock there")
	local logged = false
	for _, line in ipairs(BagForeverDB.log) do if line:find("Game bag sort, called from", 1, true) then logged = true end end
	expect(logged, "The log says who started the game's sort")

	-- An item put in an empty reserved slot by hand while a sort is still running keeps the padlock
	ns.Reserve.toggleSlot(0, 11)
	fakeBags[0].items[13] = mk(2592, 7)
	C_Container.SortBags()
	drag(0, 13, 0, 11)
	expect(marked() == "0:1 0:3 0:4 0:11", "An empty reserved slot the player fills by hand stays reserved, also during a sort")
	clock = clock + 10
	runTimers(5)
	ns.Reserve.toggleSlot(0, 11)
	fakeBags[0].items[11] = nil
	settle()

	-- By hand the padlock goes with the item too, and the slot it left is free
	local realm, charKey, ch = ns.Store.current()
	ns.UI.showBags()
	local slots = _G.BagForeverBagFrame._slotsByBag[0]
	C_Container.PickupContainerItem(0, 1)
	settle()
	expect(marked() == "0:1 0:3 0:4", "An item that is only on the cursor keeps its padlock")
	ClearCursor()
	drag(0, 1, 0, 8)
	expect(marked() == "0:3 0:4 0:8", "An item dragged to another slot takes its padlock along")
	expect(slots[8]._reserveBadge:IsShown() and not slots[1]._reserveBadge:IsShown(), "The window shows the padlock on the item's new slot only")
	drag(0, 2, 0, 1)
	expect(marked() == "0:3 0:4 0:8", "What is put in the slot it left is not protected")
	drag(0, 8, 0, 1)
	expect(marked() == "0:1 0:3 0:4" and ch.reserved[1].guid == stone.guid, "Dragged onto another item, the two trade places and the padlock stays with its own")
	drag(0, 8, 0, 3)
	expect(marked() == "0:1 0:4 0:8" and ch.reserved[8].guid == rod.guid, "Another item dragged onto a reserved one does not take its padlock")
	drag(0, 8, 0, 3)
	drag(0, 1, 0, 3)
	expect(marked() == "0:1 0:3 0:4" and ch.reserved[1].guid == rod.guid and ch.reserved[3].guid == stone.guid, "Two reserved items that trade places both keep their padlocks")
	drag(0, 1, 0, 3)
	drag(0, 1, 1, 5)
	expect(marked() == "0:3 0:4 1:5", "The padlock goes along into another bag")
	drag(1, 5, 0, 1)
	ns.Reserve.toggleSlot(0, 11)
	drag(0, 1, 0, 11)
	expect(marked() == "0:1 0:3 0:4 0:11" and ch.reserved[1] == true and ch.reserved[11].guid == stone.guid, "Dragged into an empty reserved slot, both slots stay reserved")
	drag(0, 11, 0, 1)
	ns.Reserve.toggleSlot(0, 11)
	expect(marked() == "0:1 0:3 0:4", "And back")

	-- Put into another stack of the same item; that stack is protected then
	local oldPotion = ITEM_DB[118]
	ITEM_DB[118] = { "Potion", potion2.hyperlink, 1, 1, 0, "Consumable", "Potion", 20, "", 1, 0, 0, 0, 0 }
	fakeBags[0].items[7] = mk(118, 2)
	settle()
	drag(0, 4, 0, 7)
	expect(fakeBags[0].items[4] == nil and marked() == "0:1 0:3 0:7", "A reserved stack put into another stack protects that one")
	potion2 = fakeBags[0].items[7]
	expect(ch.reserved[7].guid == potion2.guid, "And its padlock remembers that stack")
	-- A client without item GUIDs: the slot it was dropped on tells it from another stack of the same item
	local withGuid = C_Item
	C_Item = oldItem
	fakeBags[0].items[2] = mk(118, 20)
	settle()
	drag(0, 7, 0, 14)
	expect(marked() == "0:1 0:3 0:14", "Without GUIDs the padlock goes where the player dropped the item")
	drag(0, 14, 0, 4)
	fakeBags[0].items[2] = nil
	C_Item = withGuid
	settle()
	expect(marked() == "0:1 0:3 0:4", "And back again")

	-- Out of the bags: the slot stays reserved, and nothing in the bank gets a padlock
	local bankBag = ns.getBankBags()[1]
	local oldBank = fakeBags[bankBag]
	fakeBags[bankBag] = { slots = 28, items = { [3] = mk(118, 2) } }
	drag(0, 4, bankBag, 3)
	expect(marked() == "0:1 0:3 0:4" and ns.Reserve.count() == 3 and ch.reserved[4] == true, "An item moved to the bank leaves its slot reserved, and no bank slot is marked")
	drag(bankBag, 3, 0, 4)
	expect(marked() == "0:1 0:3 0:4" and ns.Reserve.count() == 3 and ch.reserved[4].id == 118, "Put back into that slot it is protected again")
	potion2 = fakeBags[0].items[4]
	fakeBags[bankBag] = oldBank
	ITEM_DB[118] = oldPotion
	clock = clock + 10

	-- Worn from a reserved slot: the padlock stays for the gear that comes off, and the next sort moves it with that
	local trinket = mk(11819)
	gear[13], fakeBags[0].items[1] = fakeBags[0].items[1], trinket
	fire("PLAYER_EQUIPMENT_CHANGED", 13)
	settle()
	expect(marked() == "0:1 0:3 0:4", "Gear worn from a reserved slot leaves the padlock for the gear that came off")
	gameSort({ [1] = carrot, [6] = trinket, [3] = rod, [4] = potion2 })
	clock = clock + 10
	runTimers(5)
	expect(marked() == "0:3 0:4 0:6", "And a sort takes the padlock along with that gear")

	-- Sorted while the addon was off: found at the next login, by what each slot held
	expect(type(ch.reserved[6]) == "table" and ch.reserved[6].guid == trinket.guid, "A reserved slot remembers its item")
	fakeBags[0].items = { [2] = trinket, [3] = rod, [4] = potion2, [6] = carrot }
	ns.Reserve.init(ns.Core.db())
	runTimers(5)
	expect(marked() == "0:2 0:3 0:4", "Items sorted while the addon was off take their padlocks along")

	-- 0.5.3 saved only the slot; the item in it now is the one it means
	ch.reserved = { [3] = true, [14] = true }
	settle()
	expect(marked() == "0:3 0:14" and ch.reserved[3].id == 16207 and ch.reserved[14] == true, "Reserved slots saved by 0.5.3 are kept")
	fakeBags[0].items[3] = nil
	settle()
	expect(marked() == "0:3 0:14" and ch.reserved[3] == true, "An item that is used up leaves its slot reserved")

	ch.reserved = nil
	fakeBags[0].items = {}
	settle()
	C_Item, ItemLocation, clock, GetInventoryItemLink = oldItem, oldLoc, oldClock, oldGear
end

-- 20. Quest items that may still be needed are never offered for deletion
do
	local function mk(id, n) return { itemID = id, stackCount = n or 1, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = ITEM_DB[id][3] } end
	local oldLog, oldInfo, oldUses, oldText = C_QuestLog, C_Container.GetContainerItemQuestInfo, GetItemSpell, GetQuestLogQuestText
	C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = false } end
	ITEM_DB[91010] = { "Letter to Tyrion", "|cffffffff|Hitem:91010|h[Letter to Tyrion]|h|r", 1, 1, 0, "Quest", "Quest", 1, "", 134939, 0, 12, 0, 1 }
	local log, objectives, numQuests
	local known = {} -- Questie: quest ID -> name
	local questieItems = { [91002] = { 502 } }
	local questieStarts = {}
	local function lib() return {
		Item = { Get = function(id, key) return key == "relatedQuests" and questieItems[id] or key == "startQuest" and questieStarts[id] or nil end },
		Quest = { Get = function(id, key) return key == "name" and known[id] or nil end },
	} end
	local function status(sl, id)
		ns.QuestClean.resetAdapters()
		local realm, charKey = ns.Store.current()
		local info = ns.Store.getSlotInfo(realm, charKey, false, 0, sl)
		local listed = false
		for _, it in ipairs(ns.QuestClean.listStaleItems()) do if it.slot == sl and it.bag == 0 then listed = true end end
		if info.itemID ~= id or listed ~= (info.questStale == true) then error("FAILED: the list and the badge disagree on " .. info.name, 2) end
		return info.questStatus, info.questStale
	end
	local done = {}
	C_QuestLog = {
		IsQuestFlaggedCompleted = function(qid) return done[qid] == true end,
		IsOnQuest = function(qid) for _, e in ipairs(log) do if e.questID == qid then return true end end return false end,
		GetNumQuestLogEntries = function() return #log, numQuests end,
		GetInfo = function(i) return log[i] end,
		GetQuestObjectives = function(qid) return objectives[qid] end,
	}
	fakeBags[0].items = { [1] = mk(91010), [2] = mk(91002, 4), [3] = mk(91003, 2) }

	-- A quest that only wants the letter delivered has no objective lines
	log = { { title = "Elwynn", isHeader = true, questID = 0 }, { title = "Report to Stormwind", isHeader = false, questID = 701 },
		{ title = "The Zhevra", isHeader = false, questID = 503 } }
	objectives, numQuests = { [701] = {}, [503] = { { text = "Zhevra Hooves: 2/4" } } }, 2
	local st, stale = status(1, 91010)
	expect(st == "unsure" and stale == false, "The letter of an active delivery quest is not called stale")
	expect(ns.QuestClean.deleteSlot(0, 1, 91010) == false and fakeBags[0].items[1] ~= nil, "And the addon refuses to delete it")
	objectives[701] = nil
	expect(status(1, 91010) == "unsure", "Also when the game returns no objectives at all")
	objectives[701] = { { text = " : 0/1" } }
	expect(status(1, 91010) == "unsure", "Also while the objective line has no item name yet")
	objectives[701] = { { text = "Wolves slain: 3/8" } }
	expect(status(1, 91010) == "unmatched", "With every quest readable, an item no quest names is listed to check")
	local texts = { [2] = { "Take this Letter to Tyrion, and thin out the wolves.", "Kill 8 wolves." }, [3] = { "The zhevra are many.", "Bring 4 hooves." } }
	GetQuestLogQuestText = function(i) return texts[i][1], texts[i][2] end
	expect(status(1, 91010) == "unsure", "An item the quest text names is kept too")
	texts[2][1] = "Thin out the wolves."
	expect(status(1, 91010) == "unmatched", "When every text can be read and none names it, the item is listed")
	GetQuestLogQuestText = function() return texts[3][1], texts[3][2] end
	expect(status(1, 91010) == "unsure", "If the game gives the selected quest's text for every quest, nothing is called stale")
	expect(ns.QuestClean.deleteSlot(0, 1, 91010) == false and fakeBags[0].items[1] ~= nil, "And nothing is deleted")
	GetQuestLogQuestText = function(i) if i == 2 then return "", "" end return texts[i][1], texts[i][2] end
	expect(status(1, 91010) == "unsure", "Nor while a quest's text is empty")
	GetQuestLogQuestText = function() error("not ready") end
	expect(status(1, 91010) == "unsure", "Nor when the texts cannot be read")
	GetQuestLogQuestText = nil
	expect(status(1, 91010) == "unsure", "Nor when the game has no such function")
	GetQuestLogQuestText = oldText

	-- An item whose name the client has not loaded yet
	local letter, record, query = fakeBags[0].items[1], ns.Core.db().items[91010], C_Item.GetItemInfo
	ns.Core.db().items[91010] = nil
	C_Item.GetItemInfo = function(arg) if tostring(arg):find("91010", 1, true) then return nil end return query(arg) end
	C_Container.GetContainerItemQuestInfo = function(_, sl) return { isQuestItem = sl == 1 } end
	fakeBags[0].items[1] = { itemID = 91010, stackCount = 1, iconFileID = 134939, quality = 1 }
	expect(status(1, 91010) == "unsure", "An item without a name yet is not called stale")
	C_Item.GetItemInfo, fakeBags[0].items[1], ns.Core.db().items[91010] = query, letter, record
	C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = false } end

	-- An item that began a quest you have finished, while another quest may want it
	C_Container.GetContainerItemQuestInfo = function(_, sl) return { isQuestItem = true, questID = sl == 3 and 900 or nil, isActive = false } end
	done[900] = true
	expect(status(3, 91003) == "active", "The item of a finished quest that an active quest asks for is not stale")
	objectives[503] = { { text = "Wolves slain: 3/8" } }
	expect(status(3, 91003) == "completed", "It is once no quest asks for it")
	objectives[701] = {}
	expect(status(3, 91003) == "unsure", "Nor is it while a delivery quest is in the log")
	objectives[701], objectives[503], done[900] = { { text = "Wolves slain: 3/8" } }, { { text = "Zhevra Hooves: 2/4" } }, nil
	C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = false } end

	-- Quests under a collapsed header are not in the list
	numQuests = 3
	expect(status(1, 91010) == "unsure", "With a quest missing from the list, nothing is called stale")
	numQuests, log[1].isCollapsed = nil, true
	expect(status(1, 91010) == "unsure", "Nor with a collapsed header when the game gives no quest count")
	log[1].isCollapsed = nil
	C_QuestLog.GetNumQuestLogEntries = function() error("not ready") end
	expect(status(1, 91010) == "unsure", "Nor when the quest log cannot be read")

	-- Classic Era's older functions
	C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetInfo = nil, nil
	GetNumQuestLogEntries = function() return #log, numQuests end
	GetQuestLogTitle = function(i) local e = log[i] return e.title, 10, nil, e.isHeader, e.isCollapsed, nil, 1, e.questID end
	numQuests = 2
	expect(status(1, 91010) == "unmatched", "Classic Era: a fully readable log still finds leftovers")
	numQuests = 5
	expect(status(1, 91010) == "unsure", "Classic Era: quests under a collapsed header count as doubt")
	objectives[701], numQuests = {}, 2
	expect(status(1, 91010) == "unsure", "Classic Era: so does a delivery quest")
	GetNumQuestLogEntries, GetQuestLogTitle = nil, nil
	C_QuestLog.GetNumQuestLogEntries = function() return #log, numQuests end
	C_QuestLog.GetInfo = function(i) return log[i] end

	-- With Questie
	GetLibQuestieDB = function() return lib() end
	expect(status(2, 91002) == "unsure", "Questie: an abandoned quest's item is kept while a quest Questie does not know may need it")
	known[701] = "Report to Stormwind"
	expect(status(2, 91002) == "abandoned", "Questie: it is listed when Questie knows every delivery quest in the log")
	questieItems[91003], done[555] = { 555 }, true
	expect(status(3, 91003) == "active", "Questie: an item of a finished quest that an active quest also asks for is active")
	questieStarts[91003] = 555
	expect(status(3, 91003) == "active", "Questie: also when the item began the finished quest")
	log[3] = nil
	numQuests = 1
	expect(status(3, 91003) == "completed", "Questie: it is listed once no quest asks for it")
	questieStarts[91003] = nil
	expect(status(3, 91003) == "completed", "Questie: the item that began the quest too")

	GetLibQuestieDB, C_QuestLog, C_Container.GetContainerItemQuestInfo, GetItemSpell = nil, oldLog, oldInfo, oldUses
	fakeBags[0].items = {}
	ns.QuestClean.resetAdapters()
end

-- 20b. Questie names an item's quests only on the quests' side, and reserved slots stay out of the cleanup
do
	local function def(id, name) ITEM_DB[id] = { name, "|cffffffff|Hitem:" .. id .. "|h[" .. name .. "]|h|r", 1, 1, 0, "Quest", "Quest", 20, "", 134327, 0, 12, 0, 1 } end
	local function mk(id, n) return { itemID = id, stackCount = n or 1, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = ITEM_DB[id][3] } end
	local oldLang = ns.lang
	ns.lang = "en"
	def(91020, "Gem of the First Khan")
	def(91021, "Lamora's Key")
	def(91022, "Mana-Siphoning Wand")
	def(91023, "Severed Legashi Horn")
	def(91024, "Honey Ripple")
	def(91025, "Brand New Token")
	local oldLog, oldInfo, oldText, oldUse = C_QuestLog, C_Container.GetContainerItemQuestInfo, GetQuestLogQuestText, GetItemSpell
	local starts = {} -- [slot] = the quest the game says the item starts
	C_Container.GetContainerItemQuestInfo = function(_, sl) return { isQuestItem = true, questID = starts[sl], isActive = false } end
	GetItemSpell = function(id) if tostring(id):find("91020", 1, true) or tostring(id):find("91022", 1, true) then return "Use", 1 end end
	-- The log holds a delivery quest without objective lines, which Questie knows
	local log = { { title = "Camp Mojache", questID = 801 }, { title = "Ley of the Land", questID = 802 } }
	local done, reads = { [803] = true }, 0
	C_QuestLog = {
		IsQuestFlaggedCompleted = function(qid) return done[qid] == true end,
		IsOnQuest = function(qid) for _, e in ipairs(log) do if e.questID == qid then return true end end return false end,
		GetNumQuestLogEntries = function() return #log, #log end,
		GetInfo = function(i) return log[i] end,
		GetQuestObjectives = function(qid) return qid == 802 and { { text = "0/1 Tear of Mennar" } } or {} end,
	}
	GetQuestLogQuestText = function(i) return "Story " .. log[i].questID, "Summary " .. log[i].questID end
	local quests = {
		[801] = { name = "Camp Mojache" },
		[802] = { name = "Ley of the Land", sourceItemId = 91022, objectives = { nil, nil, { { 91099 } } } },
		[803] = { name = "Admiral Lamora", requiredSourceItems = { 91021 } },
		[804] = { name = "The Pariah's Instructions", requiredSourceItems = { 91020 }, objectives = { nil, nil, { { 91098 } } } },
		[805] = { name = "A Sticky Situation", objectives = { nil, nil, { { 91024 } } }, preQuestSingle = { 806 } },
		[806] = { name = "Ripple Recovery" },
	}
	for i = 900, 999 do quests[i] = { name = "Filler " .. i } end
	GetLibQuestieDB = function() return {
		Item = { Get = function(id, key) return key == "name" and id ~= 91025 and ITEM_DB[id] and ITEM_DB[id][1] or nil end },
		Quest = {
			Get = function(qid, key) reads = reads + 1 return quests[qid] and quests[qid][key] end,
			GetAllIds = function() local ids = {} for qid in pairs(quests) do ids[#ids + 1] = qid end table.sort(ids) return ids end,
		},
	} end
	fakeBags[0].items = { [1] = mk(91020), [2] = mk(91021), [3] = mk(91022), [4] = mk(91023, 12), [5] = mk(91024, 2), [6] = mk(91025) }
	local function info(sl)
		local realm, charKey = ns.Store.current()
		return ns.Store.getSlotInfo(realm, charKey, false, 0, sl)
	end
	local function slots()
		local list, unsure = ns.QuestClean.listStaleItems()
		local t = {}
		for _, it in ipairs(list) do t[#t + 1] = it.slot .. "=" .. it.status end
		table.sort(t)
		return table.concat(t, " "), unsure
	end
	local function settle() for _ = 1, 20 do if ns.QuestClean.isReading() then runTimers(1) end end end
	local win = BagForeverQuestCleanFrame
	local function hint() return win._emptyHint:GetText() or "" end

	ns.QuestClean.resetAdapters()
	ns.UI.showBags()
	ns.UI.openQuestClean()
	local listed, unsure = slots()
	expect(listed == "" and unsure > 0 and ns.QuestClean.isReading(), "While Questie's quests are being read nothing is called stale")
	expect(win._emptyHint:IsShown() and not (win._status:GetText() or ""):find("clean", 1, true), "And the window does not say the bags are clean")
	local before = reads
	InCombatLockdown = function() return true end
	runTimers(3)
	expect(reads == before and ns.QuestClean.isReading(), "In combat the reading waits")
	InCombatLockdown = function() return false end
	runTimers(1)
	expect(reads > before and ns.QuestClean.isReading(), "After it the quests are read in parts")
	settle()
	listed, unsure = slots()
	expect(listed == "1=abandoned 2=completed 4=unmatched 5=abandoned", "A delivery quest Questie knows no longer hides the leftovers (" .. listed .. ")")
	expect(info(1).questName == "The Pariah's Instructions" and info(2).questName == "Admiral Lamora", "Each names its quest, also a usable item and a key")
	expect(info(3).questStatus == "active" and info(3).questID == 802, "The item a quest in the log hands out is active although no objective names it")
	expect(info(6).questStatus == "unsure" and unsure == 1, "An item Questie does not know stays uncertain while a delivery quest is in the log")
	expect(#win._entries == 4 and not win._emptyHint:IsShown() and win._status:GetText():find("1 not certain", 1, true) ~= nil, "The open window fills by itself and counts the uncertain one")
	fakeBags[0].items[1].quality = 3
	ns.QuestClean.invalidate()
	expect(info(1).questStatus == "permanent", "A rare item whose quest is still to be done is left alone")
	done[804] = true
	ns.QuestClean.invalidate()
	expect(info(1).questStatus == "completed", "Once that quest is done it is listed too")
	fakeBags[0].items[1].quality, done[804] = 1, nil
	ns.QuestClean.invalidate()
	slots()
	expect(not ns.QuestClean.isReading(), "The quests are read only once")

	-- The quest before the item's quest is in the log
	log[3] = { title = "Ripple Recovery", questID = 806 }
	ns.QuestClean.invalidate()
	expect(info(5).questStatus == "unsure", "An item for the next quest of a chain in the log is kept")
	log[3] = { title = "Something New", questID = 1500 }
	ns.QuestClean.invalidate()
	listed, unsure = slots()
	expect(listed == "" and unsure == 5, "A delivery quest Questie does not know still keeps everything (" .. listed .. ")")
	ns.UI.refreshQuestClean()
	expect(win._emptyHint:IsShown() and hint():find("5 not certain", 1, true) ~= nil and not win._status:GetText():find("clean", 1, true), "And the window says how many are uncertain instead of a clean bag")
	log[3] = nil
	ns.QuestClean.invalidate()

	-- Reserved slots
	fakeBags[0].items[7], fakeBags[0].items[8] = mk(91021), mk(91023)
	starts[8], done[807] = 807, true
	ns.UI.refreshBags(true)
	local bag = BagForeverBagFrame
	local function cross(sl) return bag._slotsByBag[0][sl]._questStaleBadge:IsShown() end
	expect(slots() == "1=abandoned 2=completed 4=unmatched 5=abandoned 7=completed 8=completed" and cross(2) and cross(8), "Before reserving, six are listed and marked")
	ns.Reserve.toggleSlot(0, 2)
	ns.Reserve.toggleSlot(0, 8)
	expect(slots() == "1=abandoned 4=unmatched 5=abandoned 7=completed", "Items in reserved slots are not in the list")
	expect(not cross(2) and not cross(8) and cross(7), "They have no cross, the copy in a free slot does")
	expect(not bag._slotsByBag[0][8]._questBang:IsShown(), "Nor does a finished quest's starter get its exclamation mark back")
	expect(bag._questCleanBtn:IsShown() and bag._questCleanBtn:GetText() == "Quest (4)", "The button does not count them")
	expect(ns.QuestClean.getStaleInfoForItem(91021).status == "completed", "The tooltip still warns about the free copy")
	fakeBags[0].items[7] = nil
	ns.QuestClean.invalidate()
	expect(ns.QuestClean.getStaleInfoForItem(91021) == nil, "With only the reserved one left it says nothing")
	expect(ns.QuestClean.deleteSlot(0, 2, 91021) == false and fakeBags[0].items[2] ~= nil, "A reserved quest item cannot be deleted")
	ns.Reserve.toggleSlot(0, 2)
	ns.Reserve.toggleSlot(0, 8)

	fakeBags[0].items = { [4] = mk(91023) }
	log[1], log[2] = { title = "Ley of the Land", questID = 802 }, nil
	ns.QuestClean.keepItem(91023)
	ns.UI.refreshQuestClean()
	expect(win._emptyHint:IsShown() and win._status:GetText() == "Bags clean", "With nothing left and nothing uncertain the bags are clean")
	ns.QuestClean.resetKept()

	ns.lang = oldLang
	GetLibQuestieDB, C_QuestLog, C_Container.GetContainerItemQuestInfo, GetQuestLogQuestText, GetItemSpell = nil, oldLog, oldInfo, oldText, oldUse
	fakeBags[0].items = {}
	win:Hide()
	ns.QuestClean.resetAdapters()
end

-- 21. Combat: slots answer clicks after an alt was viewed, and a dragged window is let go
do
	local win = _G.BagForeverBagFrame
	local function mk(id, n) return { itemID = id, stackCount = n, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = ITEM_DB[id][3] } end
	local function fight(on)
		InCombatLockdown = function() return on end
		fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
	end
	local function view(name)
		win._charBtn._OnClick(win._charBtn)
		for _, row in ipairs(_G.BagForeverCharMenu._rows) do
			if row:IsShown() and row._left:GetText():find(name, 1, true) then row._OnClick(row) return end
		end
		error("FAILED: no " .. name .. " in the character menu", 2)
	end
	local function deadSlots()
		local n = 0
		for s = 1, fakeBags[0].size do
			local b = win._slotsByBag[0][s]
			if not b:IsShown() or b._clickEnabled == false then n = n + 1 end
		end
		return n
	end
	fakeBags[0].items = { [1] = mk(118, 3), [20] = mk(118, 2) }
	ns.UI.hideBags()
	ns.UI.showBags()
	expect(deadSlots() == 0, "The current character's slots take clicks")
	view("Demir Kaya")
	expect(win._slotsByBag[0][1]._clickEnabled == false, "An alt's saved slots take no clicks")

	-- Closed before the fight
	ns.UI.hideBags()
	fight(true)
	ns.UI.showBags()
	expect(deadSlots() == 0, "Opened in combat after viewing an alt, every slot is there and takes clicks")
	fight(false)

	-- Closed and opened again during the fight
	view("Demir Kaya")
	fight(true)
	ns.UI.hideBags()
	ns.UI.showBags()
	expect(win._slotsByBag[0][1]._clickEnabled == true, "Going back to the current character in combat turns the clicks on")
	fight(false)
	expect(deadSlots() == 0, "After the fight every slot is laid out again")
	expectNoCombatViolations("Switching characters in combat makes no protected call")

	-- The fight starts while a window is being dragged
	for _, name in ipairs({ "BagForeverBagFrame", "BagForeverSettingsFrame" }) do
		local f, moving = _G[name], false
		f.StartMoving = function() moving = true end
		f.StopMovingOrSizing = function() moving = false end
		f.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 12, -34 end
		f._dragHandle._OnDragStart(f._dragHandle)
		expect(moving, name .. ": dragging the title bar moves the window")
		fight(true)
		f._dragHandle._OnDragStop(f._dragHandle)
		expect(not moving, name .. ": let go in combat, it stays where it was dropped")
		fight(false)
		f.StartMoving, f.StopMovingOrSizing, f.GetPoint = nil, nil, nil
	end
	expect(ns.Core.db().bagPos and ns.Core.db().bagPos.x == 12 and ns.Core.db().bagPos.y == -34, "And that place is saved")
	ns.UI.hideBags()
	fakeBags[0].items = {}
end

-- 22. With the window open, a change reads every slot once and leaves the slot buttons alone
do
	local win = _G.BagForeverBagFrame
	local function mk(id, n) return { itemID = id, stackCount = n or 1, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = ITEM_DB[id][3] } end
	local cc = C_Container
	local oldInfo, oldQuest, oldItems, oldSize = cc.GetContainerItemInfo, cc.GetContainerItemQuestInfo, fakeBags[1].items, fakeBags[1].size
	local oldPrice, oldStale, oldSort = ns.Core.db().lootMinPrice, ns.Core.db().markStaleQuestItems, ns.Core.db().visualSort
	local reads, quests = {}, {}
	cc.GetContainerItemInfo = function(b, s) local k = b .. ":" .. s reads[k] = (reads[k] or 0) + 1 return oldInfo(b, s) end
	cc.GetContainerItemQuestInfo = function(b, s) local k = b .. ":" .. s quests[k] = (quests[k] or 0) + 1 return { isQuestItem = false } end
	local function most(t) local m = 0 for _, n in pairs(t) do m = math.max(m, n) end return m end
	local function eachSlot(fn) for b, map in pairs(win._slotsByBag) do for s, btn in pairs(map) do fn(b, s, btn) end end end
	local hidden, moved = {}, 0
	local function watch()
		hidden, moved = {}, 0
		wipe(reads) wipe(quests)
		eachSlot(function(b, s, btn)
			btn._OnHide = function() hidden[b .. ":" .. s] = true end
			btn.ClearAllPoints = function() moved = moved + 1 end
		end)
	end
	local function places() local t = {} eachSlot(function(b, s, btn) if btn:IsShown() then t[b .. ":" .. s] = btn._pt[4] .. "," .. btn._pt[5] end end) return t end
	local function same(a, b) for k, v in pairs(a) do if b[k] ~= v then return false end end for k in pairs(b) do if a[k] == nil then return false end end return true end

	ns.Core.db().lootMinPrice, ns.Core.db().markStaleQuestItems, ns.Core.db().visualSort = 5000, true, true
	fakeBags[0].items = { [1] = mk(4306, 20), [2] = mk(6948), [3] = mk(2934, 2), [4] = mk(3670, 1), [5] = mk(99901) }
	fakeBags[1].items = {}
	ns.UI.hideBags()
	ns.UI.showBags()
	ns.UI.resortWindow(false)
	local junk = #ns.Sort.listCheapJunk()
	expect(junk == 2 and win._delJunkBtn:GetText():find("(2)", 1, true) ~= nil, "Two cheap gray stacks are counted on the junk button")

	watch()
	fakeBags[0].items[9] = mk(118, 5)
	fire("BAG_UPDATE", 0)
	fire("BAG_UPDATE_DELAYED")
	runTimers(5)
	fire("QUEST_LOG_UPDATE")
	runTimers(5)
	local btn = win._slotsByBag[0][9]
	expect(btn:IsShown() and btn._info and btn._info.itemID == 118, "A looted item appears in its slot")
	expect(next(hidden) == nil and moved == 0, "And no slot button is hidden or moved for it")

	watch()
	ns.UI.refreshBags(false)
	expect(most(reads) == 1 and most(quests) == 1, "One refresh reads each slot and its quest state once, junk and quest lists included")
	watch()
	expect(#ns.Sort.listCheapJunk() == 2 and most(reads) == 1, "Asked on its own, the junk list still reads the bags itself")

	-- Selling gray items moves slots, but never hides one that stays in the window
	watch()
	fakeBags[0].items[3] = nil
	ns.UI.refreshBags(false)
	expect(moved > 0 and next(hidden) == nil, "A sold gray item's slot moves without hiding any slot")
	expect(win._delJunkBtn:GetText():find("(1)", 1, true) ~= nil, "The junk button counts one less")
	local now = places()
	ns.UI.refreshBags(true)
	expect(same(now, places()), "Every slot is where a full layout puts it")

	-- Another bag: the window follows by itself, with and without the visual sort
	for _, sorted in ipairs({ true, false }) do
		ns.Core.db().visualSort = sorted
		fakeBags[1].size = 12
		ns.UI.refreshBags(true)
		fakeBags[1].size = 16
		ns.UI.refreshBags(false)
		local grown = win._slotsByBag[1][16]
		expect(grown and grown:IsShown(), "A bigger bag's new slots appear" .. (sorted and " (visual sort)" or " (bag order)"))
		fakeBags[1].size = 10
		ns.UI.refreshBags(false)
		expect(not grown:IsShown() and not win._slotsByBag[1][11]:IsShown() and win._slotsByBag[1][10]:IsShown(), "A smaller bag's missing slots go away" .. (sorted and " (visual sort)" or " (bag order)"))
	end

	eachSlot(function(_, _, b) b._OnHide, b.ClearAllPoints = nil, nil end)
	cc.GetContainerItemInfo, cc.GetContainerItemQuestInfo = oldInfo, oldQuest
	ns.Core.db().lootMinPrice, ns.Core.db().markStaleQuestItems, ns.Core.db().visualSort = oldPrice, oldStale, oldSort
	fakeBags[0].items, fakeBags[1].items, fakeBags[1].size = {}, oldItems, oldSize
	ns.UI.hideBags()
end

-- From here on the addon is loaded again for every check: keep new scenarios above this line.
local lastAddon
local function cfg() return lastAddon.Core.db() end
local function login(saved)
	wipe(frames)
	wipe(timers)
	BagForeverDB, BagForeverMinimapButton = saved, nil
	local fresh = {}
	lastAddon = fresh
	for _, f in ipairs(files) do assert(loadfile(dir .. "/" .. f))(ADDON, fresh) end
	fire("ADDON_LOADED", ADDON)
	fire("PLAYER_LOGIN")
	fire("PLAYER_ENTERING_WORLD", true, false)
	return fresh, BagForeverMinimapButton, BagForeverSettingsFrame._checks.showMinimap
end

-- 98. Saved item records: old ones get their missing fields, ones nobody owns any more are dropped
do
	local function old(id) local d = ITEM_DB[id] return { link = d[2], icon = d[10], name = d[1], quality = d[3] } end
	local items = {}
	for id in pairs(ITEM_DB) do items[id] = old(id) end
	items[4500] = { name = "Traveler's Backpack", link = "item:4500", icon = 1, quality = 3 }
	local notLoaded = { [10844] = true }
	local query = C_Item.GetItemInfo
	C_Item.GetItemInfo = function(arg)
		if notLoaded[type(arg) == "number" and arg or tonumber(tostring(arg):match("item:(%d+)"))] then return nil end
		return query(arg)
	end
	fakeBags[0].items = { [1] = { itemID = 99903, stackCount = 1, hyperlink = BOE_SWORD_LINK, iconFileID = 1, quality = 2 } }
	local fresh = login({ lang = "en", items = items, realms = { PvP = { Alt = {
		name = "Alt", realm = "PvP", bags = { [1] = { size = 16, link = "4500", items = { [3] = "4306;15" } } },
		bank = { [6] = { size = 24, items = { [1] = "2592" } } }, equip = { [16] = "10844" },
		mail = { { s = "118;5", exp = os.time() + 86400 }, "2934;2" }, reservedLoan = { [1003] = { id = 91003 } },
	} } } })
	local now = BagForeverDB.items
	for id, where in pairs({ [4306] = "bags", [4500] = "equipped bags", [2592] = "bank", [10844] = "equipment", [118] = "mail", [2934] = "mail saved by an older version", [91003] = "reserved slots" }) do
		expect(now[id] ~= nil, "The record of an item in an alt's " .. where .. " is kept")
	end
	expect(now[99903] ~= nil and now[3670] == nil and now[99902] == nil and now[91001] == nil, "Records of items nobody has are dropped at login")
	expect(now[99903].classID == 2 and now[99903].bindType == 2 and now[99903].sellPrice == 8500 and now[99903].type == "Weapon",
		"An old record of a carried item gets its type, class, price and bind type")
	local realm, charKey = fresh.Store.current()
	expect(fresh.Store.getSlotInfo(realm, charKey, false, 0, 1).isBoE == true, "So the bind-on-equip badge shows")

	local function found(q) local ids = {} for _, r in ipairs(fresh.Store.searchAllCharacters(q)) do ids[#ids + 1] = r.itemID end table.sort(ids) return table.concat(ids, ",") end
	expect(found("reagent") == "2592,4306", "Search: the reagent tag finds an alt's cloth")
	expect(found("consumable") == "118", "Search: the consumable tag finds an alt's potion")
	expect(found(">50s") == "99903", "Search: a price finds the sword worth 85 silver")
	expect(found("weapon") == "99903", "Search: an item the client has not loaded yet is missing at first")
	notLoaded[10844] = nil
	fire("GET_ITEM_INFO_RECEIVED", 10844, true)
	expect(found("weapon") == "10844,99903" and now[10844].classID == 2, "Search: it is found once the game has loaded it")

	local asked = 0
	C_Item.GetItemInfo = function(arg)
		if tostring(arg):find("99903", 1, true) then asked = asked + 1 end
		return query(arg)
	end
	fresh.Store.scanInventoryBags()
	expect(asked == 0, "A complete record is not asked for again on the next bag scan")
	C_Item.GetItemInfo = query
	fakeBags[0].items = {}
end

-- 98b. Blizzard's own bag functions as the game runs them, with separate bags
for _, client in ipairs({ { "WoW Forever", 18, nil, -1, true }, { "Classic Era", 2, -1, -2, false } }) do
	WOW_PROJECT_ID, BANK_CONTAINER, KEYRING_CONTAINER = client[2], client[3], client[4]
	local backpack, openedBy, calls = false, nil, {} -- backpack: Blizzard's own (hidden) backpack frame is "shown"
	local function blizzard(name, fn)
		_G[name] = function(...)
			calls[#calls + 1] = name
			fn(...)
			calls[#calls] = nil
		end
	end
	debugstack = function() return table.concat(calls, "\n") end
	blizzard("CloseAllBags", function(frame)
		if frame and frame ~= openedBy then return end
		backpack, openedBy = false, nil
	end)
	blizzard("OpenBackpack", function() if not backpack then ToggleBackpack() end end)
	blizzard("OpenAllBags", function(frame)
		if backpack then return end
		openedBy = openedBy or frame
		OpenBackpack()
	end)
	blizzard("ToggleBag", function()
		-- Only Forever closes an open backpack through CloseAllBags.
		if backpack and client[5] then CloseAllBags() else backpack = not backpack end
	end)
	blizzard("ToggleBackpack", function()
		if backpack and client[5] then CloseAllBags() else ToggleBag(0) end
	end)
	MerchantFrame = frameStub("MerchantFrame", UIParent)
	-- The bag sounds come from our window: Blizzard's own frames never show, so theirs stay silent.
	local heard = {}
	SOUNDKIT = { IG_BACKPACK_OPEN = 862, IG_BACKPACK_CLOSE = 863 }
	PlaySound = function(id) heard[#heard + 1] = id == 862 and "open" or id == 863 and "close" or tostring(id) end
	local function sounds()
		local s = table.concat(heard, " ")
		wipe(heard)
		return s
	end
	login({})
	expect(sounds() == "", client[1] .. ": logging in plays no bag sound")
	local win = BagForeverBagFrame
	local function isOpen() return win:IsShown() end

	for _, how in ipairs({ "ToggleBag", "ToggleBackpack" }) do
		local seen = {}
		for i = 1, 4 do
			clock = clock + 1
			_G[how](0)
			seen[i] = isOpen() and "open" or "closed"
		end
		expect(table.concat(seen, " ") == "open closed open closed", client[1] .. ": " .. how .. " opens and closes the bags in turn")
		expect(sounds() == "open close open close", client[1] .. ": " .. how .. " plays one bag sound for each opening and closing")
		clock = clock + 1
		_G[how](0)
		win:Hide() -- Esc or the X
		expect(sounds() == "open close", client[1] .. ": closing with Esc plays the closing sound")
		clock = clock + 1
		_G[how](0)
		expect(isOpen(), client[1] .. ": after closing with Esc the next " .. how .. " opens the bags")
		win:Hide()
		backpack = false
		sounds()
	end

	-- The merchant window calls OpenAllBags and CloseAllBags itself
	local function merchant(on)
		clock = clock + 1
		if on then OpenAllBags(MerchantFrame) else CloseAllBags(MerchantFrame) end
		fire(on and "MERCHANT_SHOW" or "MERCHANT_CLOSED")
	end
	merchant(true)
	expect(cfg().autoOpenAtVendor and isOpen(), client[1] .. ": the bags open at a merchant")
	merchant(false)
	expect(not isOpen(), client[1] .. ": and close when leaving")
	expect(sounds() == "open close", client[1] .. ": with one opening and one closing sound")
	cfg().autoOpenAtVendor = false
	merchant(true)
	expect(not isOpen(), client[1] .. ": with the option off they stay closed at a merchant")
	merchant(false)
	expect(not isOpen(), client[1] .. ": and after leaving")
	expect(sounds() == "", client[1] .. ": and silent")
	SlashCmdList.BAGFOREVER("")
	merchant(true)
	expect(isOpen(), client[1] .. ": the window opened with /bagf stays open at a merchant")
	merchant(false)
	expect(isOpen(), client[1] .. ": and after leaving")
	CloseAllBags()
	OpenAllBags()
	expect(isOpen(), client[1] .. ": anything else that opens all bags still works")
	merchant(true)
	merchant(false)
	expect(isOpen(), client[1] .. ": bags the player opened stay open when leaving the merchant")
	CloseAllBags()
	expect(not isOpen(), client[1] .. ": anything else that closes all bags still works")
end
debugstack, MerchantFrame, SOUNDKIT, PlaySound = nil, nil, nil, nil
for _, name in ipairs({ "CloseAllBags", "OpenAllBags", "OpenBackpack", "ToggleBag", "ToggleBackpack" }) do _G[name] = function() end end

-- 98c. Smart Loot gives the game's auto loot back at logout, so removing the addon leaves nothing switched off.
-- Forever has one auto loot setting for all characters, Classic Era one for each.
for _, client in ipairs({ { "WoW Forever", 18, nil, -1, false }, { "Classic Era", 2, -1, -2, true } }) do
	WOW_PROJECT_ID, BANK_CONTAINER, KEYRING_CONTAINER = client[2], client[3], client[4]
	local perCharacter, tag = client[5], client[1] .. ": "
	local oldGet, oldSet, oldFull, oldName, oldCVar = GetCVar, SetCVar, UnitFullName, UnitName, C_CVar
	local who, stored, keepsLate, leaving = "Aren", {}, true, false
	local function place() return perCharacter and who or "all" end
	GetCVar = function() return stored[place()] or "0" end
	SetCVar = function(_, v) if keepsLate or not leaving then stored[place()] = tostring(v) end end
	C_CVar = { GetCVarInfo = function() return GetCVar(), "0", not perCharacter, perCharacter, false, false, false end }
	UnitFullName, UnitName = function() return who end, function() return who end
	local function play(name, saved) who = name login(saved or BagForeverDB) end
	local function leave() leaving = true fire("PLAYER_LOGOUT") leaving = false end

	stored[place()] = "1"
	play("Aren", { lootFilterEnabled = true })
	expect(GetCVar() == "0", tag .. "Smart Loot takes over auto loot at login")
	leave()
	expect(GetCVar() == "1", tag .. "logging out turns the game's auto loot on again")
	play("Aren")
	expect(GetCVar() == "0", tag .. "the next login takes over again")
	leave()

	-- A character whose auto loot is off by choice
	play("Bela")
	leave()
	if perCharacter then
		expect(stored.Bela == nil and stored.Aren == "1", tag .. "a character who keeps auto loot off is left alone")
	else
		expect(stored.all == "1", tag .. "the shared setting is given back by the next character too")
	end

	-- If the game does not save what is set at logout, switching Smart Loot off still gives auto loot back
	play("Aren")
	keepsLate = false
	leave()
	expect(GetCVar() == "0", tag .. "(a setting changed at logout is lost)")
	play("Aren")
	cfg().lootFilterEnabled = false
	SlashCmdList.BAGFOREVER("loot off")
	expect(GetCVar() == "1", tag .. "switching Smart Loot off gives auto loot back even then")
	leave()
	SetCVar("autoLootDefault", "0")
	play("Aren")
	leave()
	expect(GetCVar() == "0", tag .. "after that the player's own choice stays")
	keepsLate = true

	-- A file saved by 0.5.0 does not say which character it was
	stored = { all = "0", Aren = "0", Bela = "0" }
	play("Bela", { lootFilterEnabled = true, lootAutoLootRestore = "1" })
	leave()
	expect(GetCVar() == (perCharacter and "0" or "1"), tag .. (perCharacter and "0.5.0's note is not used for a character it may not belong to" or "0.5.0's note still gives auto loot back"))
	play("Aren")
	SlashCmdList.BAGFOREVER("loot off")
	expect(GetCVar() == "1" and BagForeverDB.lootAutoLootRestore == nil, tag .. "switching Smart Loot off settles 0.5.0's note")

	-- Combat
	InCombatLockdown = function() return true end
	play("Aren", { lootFilterEnabled = true })
	InCombatLockdown = function() return false end
	fire("PLAYER_REGEN_ENABLED")
	expect(GetCVar() == "0", tag .. "after a login in combat it takes over when the fight ends")
	SetCVar("autoLootDefault", "1")
	fire("PLAYER_REGEN_ENABLED")
	expect(GetCVar() == "1", tag .. "later fights leave the player's own choice alone")

	GetCVar, SetCVar, UnitFullName, UnitName, C_CVar = oldGet, oldSet, oldFull, oldName, oldCVar
end
cvars.autoLootDefault = "1"

-- 98d. Confirmation popups, with the game's own order: showing a popup again cancels the open one first
do
	local open
	local oldShow = StaticPopup_Show
	StaticPopup_Show = function(which, _, _, data)
		local d = StaticPopupDialogs[which]
		if open and open.which == which and d.OnCancel then d.OnCancel(open, open.data, "override") end
		open = { which = which, data = data }
		return open
	end
	local function press(accept)
		local p, d = open, StaticPopupDialogs[open.which]
		open = nil
		if accept then d.OnAccept(p, p.data) elseif d.OnCancel then d.OnCancel(p, p.data, "clicked") end
	end

	-- Two quest items in a row
	local function mk(id) return { itemID = id, stackCount = 1, hyperlink = ITEM_DB[id][2], iconFileID = ITEM_DB[id][10], quality = 1 } end
	local oldLog, realms = C_QuestLog, { PvP = {} }
	for i = 1, 7 do
		realms.PvP["Alt" .. i] = { name = "Alt" .. i, realm = "PvP", class = "MAGE", money = i, bags = { [0] = { size = 16, items = { [1] = "4306;5" } } } }
	end
	C_QuestLog = { GetNumQuestLogEntries = function() return 0, 0 end, GetInfo = function() end }
	fakeBags[0].items = { [1] = mk(91002), [2] = mk(91010) }
	local fresh = login({ lang = "en", realms = realms })
	local list = fresh.QuestClean.listStaleItems()
	expect(#list == 2, "Two leftover quest items are listed")
	local second = list[2]
	fresh.Core.askDeleteQuestItem(list[1])
	fresh.Core.askDeleteQuestItem(second)
	press(true)
	expect(fakeBags[0].items[second.slot] == nil and fakeBags[0].items[list[1].slot] ~= nil, "Asking for a second item while the popup is open deletes the second, and only that")
	fresh.Core.askDeleteQuestItem(list[1])
	press(false)
	expect(fakeBags[0].items[list[1].slot] ~= nil, "Cancel deletes nothing")
	C_QuestLog = oldLog
	fakeBags[0].items = {}

	-- Saved characters: eight of them, five rows
	local win = BagForeverSettingsFrame
	local function shown()
		local t = {}
		for _, row in ipairs(win._charRows) do if row:IsShown() then t[#t + 1] = row end end
		return t
	end
	local seen = {}
	local function look() for _, row in ipairs(shown()) do seen[row._fs:GetText():match("Alt%d") or "current"] = true end end
	local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	fresh.UI.toggleSettings()
	look()
	expect(#shown() == 5 and count(seen) == 5 and win._charRange:GetText() == "1-5 / 8", "Settings list five of eight characters and say so")
	win._charNext._OnClick(win._charNext)
	look()
	expect(#shown() == 5 and count(seen) == 8 and win._charRange:GetText() == "4-8 / 8", "The arrow reaches the others")
	win._inset._OnMouseWheel(win._inset, 1)
	expect(win._charRange:GetText() == "3-7 / 8", "The mouse wheel scrolls the list")
	win._charPrev._OnClick(win._charPrev)
	expect(win._charRange:GetText() == "1-5 / 8", "The other arrow goes back to the top")

	local row
	for _, r in ipairs(shown()) do if r._fs:GetText():find("Alt", 1, true) then row = r end end
	local name = row._fs:GetText():match("Alt%d")
	row._del._OnClick(row._del)
	expect(open and open.which == "BAGFOREVER_DELETE_CHARACTER" and StaticPopupDialogs[open.which].text:find(name, 1, true) ~= nil and realms.PvP[name] ~= nil,
		"Del asks first and names the character")
	press(false)
	expect(realms.PvP[name] ~= nil, "Cancel keeps the character")
	row._del._OnClick(row._del)
	press(true)
	expect(realms.PvP[name] == nil and win._charRange:GetText() == "1-5 / 7", "Delete removes the character and updates the list")
	for i = 1, 7 do realms.PvP["Alt" .. i] = i <= 3 and realms.PvP["Alt" .. i] or nil end
	fresh.UI.onCharacterDeleted()
	expect(#shown() <= 4 and win._charRange:GetText() == "" and not win._charNext:IsShown(), "With five or fewer there is nothing to page")
	StaticPopup_Show = oldShow
end

-- 98d. Every character has its own settings and reserved slots
for _, client in ipairs({ { "WoW Forever", 18, nil, -1 }, { "Classic Era", 2, -1, -2 } }) do
	WOW_PROJECT_ID, BANK_CONTAINER, KEYRING_CONTAINER = client[2], client[3], client[4]
	local tag = client[1] .. ": "
	local oldFull, oldName = UnitFullName, UnitName
	local who
	UnitFullName, UnitName = function() return who end, function() return who end
	local function play(name, saved)
		who = name
		return login(saved or BagForeverDB)
	end
	fakeBags[0].items = {}

	-- A file saved by 0.5.3: one set of settings for all
	local a = play("Aren", { lang = "tr", columns = 14, autoSellJunk = true, reserveSell = false, bagPos = { point = "CENTER", rel = "CENTER", x = 5, y = 6 },
		questKeepItems = { [91002] = true }, glyphFixV1 = true, lootCloseFixV1 = true, keyringDefaultOffV1 = true, lootClose2sV1 = true, lootCloseSkipped = false, showKeyring = true })
	expect(cfg().columns == 14 and cfg().autoSellJunk and cfg().reserveSell == false and cfg().bagPos.x == 5 and cfg().questKeepItems[91002] and not cfg().lootCloseSkipped and cfg().showKeyring,
		tag .. "the first character starts with the settings saved before")
	expect(cfg().visualSort == true and a.lang == "tr", tag .. "a setting never saved has its default")
	cfg().columns, cfg().autoSellJunk = 8, false
	cfg().questKeepItems[91003] = true
	cfg().bagPos = nil
	a.Reserve.toggleSlot(0, 4)
	local box = BagForeverSettingsFrame._checks.showBagBar
	box:SetChecked(false)
	box._OnClick(box)
	expect(cfg().showBagBar == false, tag .. "a box in the settings changes this character")

	local b = play("Bela")
	expect(cfg().columns == 14 and cfg().autoSellJunk and cfg().showBagBar == true and cfg().bagPos.x == 5, tag .. "what one character changes does not reach the next")
	expect(cfg().questKeepItems[91002] and not cfg().questKeepItems[91003], tag .. "nor do its kept quest items")
	expect(b.Reserve.count() == 0 and not b.Reserve.isReserved(0, 4), tag .. "nor its reserved slots")
	cfg().columns = 11
	b.Reserve.toggleSlot(0, 9)
	SlashCmdList.BAGFOREVER("lang en")

	a = play("Aren")
	expect(cfg().columns == 8 and not cfg().autoSellJunk and cfg().showBagBar == false and cfg().bagPos == nil and cfg().questKeepItems[91003],
		tag .. "the first character finds its own settings again")
	expect(BagForeverSettingsFrame._checks.showBagBar:GetChecked() == false, tag .. "and its settings window shows them")
	expect(a.Reserve.count() == 1 and a.Reserve.isReserved(0, 4), tag .. "and its own reserved slots")
	expect(a.lang == "en" and cfg().lang == "en", tag .. "the language is the same for all")
	expect(cfg().realms == BagForeverDB.realms and cfg().items == BagForeverDB.items and cfg().log == BagForeverDB.log, tag .. "and so are the saved characters and items")

	-- Nothing saved yet
	play("Aren", {})
	cfg().columns = 16
	play("Bela")
	expect(cfg().columns == 10 and BagForeverDB.columns == nil, tag .. "on a new install each character starts with the defaults")
	UnitFullName, UnitName = oldFull, oldName
end

-- 98e. The keyring button follows the game's keyring, not whether there is a key in it
for _, client in ipairs({ { "WoW Forever", 18, nil, -1 }, { "Classic Era", 2, -1, -2 } }) do
	WOW_PROJECT_ID, BANK_CONTAINER, KEYRING_CONTAINER = client[2], client[3], client[4]
	local tag, KEYS = client[1] .. ": ", client[4]
	local oldHasKey, oldKeys, oldMinus1 = HasKey, fakeBags[KEYS], fakeBags[-1]
	local inGame = true
	local function rule() return inGame end
	if client[2] == 18 then C_ActionBar = { ShouldShowKeyring = rule } else IsKeyRingEnabled = rule end
	HasKey = function() return next(fakeBags[KEYS].items) ~= nil end
	fakeBags[0].items = {}
	fakeBags[KEYS] = { size = 32, items = {} }
	local KEY = { itemID = 7146, stackCount = 1, hyperlink = "|cffffffff|Hitem:7146::::::::60:::::::|h[The Scarlet Key]|h|r", iconFileID = 1, quality = 1 }

	local realm, me = login({}).Store.current()
	local fresh = login({ lang = "en", realms = { [realm] = { Alt = { name = "Alt", realm = realm,
		bags = { [0] = { size = 16, items = {} }, [KEYS] = { size = 32, items = { [1] = "7146" } } } } } } })
	fresh.UI.showBags()
	local win = BagForeverBagFrame
	local function shownButtons() local n = 0 for _, b in ipairs(win._bagButtons) do if b:IsShown() then n = n + 1 end end return n end
	local bagCount = #fresh.getInventoryBags(false)
	local btn = win._bagButtons[bagCount + 1]
	local function tip() wipe(tipLines) btn._OnEnter(btn) return table.concat(tipLines, "\n") end
	local function view(name)
		win._charBtn._OnClick(win._charBtn)
		for _, row in ipairs(BagForeverCharMenu._rows) do
			if row:IsShown() and row._left:GetText():find(name, 1, true) then row._OnClick(row) return end
		end
		error("FAILED: no " .. name .. " in the character menu", 2)
	end
	expect(shownButtons() == bagCount + 1 and btn:IsShown(), tag .. "a character without a key has the keyring button, after its bags")
	expect(tip():find("Keyring (Closed)", 1, true) and tip():find("no keys yet", 1, true), tag .. "its tooltip says that there are no keys")
	expect(win._slotsByBag[KEYS] == nil, tag .. "the keyring starts closed")
	btn._OnClick(btn, "LeftButton")
	expect(cfg().showKeyring == true and win._slotsByBag[KEYS] and win._slotsByBag[KEYS][1]:IsShown(), tag .. "a click opens the empty keyring")

	fakeBags[KEYS].items[1] = KEY
	fire("BAG_UPDATE", KEYS)
	runTimers()
	expect(tip():find("Keys: 1", 1, true), tag .. "the first key is counted")
	expect(fresh.Store.getSlotInfo(realm, me, false, KEYS, 1).itemID == 7146, tag .. "and shown")
	fakeBags[KEYS].items[1] = nil
	fire("BAG_UPDATE", KEYS)
	runTimers()
	expect(fresh.Store.getItemCounts(7146).total == 1, tag .. "a key that is gone is no longer counted for this character")

	view("Alt")
	expect(btn:IsShown() and tip():find("Keys: 1", 1, true), tag .. "another character's keys open from a character without a key")

	-- The game has no keyring: no button, and nothing saved
	inGame = false
	fresh.Store.scanInventoryBags()
	fresh.UI.viewCurrent()
	expect(not btn:IsShown() and shownButtons() == bagCount and BagForeverDB.realms[realm][me].bags[KEYS] == nil, tag .. "no button where the game has no keyring")
	-- A client with neither function: only HasKey can tell
	C_ActionBar, IsKeyRingEnabled = nil, nil
	expect(not fresh.hasKeyring(), tag .. "without the game's own answer, no key means no keyring")
	fakeBags[KEYS].items[1] = KEY
	expect(fresh.hasKeyring(), tag .. "and a key means there is one")
	fakeBags[KEYS], fakeBags[-1] = oldKeys, oldMinus1
	HasKey = oldHasKey
end

-- 99. A new install, and one where the button was hidden, on both clients of the TOC
for _, client in ipairs({ { "WoW Forever", 18, nil, -1 }, { "Classic Era", 2, -1, -2 } }) do
	WOW_PROJECT_ID, BANK_CONTAINER, KEYRING_CONTAINER = client[2], client[3], client[4]
	local fresh, b, box = login(nil)
	expect(fresh.IS_FOREVER == (client[2] == 18) and b and b:IsShown() and box:GetChecked() and cfg().showMinimap == true,
		client[1] .. ": a new install shows the minimap button")
	local _, _, _, x, y = b:GetPoint()
	expect(cfg().minimapPos == 230 and math.abs(math.deg(math.atan2(y, x)) % 360 - 230) < 0.01,
		client[1] .. ": on a new install the button starts at 230 degrees")
	login({ minimapPos = 225 })
	expect(cfg().minimapPos == 225, client[1] .. ": a place saved before, also the old default, is kept")
	_, b, box = login({ showMinimap = false, minimapPos = 90 })
	expect(b and not b:IsShown() and not box:GetChecked() and cfg().minimapPos == 90,
		client[1] .. ": a hidden button stays hidden after the next login, and keeps its place")
	SlashCmdList["BAGFOREVER"]("minimap")
	expect(b:IsShown() and cfg().showMinimap == true, client[1] .. ": /bagf minimap brings it back")
end

print("SIM DONE")
