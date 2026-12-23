local ADDON, ns = ...
local L = ns.L
local P = ns.Parser
local Store = ns.Store

-- Events, debounced bag/bank scanning, Blizzard frame overrides, action log and slash commands.
local Core = {}
ns.Core = Core

local db
local LOG_MAX = 400
local lastBlockedSay = -1000
local pendingBags = {}
local bagFlushSeq = 0
local sortCooldownUntil = 0
local itemInfoPending = false
local disabledParent
local tinyParent
local overridesInstalled = false
local bankMoved = false
local bankOrigOnHide = nil

local function now() return GetTime() end

local function Print(msg)
	local line = "|cff69ccf0Bag Forever:|r " .. ns.T(tostring(msg))
	local f = DEFAULT_CHAT_FRAME or ChatFrame1
	if f then f:AddMessage(line) end
end
ns.Print = Print

local function log(msg)
	if not db then return end
	if type(db.log) ~= "table" then db.log = {} end
	local clock = (date and date("%H:%M:%S")) or (os and os.date and os.date("%H:%M:%S")) or "?"
	local text = P.stripEscapes(tostring(msg)):gsub("|", "/")
	db.log[#db.log + 1] = clock .. " " .. text
	while #db.log > LOG_MAX do table.remove(db.log, 1) end
end
Core.log = log

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

function Core.db() return db end

-- Every character has its own settings, in its own saved table. One seen for the first time starts with the settings the
-- account shared up to 0.5.3, if there are any. The modules get one table that reads and writes each key where it lives.
local function openSettings(account, ch)
	if type(ch.settings) ~= "table" then
		local before = {}
		for k, v in pairs(account) do
			if not ns.SHARED[k] then before[k] = v end
		end
		ch.settings = {}
		copyDefaults(ch.settings, before)
	end
	local settings = ch.settings
	copyDefaults(settings, ns.DEFAULTS)
	return setmetatable({}, {
		__index = function(_, k)
			if ns.SHARED[k] then return account[k] end
			return settings[k]
		end,
		__newindex = function(_, k, v)
			if ns.SHARED[k] then account[k] = v else settings[k] = v end
		end,
	})
end

-- Drop events carrying secret values safely (Midnight / modern lockdown guard).
local function hasSecret(...)
	if not issecretvalue then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end
	return false
end

local frame = CreateFrame("Frame")
local handlers = {}
local function on(event, fn)
	local ok, err = pcall(frame.RegisterEvent, frame, event)
	if ok then
		handlers[event] = fn
	else
		log("SKIP event (" .. tostring(event) .. "): " .. tostring(err))
	end
end
Core.on = on

frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if not fn or hasSecret(...) then return end
	local ok, err = pcall(fn, ...)
	if not ok then
		log("ERROR (" .. event .. "): " .. tostring(err))
		Print("Error (" .. event .. "): " .. tostring(err))
	end
end)

local function onBlocked(kind, addon, fn)
	if addon ~= ADDON then return end
	local combat = InCombatLockdown and InCombatLockdown()
	log("BLOCKED (" .. kind .. "): " .. tostring(fn) .. " [combat=" .. (combat and "yes" or "no") .. "]")
	if debugstack then
		local ok, stack = pcall(debugstack, 2, 6, 0)
		if ok and type(stack) == "string" then log("  " .. stack:gsub("\n", " | ")) end
	end
	if combat or now() - lastBlockedSay < 30 then return end
	lastBlockedSay = now()
	Print(L("Oyun şu işlemi engelledi: ", "The game blocked this call: ") .. tostring(fn)
		.. L(" (detaylar /bagf log içinde)", " (details in /bagf log)"))
end

-- ---------------------------------------------------------------------------------------------
-- Reload confirmation popup (used after changing interface language)

StaticPopupDialogs["BAGFOREVER_RELOAD"] = {
	text = "",
	button1 = "Reload",
	button2 = "Later",
	OnAccept = function() ReloadUI() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function Core.askReload()
	local d = StaticPopupDialogs["BAGFOREVER_RELOAD"]
	d.text = ns.T(L("Dil değişikliğinin uygulanması için arayüz yeniden yüklensin mi?",
		"Reload the interface now to apply the language change?"))
	d.button1 = ns.T(L("Yeniden Yükle", "Reload"))
	d.button2 = ns.T(L("Sonra", "Later"))
	if StaticPopup_Show then
		local ok, dialog = pcall(StaticPopup_Show, "BAGFOREVER_RELOAD")
		if ok and dialog and dialog.SetFrameStrata then dialog:SetFrameStrata("FULLSCREEN_DIALOG") end
	end
end

local pendingBuyCost = nil

-- Classic Era only. Forever's C_Bank.PurchaseBankTab is closed to addons: there UI.lua puts Blizzard's own buy button on
-- top of ours.
StaticPopupDialogs["BAGFOREVER_BUY_BANK_SLOT"] = {
	text = "",
	button1 = "Purchase",
	button2 = "Cancel",
	OnAccept = function()
		if not (Store.atBank and PurchaseSlot) then return end
		if InCombatLockdown and InCombatLockdown() then
			Print(L("Savaş sırasında banka slotu satın alınamaz.", "Cannot purchase a bank slot during combat."))
			return
		end
		local realm, charKey = Store.current()
		local _, bankFull, liveCost = Store.getBankSlotPurchaseInfo(realm, charKey)
		if bankFull then
			Print(L("Tüm banka slotları zaten satın alınmış.", "All bank bag slots are already purchased."))
			return
		end
		local cost = liveCost or pendingBuyCost
		local money = (GetMoney and GetMoney()) or 0
		if cost and money < cost then
			local errMsg = L("Yeni banka slotu için yeterli altınınız yok (", "Not enough gold for the next bank slot (")
				.. P.formatMoney(cost, true) .. ")."
			if UIErrorsFrame and UIErrorsFrame.AddMessage then
				pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, ns.T(L("Yeterli altınınız yok.", "Not enough money.")), 1.0, 0.1, 0.1, 1.0)
			end
			Print(errMsg)
			return
		end
		if pcall(PurchaseSlot) and C_Timer and C_Timer.After then
			C_Timer.After(0.4, function()
				if Store.atBank then
					Store.scanBank()
					if ns.UI and ns.UI.refreshBank then ns.UI.refreshBank(true) end
				end
			end)
		end
	end,
	timeout = 0,
	whileDead = false,
	hideOnEscape = true,
	preferredIndex = 3,
}

function Core.askBuyBankSlot(cost)
	if not Store.atBank then return end
	if not PurchaseSlot then
		Print(L("Banka sekmesi almak için bankacıyla Shift basılıyken konuşun; Blizzard'ın bankası açılır.",
			"To buy a bank tab, hold Shift while talking to the banker to open Blizzard's bank."))
		return
	end
	if InCombatLockdown and InCombatLockdown() then
		Print(L("Savaş sırasında banka slotu satın alınamaz.", "Cannot purchase a bank slot during combat."))
		return
	end
	local realm, charKey = Store.current()
	local numPurchased, bankFull, liveCost = Store.getBankSlotPurchaseInfo(realm, charKey)
	if bankFull then
		Print(L("Tüm banka slotları zaten satın alınmış.", "All bank bag slots are already purchased."))
		return
	end
	if cost == nil then cost = liveCost end
	pendingBuyCost = cost
	local money = (GetMoney and GetMoney()) or 0
	local canAfford = (not cost) or (money >= cost)
	local nextIdx = (numPurchased or 0) + 1
	log("askBuyBankSlot(#" .. tostring(nextIdx) .. ", cost=" .. tostring(cost) .. ", canAfford=" .. tostring(canAfford) .. ")")
	local d = StaticPopupDialogs["BAGFOREVER_BUY_BANK_SLOT"]
	local priceStr = cost and P.formatMoney(cost, "icons") or nil
	if priceStr and not canAfford then
		priceStr = "|cffff4444" .. priceStr .. "|r"
	end
	if priceStr then
		d.text = ns.T(string.format(L("Banka çanta slotu #%d satın alınsın mı?", "Purchase bank bag slot #%d?"), nextIdx))
			.. "\n\n" .. priceStr
	else
		d.text = ns.T(string.format(L("Banka çanta slotu #%d satın alınsın mı?", "Purchase bank bag slot #%d?"), nextIdx))
	end
	d.button1 = ns.T(L("Satın Al", "Purchase"))
	d.button2 = ns.T(L("İptal", "Cancel"))
	if StaticPopup_Show then
		local ok, dialog = pcall(StaticPopup_Show, "BAGFOREVER_BUY_BANK_SLOT")
		if ok and dialog and dialog.SetFrameStrata then dialog:SetFrameStrata("FULLSCREEN_DIALOG") end
	end
end

-- The request travels as the popup's data: asking for a second item cancels the open popup first.
StaticPopupDialogs["BAGFOREVER_DELETE_QUEST_ITEM"] = {
	text = "",
	button1 = "Delete",
	button2 = "Cancel",
	OnAccept = function(_, req)
		if not (req and ns.QuestClean and ns.QuestClean.deleteSlot) then return end
		ns.QuestClean.deleteSlot(req.bag, req.slot, req.itemID)
		if ns.UI then
			if ns.UI.refreshQuestClean then ns.UI.refreshQuestClean() end
			if ns.UI.refreshBags then ns.UI.refreshBags(false) end
		end
	end,
	timeout = 0,
	whileDead = false,
	hideOnEscape = true,
	preferredIndex = 3,
}

function Core.askDeleteQuestItem(entry)
	if type(entry) ~= "table" or not entry.itemID then return end
	if InCombatLockdown and InCombatLockdown() then
		Print(L("Savaş sırasında eşya silinemez.", "Cannot delete items during combat."))
		return
	end
	if CursorHasItem and CursorHasItem() then
		Print(L("Önce imleçteki eşyayı bırakın.", "Drop the item on your cursor first."))
		return
	end
	local itemLabel = entry.link or entry.name or ("Item #" .. tostring(entry.itemID))
	if entry.count and entry.count > 1 then
		itemLabel = itemLabel .. " |cffffd100x" .. tostring(entry.count) .. "|r"
	end
	local qTitle = entry.questName and (" — " .. ns.T(entry.questName)) or ""
	local reasonLine
	if entry.status == "completed" then
		reasonLine = "|cffff5555" .. ns.T(L("Görev tamamlandı", "Quest completed")) .. "|r|cffcccccc" .. qTitle .. "|r"
	elseif entry.status == "abandoned" then
		reasonLine = "|cffffa033" .. ns.T(L("Aktif görev günlüğünde yok", "Not in active quest log")) .. "|r|cffcccccc" .. qTitle .. "|r"
	else
		reasonLine = "|cffffcc66" .. ns.T(L("Aktif görevlerle eşleşmedi (kontrol edin)", "Not matched in active quests (verify)")) .. "|r"
	end
	local d = StaticPopupDialogs["BAGFOREVER_DELETE_QUEST_ITEM"]
	d.text = ns.T(L("Bu görev eşyasını silmek istediğinizden emin misiniz?", "Are you sure you want to delete this quest item?"))
		.. "\n\n" .. itemLabel .. "\n" .. reasonLine
	d.button1 = ns.T(L("Sil", "Delete"))
	d.button2 = ns.T(L("İptal", "Cancel"))
	if StaticPopup_Show then
		local req = { bag = entry.bag, slot = entry.slot, itemID = entry.itemID }
		local ok, dialog = pcall(StaticPopup_Show, "BAGFOREVER_DELETE_QUEST_ITEM", nil, nil, req)
		if ok and dialog and dialog.SetFrameStrata then dialog:SetFrameStrata("FULLSCREEN_DIALOG") end
	end
end

StaticPopupDialogs["BAGFOREVER_DELETE_CHARACTER"] = {
	text = "",
	button1 = "Delete",
	button2 = "Cancel",
	OnAccept = function(_, req)
		if not req then return end
		if Store.deleteCharacter(req.realm, req.charKey) and ns.UI and ns.UI.onCharacterDeleted then
			ns.UI.onCharacterDeleted()
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function Core.askDeleteCharacter(c)
	if type(c) ~= "table" or not c.realm or not c.charKey then return end
	local d = StaticPopupDialogs["BAGFOREVER_DELETE_CHARACTER"]
	d.text = ns.T(L("Bu karakterin kayıtları silinsin mi?", "Delete the saved data of this character?"))
		.. "\n\n" .. ns.T(ns.colorizeClass(c.name, c.class)) .. " |cff888888(" .. ns.T(c.realm) .. ")|r\n\n"
		.. ns.T(L("Çanta, banka, ekipman ve posta bilgisi o karakterle oynadıkça yeniden kaydedilir. Ayarları ve rezerve slotları geri gelmez.",
			"Bags, bank, gear and mail are saved again as you play that character. Its settings and reserved slots do not come back."))
	d.button1 = ns.T(L("Sil", "Delete"))
	d.button2 = ns.T(L("İptal", "Cancel"))
	if StaticPopup_Show then
		local req = { realm = c.realm, charKey = c.charKey }
		local ok, dialog = pcall(StaticPopup_Show, "BAGFOREVER_DELETE_CHARACTER", nil, nil, req)
		if ok and dialog and dialog.SetFrameStrata then dialog:SetFrameStrata("FULLSCREEN_DIALOG") end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Debounced bag & bank updates

local function flushPendingBags(seq)
	if seq and seq ~= bagFlushSeq then return end
	local touchedInv, touchedBank = false, false
	local copy = {}
	for bag in pairs(pendingBags) do
		copy[#copy + 1] = bag
	end
	wipe(pendingBags)
	if #copy == 0 then return end

	Store.scanBagsBatch(copy)
	if ns.QuestClean and ns.QuestClean.invalidate then ns.QuestClean.invalidate() end
	for i = 1, #copy do
		if ns.isBankBag(copy[i]) then
			touchedBank = true
		else
			touchedInv = true
		end
	end

	if ns.UI then
		if touchedInv and ns.UI.refreshBags then ns.UI.refreshBags() end
		if touchedBank and ns.UI.refreshBank then ns.UI.refreshBank() end
		if (touchedInv or touchedBank) and ns.UI.refreshSearch then ns.UI.refreshSearch() end
		if touchedInv and ns.UI.refreshQuestClean then ns.UI.refreshQuestClean() end
	end
end

-- True trailing debounce: bursts of 50+ BAG_UPDATE events during C_Container.SortBags() coalesce into ONE UI redraw!
local function scheduleFlush(delay)
	bagFlushSeq = bagFlushSeq + 1
	local mySeq = bagFlushSeq
	local wait = delay or 0.12
	if sortCooldownUntil > now() then
		wait = math.max(wait, 0.30)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(wait, function() flushPendingBags(mySeq) end)
	else
		flushPendingBags(mySeq)
	end
end

function Core.markSortBurst()
	sortCooldownUntil = now() + 3.0
end

local function queueBag(bag)
	if not ns.isTrackedBag(bag) then return end
	pendingBags[bag] = true
	scheduleFlush(0.12)
end

local function queueAllBankBags()
	local bags = ns.getBankBags()
	for i = 1, #bags do
		queueBag(bags[i])
	end
end

-- ---------------------------------------------------------------------------------------------
-- Taint-free Blizzard bag & bank frame overrides (inspired by BagBrother/uiOverrides.lua)

local function shouldReplaceBagID(bag)
	if not db or type(bag) ~= "number" then return false end
	if ns.isBankBag(bag) then
		return (db.replaceBank and not Core.bankBypass) and true or false
	end
	return db.replaceBags and true or false
end

-- Holding Shift while talking to the banker opens Blizzard's own bank for that visit
-- (Forever's account bank and bank tab purchases live there).
local function bankBypassNow()
	if Core.bankBypass then return true end
	if IsShiftKeyDown and IsShiftKeyDown() then
		Core.bankBypass = true
	end
	return Core.bankBypass and true or false
end

local function syncBlizzardBagParents()
	if InCombatLockdown and InCombatLockdown() then return end
	local defaultParent = ContainerFrameContainer or UIParent
	local maxFrames = NUM_CONTAINER_FRAMES or 13
	for i = 1, maxFrames do
		local cf = _G["ContainerFrame" .. i]
		if cf and cf.SetParent and cf.GetID then
			local bag = cf:GetID()
			if shouldReplaceBagID(bag) then
				cf:SetParent(disabledParent)
			elseif cf:GetParent() == disabledParent then
				cf:SetParent(defaultParent)
			end
		end
	end
	-- Forever: with "Use Combined Bags" (or the gamepad UI) Blizzard opens one combined bag window instead.
	local combined = ContainerFrameCombinedBags
	if combined and combined.SetParent and disabledParent then
		if db and db.replaceBags then
			combined:SetParent(disabledParent)
		elseif combined:GetParent() == disabledParent then
			combined:SetParent(UIParent)
		end
	end
end
Core.syncBlizzardBagParents = syncBlizzardBagParents

local function installOverrides()
	if overridesInstalled or not hooksecurefunc then return end
	overridesInstalled = true

	local defaultParent = ContainerFrameContainer or UIParent
	disabledParent = CreateFrame("Frame", nil, defaultParent)
	disabledParent:SetAllPoints()
	disabledParent:Hide()

	tinyParent = CreateFrame("Frame", nil, UIParent)
	tinyParent:SetScale(0.001)

	local maxFrames = NUM_CONTAINER_FRAMES or 13
	for i = 1, maxFrames do
		local cf = _G["ContainerFrame" .. i]
		if cf and cf.SetID then
			pcall(hooksecurefunc, cf, "SetID", function(self, bag)
				if InCombatLockdown and InCombatLockdown() then return end
				if shouldReplaceBagID(bag) then
					self:SetParent(disabledParent)
				elseif self:GetParent() == disabledParent then
					self:SetParent(defaultParent)
				end
			end)
		end
	end

	local combined = ContainerFrameCombinedBags
	if combined and combined.HookScript then
		pcall(combined.HookScript, combined, "OnShow", function(self)
			if InCombatLockdown and InCombatLockdown() then return end
			if db and db.replaceBags and self:GetParent() ~= disabledParent then
				self:SetParent(disabledParent)
			end
		end)
	end

	local function stackHas(pattern)
		if not debugstack then return false end
		local ok, s = pcall(debugstack, 2, 8, 0)
		return ok and type(s) == "string" and s:find(pattern, 1, true) ~= nil
	end

	-- With separate bags, Forever's ToggleBackpack and ToggleBag(0) close an open backpack through CloseAllBags. The window
	-- closed by that hook must not be opened again by the toggle's own hook, which runs right after it.
	local closedAt
	local function justClosed()
		return closedAt ~= nil and closedAt == GetTime()
	end
	-- Blizzard's merchant window opens and closes the bags itself.
	local function leaveToPlayer(frame)
		return frame ~= nil and frame == MerchantFrame and not db.autoOpenAtVendor
	end

	if ToggleAllBags then
		pcall(hooksecurefunc, "ToggleAllBags", function()
			if not db.replaceBags or stackHas("Manager") then return end
			if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() end
		end)
	end
	if ToggleBackpack then
		pcall(hooksecurefunc, "ToggleBackpack", function()
			-- OpenAllBags opens the backpack through ToggleBackpack; its own hook below decides what our window does.
			if not db.replaceBags or justClosed() or stackHas("ToggleAllBags") or stackHas("OpenAllBags") or stackHas("Manager") then return end
			if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() end
		end)
	end
	if ToggleBag then
		pcall(hooksecurefunc, "ToggleBag", function(bag)
			if not shouldReplaceBagID(bag) then return end
			if stackHas("OpenBackpack") or stackHas("ToggleBackpack") or stackHas("ToggleAllBags") or stackHas("Manager") then return end
			if ns.isBankBag(bag) then
				if ns.UI and ns.UI.toggleBank then ns.UI.toggleBank() end
			elseif not justClosed() then
				if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() end
			end
		end)
	end
	if OpenAllBags then
		pcall(hooksecurefunc, "OpenAllBags", function(frame)
			if not db.replaceBags or leaveToPlayer(frame) then return end
			if ns.UI and ns.UI.showBags then ns.UI.showBags() end
		end)
	end
	if CloseAllBags then
		pcall(hooksecurefunc, "CloseAllBags", function(frame)
			if not db.replaceBags or leaveToPlayer(frame) then return end
			if ns.UI and ns.UI.hideBags and ns.UI.hideBags() then closedAt = GetTime() end
		end)
	end
	if ShowUIPanel then
		pcall(hooksecurefunc, "ShowUIPanel", function(panel)
			if not (panel and panel.GetName and panel:GetName() == "BankFrame") then return end
			if InCombatLockdown and InCombatLockdown() then return end
			if db.replaceBank and not bankBypassNow() then
				if not bankMoved then
					bankMoved = true
					bankOrigOnHide = panel:GetScript("OnHide")
				end
				panel:SetScript("OnHide", nil)
				panel:SetParent(tinyParent)
				if C_Timer and C_Timer.After then
					C_Timer.After(0, function()
						if not (InCombatLockdown and InCombatLockdown()) and panel:GetParent() == tinyParent then
							panel:SetParent(disabledParent)
						end
					end)
				end
			elseif bankMoved then
				-- Shift at the banker: put Blizzard's bank back on screen with its own OnHide.
				bankMoved = nil
				panel:SetScript("OnHide", bankOrigOnHide)
				bankOrigOnHide = nil
				panel:SetParent(UIParent)
			end
		end)
	end
	if HideUIPanel then
		pcall(hooksecurefunc, "HideUIPanel", function(panel)
			if panel and panel.GetName and panel:GetName() == "BankFrame" and db.replaceBank and not Core.bankBypass then
				if ns.UI and ns.UI.hideBank then ns.UI.hideBank() end
			end
		end)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Chat search & gold summary helpers

function Core.printSearch(query)
	query = strtrim(query or "")
	if query == "" then
		Print(L("Kullanım: /bagf <eşya adı>  (ör: /bagf silk)", "Usage: /bagf <item name>  (e.g. /bagf silk)"))
		return
	end
	local results = Store.searchAllCharacters(query)
	if #results == 0 then
		Print(L("Hiçbir karakterde eşleşen eşya bulunamadı: ", "No matching items found on any character: ") .. query)
		return
	end
	local curRealm = Store.current()
	local nowTs = (time and time()) or 0
	local maxShow = math.min(#results, 15)
	Print(string.format(L("'%s' için %d eşya bulundu:", "'%s': found %d item(s):"), query, #results))
	for i = 1, maxShow do
		local item = results[i]
		local _, _, _, hex = ns.qualityColor(item.quality)
		local itemTitle = "|c" .. hex .. "[" .. item.name .. "]|r"
		local parts = {}
		for j = 1, #item.entries do
			local e = item.entries[j]
			local mailTime
			if e.mail and e.mail > 0 and e.mailExp and nowTs > 0 then
				mailTime = P.formatMailTimeLeft(e.mailExp - nowTs, e.mailDel, L)
			end
			local _, locText = P.formatLocations(e.bags, e.bank, e.equip, e.mail, L, mailTime)
			local who = ns.colorizeClass(e.name, e.class)
			if not db.sameRealmOnly and e.realm ~= curRealm then
				who = who .. "(" .. e.realm .. ")"
			end
			parts[#parts + 1] = who .. " (" .. locText .. ")"
		end
		Print("  " .. itemTitle .. " x" .. item.total .. " — " .. table.concat(parts, ", "))
	end
	if #results > maxShow then
		Print(string.format(L("... ve %d eşya daha (/bagf ara %s ile pencereden gör)",
			"... and %d more (use /bagf search %s to view in window)"), #results - maxShow, query))
	end
end

function Core.printGold()
	local data = Store.getAllMoney()
	local curRealm = Store.current()
	Print(L("Karakter altın özeti:", "Character gold summary:"))
	for i = 1, #data.entries do
		local e = data.entries[i]
		local who = ns.colorizeClass(e.name, e.class)
		if not db.sameRealmOnly and e.realm ~= curRealm then
			who = who .. " (" .. e.realm .. ")"
		end
		local line = "  " .. who .. ": " .. P.formatMoney(e.money, true)
		if e.mailMoney and e.mailMoney > 0 then
			line = line .. " |cffaaaaaa(+ " .. P.formatMoney(e.mailMoney, true) .. " " .. L("Posta", "Mail") .. ")|r"
		end
		Print(line)
	end
	local totLine = L("Toplam: ", "Total: ") .. P.formatMoney(data.total, true)
	if data.totalMail and data.totalMail > 0 then
		totLine = totLine .. " |cffaaaaaa(+ " .. P.formatMoney(data.totalMail, true) .. " " .. L("Posta", "Mail") .. ")|r"
	end
	Print(totLine)
end

-- ---------------------------------------------------------------------------------------------
-- Slash commands (/bagf, /bagforever)

local function onSlash(raw)
	local clean = strtrim(raw or "")
	local cmd, rest = clean:match("^(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()
	rest = strtrim(rest or "")

	if cmd == "" then
		if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() else Print("v" .. ns.VERSION) end
	elseif cmd == "bank" or cmd == "banka" then
		if ns.UI and ns.UI.toggleBank then ns.UI.toggleBank() end
	elseif cmd == "mail" or cmd == "posta" then
		if ns.UI and ns.UI.toggleMail then ns.UI.toggleMail(rest) end
	elseif cmd == "search" or cmd == "find" or cmd == "ara" or cmd == "bul" then
		if ns.UI and ns.UI.openSearch then
			ns.UI.openSearch(rest)
		else
			Core.printSearch(rest)
		end
	elseif cmd == "gold" or cmd == "altin" or cmd == "para" then
		Core.printGold()
	elseif cmd == "sort" or cmd == "duzenle" then
		if ns.Sort and ns.Sort.run then
			local isBank = (rest == "bank" or rest == "banka")
			local useNative = (rest == "native" or rest == "fiziksel")
			ns.Sort.run(isBank, useNative)
		end
	elseif cmd == "deljunk" or cmd == "copsil" then
		if ns.Sort and ns.Sort.deleteNextCheapJunk then
			ns.Sort.deleteNextCheapJunk()
		end
	elseif cmd == "questclean" or cmd == "qc" or cmd == "gorevtemizle" or cmd == "gorev" then
		if ns.UI and ns.UI.toggleQuestClean then
			ns.UI.toggleQuestClean()
		end
	elseif cmd == "fiyat" or cmd == "price" then
		if rest == "" then
			Print(string.format(L("Mevcut ucuz çöp fiyat eşiği: %s (Akıllı Loot: %s). Değiştirmek için: /bagf fiyat 1s",
				"Current cheap junk price limit: %s (Smart Loot: %s). Change with: /bagf price 1s"),
				P.formatMoney(db.lootMinPrice or 50, true),
				db.lootFilterEnabled and L("Açık", "On") or L("Kapalı", "Off")))
		else
			local copper = P.parseMoneyInput(rest)
			if copper then
				db.lootMinPrice = copper
				if ns.UI and ns.UI.refreshAll then ns.UI.refreshAll() end
				Print(L("Ucuz çöp fiyat eşiği ayarlandı: ", "Cheap junk price limit set to: ") .. P.formatMoney(copper, true))
			else
				Print(L("Geçersiz fiyat. Örnek: /bagf fiyat 50c  veya  /bagf fiyat 1s", "Invalid price. Example: /bagf price 50c  or  /bagf price 1s"))
			end
		end
	elseif cmd == "loot" then
		if rest == "on" or rest == "ac" then
			db.lootFilterEnabled = true
		elseif rest == "off" or rest == "kapat" then
			db.lootFilterEnabled = false
		else
			db.lootFilterEnabled = not db.lootFilterEnabled
		end
		if ns.Sort and ns.Sort.syncAutoLoot then ns.Sort.syncAutoLoot() end
		Print(L("Akıllı Loot (eşik altı çöp alma): ", "Smart Loot (skip cheap junk): ")
			.. (db.lootFilterEnabled and L("Açık", "On") or L("Kapalı", "Off"))
			.. " (" .. P.formatMoney(db.lootMinPrice or 50, true) .. ")")
	elseif cmd == "repair" or cmd == "onar" then
		if rest == "on" or rest == "ac" then
			db.autoRepair = true
		elseif rest == "off" or rest == "kapat" then
			db.autoRepair = false
		else
			db.autoRepair = not db.autoRepair
		end
		Print(L("Satıcıda otomatik onarım: ", "Auto-repair at vendor: ")
			.. (db.autoRepair and L("Açık", "On") or L("Kapalı", "Off")))
	elseif cmd == "reserve" or cmd == "rezerv" or cmd == "rezerve" then
		if ns.Reserve and ns.Reserve.setEnabled then
			local on = not db.reserveEnabled
			if rest == "on" or rest == "ac" then on = true elseif rest == "off" or rest == "kapat" then on = false end
			ns.Reserve.setEnabled(on)
		end
	elseif cmd == "minimap" then
		local on = db.showMinimap == false
		if rest == "on" or rest == "ac" then on = true elseif rest == "off" or rest == "kapat" then on = false end
		if ns.UI and ns.UI.setMinimapShown then ns.UI.setMinimapShown(on) end
		Print(L("Minimap düğmesi: ", "Minimap button: ") .. (on and L("Açık", "On") or L("Kapalı", "Off")))
	elseif cmd == "options" or cmd == "config" or cmd == "ayar" or cmd == "settings" then
		if ns.UI and ns.UI.toggleSettings then ns.UI.toggleSettings() end
	elseif cmd == "lang" or cmd == "dil" then
		if rest == "tr" or rest == "en" then
			db.lang, ns.lang = rest, rest
			ns.setBindingNames()
			Core.askReload()
		else
			Print(L("Kullanım: /bagf lang tr | en", "Usage: /bagf lang tr | en"))
		end
	elseif cmd == "harf" then
		db.realLetters = not db.realLetters
		ns.realLetters = db.realLetters
		Print(L("Gerçek Türkçe harfler: ", "Native Turkish letters: ") .. tostring(db.realLetters))
		if ns.UI and ns.UI.refreshAll then ns.UI.refreshAll() end
	elseif cmd == "cols" or cmd == "sutun" then
		local n = tonumber(rest)
		if n and n >= 6 and n <= 16 then
			db.columns = math.floor(n)
			if ns.UI and ns.UI.refreshBags then ns.UI.refreshBags(true) end
			Print(L("Çanta sütun sayısı: ", "Bag columns: ") .. db.columns)
		else
			Print(L("Kullanım: /bagf cols 6-16", "Usage: /bagf cols 6-16"))
		end
	elseif cmd == "log" then
		local list = (db and db.log) or {}
		if #list == 0 then
			Print(L("Log boş.", "Log is empty."))
		else
			local start = math.max(1, #list - 19)
			for i = start, #list do Print(list[i]) end
		end
	elseif cmd == "reset" then
		db.bagPos, db.bankPos, db.searchPos, db.mailPos, db.questCleanPos = nil, nil, nil, nil, nil
		if ns.UI and ns.UI.resetPositions then ns.UI.resetPositions() end
		Print(L("Pencere konumları sıfırlandı.", "Window positions reset."))
	elseif cmd == "help" or cmd == "yardim" then
		Print(L("/bagf — çanta | /bagf bank — banka | /bagf posta — posta kutusu & kalan gün | /bagf gorevtemizle — eski görev eşyaları | /bagf sort — düzenle | /bagf rezerv — rezerve slot koruması | /bagf copsil — ucuz çöp sil | /bagf loot — akıllı loot | /bagf fiyat 1s — eşik | /bagf ara [isim] | /bagf gold | /bagf minimap — minimap düğmesini gizle / göster | /bagf lang tr|en",
			"/bagf — bags | /bagf bank — bank | /bagf mail — mailbox & days left | /bagf questclean — stale quest items | /bagf sort — sort | /bagf reserve — reserved slot protection | /bagf deljunk — delete cheap junk | /bagf loot — smart loot | /bagf price 1s — limit | /bagf search [name] | /bagf gold | /bagf minimap — hide / show the minimap button | /bagf lang tr|en"))
	else
		-- Any other text searches directly across all characters in chat!
		Core.printSearch(clean)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Startup & Events

on("PLAYER_LOGIN", function()
	if type(BagForeverDB) ~= "table" then BagForeverDB = {} end
	local account = BagForeverDB
	copyDefaults(account, ns.SHARED_DEFAULTS)
	-- One-time reset for earlier checkbox label that inverted realLetters
	if not account.glyphFixV1 then
		account.realLetters = false
		account.glyphFixV1 = true
	end
	-- One-time reset so Keyring starts collapsed and opens when clicked in the bag bar
	if not account.keyringDefaultOffV1 then
		account.showKeyring = nil
		account.keyringDefaultOffV1 = true
	end
	-- One-time enable for 2-second auto-close of empty/skipped loot windows
	if not account.lootClose2sV1 then
		account.lootCloseSkipped = nil
		account.lootClose2sV1 = true
	end
	db = openSettings(account, Store.openCharacter(account))
	-- Always replace Blizzard bags & bank (checkboxes intentionally removed)
	db.replaceBags = true
	db.replaceBank = true
	ns.lang = db.lang
	ns.realLetters = db.realLetters
	ns.setBindingNames()

	Store.init(db)
	if ns.QuestClean and ns.QuestClean.init then ns.QuestClean.init(db) end
	if ns.Reserve and ns.Reserve.init then ns.Reserve.init(db) end
	if ns.Sort and ns.Sort.init then ns.Sort.init(db) end
	if ns.Tooltip and ns.Tooltip.init then ns.Tooltip.init(db) end
	installOverrides()
	if SendMail and hooksecurefunc then
		pcall(hooksecurefunc, "SendMail", function(recipient, subject)
			Store.onSendMail(recipient, subject)
		end)
	end

	on("ADDON_ACTION_BLOCKED", function(...) onBlocked("BLOCKED", ...) end)
	on("ADDON_ACTION_FORBIDDEN", function(...) onBlocked("FORBIDDEN", ...) end)

	on("BAG_UPDATE", function(bag) queueBag(bag) end)
	on("BAG_CLOSED", function(bag) queueBag(bag) end)
	on("BAG_UPDATE_DELAYED", function()
		scheduleFlush(0.15)
		if ns.Reserve and ns.Reserve.onItemsChanged then ns.Reserve.onItemsChanged() end
	end)
	on("ITEM_LOCK_CHANGED", function(bag, slot)
		if ns.UI and ns.UI.refreshLocks then ns.UI.refreshLocks(bag, slot) end
	end)
	on("BAG_UPDATE_COOLDOWN", function()
		if ns.UI and ns.UI.refreshCooldowns then ns.UI.refreshCooldowns() end
	end)

	on("BANKFRAME_OPENED", function()
		Store.atBank = true
		if ns.Reserve and ns.Reserve.update then ns.Reserve.update(false) end
		Store.scanBank()
		local bypass = bankBypassNow()
		local r, ck = Store.current()
		local bp, bf, bc, bl = Store.getBankSlotPurchaseInfo(r, ck)
		log("BANKFRAME_OPENED" .. (bypass and " (Shift: Blizzard bank)" or "")
			.. " slots=" .. tostring(bp) .. " full=" .. tostring(bf) .. " cost=" .. tostring(bc) .. " live=" .. tostring(bl))
		if bypass then
			if ns.UI and ns.UI.showBags then ns.UI.showBags() end
		elseif ns.UI and ns.UI.onBankOpened then
			ns.UI.onBankOpened()
		end
	end)
	on("PLAYERBANKSLOTS_CHANGED", function()
		if Store.atBank then queueAllBankBags() end
	end)
	local function onBankBagSlotsChanged()
		if Store.atBank then
			Store.scanBank()
			if ns.UI and ns.UI.refreshBank then ns.UI.refreshBank(true) end
		end
	end
	on("PLAYERBANKBAGSLOTS_CHANGED", onBankBagSlotsChanged)
	on("BAG_CONTAINER_UPDATE", onBankBagSlotsChanged)
	on("BANK_TABS_CHANGED", onBankBagSlotsChanged)
	on("BANK_TAB_SETTINGS_UPDATED", onBankBagSlotsChanged)
	on("BANK_BAG_SLOT_FLAGS_UPDATED", onBankBagSlotsChanged)
	local function setReserveOpen(field, open)
		if ns.Reserve and ns.Reserve.setOpen then ns.Reserve.setOpen(field, open) end
	end
	on("AUCTION_HOUSE_SHOW", function() setReserveOpen("atAuction", true) end)
	on("AUCTION_HOUSE_CLOSED", function() setReserveOpen("atAuction", false) end)

	on("BANKFRAME_CLOSED", function()
		if Store.atBank then Store.scanBank() end
		Store.atBank = false
		if ns.Reserve and ns.Reserve.update then ns.Reserve.update(false) end
		Core.bankBypass = false
		log("BANKFRAME_CLOSED")
		if ns.UI and ns.UI.onBankClosed then ns.UI.onBankClosed() end
	end)

	on("PLAYER_EQUIPMENT_CHANGED", function(slot)
		Store.scanEquipSlot(slot)
		if ns.Reserve and ns.Reserve.onItemsChanged then ns.Reserve.onItemsChanged() end
		if ns.UI and ns.UI.refreshSearch then ns.UI.refreshSearch() end
	end)
	on("PLAYER_MONEY", function()
		Store.scanMoney()
		if ns.UI and ns.UI.refreshMoney then ns.UI.refreshMoney() end
	end)
	on("PLAYER_LEVEL_UP", function(level)
		Store.scanLevel(level)
	end)
	on("MAIL_INBOX_UPDATE", function()
		Store.mailInboxReady = true
		Store.scanMail()
		if ns.UI and ns.UI.refreshSearch then ns.UI.refreshSearch() end
		if ns.UI and ns.UI.refreshMail then ns.UI.refreshMail() end
	end)
	on("MAIL_SEND_SUCCESS", function()
		Store.onMailSendSuccess()
		if ns.UI and ns.UI.refreshSearch then ns.UI.refreshSearch() end
		if ns.UI and ns.UI.refreshMail then ns.UI.refreshMail() end
	end)
	on("MAIL_FAILED", function()
		Store.onMailFailed()
	end)
	on("GET_ITEM_INFO_RECEIVED", function(itemID, success)
		-- Fill in names for items we already keep; never add every item the client sees (AH, chat, other addons).
		if success and itemID and db.items and db.items[tonumber(itemID)] then
			Store.rememberItem(itemID)
			if not itemInfoPending then
				itemInfoPending = true
				local finish = function()
					itemInfoPending = false
					if ns.UI and ns.UI.onItemInfoReceived then ns.UI.onItemInfoReceived() end
				end
				if C_Timer and C_Timer.After then
					C_Timer.After(0.25, finish)
				else
					finish()
				end
			end
		end
	end)
	on("LOOT_OPENED", function()
		if ns.Sort and ns.Sort.onLootOpened then ns.Sort.onLootOpened() end
	end)
	on("LOOT_CLOSED", function()
		if ns.Sort and ns.Sort.onLootClosed then ns.Sort.onLootClosed() end
	end)
	local questRefreshSeq = 0
	local function onQuestStateChanged()
		if ns.QuestClean and ns.QuestClean.invalidate then ns.QuestClean.invalidate() end
		questRefreshSeq = questRefreshSeq + 1
		local mySeq = questRefreshSeq
		local finish = function()
			if mySeq ~= questRefreshSeq then return end
			if ns.UI and ns.UI.refreshBags then ns.UI.refreshBags(false) end
			if ns.UI and ns.UI.refreshQuestClean then ns.UI.refreshQuestClean() end
		end
		if C_Timer and C_Timer.After then
			C_Timer.After(0.25, finish)
		else
			finish()
		end
	end
	on("QUEST_LOG_UPDATE", onQuestStateChanged)
	on("QUEST_ACCEPTED", onQuestStateChanged)
	on("QUEST_TURNED_IN", onQuestStateChanged)
	on("QUEST_REMOVED", onQuestStateChanged)
	on("PLAYER_LOGOUT", function()
		if ns.Sort and ns.Sort.restoreAutoLoot then ns.Sort.restoreAutoLoot() end
	end)
	on("PLAYER_REGEN_DISABLED", function()
		if ns.Sort and ns.Sort.stop then ns.Sort.stop() end
	end)

	-- Auto-open / auto-close convenience hooks (only outside combat)
	on("MERCHANT_SHOW", function()
		setReserveOpen("atMerchant", true)
		if ns.UI and ns.UI.viewCurrent then ns.UI.viewCurrent() end
		if db.replaceBags and db.autoOpenAtVendor and ns.UI and ns.UI.showBags then ns.UI.showBags() end
		if db.autoSellJunk and ns.Sort and ns.Sort.sellAllJunk then ns.Sort.sellAllJunk() end
		if db.autoRepair and ns.Sort and ns.Sort.repairAll then ns.Sort.repairAll() end
	end)
	on("MERCHANT_CLOSED", function()
		setReserveOpen("atMerchant", false)
		if db.replaceBags and db.autoOpenAtVendor and ns.UI and ns.UI.hideBags then ns.UI.hideBags() end
	end)
	on("MAIL_SHOW", function()
		Store.atMail = true
		Store.mailInboxReady = false
		if db.replaceBags and db.autoOpenAtMail and ns.UI and ns.UI.showBags then ns.UI.showBags() end
	end)
	on("MAIL_CLOSED", function()
		if Store.atMail and Store.mailInboxReady then
			Store.scanMail()
		end
		Store.atMail = false
		Store.mailInboxReady = false
		if ns.UI and ns.UI.refreshMail then ns.UI.refreshMail() end
		if db.replaceBags and db.autoOpenAtMail and ns.UI and ns.UI.hideBags then ns.UI.hideBags() end
	end)
	on("TRADE_SHOW", function()
		if db.replaceBags and db.autoOpenAtTrade and ns.UI and ns.UI.showBags then ns.UI.showBags() end
	end)
	on("TRADE_CLOSED", function()
		if db.replaceBags and db.autoOpenAtTrade and ns.UI and ns.UI.hideBags then ns.UI.hideBags() end
	end)
	local warnedMail = false
	on("PLAYER_ENTERING_WORLD", function()
		Store.scanInventoryBags()
		Store.enableNewItemTracking()
		Store.scanMoney()
		syncBlizzardBagParents()
		if ns.UI and ns.UI.init then ns.UI.init(db) end
		if not warnedMail then
			warnedMail = true
			local exp = Store.getExpiringMailSummary(3)
			if exp and exp.count > 0 then
				local parts = {}
				for i = 1, math.min(#exp.chars, 4) do
					local c = exp.chars[i]
					local tStr = P.formatTimeLeftColored(c.minSecondsLeft, L)
					parts[#parts + 1] = ns.colorizeClass(c.name, c.class) .. " (" .. tStr .. ")"
				end
				Print(L("Süresi dolmak üzere olan postalar: ", "Expiring mail alert: ")
					.. table.concat(parts, ", ")
					.. L(" — görmek için /bagf posta", " — view with /bagf mail"))
			end
		end
	end)

	SLASH_BAGFOREVER1 = "/bagf"
	SLASH_BAGFOREVER2 = "/bagforever"
	SlashCmdList["BAGFOREVER"] = onSlash
	log("PLAYER_LOGIN v" .. ns.VERSION)
end)

function BagForever_Toggle()
	if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() end
end

function BagForever_ToggleBank()
	if ns.UI and ns.UI.toggleBank then ns.UI.toggleBank() end
end

function BagForever_ToggleMail()
	if ns.UI and ns.UI.toggleMail then ns.UI.toggleMail() end
end

function BagForever_ToggleSearch()
	if ns.UI and ns.UI.toggleSearch then ns.UI.toggleSearch() end
end

function BagForever_SortBags()
	if ns.Sort and ns.Sort.run then ns.Sort.run(false) end
end

function BagForever_DeleteCheapJunk()
	if ns.Sort and ns.Sort.deleteNextCheapJunk then ns.Sort.deleteNextCheapJunk() end
end

function BagForever_ToggleQuestClean()
	if ns.UI and ns.UI.toggleQuestClean then ns.UI.toggleQuestClean() end
end

function BagForever_OnAddonCompartmentClick(_, button)
	if button == "RightButton" then
		if ns.UI and ns.UI.toggleSearch then ns.UI.toggleSearch() end
	else
		if ns.UI and ns.UI.toggleBags then ns.UI.toggleBags() end
	end
end
