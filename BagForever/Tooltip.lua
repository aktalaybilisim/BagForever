local ADDON, ns = ...
local L = ns.L
local P = ns.Parser

-- Injects cross-character item counts into item tooltips (Forever 1.60.x & Classic Era 1.15.x).
local Tooltip = {}
ns.Tooltip = Tooltip

local db
local hookedTips = {}
local addedToTip = {}
local installed = false

local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

function Tooltip.appendCounts(tip, link, itemID)
	if not tip or not db or not db.showTooltips then return end
	if addedToTip[tip] then return end
	if isSecret(link) or isSecret(itemID) then return end

	if not itemID and link then
		itemID = P.parseItemLink(link)
	end
	itemID = tonumber(itemID)
	if not itemID or itemID <= 0 or itemID == ns.HEARTHSTONE_ID then return end

	local counts = ns.Store.getItemCounts(itemID)
	local staleInfo = (db.markStaleQuestItems ~= false) and ns.QuestClean and ns.QuestClean.getStaleInfoForItem
		and ns.QuestClean.getStaleInfoForItem(itemID) or nil
	if (not counts or counts.total <= 0) and not staleInfo then return end

	-- Only items some character owns are remembered, so the saved file does not grow with every hover.
	if link and counts and counts.total > 0 then
		ns.Store.rememberItem(itemID, link)
	end

	local curRealm = ns.Store.current()
	local nowTs = (time and time()) or 0
	tip:AddLine(" ")
	tip:AddLine("|cff69ccf0Bag Forever|r")

	if staleInfo then
		local qTitle = staleInfo.questName and (" — " .. ns.T(staleInfo.questName)) or ""
		if staleInfo.status == "completed" then
			tip:AddLine("|cffff5555" .. ns.T(L("Görev tamamlandı", "Quest completed")) .. qTitle .. "|r |cffaaaaaa("
				.. ns.T(L("silinebilir", "safe to delete")) .. ")|r")
		elseif staleInfo.status == "abandoned" then
			tip:AddLine("|cffffa033" .. ns.T(L("Aktif görev günlüğünde yok", "Not in active quest log")) .. qTitle .. "|r")
		else
			tip:AddLine("|cffffcc66" .. ns.T(L("Aktif görevlerle eşleşmedi", "Not matched in active quests")) .. "|r |cffaaaaaa("
				.. ns.T(L("kontrol edin", "verify")) .. ")|r")
		end
	end

	if counts and counts.entries then
		for i = 1, #counts.entries do
			local e = counts.entries[i]
			local mailTime
			if e.mail and e.mail > 0 and e.mailExp and nowTs > 0 then
				mailTime = P.formatMailTimeLeft(e.mailExp - nowTs, e.mailDel, L)
			end
			local _, locText = P.formatLocations(e.bags, e.bank, e.equip, e.mail, L, mailTime)
			local who = ns.colorizeClass(ns.T(e.name), e.class)
			if not db.sameRealmOnly and e.realm and e.realm ~= curRealm then
				who = who .. " |cff999999(" .. ns.T(e.realm) .. ")|r"
			end
			tip:AddDoubleLine(who, "|cffffffff" .. ns.T(locText) .. "|r")
		end

		if #counts.entries > 1 then
			tip:AddDoubleLine("|cffffd100" .. ns.T(L("Toplam", "Total")) .. "|r", "|cffffffff" .. tostring(counts.total) .. "|r")
		end
	end

	addedToTip[tip] = true
	if tip.Show then pcall(tip.Show, tip) end
end

local function onTooltipItem(tip, data)
	if not tip then return end
	local link, itemID
	if type(data) == "table" and data.id and not isSecret(data.id) then
		itemID = data.id
	end
	if tip.GetItem then
		local ok, _, itemLink, id = pcall(tip.GetItem, tip)
		if ok then
			if not isSecret(itemLink) and type(itemLink) == "string" then link = itemLink end
			if not itemID and not isSecret(id) then itemID = id end
		end
	elseif TooltipUtil and TooltipUtil.GetDisplayedItem then
		local ok, _, itemLink, id = pcall(TooltipUtil.GetDisplayedItem, tip)
		if ok then
			if not isSecret(itemLink) and type(itemLink) == "string" then link = itemLink end
			if not itemID and not isSecret(id) then itemID = id end
		end
	end
	if link or itemID then
		Tooltip.appendCounts(tip, link, itemID)
	end
end

local function hookClassicTooltip(tip)
	if not tip or hookedTips[tip] then return end
	if tip.IsForbidden then
		local ok, forb = pcall(tip.IsForbidden, tip)
		if ok and forb then return end
	end
	hookedTips[tip] = true

	if tip.HookScript then
		pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) addedToTip[self] = nil end)
		pcall(tip.HookScript, tip, "OnTooltipSetItem", function(self) onTooltipItem(self) end)
	end
	if hooksecurefunc then
		if tip.SetQuestItem and GetQuestItemLink then
			pcall(hooksecurefunc, tip, "SetQuestItem", function(self, qType, index)
				local ok, l = pcall(GetQuestItemLink, qType, index)
				if ok and l then Tooltip.appendCounts(self, l) end
			end)
		end
		if tip.SetQuestLogItem and GetQuestLogItemLink then
			pcall(hooksecurefunc, tip, "SetQuestLogItem", function(self, qType, index)
				local ok, l = pcall(GetQuestLogItemLink, qType, index)
				if ok and l then Tooltip.appendCounts(self, l) end
			end)
		end
		if tip.SetTradeSkillItem and GetTradeSkillItemLink then
			pcall(hooksecurefunc, tip, "SetTradeSkillItem", function(self, skill, reagent)
				local link
				if reagent and GetTradeSkillReagentItemLink then
					local ok, l = pcall(GetTradeSkillReagentItemLink, skill, reagent)
					if ok then link = l end
				else
					local ok, l = pcall(GetTradeSkillItemLink, skill)
					if ok then link = l end
				end
				if link then Tooltip.appendCounts(self, link) end
			end)
		end
		if tip.SetCraftItem and GetCraftReagentItemLink then
			pcall(hooksecurefunc, tip, "SetCraftItem", function(self, ...)
				local ok, l = pcall(GetCraftReagentItemLink, ...)
				if ok and l then Tooltip.appendCounts(self, l) end
			end)
		end
	end
end

function Tooltip.init(savedDb)
	db = savedDb
	if installed then return end
	installed = true

	if C_TooltipInfo and TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tip, data)
			addedToTip[tip] = nil
			onTooltipItem(tip, data)
		end)
		return
	end

	local tips = { GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }
	for i = 1, #tips do
		hookClassicTooltip(tips[i])
	end
end
