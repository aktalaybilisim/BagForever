local ADDON, ns = ...
local L = ns.L
local P = ns.Parser
local Store = ns.Store

-- 100% Native Blizzard WoW UI: PortraitFrameTemplate, InsetFrameTemplate, UIPanelButtonTemplate,
-- SearchBoxTemplate, and native ItemButton (ContainerFrameItemButtonTemplate / BankItemButtonGenericTemplate).
local UI = {}
ns.UI = UI

local db
local initialized = false
local viewRealm, viewCharKey
local bagWin, bankWin, searchWin, mailWin, questCleanWin, settingsWin, charMenu, minimapBtn
local dummyBtn
local searchQuery = ""
local layoutPendingAfterCombat = false

local LOGO_TEX = "Interface\\AddOns\\BagForever\\Media\\Logo"
local SORT_TEX = "Interface\\AddOns\\BagForever\\Media\\Sort"
local RESERVE_TEX = "Interface\\AddOns\\BagForever\\Media\\Reserve"
local EMPTY_SLOT_TEX = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"

local DIALOG_BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true,
	tileSize = 32,
	edgeSize = 24,
	insets = { left = 6, right = 6, top = 6, bottom = 6 },
}

-- ---------------------------------------------------------------------------------------------
-- Native WoW UI Helpers (every displayed string passes through ns.T)

local function inCombat()
	return InCombatLockdown and InCombatLockdown()
end

local function setText(obj, s)
	if obj and obj.SetText then obj:SetText(ns.T(tostring(s or ""))) end
end

local function setWindowTitle(win, titleStr)
	local safe = ns.T(tostring(titleStr or ""))
	if win.SetTitle then
		pcall(win.SetTitle, win, safe)
	elseif win.TitleText then
		win.TitleText:SetText(safe)
	elseif win._fallbackTitle then
		win._fallbackTitle:SetText(safe)
	end
end

local function createBlizzardWindow(name, width, height, saveKey)
	local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "PortraitFrameTemplate")
	if not ok or not f then
		ok, f = pcall(CreateFrame, "Frame", name, UIParent, "BasicFrameTemplateWithInset")
	end
	if not ok or not f then
		local tpl = BackdropTemplateMixin and "BackdropTemplate" or nil
		f = CreateFrame("Frame", name, UIParent, tpl)
		if f.SetBackdrop then f:SetBackdrop(DIALOG_BACKDROP) end
		local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t:SetPoint("TOP", 0, -10)
		f._fallbackTitle = t
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		f.CloseButton = close
	end

	f:SetSize(width, height)
	f:SetClampedToScreen(true)
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)

	-- Set our circular portrait icon on PortraitFrameTemplate
	if f.SetPortraitToAsset then
		pcall(f.SetPortraitToAsset, f, LOGO_TEX)
	elseif f.portrait and SetPortraitToTexture then
		pcall(SetPortraitToTexture, f.portrait, LOGO_TEX)
	elseif name and _G[name .. "Portrait"] and SetPortraitToTexture then
		pcall(SetPortraitToTexture, _G[name .. "Portrait"], LOGO_TEX)
	end

	-- Invisible drag handle across the Blizzard title bar
	local drag = CreateFrame("Frame", nil, f)
	drag:SetPoint("TOPLEFT", 50, 0)
	drag:SetPoint("TOPRIGHT", -30, 0)
	drag:SetHeight(26)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function()
		if not inCombat() then f:StartMoving() end
	end)
	-- Also when a fight began during the drag: the window is not protected, and would stick to the mouse.
	drag:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		if db and saveKey and f.GetPoint then
			local point, _, relPoint, x, y = f:GetPoint()
			if point then
				db[saveKey] = { point = point, rel = relPoint or point, x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
			end
		end
	end)
	f._dragHandle = drag

	if name and UISpecialFrames then
		tinsert(UISpecialFrames, name)
	end
	return f
end

local function createInset(parent)
	local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
	if not ok or not inset then
		inset = CreateFrame("Frame", nil, parent)
		local bg = inset:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.45)
	end
	return inset
end

local function restorePosition(f, saveKey, defPoint, defX, defY)
	if inCombat() then return end
	f:ClearAllPoints()
	local pos = db and saveKey and db[saveKey]
	if type(pos) == "table" and pos.point then
		f:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
	else
		f:SetPoint(defPoint or "CENTER", UIParent, defPoint or "CENTER", defX or 0, defY or 0)
	end
end

local function createButton(parent, width, height, label, onClick, tipText)
	local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
	if not ok or not b then
		b = CreateFrame("Button", nil, parent)
	end
	b:SetSize(width, height or 22)
	setText(b, label)
	if onClick then b:SetScript("OnClick", onClick) end
	if tipText then
		b:SetScript("OnEnter", function(self)
			if GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(ns.T(tipText), 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function()
			if GameTooltip then GameTooltip:Hide() end
		end)
	end
	return b
end

-- Forever sells bank tabs only to its own code: C_Bank.PurchaseBankTab is forbidden from an addon, also behind a click.
-- Blizzard ships a button template for addons that opens its purchase popup, so one lies over ours and takes the click.
-- Never set its OnClick: the purchase would be ours again, and blocked. Nil on Classic Era, where PurchaseSlot is free.
local BUY_TAB_TEMPLATE = "BankPanelPurchaseButtonScriptTemplate"
local function coverWithBuyTabButton(owner)
	if owner._buyTabBtn then return owner._buyTabBtn end
	local bankType = Enum and Enum.BankType and Enum.BankType.Character
	if bankType == nil or not (C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo(BUY_TAB_TEMPLATE)) then
		return nil
	end
	local cover = CreateFrame("Button", nil, owner, BUY_TAB_TEMPLATE)
	cover:SetAttribute("overrideBankType", bankType)
	cover:SetAllPoints(owner)
	-- The button below keeps its look and its tooltip.
	local function pass(event)
		local fn = owner:GetScript(event)
		if fn then fn(owner) end
	end
	cover:SetScript("OnEnter", function() owner:LockHighlight(); pass("OnEnter") end)
	cover:SetScript("OnLeave", function() owner:UnlockHighlight(); pass("OnLeave") end)
	cover:SetScript("OnHide", function() owner:UnlockHighlight() end)
	owner._buyTabBtn = cover
	return cover
end

-- Native WoW Slot Icon Button (Style A: crisp 22x22 WoW icon inside Blizzard's metallic UI-Quickslot2 frame)
local function createIconButton(parent, size, texturePath, onClick, tipTitle, tipBody)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local tex = b:CreateTexture(nil, "ARTWORK")
	tex:SetPoint("TOPLEFT", 1, -1)
	tex:SetPoint("BOTTOMRIGHT", -1, 1)
	tex:SetTexture(texturePath)
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b._tex = tex

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetPoint("CENTER", 0, 0)
	border:SetSize(math.floor(size * 1.73), math.floor(size * 1.73))
	border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
	b._border = border

	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

	if onClick then b:SetScript("OnClick", onClick) end
	if tipTitle then
		b:SetScript("OnEnter", function(self)
			if GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine(ns.T(tipTitle), 1, 0.82, 0)
				if tipBody then
					local body = type(tipBody) == "function" and tipBody() or tipBody
					if body and body ~= "" then GameTooltip:AddLine(ns.T(body), 1, 1, 1, true) end
				end
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function()
			if GameTooltip then GameTooltip:Hide() end
		end)
	end
	return b
end

local searchCounter = 0
local function createSearchBox(parent, width, placeholder, onChanged, tipText)
	searchCounter = searchCounter + 1
	local name = "BagForeverSearchBox" .. searchCounter
	local ok, box = pcall(CreateFrame, "EditBox", name, parent, "SearchBoxTemplate")
	if not ok or not box then
		ok, box = pcall(CreateFrame, "EditBox", name, parent, "InputBoxTemplate")
	end
	if not ok or not box then
		box = CreateFrame("EditBox", name, parent)
	end
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	if box.Instructions then
		setText(box.Instructions, placeholder)
	end
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	local function handleChange(self)
		if self._fixingText then return end
		local raw = self:GetText() or ""
		local safe = ns.T(raw)
		if safe ~= raw then
			local cur = self.GetCursorPosition and self:GetCursorPosition() or #raw
			local fixedPrefix = ns.T(raw:sub(1, cur))
			self._fixingText = true
			self:SetText(safe)
			if self.SetCursorPosition then self:SetCursorPosition(#fixedPrefix) end
			self._fixingText = false
			raw = safe
		end
		if onChanged then onChanged(raw) end
	end
	if box.HookScript then
		box:HookScript("OnTextChanged", handleChange)
	else
		box:SetScript("OnTextChanged", handleChange)
	end
	if tipText then
		local onEnter = function(self)
			if GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine(ns.T(L("Akıllı Arama Etiketleri", "Smart Search Filters")), 1, 0.82, 0)
				GameTooltip:AddLine(ns.T(tipText), 1, 1, 1, true)
				GameTooltip:Show()
			end
		end
		local onLeave = function()
			if GameTooltip then GameTooltip:Hide() end
		end
		if box.HookScript then
			box:HookScript("OnEnter", onEnter)
			box:HookScript("OnLeave", onLeave)
		else
			box:SetScript("OnEnter", onEnter)
			box:SetScript("OnLeave", onLeave)
		end
	end
	return box
end

local function getViewedChar()
	local curRealm, curKey = Store.current()
	if not viewRealm or not viewCharKey or not Store.getCharData(viewRealm, viewCharKey) then
		viewRealm, viewCharKey = curRealm, curKey
	end
	return viewRealm, viewCharKey, Store.getCharData(viewRealm, viewCharKey)
end

-- ---------------------------------------------------------------------------------------------
-- Safe offline overlay button (prevents accidental live item use when inspecting alts/offline bank)

local function ensureDummy()
	if dummyBtn then return dummyBtn end
	dummyBtn = CreateFrame("Button", "BagForeverDummySlot", UIParent)
	dummyBtn:SetFrameStrata("TOOLTIP")
	dummyBtn:RegisterForClicks("AnyUp")
	dummyBtn:Hide()

	local function showCachedTip(self)
		local target = self._target
		local info = target and target._info
		if not GameTooltip then return end
		if not (info and info.link) then
			-- An empty saved slot: hide the live tooltip the template just showed for this bag/slot.
			GameTooltip:Hide()
			return
		end
		-- Own the tooltip ourselves: the template's UpdateTooltip would swap in the live item at this slot.
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		if target.LockHighlight then pcall(target.LockHighlight, target) end
		pcall(GameTooltip.SetHyperlink, GameTooltip, info.link)
		GameTooltip:Show()
	end

	dummyBtn:SetScript("OnShow", showCachedTip)
	dummyBtn:SetScript("OnEnter", showCachedTip)
	dummyBtn:SetScript("OnClick", function(self)
		local target = self._target
		local info = target and target._info
		if info and info.link and HandleModifiedItemClick then
			pcall(HandleModifiedItemClick, info.link)
		end
	end)
	dummyBtn:SetScript("OnLeave", function(self)
		local target = self._target
		if target and target.UnlockHighlight then pcall(target.UnlockHighlight, target) end
		if GameTooltip then GameTooltip:Hide() end
		self._target = nil
		self:Hide()
	end)
	return dummyBtn
end

local function attachDummy(slotBtn)
	local d = ensureDummy()
	d._target = slotBtn
	d:SetParent(slotBtn)
	d:ClearAllPoints()
	d:SetAllPoints(slotBtn)
	d:SetFrameLevel((slotBtn:GetFrameLevel() or 1) + 5)
	d:Show()
end

-- ---------------------------------------------------------------------------------------------
-- Native Blizzard Item Slot Buttons (ItemButton + ContainerFrameItemButtonTemplate)

local slotCounter = 0

local function createSlotButton(proxy, bag, slot)
	slotCounter = slotCounter + 1
	local name = "BagForeverSlot" .. slotCounter
	local tpl = (ns.BANK_BAG and bag == ns.BANK_BAG and "BankItemButtonGenericTemplate") or "ContainerFrameItemButtonTemplate"
	local ok, btn = pcall(CreateFrame, "ItemButton", name, proxy, tpl)
	if not ok or not btn then
		ok, btn = pcall(CreateFrame, "Button", name, proxy, tpl)
	end
	if not ok or not btn then
		btn = CreateFrame("Button", name, proxy)
	end
	btn:SetID(slot)
	if btn.SetBagID then pcall(btn.SetBagID, btn, bag) end
	btn._bag = bag
	btn._slot = slot
	btn._proxy = proxy

	-- Keep Blizzard's template from fighting our managed updates
	btn:SetScript("OnEvent", nil)
	btn:SetScript("OnShow", nil)

	-- Hide Blizzard glow/badge overlays that default to visible or cause unwanted tinting
	if btn.NewItemTexture then btn.NewItemTexture:Hide() end
	if btn.BattlepayItemTexture then btn.BattlepayItemTexture:Hide() end
	if btn.JunkIcon then btn.JunkIcon:Hide() end
	if btn.IconQuestTexture then btn.IconQuestTexture:Hide() end
	if btn.UpgradeIcon then btn.UpgradeIcon:Hide() end
	if btn.IconOverlay then btn.IconOverlay:Hide() end
	if btn.flashAnim and btn.flashAnim.Stop then pcall(btn.flashAnim.Stop, btn.flashAnim) end
	if btn.newitemglowAnim and btn.newitemglowAnim.Stop then pcall(btn.newitemglowAnim.Stop, btn.newitemglowAnim) end

	-- Subtle warm yellow mist/haze for quest items on ARTWORK (above icon, cleanly below
	-- Blizzard's OVERLAY ItemContextOverlay / searchOverlay so Comprehend Scroll & Enchanting dim properly).
	local questMist = btn:CreateTexture(nil, "ARTWORK", nil, 1)
	questMist:SetPoint("TOPLEFT", 2, -2)
	questMist:SetPoint("BOTTOMRIGHT", -2, 2)
	questMist:SetColorTexture(1.0, 0.86, 0.22, 0.14)
	questMist:Hide()
	btn._questMist = questMist

	local questGlow = btn:CreateTexture(nil, "ARTWORK", nil, 2)
	questGlow:SetPoint("TOPLEFT", 1, -1)
	questGlow:SetPoint("BOTTOMRIGHT", -1, 1)
	questGlow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	questGlow:SetBlendMode("ADD")
	questGlow:SetVertexColor(1.0, 0.84, 0.22, 0.42)
	questGlow:Hide()
	btn._questGlow = questGlow

	-- Native Blizzard quest-starter exclamation mark ("!" with heavy dark outline) kept on ARTWORK
	-- sublevel 3 so it stands out sharply even on bright yellow scrolls AND still dims cleanly under OVERLAY dimmers.
	local qBang = btn:CreateTexture(nil, "ARTWORK", nil, 3)
	qBang:SetAllPoints()
	qBang:SetTexture(TEXTURE_ITEM_QUEST_BANG or "Interface\\ContainerFrame\\UI-Icon-QuestBang")
	qBang:Hide()
	btn._questBang = qBang

	-- Stale / completed quest item indicator on ARTWORK (dims cleanly under OVERLAY dimmers).
	local qStaleMist = btn:CreateTexture(nil, "ARTWORK", nil, 1)
	qStaleMist:SetPoint("TOPLEFT", 2, -2)
	qStaleMist:SetPoint("BOTTOMRIGHT", -2, 2)
	qStaleMist:SetColorTexture(0.95, 0.22, 0.18, 0.22)
	qStaleMist:Hide()
	btn._questStaleMist = qStaleMist

	local qStaleBadge = btn:CreateTexture(nil, "ARTWORK", nil, 3)
	qStaleBadge:SetSize(13, 13)
	qStaleBadge:SetPoint("TOPLEFT", 1, -1)
	qStaleBadge:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
	qStaleBadge:Hide()
	btn._questStaleBadge = qStaleBadge

	-- Subtle warm golden border glow + corner star for newly acquired items (kept on ARTWORK below OVERLAY dimmers).
	local newGlow = btn:CreateTexture(nil, "ARTWORK", nil, 2)
	newGlow:SetPoint("TOPLEFT", -2, 2)
	newGlow:SetPoint("BOTTOMRIGHT", 2, -2)
	newGlow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	if newGlow.SetTexCoord then newGlow:SetTexCoord(0.18, 0.82, 0.18, 0.82) end
	newGlow:SetBlendMode("ADD")
	newGlow:SetVertexColor(1.0, 0.90, 0.42, 0.78)
	newGlow:Hide()
	btn._newGlow = newGlow

	local newSpark = btn:CreateTexture(nil, "ARTWORK", nil, 3)
	newSpark:SetSize(13, 13)
	newSpark:SetPoint("TOPRIGHT", 2, 2)
	newSpark:SetTexture("Interface\\Cooldown\\star4")
	newSpark:SetBlendMode("ADD")
	newSpark:SetVertexColor(1.0, 0.92, 0.52, 0.95)
	newSpark:Hide()
	btn._newSpark = newSpark

	-- Crisp corner BoE / BoU tag on ARTWORK (dims cleanly under Blizzard's OVERLAY target dimmers).
	local bindTag = btn:CreateFontString(nil, "ARTWORK", "NumberFontNormalSmall")
	bindTag:SetPoint("BOTTOMLEFT", 2, 2)
	if bindTag.GetFont and bindTag.SetFont then
		local fPath = bindTag:GetFont()
		if fPath then pcall(bindTag.SetFont, bindTag, fPath, 9, "OUTLINE") end
	end
	bindTag:Hide()
	btn._bindTag = bindTag

	-- Resolve native icon, count, and cooldown widgets
	local icon = btn.icon or _G[name .. "IconTexture"]
	if not icon then
		icon = btn:CreateTexture(name .. "IconTexture", "ARTWORK")
		icon:SetAllPoints()
		btn.icon = icon
	end
	btn._icon = icon

	local count = btn.Count or _G[name .. "Count"]
	if not count then
		count = btn:CreateFontString(name .. "Count", "OVERLAY", "NumberFontNormal")
		count:SetPoint("BOTTOMRIGHT", -2, 2)
		btn.Count = count
	end
	btn._count = count
	btn._cooldown = btn.Cooldown or _G[name .. "Cooldown"]

	-- Subtle translucent tint ONLY shown on empty slots of Reagent / Key / specialized bags.
	-- Placed on ARTWORK inset by 4px so Blizzard's rounded slot border always sits cleanly on top.
	local bagTint = btn:CreateTexture(nil, "ARTWORK", nil, 1)
	bagTint:SetPoint("TOPLEFT", 4, -4)
	bagTint:SetPoint("BOTTOMRIGHT", -4, 4)
	bagTint:Hide()
	btn._bagTint = bagTint

	-- Native Blizzard highlight when hovering a bag in the bottom bag bar
	local focusTex = btn:CreateTexture(nil, "OVERLAY")
	focusTex:SetAllPoints()
	focusTex:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	focusTex:SetBlendMode("ADD")
	focusTex:Hide()
	btn._focusTex = focusTex

	if btn.HookScript then
		-- Saved (offline / alt) view: cover every slot, empty ones too, so no click reaches the live
		-- template button, which would pick up, use or sell the current character's item at that slot.
		btn:HookScript("OnEnter", function(self)
			if ns.Reserve and ns.Reserve.onSlotEnter then ns.Reserve.onSlotEnter(self) end
			if self._cached then
				attachDummy(self)
			elseif Store.isNewSlot and Store.isNewSlot(self._bag, self._slot) then
				Store.clearNewSlot(self._bag, self._slot)
				if self._newGlow then self._newGlow:Hide() end
				if self._newSpark then self._newSpark:Hide() end
			end
		end)
	end

	return btn
end

local function updateSlotButton(btn, info, family, query, focusedBag, bagName)
	btn._info = info
	btn._cached = (info and info.cached) or (btn._forceCached and true or false)
	-- Also in combat: slot buttons are not protected, and a click must reach the item the slot now shows.
	if btn.SetMouseClickEnabled and btn._clickOff ~= btn._cached then
		if pcall(btn.SetMouseClickEnabled, btn, not btn._cached) then btn._clickOff = btn._cached end
	end
	btn.hasItem = info and true or false
	btn.readable = info and info.isReadable or false

	if btn.NewItemTexture then btn.NewItemTexture:Hide() end
	if btn.BattlepayItemTexture then btn.BattlepayItemTexture:Hide() end
	if btn.IconOverlay then btn.IconOverlay:Hide() end

	local nt = btn.GetNormalTexture and btn:GetNormalTexture()
	local tone = ns.getBagTone(btn._bag, family, bagName)

	if info then
		local tex = info.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
		if SetItemButtonTexture then pcall(SetItemButtonTexture, btn, tex) end
		if btn._icon and btn._icon.SetTexture then btn._icon:SetTexture(tex) end

		if SetItemButtonCount then
			pcall(SetItemButtonCount, btn, info.count or 1)
		elseif btn._count then
			btn._count:SetText(info.count and info.count > 1 and tostring(info.count) or "")
		end

		local matched = P.matchesQuery(query, info.name, info.itemID, (info.type or "") .. " " .. (info.subType or ""), info)
		btn:SetAlpha(matched and 1.0 or 0.25)
		if SetItemButtonDesaturated then
			pcall(SetItemButtonDesaturated, btn, (not matched) or info.isLocked)
		end
		if SetItemButtonTextureVertexColor then pcall(SetItemButtonTextureVertexColor, btn, 1, 1, 1) end
		if btn._bagTint then btn._bagTint:Hide() end
		local isQuest = info.isQuest and true or false
		local isStarter = info.isStarter and true or false

		if nt and nt.SetVertexColor then
			if tone and tone.rim then
				nt:SetVertexColor(tone.rim[1], tone.rim[2], tone.rim[3])
			else
				nt:SetVertexColor(1, 1, 1)
			end
		end

		if SetItemButtonQuality then
			pcall(SetItemButtonQuality, btn, info.quality, info.link)
		end
		if btn.IconBorder then
			if (info.quality or 1) >= 2 and matched then
				local r, g, b = ns.qualityColor(info.quality)
				btn.IconBorder:SetVertexColor(r, g, b)
				btn.IconBorder:Show()
			else
				btn.IconBorder:Hide()
			end
		end
		if btn.IconQuestTexture then btn.IconQuestTexture:Hide() end
		local markStale = matched and (not btn._cached) and (db and db.markStaleQuestItems ~= false) and info.questStale and true or false
		if btn._questMist then btn._questMist:SetShown(isQuest and not isStarter and not markStale and matched) end
		if btn._questGlow then btn._questGlow:SetShown(isQuest and not isStarter and not markStale and matched) end
		if btn._questBang then btn._questBang:SetShown(isStarter and not markStale and matched) end
		if btn._questStaleMist then
			if markStale then
				if info.questStatus == "completed" then
					btn._questStaleMist:SetColorTexture(0.95, 0.20, 0.18, 0.24)
				else
					btn._questStaleMist:SetColorTexture(0.95, 0.56, 0.14, 0.18)
				end
				btn._questStaleMist:Show()
			else
				btn._questStaleMist:Hide()
			end
		end
		if btn._questStaleBadge then
			if markStale then
				if btn._questStaleBadge.SetVertexColor then
					if info.questStatus == "completed" then
						btn._questStaleBadge:SetVertexColor(1.0, 0.25, 0.25)
					else
						btn._questStaleBadge:SetVertexColor(1.0, 0.68, 0.20)
					end
				end
				btn._questStaleBadge:Show()
			else
				btn._questStaleBadge:Hide()
			end
		end
		local showNew = matched and (not btn._cached) and (db and db.highlightNewItems ~= false) and info.isNew and true or false
		if btn._newGlow then btn._newGlow:SetShown(showNew) end
		if btn._newSpark then btn._newSpark:SetShown(showNew) end
		if btn._bindTag then
			local showBind = matched and (db and db.showBoEBadge ~= false) and ((info.quality or 1) >= 2) and (info.isBoE or info.isBoU)
			if showBind then
				if info.isBoE then
					btn._bindTag:SetText("BoE")
					if btn._bindTag.SetTextColor then btn._bindTag:SetTextColor(0.36, 1.0, 0.54) end
				else
					btn._bindTag:SetText("BoU")
					if btn._bindTag.SetTextColor then btn._bindTag:SetTextColor(0.55, 0.88, 1.0) end
				end
				btn._bindTag:Show()
			else
				btn._bindTag:Hide()
			end
		end
		if btn.JunkIcon then
			btn.JunkIcon:SetShown(matched and (info.quality == 0) and not isQuest)
		end
	else
		if SetItemButtonTexture then pcall(SetItemButtonTexture, btn, EMPTY_SLOT_TEX) end
		if btn._icon and btn._icon.SetTexture then btn._icon:SetTexture(EMPTY_SLOT_TEX) end
		if SetItemButtonCount then
			pcall(SetItemButtonCount, btn, 0)
		elseif btn._count then
			btn._count:SetText("")
		end
		btn:SetAlpha((query and query ~= "") and 0.30 or 1.0)
		if SetItemButtonDesaturated then pcall(SetItemButtonDesaturated, btn, false) end
		if SetItemButtonQuality then pcall(SetItemButtonQuality, btn, nil) end
		if btn.IconBorder then btn.IconBorder:Hide() end
		if btn.IconQuestTexture then btn.IconQuestTexture:Hide() end
		if btn._questMist then btn._questMist:Hide() end
		if btn._questGlow then btn._questGlow:Hide() end
		if btn._questBang then btn._questBang:Hide() end
		if btn._questStaleMist then btn._questStaleMist:Hide() end
		if btn._questStaleBadge then btn._questStaleBadge:Hide() end
		if btn._newGlow then btn._newGlow:Hide() end
		if btn._newSpark then btn._newSpark:Hide() end
		if btn._bindTag then btn._bindTag:Hide() end
		if btn.JunkIcon then btn.JunkIcon:Hide() end

		if tone then
			local w, rim = tone.wash, tone.rim
			if btn._bagTint and w then
				btn._bagTint:SetColorTexture(w[1], w[2], w[3], w[4])
				btn._bagTint:Show()
			end
			if SetItemButtonTextureVertexColor and rim then pcall(SetItemButtonTextureVertexColor, btn, rim[1], rim[2], rim[3]) end
			if nt and nt.SetVertexColor and rim then nt:SetVertexColor(rim[1], rim[2], rim[3]) end
		else
			if btn._bagTint then btn._bagTint:Hide() end
			if SetItemButtonTextureVertexColor then pcall(SetItemButtonTextureVertexColor, btn, 1, 1, 1) end
			if nt and nt.SetVertexColor then nt:SetVertexColor(1, 1, 1) end
		end
	end

	-- Cooldown only for live items
	if btn._cooldown and CooldownFrame_Set then
		if info and not info.cached then
			local fn = (C_Container and C_Container.GetContainerItemCooldown) or GetContainerItemCooldown
			if fn then
				local ok, start, dur, enable = pcall(fn, btn._bag, btn._slot)
				if ok then pcall(CooldownFrame_Set, btn._cooldown, start, dur, enable) end
			end
		else
			pcall(CooldownFrame_Set, btn._cooldown, 0, 0, 0)
		end
	end

	if btn._focusTex then
		btn._focusTex:SetShown(focusedBag ~= nil and focusedBag == btn._bag)
	end
	if ns.Reserve and ns.Reserve.updateSlot then ns.Reserve.updateSlot(btn) end
end

-- ---------------------------------------------------------------------------------------------
-- Character Picker Popup (Native Blizzard DialogBox chrome)

local function hideCharMenu()
	if charMenu then charMenu:Hide() end
end

local function showCharMenu(anchorBtn)
	if not charMenu then
		local tpl = BackdropTemplateMixin and "BackdropTemplate" or nil
		charMenu = CreateFrame("Frame", "BagForeverCharMenu", UIParent, tpl)
		charMenu:SetFrameStrata("DIALOG")
		charMenu:EnableMouse(true)
		if charMenu.SetBackdrop then
			charMenu:SetBackdrop(DIALOG_BACKDROP)
			charMenu:SetBackdropColor(0.06, 0.06, 0.08, 0.96)
		end
		local solidBg = charMenu:CreateTexture(nil, "BACKGROUND", nil, -8)
		solidBg:SetPoint("TOPLEFT", 6, -6)
		solidBg:SetPoint("BOTTOMRIGHT", -6, 6)
		solidBg:SetColorTexture(0.05, 0.05, 0.07, 0.96)
		charMenu._rows = {}
		charMenu:Hide()
	end
	if charMenu:IsShown() and charMenu._anchor == anchorBtn then
		charMenu:Hide()
		return
	end
	charMenu._anchor = anchorBtn

	local chars = Store.listCharacters()
	local expSummary = Store.getExpiringMailSummary(3)
	local expByChar = {}
	if expSummary and expSummary.chars then
		for i = 1, #expSummary.chars do
			local ec = expSummary.chars[i]
			expByChar[ec.realm .. "\0" .. ec.charKey] = ec.minSecondsLeft
		end
	end
	local vRealm, vKey = getViewedChar()
	local rowH = 22
	for i = 1, #charMenu._rows do charMenu._rows[i]:Hide() end

	for i = 1, #chars do
		local c = chars[i]
		local row = charMenu._rows[i]
		if not row then
			row = CreateFrame("Button", nil, charMenu)
			row:SetHeight(rowH)
			local hl = row:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			local left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			left:SetPoint("LEFT", 6, 0)
			local right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			right:SetPoint("RIGHT", -6, 0)
			row._left, row._right = left, right
			charMenu._rows[i] = row
		end
		row:SetPoint("TOPLEFT", 10, -10 - (i - 1) * rowH)
		row:SetPoint("TOPRIGHT", -10, -10 - (i - 1) * rowH)
		local mark = (c.realm == vRealm and c.charKey == vKey) and "* " or "  "
		local curTag = c.isCurrent and (" |cffffd100" .. L("(Şu an)", "(Now)") .. "|r") or ""
		local expSec = expByChar[c.realm .. "\0" .. c.charKey]
		local mailWarn = expSec and (" " .. P.formatTimeLeftColored(expSec, L)) or ""
		setText(row._left, mark .. ns.colorizeClass(c.name, c.class) .. curTag .. mailWarn)
		setText(row._right, P.formatMoney(c.money, "icons"))
		row:SetScript("OnClick", function()
			viewRealm, viewCharKey = c.realm, c.charKey
			charMenu:Hide()
			UI.refreshBags(true)
			UI.refreshBank(true)
			if mailWin and mailWin:IsShown() then
				mailWin._allChars = false
				UI.refreshMail()
			end
		end)
		row:Show()
	end

	local h = math.max(40, #chars * rowH + 20)
	charMenu:SetSize(250, h)
	if charMenu.SetClampedToScreen then charMenu:SetClampedToScreen(true) end
	charMenu:ClearAllPoints()
	local anchorRight = anchorBtn and anchorBtn.GetRight and anchorBtn:GetRight()
	if anchorRight and anchorRight < 265 then
		charMenu:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -2)
	else
		charMenu:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMRIGHT", 0, -2)
	end
	charMenu:Show()
end

-- ---------------------------------------------------------------------------------------------
-- Gold Tooltip (native GameTooltip with coin icons)

local function showMoneyTooltip(owner)
	if not GameTooltip then return end
	local data = Store.getAllMoney()
	local curRealm = Store.current()
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:AddLine("Bag Forever - " .. ns.T(L("Karakter Altınları", "Character Gold")), 1, 0.82, 0)
	for i = 1, #data.entries do
		local e = data.entries[i]
		local who = ns.colorizeClass(ns.T(e.name), e.class)
		if not db.sameRealmOnly and e.realm ~= curRealm then
			who = who .. " |cff999999(" .. ns.T(e.realm) .. ")|r"
		end
		local valTxt = P.formatMoney(e.money, "icons")
		if e.mailMoney and e.mailMoney > 0 then
			valTxt = valTxt .. " |cffaaaaaa(+" .. P.formatMoney(e.mailMoney, "icons") .. " " .. ns.T(L("Posta", "Mail")) .. ")|r"
		end
		GameTooltip:AddDoubleLine(who, valTxt)
	end
	GameTooltip:AddLine(" ")
	local totTxt = P.formatMoney(data.total, "icons")
	if data.totalMail and data.totalMail > 0 then
		totTxt = totTxt .. " |cffaaaaaa(+" .. P.formatMoney(data.totalMail, "icons") .. " " .. ns.T(L("Posta", "Mail")) .. ")|r"
	end
	GameTooltip:AddDoubleLine("|cffffd100" .. ns.T(L("Toplam", "Total")) .. "|r", totTxt)
	GameTooltip:Show()
end

-- ---------------------------------------------------------------------------------------------
-- Shared Native WoW Container Window Builder (Unified Bags & Unified Bank)

local function createContainerWindow(name, isBank, saveKey)
	local win = createBlizzardWindow(name, 430, 360, saveKey)
	win._isBank = isBank
	win._saveKey = saveKey
	win._proxies = {}
	win._slotsByBag = {}
	win._hiddenBags = {}
	win._bagButtons = {}
	win._focusedBag = nil
	win._query = ""

	-- Single-row WoW Icon Toolbar (fits cleanly on 1 row even at 6 columns!)
	local toolbar = CreateFrame("Frame", nil, win)
	toolbar:SetHeight(24)
	toolbar:SetPoint("TOPLEFT", 62, -28)
	toolbar:SetPoint("TOPRIGHT", -10, -28)
	win._toolbar = toolbar

	local optBtn = createIconButton(toolbar, 22, "Interface\\Icons\\Trade_Engineering", function()
		UI.toggleSettings()
	end, L("Ayarlar", "Settings"), L("Sütun sayısı, akıllı loot eşiği ve dil ayarları", "Columns, smart loot limit, and language"))
	optBtn:SetPoint("RIGHT", 0, 0)

	local allBtn = createIconButton(toolbar, 22, "Interface\\Icons\\INV_Misc_Spyglass_03", function()
		UI.openSearch(win._searchBox and win._searchBox:GetText() or "")
	end, L("Tüm Karakterlerde Ara", "Search All Characters"), L("Hangi karakterde hangi eşyadan kaç adet var?", "Find item counts across all saved characters"))
	allBtn:SetPoint("RIGHT", optBtn, "LEFT", -2, 0)

	local mailBtn = createIconButton(toolbar, 22, "Interface\\Icons\\INV_Letter_15", function()
		UI.toggleMail()
	end, L("Posta Kutusu (Çevrimdışı)", "Mailbox (Offline)"), function()
		local base = L("Karakterlerin posta kutularındaki eşyaları ve kalan gün sayaçlarını gör",
			"Inspect cached mailbox items & expiry countdowns across characters")
		local exp = Store.getExpiringMailSummary(3)
		if exp and exp.count > 0 then
			local warns = {}
			for i = 1, math.min(#exp.chars, 3) do
				local ec = exp.chars[i]
				warns[#warns + 1] = ec.name .. " (" .. P.formatTimeLeft(ec.minSecondsLeft, L) .. ")"
			end
			return base .. "\n|cffff5555" .. L("Süresi dolmak üzere: ", "Expiring soon: ") .. table.concat(warns, ", ") .. "|r"
		end
		return base
	end)
	mailBtn:SetPoint("RIGHT", allBtn, "LEFT", -2, 0)
	local mailAlert = mailBtn:CreateTexture(nil, "OVERLAY", nil, 3)
	mailAlert:SetSize(7, 7)
	mailAlert:SetPoint("TOPRIGHT", 1, 1)
	mailAlert:SetColorTexture(1.0, 0.22, 0.22, 0.98)
	mailAlert:Hide()
	mailBtn._alertDot = mailAlert

	local switchIcon = isBank and "Interface\\Buttons\\Button-Backpack-Up" or "Interface\\Icons\\INV_Box_02"
	local switchTitle = isBank and L("Çanta", "Bags") or L("Banka", "Bank")
	local switchDesc = isBank and L("Birleşik çanta penceresini aç", "Toggle unified bags")
		or L("Bankayı aç (bankacı dışında çevrimdışı mod)", "Toggle bank (offline view away from banker)")
	local switchBtn = createIconButton(toolbar, 22, switchIcon, function()
		if isBank then UI.toggleBags() else UI.toggleBank() end
	end, switchTitle, switchDesc)
	switchBtn:SetPoint("RIGHT", mailBtn, "LEFT", -2, 0)

	local charBtn = createIconButton(toolbar, 22, "Interface\\Icons\\INV_Misc_GroupLooking", function(self)
		showCharMenu(self)
	end, L("Karakterler", "Characters"), L("Diğer karakterlerin çantasını, bankasını ve postasını çevrimdışı gör", "Inspect other characters' bags, bank, and mail offline"))
	charBtn:SetPoint("RIGHT", switchBtn, "LEFT", -2, 0)

	local sortBtn = createIconButton(toolbar, 22, SORT_TEX, function(_, button)
		if button == "RightButton" then
			if db then
				db.visualSort = not db.visualSort
				local _, _, ch = getViewedChar()
				local modeKey = isBank and "bank" or "bags"
				if ch and ch.visualOrder then
					ch.visualOrder[modeKey] = nil
				end
				if db.visualSort then
					win._resortNow = true
				end
				UI.refreshContainerWindow(win, true)
				if ns.Print then
					ns.Print(L("Türe göre görsel sıralama (Junk en altta): ", "Visual type sorting (Junk at bottom): ")
						.. (db.visualSort and L("Açık", "On") or L("Kapalı", "Off")))
				end
			end
		elseif ns.Sort and ns.Sort.run then
			ns.Sort.run(isBank)
		end
	end, L("Düzenle (Anında)", "Sort (Instant)"), function()
		return L("Sol tık: Türüne göre anında sırala (Junk en altta) + eksik yığınları birleştir\nEşyaları sürükleyerek yerini istediğin gibi değiştirebilirsin\nSağ tık: Görsel sıralamayı aç/kapat (Şu an: ",
			"Left click: Instant sort by type (Junk at bottom) + merge partial stacks\nYou can freely drag & drop items into any slot afterwards\nRight click: Toggle visual sorting (Now: ")
			.. ((db and db.visualSort) and L("Açık", "On") or L("Kapalı", "Off")) .. ")"
	end)
	sortBtn:SetPoint("RIGHT", charBtn, "LEFT", -2, 0)

	-- Reserved slots switch (bags only: nothing has to be protected from selling inside the bank)
	local reserveBtn
	if not isBank and ns.Reserve and ns.Reserve.attach then
		reserveBtn = createIconButton(toolbar, 22, RESERVE_TEX, function()
			ns.Reserve.onToggleClick()
		end, L("Rezerve Slotlar", "Reserved Slots"), ns.Reserve.tooltip)
		reserveBtn:SetPoint("RIGHT", sortBtn, "LEFT", -2, 0)
		win._reserveBtn = reserveBtn
		win._toolbarBtns = { optBtn, allBtn, mailBtn, switchBtn, charBtn, sortBtn, reserveBtn } -- right to left
		ns.Reserve.attach(win, reserveBtn)
	end

	local searchBox = createSearchBox(toolbar, 110, L("Ara...", "Search..."), function(txt)
		win._query = txt
		UI.refreshContainerWindow(win, false)
	end, L("Etiketler: boe, bagli, yeni, gorev, cop, yesil, mavi, mor, ekipman, malzeme, >50s\nHariç tutmak için başına ! koy (ör: ekipman !bagli)",
		"Tags: boe, bound, new, quest, junk, green, blue, epic, equip, reagent, >50s\nPrefix with ! to exclude (e.g. equip !bound)"))
	searchBox:SetPoint("LEFT", 4, 0)
	searchBox:SetPoint("RIGHT", reserveBtn or sortBtn, "LEFT", -6, 0)

	win._optBtn = optBtn
	win._allBtn = allBtn
	win._mailBtn = mailBtn
	win._switchBtn = switchBtn
	win._charBtn = charBtn
	win._sortBtn = sortBtn
	win._searchBox = searchBox

	-- Native Blizzard recessed InsetFrame for the item grid
	local inset = createInset(win)
	inset:SetPoint("TOPLEFT", 10, -58)
	inset:SetPoint("BOTTOMRIGHT", -10, 56)
	win._inset = inset

	local grid = CreateFrame("Frame", nil, inset)
	grid:SetPoint("TOPLEFT", 10, -10)
	win._grid = grid
	win._dividers = {}

	local emptyHint = grid:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	emptyHint:SetPoint("CENTER", inset, "CENTER", 0, 0)
	emptyHint:SetWidth(320)
	emptyHint:SetJustifyH("CENTER")
	emptyHint:Hide()
	win._emptyHint = emptyHint

	-- Bottom bag bar (equipped bags + one-click cheap junk delete button on the right)
	local bagBar = CreateFrame("Frame", nil, win)
	bagBar:SetHeight(24)
	bagBar:SetPoint("BOTTOMLEFT", 12, 28)
	bagBar:SetPoint("BOTTOMRIGHT", -12, 28)
	win._bagBar = bagBar

	if not isBank then
		local delJunkBtn = createButton(bagBar, 86, 20, L("Çöp Sil", "Del Junk"), function()
			if ns.Sort and ns.Sort.deleteNextCheapJunk then
				ns.Sort.deleteNextCheapJunk()
			end
		end)
		delJunkBtn:SetPoint("RIGHT", 0, 0)
		delJunkBtn:SetScript("OnEnter", function(self)
			if not (GameTooltip and ns.Sort and ns.Sort.listCheapJunk) then return end
			local list = ns.Sort.listCheapJunk()
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(ns.T(L("Ucuz Çöpleri Sil (Tek Tık)", "Delete Cheap Junk (1 Click)")), 1, 0.82, 0)
			GameTooltip:AddLine(ns.T(L("Eşik fiyat: ", "Price limit: ")) .. P.formatMoney(db and db.lootMinPrice or 50, "icons"), 0.8, 0.8, 0.8)
			if #list == 0 then
				GameTooltip:AddLine(ns.T(L("Eşik altında ucuz çöp yok.", "No cheap junk below price limit.")), 0.65, 0.65, 0.65)
			else
				for i = 1, math.min(#list, 8) do
					local it = list[i]
					GameTooltip:AddDoubleLine("|cff9d9d9d" .. ns.T(it.name) .. (it.count > 1 and (" x" .. it.count) or "") .. "|r",
						P.formatMoney(it.totalPrice, "icons"))
				end
				if #list > 8 then
					GameTooltip:AddLine("... +" .. (#list - 8), 0.7, 0.7, 0.7)
				end
			end
			GameTooltip:Show()
		end)
		delJunkBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		win._delJunkBtn = delJunkBtn

		local questCleanBtn = createButton(bagBar, 82, 20, L("Görev (0)", "Quest (0)"), function()
			UI.toggleQuestClean()
		end)
		questCleanBtn:SetPoint("RIGHT", delJunkBtn, "LEFT", -4, 0)
		questCleanBtn:SetScript("OnEnter", function(self)
			if not (GameTooltip and ns.QuestClean and ns.QuestClean.listStaleItems) then return end
			local list = ns.QuestClean.listStaleItems()
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(ns.T(L("Eski / Tamamlanmış Görev Eşyaları", "Completed & Stale Quest Items")), 1, 0.82, 0)
			if #list == 0 then
				GameTooltip:AddLine(ns.T(L("Temizlenecek eski görev eşyası yok.", "No stale quest items found.")), 0.65, 0.65, 0.65)
			else
				for i = 1, math.min(#list, 8) do
					local it = list[i]
					local tag = it.status == "completed"
						and ("|cffff5555" .. L("Tamamlandı", "Done") .. "|r")
						or (it.status == "abandoned"
							and ("|cffffa033" .. L("Görevde yok", "Not in log") .. "|r")
							or ("|cffffcc66" .. L("Kontrol et", "Verify") .. "|r"))
					GameTooltip:AddDoubleLine(ns.T(it.name) .. (it.count > 1 and (" x" .. it.count) or ""), ns.T(tag), 1, 1, 1)
				end
				if #list > 8 then
					GameTooltip:AddLine("... +" .. (#list - 8), 0.7, 0.7, 0.7)
				end
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(ns.T(L("Temizleme penceresini açmak için tıklayın", "Click to open Quest Cleanup window")), 0.4, 0.95, 0.55)
			end
			GameTooltip:Show()
		end)
		questCleanBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		questCleanBtn:Hide()
		win._questCleanBtn = questCleanBtn
	else
		local buySlotBtn = createButton(bagBar, 78, 20, L("Slot Al", "Buy Slot"), function()
			if ns.Core and ns.Core.askBuyBankSlot then
				ns.Core.askBuyBankSlot(win._nextBuyCost)
			end
		end)
		buySlotBtn:SetPoint("RIGHT", 0, 0)
		buySlotBtn:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(ns.T(L("Yeni Banka Çanta Slotu Satın Al", "Purchase Additional Bank Bag Slot")), 1, 0.82, 0)
			if win._nextBuyCost then
				local money = (GetMoney and GetMoney()) or 0
				local canAfford = money >= win._nextBuyCost
				GameTooltip:AddDoubleLine(ns.T(L("Ücret:", "Cost:")), P.formatMoney(win._nextBuyCost, "icons"),
					1, 1, 1, canAfford and 1 or 1, canAfford and 1 or 0.25, canAfford and 1 or 0.25)
				if canAfford then
					GameTooltip:AddLine(ns.T(L("Satın almak için tıklayın.", "Click to purchase.")), 0.2, 1, 0.4)
				else
					GameTooltip:AddLine(ns.T(L("Yeterli altınınız yok.", "Not enough gold.")), 1, 0.3, 0.3)
				end
			end
			GameTooltip:Show()
		end)
		buySlotBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		buySlotBtn:Hide()
		win._buySlotBtn = buySlotBtn

		local buyCostText = bagBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		buyCostText:SetPoint("RIGHT", buySlotBtn, "LEFT", -6, 0)
		buyCostText:Hide()
		win._buyCostText = buyCostText
	end

	-- Bottom status & gold bar
	local footer = CreateFrame("Frame", nil, win)
	footer:SetHeight(20)
	footer:SetPoint("BOTTOMLEFT", 12, 7)
	footer:SetPoint("BOTTOMRIGHT", -12, 7)

	local moneyBtn = CreateFrame("Button", nil, footer)
	moneyBtn:SetSize(150, 20)
	moneyBtn:SetPoint("RIGHT", 0, 0)
	local moneyText = moneyBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	moneyText:SetPoint("RIGHT", -2, 0)
	moneyBtn:SetScript("OnEnter", function(self) showMoneyTooltip(self) end)
	moneyBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	moneyBtn:SetScript("OnClick", function()
		if ns.Core and ns.Core.printGold then ns.Core.printGold() end
	end)
	win._moneyText = moneyText

	local summaryBtn = CreateFrame("Button", nil, footer)
	summaryBtn:SetHeight(20)
	summaryBtn:SetPoint("LEFT", 0, 0)
	summaryBtn:SetPoint("RIGHT", moneyBtn, "LEFT", -4, 0)
	local slotSummary = summaryBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	slotSummary:SetPoint("LEFT", 2, 0)
	summaryBtn:SetScript("OnEnter", function(self)
		local bd = win._spaceBreakdown
		if not (GameTooltip and bd) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(ns.T(isBank and L("Banka Alanı", "Bank Space") or L("Çanta Alanı", "Bag Space")), 1, 0.82, 0)
		local nFreeStr = (bd.normalFree == 0 and bd.normalTotal > 0) and "|cffff55550|r" or tostring(bd.normalFree)
		GameTooltip:AddDoubleLine(ns.T(L("Normal Çantalar", "Normal Bags")),
			string.format(ns.T(L("%s / %d boş", "%s / %d free")), nFreeStr, bd.normalTotal), 1, 1, 1, 0.9, 0.9, 0.9)
		for i = 1, #bd.specGroups do
			local g = bd.specGroups[i]
			local r, gr, b = g.tone.rim[1], g.tone.rim[2], g.tone.rim[3]
			GameTooltip:AddDoubleLine(ns.T(L(g.tone.tr, g.tone.en)),
				string.format(ns.T(L("%d / %d boş", "%d / %d free")), g.free, g.total), r, gr, b, r, gr, b)
		end
		if bd.reagTotal > 0 then
			local rt = ns.BAG_TONES.reagent
			GameTooltip:AddDoubleLine(ns.T(L(rt.tr, rt.en)),
				string.format(ns.T(L("%d / %d boş", "%d / %d free")), bd.reagFree, bd.reagTotal),
				rt.rim[1], rt.rim[2], rt.rim[3], rt.rim[1], rt.rim[2], rt.rim[3])
		end
		if bd.keyTotal > 0 and not isBank then
			local kt = ns.BAG_TONES.key
			GameTooltip:AddDoubleLine(ns.T(L(kt.tr, kt.en)),
				string.format(ns.T(L("%d anahtar (%d boş)", "%d key(s) (%d free)")), bd.keyUsed, math.max(0, bd.keyTotal - bd.keyUsed)),
				kt.rim[1], kt.rim[2], kt.rim[3], kt.rim[1], kt.rim[2], kt.rim[3])
		end
		GameTooltip:Show()
	end)
	summaryBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	win._slotSummary = slotSummary

	win:SetScript("OnHide", function()
		hideCharMenu()
		if dummyBtn and dummyBtn:IsShown() then dummyBtn:Hide() end
		if not isBank and Store.clearAllNewItems then
			Store.clearAllNewItems()
		end
		if isBank and Store.atBank then
			-- Forever's tabbed bank closes through C_Bank; the global is the Vanilla bank's.
			local closeBank = (C_Bank and C_Bank.CloseBankFrame) or CloseBankFrame
			if closeBank then pcall(closeBank) end
		end
		-- Once both windows are closed, the next open shows the current character again. The bags are laid out for them
		-- now (or right after the fight), because opening in combat keeps the slots where they are.
		if not ((bagWin and bagWin:IsShown()) or (bankWin and bankWin:IsShown())) then
			local r, k = Store.current()
			if viewRealm ~= r or viewCharKey ~= k then
				viewRealm, viewCharKey = r, k
				UI.refreshContainerWindow(bagWin, true)
			end
		end
	end)

	win:Hide()
	-- The game plays these when its own bag frames show and hide, which stay under a hidden parent while this window
	-- replaces them. Hooked after the Hide above, so that logging in makes no sound.
	if not isBank then
		win:HookScript("OnShow", function() ns.playSound("IG_BACKPACK_OPEN") end)
		win:HookScript("OnHide", function() ns.playSound("IG_BACKPACK_CLOSE") end)
	end
	return win
end

local function ensureBagProxy(win, bag)
	local p = win._proxies[bag]
	if not p then
		p = CreateFrame("Frame", nil, win._grid)
		p:SetID(bag)
		win._proxies[bag] = p
		win._slotsByBag[bag] = {}
	end
	return p
end

-- Fast focus highlight updater (never hides or redraws bag bar buttons on hover).
local function updateFocusHighlights(win)
	if not win or not win._slotsByBag then return end
	local focused = win._focusedBag
	for bag, map in pairs(win._slotsByBag) do
		local hit = (focused ~= nil and focused == bag)
		for _, btn in pairs(map) do
			if btn._focusTex then btn._focusTex:SetShown(hit) end
		end
	end
end

local function updateBankBuyControls(win, realm, charKey, gridW)
	if not (win and win._isBank and win._buySlotBtn) then return end
	if not realm or not charKey then realm, charKey = getViewedChar() end
	local _, bankFull, buyCost, bankLive = Store.getBankSlotPurchaseInfo(realm, charKey)
	win._nextBuyCost = buyCost
	local showBar = db and db.showBagBar
	local w = gridW or (win._lastGridW or 440)

	if showBar and bankLive and not bankFull and buyCost then
		local money = (GetMoney and GetMoney()) or 0
		local canAfford = money >= buyCost
		if w >= 325 then
			win._buySlotBtn:Show()
			if win._buySlotBtn.Enable then win._buySlotBtn:Enable() end
			win._buySlotBtn:SetAlpha(canAfford and 1.0 or 0.85)
			coverWithBuyTabButton(win._buySlotBtn)
		else
			win._buySlotBtn:Hide()
		end
		if win._buyCostText then
			if w >= 400 then
				local priceTxt = P.formatMoney(buyCost, "icons")
				if not canAfford then priceTxt = "|cffff4444" .. priceTxt .. "|r" end
				setText(win._buyCostText, priceTxt)
				win._buyCostText:Show()
			else
				win._buyCostText:Hide()
			end
		end
	else
		win._buySlotBtn:Hide()
		if win._buyCostText then win._buyCostText:Hide() end
	end
end

local function refreshBagBar(win, bags, realm, charKey, cols, gridW)
	local showBar = db and db.showBagBar
	win._bagBar:SetShown(showBar and true or false)
	if not showBar then return end

	local isLive = Store.isCurrentChar(realm, charKey) and (not win._isBank or Store.atBank)
	local bankPurchased, bankFull, buyCost
	if win._isBank then
		bankPurchased, bankFull, buyCost = Store.getBankSlotPurchaseInfo(realm, charKey)
		updateBankBuyControls(win, realm, charKey, gridW)
	end

	local x = 0
	for i = 1, #bags do
		local bag = bags[i]
		local size, free, family, icon, bagName = Store.getBagMeta(realm, charKey, win._isBank, bag)
		local b = win._bagButtons[i]
		if not b then
			b = CreateFrame("Button", nil, win._bagBar)
			b:SetSize(22, 22)
			if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
			if b.RegisterForDrag then b:RegisterForDrag("LeftButton") end
			local tex = b:CreateTexture(nil, "ARTWORK")
			tex:SetAllPoints()
			b._tex = tex
			local lockTint = b:CreateTexture(nil, "OVERLAY")
			lockTint:SetPoint("TOPLEFT", 1, -1)
			lockTint:SetPoint("BOTTOMRIGHT", -1, 1)
			lockTint:SetColorTexture(0.70, 0.08, 0.08, 0.45)
			lockTint:Hide()
			b._lockTint = lockTint
			local border = b:CreateTexture(nil, "OVERLAY", nil, 1)
			border:SetPoint("CENTER", 0, 0)
			border:SetSize(38, 38)
			border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
			b._border = border
			local buyBadge = b:CreateTexture(nil, "OVERLAY", nil, 2)
			buyBadge:SetSize(11, 11)
			buyBadge:SetPoint("BOTTOMRIGHT", 2, -2)
			buyBadge:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
			buyBadge:Hide()
			b._buyBadge = buyBadge
			b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
			win._bagButtons[i] = b
		end
		b:ClearAllPoints()
		b:SetPoint("LEFT", x, 0)
		x = x + ((cols and cols <= 6) and 23 or 26)

		local kind = ns.getBagKind(bag, family)
		local tone = ns.getBagTone(bag, family, bagName)
		local isBankBagSlot = win._isBank and (not ns.BANK_BAG or bag ~= ns.BANK_BAG)
		local bankIdx = isBankBagSlot and (bag - ns.NUM_BAG_SLOTS) or nil
		local isPurchased = (not isBankBagSlot) or (bankPurchased == nil) or (bankIdx <= bankPurchased)
		local isNextBuy = isBankBagSlot and (not isPurchased) and (not bankFull) and (bankPurchased ~= nil) and (bankIdx == bankPurchased + 1)
		local invSlot = isLive and Store.bagToInvSlot(bag) or nil

		local defaultIcon = (bag == ns.BACKPACK_BAG and "Interface\\Buttons\\Button-Backpack-Up")
			or (kind == "key" and "Interface\\ContainerFrame\\KeyRing-Bag-Icon")
			or (ns.BANK_BAG and bag == ns.BANK_BAG and "Interface\\Icons\\INV_Box_02")
			or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"

		if not isPurchased then
			b._tex:SetTexture("Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
			if b._tex.SetVertexColor then b._tex:SetVertexColor(1.0, 0.28, 0.28) end
			if b._lockTint then b._lockTint:Show() end
			if b._buyBadge then b._buyBadge:SetShown(isNextBuy and true or false) end
			if b._border then
				if isNextBuy then
					b._border:SetVertexColor(1.0, 0.65, 0.20)
				else
					b._border:SetVertexColor(0.90, 0.22, 0.22)
				end
			end
			b:SetAlpha(isNextBuy and 1.0 or 0.72)
		else
			b._tex:SetTexture(icon or defaultIcon)
			if b._tex.SetVertexColor then b._tex:SetVertexColor(1, 1, 1) end
			if b._lockTint then b._lockTint:Hide() end
			if b._buyBadge then b._buyBadge:Hide() end

			if b._border then
				if size <= 0 and isBankBagSlot then
					b._border:SetVertexColor(0.45, 0.85, 0.55)
				elseif tone and tone.rim then
					b._border:SetVertexColor(tone.rim[1], tone.rim[2], tone.rim[3])
				else
					b._border:SetVertexColor(1, 1, 1)
				end
			end

			local isKeyToggle = (not win._isBank) and (kind == "key")
			local keyOpen = isKeyToggle and (db and db.showKeyring and true or false)
			local hidden = win._hiddenBags[bag]
			if isKeyToggle then
				b:SetAlpha(keyOpen and 1.0 or 0.45)
			elseif size <= 0 then
				b:SetAlpha(isBankBagSlot and 0.90 or 0.45)
			else
				b:SetAlpha(hidden and 0.4 or 1.0)
			end
		end

		local canBuyHere = (isLive and not isPurchased) and true or false
		local buyTabBtn = b._buyTabBtn or (canBuyHere and coverWithBuyTabButton(b))
		if buyTabBtn then buyTabBtn:SetShown(canBuyHere) end

		b:SetScript("OnEnter", function(self)
			local isKeyToggle = (not win._isBank) and (kind == "key")
			local keyOpen = isKeyToggle and (db and db.showKeyring and true or false)
			if isPurchased and size > 0 and (not isKeyToggle or keyOpen) then
				win._focusedBag = bag
				updateFocusHighlights(win)
			end
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			if not isPurchased then
				GameTooltip:AddLine(ns.T(string.format(L("Satın Alınmamış Banka Slotu (#%d)", "Unpurchased Bank Bag Slot (#%d)"), bankIdx or 0)), 1, 0.28, 0.28)
				if buyCost then
					local money = (GetMoney and GetMoney()) or 0
					local canAfford = money >= buyCost
					GameTooltip:AddDoubleLine(ns.T(L("Sonraki slot ücreti:", "Next slot cost:")), P.formatMoney(buyCost, "icons"),
						1, 1, 1, 1, canAfford and 1 or 0.25, canAfford and 1 or 0.25)
					if isLive then
						if canAfford then
							GameTooltip:AddLine(ns.T(L("Satın almak için tıklayın", "Click to purchase slot")), 0.2, 1, 0.4)
						else
							GameTooltip:AddLine(ns.T(L("Yeterli altınınız yok", "Not enough gold")), 1, 0.3, 0.3)
						end
					end
				elseif isLive then
					GameTooltip:AddLine(ns.T(L("Satın almak için tıklayın (veya Shift+Bankacı)", "Click to purchase slot (or Shift+Banker)")), 0.2, 1, 0.4)
				else
					GameTooltip:AddLine(ns.T(L("Bankacıda satın alınabilir", "Visit a banker to purchase")), 0.7, 0.7, 0.7)
				end
			elseif isKeyToggle then
				local usedKeys = math.max(0, size - free)
				local stateStr = keyOpen and L("Açık", "Open") or L("Kapalı", "Closed")
				GameTooltip:AddLine(ns.T(L("Anahtarlık", "Keyring") .. " (" .. stateStr .. ")"), 1, 0.82, 0)
				if usedKeys == 0 then
					GameTooltip:AddLine(ns.T(L("Bu karakterde henüz anahtar yok", "This character has no keys yet")), 1, 1, 1)
				else
					GameTooltip:AddLine(ns.T(string.format(L("Anahtar: %d  |  Boş: %d / %d", "Keys: %d  |  Free: %d / %d"), usedKeys, free, size)), 1, 1, 1)
				end
				GameTooltip:AddLine(ns.T(keyOpen and L("Kapatmak için tıklayın", "Click to hide keyring slots") or L("Açmak için tıklayın", "Click to open keyring slots")), 0.75, 0.9, 0.75)
			elseif size <= 0 then
				local title = isBankBagSlot and L("Boş Banka Çanta Slotu (Satın Alınmış)", "Empty Bank Bag Slot (Purchased)")
					or L("Boş Çanta Slotu", "Empty Bag Slot")
				GameTooltip:AddLine(ns.T(title), 0.45, 0.95, 0.55)
				if isLive then
					GameTooltip:AddLine(ns.T(L("Buraya bir çanta sürükleyip veya tıklayıp takabilirsiniz", "Drag or click with a bag to equip here")), 1, 1, 1)
				end
			else
				local liveName = isLive and Store.getBagName(bag) or nil
				local label = liveName
					or bagName
					or (bag == ns.BACKPACK_BAG and L("Sırt Çantası", "Backpack"))
					or (kind == "reagent" and L("Malzeme Çantası", "Reagent Bag"))
					or (ns.BANK_BAG and bag == ns.BANK_BAG and L("Ana Banka", "Main Bank"))
					or (L("Çanta #", "Bag #") .. tostring(bag))
				GameTooltip:AddLine(ns.T(label), 1, 0.82, 0)
				if tone and tone.rim then
					GameTooltip:AddLine(ns.T(L(tone.tr, tone.en)), tone.rim[1], tone.rim[2], tone.rim[3])
				end
				GameTooltip:AddLine(ns.T(string.format(L("Boş: %d / %d (tıkla: filtrele)", "Free: %d / %d (click: filter)"), free, size)), 1, 1, 1)
				if invSlot then
					GameTooltip:AddLine(ns.T(L("Sürükle veya Shift+Sağ tık: çantayı çıkar / değiştir", "Drag or Shift+Right-click: swap / remove bag")), 0.75, 0.75, 0.75)
				end
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function()
			win._focusedBag = nil
			updateFocusHighlights(win)
			if GameTooltip then GameTooltip:Hide() end
		end)
		b:SetScript("OnDragStart", function()
			if isPurchased and invSlot and size > 0 and not inCombat() and PickupBagFromSlot then
				pcall(PickupBagFromSlot, invSlot)
			end
		end)
		b:SetScript("OnReceiveDrag", function()
			if isPurchased and invSlot and not inCombat() and CursorHasItem and CursorHasItem() and PutItemInBag then
				pcall(PutItemInBag, invSlot)
			end
		end)
		b:SetScript("OnClick", function(_, button)
			if not isPurchased then
				if isLive and ns.Core and ns.Core.askBuyBankSlot then
					ns.Core.askBuyBankSlot(buyCost)
				end
				return
			end
			if (not win._isBank) and (kind == "key") then
				if db then
					db.showKeyring = not db.showKeyring
					if settingsWin and settingsWin._checks and settingsWin._checks.showKeyring then
						settingsWin._checks.showKeyring:SetChecked(db.showKeyring and true or false)
					end
					UI.refreshContainerWindow(win, true)
				end
				return
			end
			if invSlot and not inCombat() then
				if CursorHasItem and CursorHasItem() and PutItemInBag then
					pcall(PutItemInBag, invSlot)
					return
				end
				if button == "RightButton" and IsShiftKeyDown and IsShiftKeyDown() and size > 0 and PickupBagFromSlot then
					pcall(PickupBagFromSlot, invSlot)
					return
				end
			end
			if size > 0 then
				win._hiddenBags[bag] = not win._hiddenBags[bag] or nil
				UI.refreshContainerWindow(win, true)
			end
		end)
		b:Show()
	end
	for i = #bags + 1, #win._bagButtons do
		win._bagButtons[i]:Hide()
	end
end

-- Seven buttons would leave no room for typing in the search box of a 6-column bag window, so they get smaller there.
local function layoutToolbar(win, narrow)
	local btns = win._toolbarBtns
	if not btns or win._toolbarNarrow == narrow then return end
	win._toolbarNarrow = narrow
	local size, gap = narrow and 19 or 22, narrow and 1 or 2
	for i = 1, #btns do
		local b = btns[i]
		b:SetSize(size, size)
		if b._border then b._border:SetSize(math.floor(size * 1.73), math.floor(size * 1.73)) end
		b:ClearAllPoints()
		if i == 1 then b:SetPoint("RIGHT", 0, 0) else b:SetPoint("RIGHT", btns[i - 1], "LEFT", -gap, 0) end
	end
end

-- Determine how many slots to display for a bag.
-- Keyring (32 slots) displays compactly (highest occupied slot + 2 spare, rounded to one row) so it doesn't add empty clutter.
local function visibleSlotCount(realm, charKey, isBank, bag, size, kind, cols)
	if kind ~= "key" or size <= cols then return size end
	local maxUsed = 0
	for s = 1, size do
		if Store.getSlotInfo(realm, charKey, isBank, bag, s) then
			maxUsed = s
		end
	end
	local want = math.min(size, math.max(cols, math.ceil((maxUsed + 2) / cols) * cols))
	return want
end

local function packSlot(bag, slot)
	return bag * 1000 + slot
end

local function hasHiddenBags(win)
	if not win or not win._hiddenBags then return false end
	for _ in pairs(win._hiddenBags) do return true end
	return false
end

-- Group specialty/profession bag slots into one clean section per profession tone (preserving first-seen order).
local function appendSpecialSections(dst, entries)
	if not entries or #entries == 0 then return end
	local groups, byKey = {}, {}
	for i = 1, #entries do
		local e = entries[i]
		local t = e.tone or ns.BAG_TONES.special
		local k = t.key or tostring(e.family or 0)
		local g = byKey[k]
		if not g then
			g = { kind = "special", tone = t, entries = {} }
			byKey[k] = g
			groups[#groups + 1] = g
		end
		g.entries[#g.entries + 1] = e
	end
	for i = 1, #groups do
		dst[#dst + 1] = groups[i]
	end
end

local function sameList(a, b)
	if not a or #a ~= #b then return false end
	for i = 1, #b do
		if a[i] ~= b[i] then return false end
	end
	return true
end

-- relayout: place every slot again even if nothing seems to have moved.
function UI.refreshContainerWindow(win, relayout)
	if not win or not db then return end
	local realm, charKey, ch = getViewedChar()
	local isCurrent = Store.isCurrentChar(realm, charKey)
	local live = isCurrent and (not win._isBank or Store.atBank)
	if live and ns.QuestClean and ns.QuestClean.invalidate then
		ns.QuestClean.invalidate()
	end

	local baseTitle = win._isBank and L("Banka", "Bank") or "Bag Forever"
	local who = ch and ns.colorizeClass(ch.name or charKey, ch.class) or charKey
	local tag = ""
	if not live then
		tag = " |cffaaaaaa(" .. L("Çevrimdışı", "Offline") .. ")|r"
	elseif win._isBank then
		tag = " |cff44dd88(" .. L("Canlı", "Live") .. ")|r"
	end
	setWindowTitle(win, baseTitle .. " - " .. who .. tag)

	local bags = win._isBank and ns.getBankBags() or ns.getInventoryBags(db.showKeyring)
	local cols = win._isBank and (db.bankColumns or 12) or (db.columns or 10)
	local slotSize = db.slotSize or 37
	local gap = 5
	local barH = db.showBagBar and 28 or 0

	-- Measure bags once so we can auto-fit cols & slotSize and track normal vs. specialty/reagent space separately
	local bagInfos = {}
	local normalTotal, normalFree, specTotal, specFree, reagTotal, reagFree, keyUsed, keyTotal = 0, 0, 0, 0, 0, 0, 0, 0
	local specGroups, specGroupByKey = {}, {}
	for bi = 1, #bags do
		local bag = bags[bi]
		local size, free, family, _, bagName = Store.getBagMeta(realm, charKey, win._isBank, bag)
		local kind = ns.getBagKind(bag, family)
		local tone = ns.getBagTone(bag, family, bagName)
		if kind == "key" then
			keyTotal = keyTotal + size
			keyUsed = keyUsed + math.max(0, size - free)
		elseif kind == "reagent" then
			reagTotal = reagTotal + size
			reagFree = reagFree + free
		elseif kind == "special" then
			specTotal = specTotal + size
			specFree = specFree + free
			if size > 0 then
				local t = tone or ns.BAG_TONES.special
				local k = t.key or tostring(family)
				local g = specGroupByKey[k]
				if not g then
					g = { tone = t, free = 0, total = 0 }
					specGroupByKey[k] = g
					specGroups[#specGroups + 1] = g
				end
				g.free = g.free + free
				g.total = g.total + size
			end
		else
			normalTotal = normalTotal + size
			normalFree = normalFree + free
		end
		bagInfos[bi] = { bag = bag, size = size, free = free, family = family, kind = kind, bagName = bagName, tone = tone }
	end

	local SECTION_GAP = 12
	local useVisualSort = db.visualSort and true or false
	local modeKey = win._isBank and "bank" or "bags"
	local savedOrder = ch and ch.visualOrder and ch.visualOrder[modeKey]
	local computeFreshSort = useVisualSort and (win._resortNow or type(savedOrder) ~= "table")

	-- Build ordered item buckets ONCE (never inside the screen-fit loop!) for O(1) viewport math.
	local normalItems, normalEmpty, junkItems, reservedSlots = {}, {}, {}, {}
	local isReservedSlot = live and (not win._isBank) and ns.Reserve and ns.Reserve.protects or nil
	local specialSlots, reagentSlots, rawSections = {}, {}, {}
	local slotLookup, slotOrderList = {}, {}
	local keyBagInfos = {}
	local known = {} -- known[bag][slot] = info, or false for an empty slot: read once, used by the lists below as well
	local function readSlot(bag, slot)
		local info = Store.getSlotInfo(realm, charKey, win._isBank, bag, slot)
		known[bag] = known[bag] or {}
		known[bag][slot] = info or false
		return info
	end

	for bi = 1, #bagInfos do
		local biInfo = bagInfos[bi]
		local bag, size, family, kind, bagName, tone = biInfo.bag, biInfo.size, biInfo.family, biInfo.kind, biInfo.bagName, biInfo.tone
		if size > 0 and not win._hiddenBags[bag] then
			if kind == "key" then
				local maxUsed = 0
				local allKeyEntries = {}
				for slot = 1, size do
					local info = readSlot(bag, slot)
					if info then maxUsed = slot end
					allKeyEntries[slot] = { bag = bag, slot = slot, family = family, bagName = bagName, info = info }
				end
				keyBagInfos[#keyBagInfos + 1] = { size = size, maxUsed = maxUsed, entries = allKeyEntries }
			elseif useVisualSort and computeFreshSort then
				for slot = 1, size do
					local info = readSlot(bag, slot)
					local entry = { bag = bag, slot = slot, family = family, kind = kind, bagName = bagName, tone = tone, info = info }
					if kind == "reagent" then
						entry.sort = info and ns.Sort and ns.Sort.classifyItem(bag, slot, info, live) or nil
						reagentSlots[#reagentSlots + 1] = entry
					elseif kind == "special" then
						entry.sort = info and ns.Sort and ns.Sort.classifyItem(bag, slot, info, live) or nil
						specialSlots[#specialSlots + 1] = entry
					elseif isReservedSlot and isReservedSlot(bag, slot) then
						reservedSlots[#reservedSlots + 1] = entry
					elseif info then
						entry.sort = ns.Sort and ns.Sort.classifyItem(bag, slot, info, live) or nil
						if entry.sort and entry.sort.group == 99 then
							junkItems[#junkItems + 1] = entry
						else
							normalItems[#normalItems + 1] = entry
						end
					else
						normalEmpty[#normalEmpty + 1] = entry
					end
				end
			elseif useVisualSort then
				-- Pinned visual snapshot mode: keeps sorted grid positions intact while letting the user
				-- freely drag & drop items into ANY empty slot or swap any two items!
				for slot = 1, size do
					local info = readSlot(bag, slot)
					local code = packSlot(bag, slot)
					local entry = { bag = bag, slot = slot, family = family, kind = kind, bagName = bagName, tone = tone, info = info, code = code }
					slotLookup[code] = entry
					slotOrderList[#slotOrderList + 1] = entry
				end
			else
				local tKey = (kind == "special" and tone and tone.key) or kind
				local sec = rawSections[#rawSections]
				if not sec or sec.kind ~= kind or (kind == "special" and sec.toneKey ~= tKey) then
					sec = { kind = kind, tone = tone, toneKey = tKey, entries = {} }
					rawSections[#rawSections + 1] = sec
				end
				for slot = 1, size do
					local info = readSlot(bag, slot)
					sec.entries[#sec.entries + 1] = { bag = bag, slot = slot, family = family, bagName = bagName, tone = tone, info = info }
				end
			end
		end
	end

	local baseSections = {}
	if useVisualSort and computeFreshSort then
		table.sort(normalItems, function(a, b)
			if a.sort and b.sort then return P.compareSortItems(a.sort, b.sort) end
			return a.bag == b.bag and a.slot < b.slot or a.bag < b.bag
		end)
		table.sort(junkItems, function(a, b)
			local pa = (a.sort and a.sort.sellPrice) or 0
			local pb = (b.sort and b.sort.sellPrice) or 0
			if pa ~= pb then return pa > pb end
			if a.sort and b.sort then return P.compareSortItems(a.sort, b.sort) end
			return a.bag == b.bag and a.slot < b.slot or a.bag < b.bag
		end)
		local regFull, regEmpty = {}, {}
		for i = 1, #reagentSlots do
			if reagentSlots[i].info then regFull[#regFull + 1] = reagentSlots[i] else regEmpty[#regEmpty + 1] = reagentSlots[i] end
		end
		table.sort(regFull, function(a, b)
			if a.sort and b.sort then return P.compareSortItems(a.sort, b.sort) end
			return a.slot < b.slot
		end)
		local regMerged = {}
		for i = 1, #regFull do regMerged[#regMerged + 1] = regFull[i] end
		for i = 1, #regEmpty do regMerged[#regMerged + 1] = regEmpty[i] end

		-- Sort occupied slots before empty slots within each specialty/profession bag section
		local specSections = {}
		appendSpecialSections(specSections, specialSlots)
		local specMergedAll = {}
		for si = 1, #specSections do
			local grp = specSections[si]
			local sFull, sEmpty = {}, {}
			for i = 1, #grp.entries do
				if grp.entries[i].info then sFull[#sFull + 1] = grp.entries[i] else sEmpty[#sEmpty + 1] = grp.entries[i] end
			end
			table.sort(sFull, function(a, b)
				if a.sort and b.sort then return P.compareSortItems(a.sort, b.sort) end
				return a.bag == b.bag and a.slot < b.slot or a.bag < b.bag
			end)
			local merged = {}
			for i = 1, #sFull do merged[#merged + 1] = sFull[i]; specMergedAll[#specMergedAll + 1] = sFull[i] end
			for i = 1, #sEmpty do merged[#merged + 1] = sEmpty[i]; specMergedAll[#specMergedAll + 1] = sEmpty[i] end
			grp.entries = merged
		end

		-- Reserved slots keep their own order at the front, so sorting never moves them around.
		local normalMerged = {}
		for i = 1, #reservedSlots do normalMerged[#normalMerged + 1] = reservedSlots[i] end
		for i = 1, #normalItems do normalMerged[#normalMerged + 1] = normalItems[i] end
		for i = 1, #normalEmpty do normalMerged[#normalMerged + 1] = normalEmpty[i] end

		if #normalMerged > 0 then baseSections[#baseSections + 1] = { kind = "normal", entries = normalMerged } end
		if #junkItems > 0 then baseSections[#baseSections + 1] = { kind = "junk", entries = junkItems } end
		for si = 1, #specSections do baseSections[#baseSections + 1] = specSections[si] end
		if #regMerged > 0 then baseSections[#baseSections + 1] = { kind = "reagent", entries = regMerged } end

		-- Save sorted slot snapshot so subsequent manual drags stay exactly where dropped!
		if ch and not hasHiddenBags(win) then
			if type(ch.visualOrder) ~= "table" then ch.visualOrder = {} end
			local nCodes, jCodes, sCodes, rCodes = {}, {}, {}, {}
			for i = 1, #normalMerged do nCodes[i] = packSlot(normalMerged[i].bag, normalMerged[i].slot) end
			for i = 1, #junkItems do jCodes[i] = packSlot(junkItems[i].bag, junkItems[i].slot) end
			for i = 1, #specMergedAll do sCodes[i] = packSlot(specMergedAll[i].bag, specMergedAll[i].slot) end
			for i = 1, #regMerged do rCodes[i] = packSlot(regMerged[i].bag, regMerged[i].slot) end
			ch.visualOrder[modeKey] = { normal = nCodes, junk = jCodes, special = sCodes, reagent = rCodes }
		end
		win._resortNow = false
	elseif useVisualSort then
		local seen = {}
		local normalMerged, junkActive, specMerged, regMerged = {}, {}, {}, {}
		local newNormalCodes, newJunkCodes, newSpecCodes, newRegCodes = {}, {}, {}, {}

		if type(savedOrder.normal) == "table" then
			for i = 1, #savedOrder.normal do
				local code = savedOrder.normal[i]
				local e = slotLookup[code]
				if e and e.kind == "normal" and not seen[code] then
					seen[code] = true
					normalMerged[#normalMerged + 1] = e
					newNormalCodes[#newNormalCodes + 1] = code
				end
			end
		end
		if type(savedOrder.junk) == "table" then
			for i = 1, #savedOrder.junk do
				local code = savedOrder.junk[i]
				local e = slotLookup[code]
				if e and e.kind == "normal" and not seen[code] then
					seen[code] = true
					if e.info then
						junkActive[#junkActive + 1] = e
						newJunkCodes[#newJunkCodes + 1] = code
					else
						-- Sold / deleted / moved out of junk row: fold empty slot cleanly back to normal
						normalMerged[#normalMerged + 1] = e
						newNormalCodes[#newNormalCodes + 1] = code
					end
				end
			end
		end
		if type(savedOrder.special) == "table" then
			for i = 1, #savedOrder.special do
				local code = savedOrder.special[i]
				local e = slotLookup[code]
				if e and e.kind == "special" and not seen[code] then
					seen[code] = true
					specMerged[#specMerged + 1] = e
					newSpecCodes[#newSpecCodes + 1] = code
				end
			end
		end
		if type(savedOrder.reagent) == "table" then
			for i = 1, #savedOrder.reagent do
				local code = savedOrder.reagent[i]
				local e = slotLookup[code]
				if e and e.kind == "reagent" and not seen[code] then
					seen[code] = true
					regMerged[#regMerged + 1] = e
					newRegCodes[#newRegCodes + 1] = code
				end
			end
		end
		-- Append any newly equipped or migrated bag slots into their proper section
		for i = 1, #slotOrderList do
			local e = slotOrderList[i]
			if not seen[e.code] then
				seen[e.code] = true
				if e.kind == "reagent" then
					regMerged[#regMerged + 1] = e
					newRegCodes[#newRegCodes + 1] = e.code
				elseif e.kind == "special" then
					specMerged[#specMerged + 1] = e
					newSpecCodes[#newSpecCodes + 1] = e.code
				else
					normalMerged[#normalMerged + 1] = e
					newNormalCodes[#newNormalCodes + 1] = e.code
				end
			end
		end
		if ch and not hasHiddenBags(win) then
			ch.visualOrder[modeKey] = { normal = newNormalCodes, junk = newJunkCodes, special = newSpecCodes, reagent = newRegCodes }
		end

		if #normalMerged > 0 then baseSections[#baseSections + 1] = { kind = "normal", entries = normalMerged } end
		if #junkActive > 0 then baseSections[#baseSections + 1] = { kind = "junk", entries = junkActive } end
		appendSpecialSections(baseSections, specMerged)
		if #regMerged > 0 then baseSections[#baseSections + 1] = { kind = "reagent", entries = regMerged } end
	else
		baseSections = rawSections
	end

	local function keyDisplayCount(kb, testCols)
		if kb.size <= testCols then return kb.size end
		return math.min(kb.size, math.max(testCols, math.ceil((kb.maxUsed + 2) / testCols) * testCols))
	end

	-- Pure arithmetic viewport sizing (zero item API calls inside loop!)
	local screenW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1280
	local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
	if screenW < 400 then screenW = 1280 end
	if screenH < 300 then screenH = 768 end
	local maxWinW = screenW - 40
	local maxWinH = screenH - 70
	local topOffset = 58

	local function calcDims(c, sz, g)
		local st = sz + g
		local rows = 0
		local numSecs = #baseSections
		for i = 1, #baseSections do
			rows = rows + math.max(1, math.ceil(#baseSections[i].entries / c))
		end
		if #keyBagInfos > 0 then
			local keySlotsCnt = 0
			for i = 1, #keyBagInfos do keySlotsCnt = keySlotsCnt + keyDisplayCount(keyBagInfos[i], c) end
			if keySlotsCnt > 0 then
				numSecs = numSecs + 1
				rows = rows + math.max(1, math.ceil(keySlotsCnt / c))
			end
		end
		rows = math.max(1, rows)
		local sectionGaps = math.max(0, numSecs - 1)
		local gw = c * st - g
		local gh = math.max(84, rows * st - g + sectionGaps * SECTION_GAP)
		local ww = math.max(250, gw) + 40
		local wh = gh + topOffset + 52 + barH
		return rows, sectionGaps, gw, gh, ww, wh
	end

	local totalRows, sectionGaps, gridW, gridH, winW, winH = calcDims(cols, slotSize, gap)
	while winW > maxWinW and slotSize > 28 do
		slotSize = slotSize - 2
		gap = slotSize <= 32 and 3 or 4
		totalRows, sectionGaps, gridW, gridH, winW, winH = calcDims(cols, slotSize, gap)
	end
	while winW > maxWinW and cols > 6 do
		cols = cols - 1
		totalRows, sectionGaps, gridW, gridH, winW, winH = calcDims(cols, slotSize, gap)
	end
	while winH > maxWinH and slotSize > 28 do
		slotSize = slotSize - 2
		gap = slotSize <= 32 and 3 or 4
		totalRows, sectionGaps, gridW, gridH, winW, winH = calcDims(cols, slotSize, gap)
	end
	while winH > maxWinH and cols < 16 and (winW + slotSize + gap) <= maxWinW do
		cols = cols + 1
		totalRows, sectionGaps, gridW, gridH, winW, winH = calcDims(cols, slotSize, gap)
	end

	local sections = {}
	for i = 1, #baseSections do sections[#sections + 1] = baseSections[i] end
	if #keyBagInfos > 0 then
		local keyList = {}
		for i = 1, #keyBagInfos do
			local kb = keyBagInfos[i]
			local cnt = keyDisplayCount(kb, cols)
			for s = 1, cnt do keyList[#keyList + 1] = kb.entries[s] end
		end
		if #keyList > 0 then sections[#sections + 1] = { kind = "key", entries = keyList } end
	end

	-- Slots are only placed again when their order or the sizes changed. Hiding a button drops a click held on it and
	-- closes its stack-split box, so a slot that stays in the window is never hidden either.
	local step = slotSize + gap
	local layout = { cols, slotSize, gap, barH, gridW, gridH, live and 1 or 0 }
	for si = 1, #sections do
		local sec = sections[si]
		layout[#layout + 1] = sec.kind
		layout[#layout + 1] = sec.tone and sec.tone.key or ""
		layout[#layout + 1] = #sec.entries
		for ei = 1, #sec.entries do
			layout[#layout + 1] = packSlot(sec.entries[ei].bag, sec.entries[ei].slot)
		end
	end
	local needLayout = relayout or not sameList(win._layout, layout)
	local canLayout = needLayout and not inCombat()
	if needLayout and inCombat() then layoutPendingAfterCombat = true end
	local placed = {}

	-- Place each section (Normal -> Junk -> Reagent -> Keyring) with clean dividers and zero server moves
	local row, extraY, divIdx = 0, 0, 0
	for si = 1, #sections do
		local sec = sections[si]
		if si > 1 then
			if canLayout then
				divIdx = divIdx + 1
				local line = win._dividers[divIdx]
				if not line then
					line = win._grid:CreateTexture(nil, "ARTWORK")
					win._dividers[divIdx] = line
				end
				if sec.kind == "special" and sec.tone and sec.tone.rim then
					line:SetColorTexture(sec.tone.rim[1] * 0.72, sec.tone.rim[2] * 0.72, sec.tone.rim[3] * 0.72, 0.62)
				elseif sec.kind == "reagent" then
					line:SetColorTexture(0.24, 0.56, 0.44, 0.55)
				elseif sec.kind == "key" then
					line:SetColorTexture(0.68, 0.54, 0.22, 0.55)
				else
					line:SetColorTexture(0.50, 0.44, 0.34, 0.45)
				end
				local lineY = row * step + extraY + math.floor(SECTION_GAP / 2) - 2
				line:ClearAllPoints()
				line:SetPoint("TOPLEFT", win._grid, "TOPLEFT", 2, -lineY)
				line:SetSize(math.max(240, gridW) - 4, 1)
				line:Show()
			end
			extraY = extraY + SECTION_GAP
		end

		local col = 0
		for ei = 1, #sec.entries do
			local e = sec.entries[ei]
			local proxy = ensureBagProxy(win, e.bag)
			local slotMap = win._slotsByBag[e.bag]
			local btn = slotMap[e.slot]
			if not btn and not inCombat() then
				btn = createSlotButton(proxy, e.bag, e.slot)
				slotMap[e.slot] = btn
			end
			if btn then
				btn._forceCached = not live
				if canLayout then
					btn:SetSize(slotSize, slotSize)
					local nt = btn.GetNormalTexture and btn:GetNormalTexture()
					if nt and nt.SetSize then nt:SetSize(math.floor(slotSize * 1.73), math.floor(slotSize * 1.73)) end
					if btn.IconBorder and btn.IconBorder.SetSize then btn.IconBorder:SetSize(slotSize, slotSize) end
					if btn.IconQuestTexture and btn.IconQuestTexture.SetSize then btn.IconQuestTexture:SetSize(slotSize, slotSize) end
					btn:ClearAllPoints()
					btn:SetPoint("TOPLEFT", win._grid, "TOPLEFT", col * step, -(row * step + extraY))
					btn:Show()
					placed[btn] = true
				end
				updateSlotButton(btn, e.info, e.family, win._query, win._focusedBag, e.bagName)
				col = col + 1
				if col >= cols then
					col = 0
					row = row + 1
				end
			end
		end
		if col > 0 then row = row + 1 end
	end

	if canLayout then
		for _, map in pairs(win._slotsByBag) do
			for _, btn in pairs(map) do
				if not placed[btn] then btn:Hide() end
			end
		end
		for i = divIdx + 1, #win._dividers do win._dividers[i]:Hide() end
		win._layout = layout
	end

	if win._sortBtn then
		win._sortBtn:SetShown(live and true or false)
		if win._reserveBtn then win._reserveBtn:SetShown(live and true or false) end
		if win._sortBtn._border then
			if useVisualSort then
				win._sortBtn._border:SetVertexColor(1.0, 0.85, 0.35)
			else
				win._sortBtn._border:SetVertexColor(1, 1, 1)
			end
		end
		if canLayout and win._searchBox then
			win._searchBox:ClearAllPoints()
			win._searchBox:SetPoint("LEFT", win._toolbar, "LEFT", 4, 0)
			if live then
				win._searchBox:SetPoint("RIGHT", win._reserveBtn or win._sortBtn, "LEFT", -6, 0)
			else
				win._searchBox:SetPoint("RIGHT", win._charBtn, "LEFT", -6, 0)
			end
		end
	end

	if canLayout then
		layoutToolbar(win, gridW < 280)
		win._grid:SetSize(math.max(250, gridW), gridH)
		win._inset:ClearAllPoints()
		win._inset:SetPoint("TOPLEFT", 10, -topOffset)
		win._inset:SetPoint("BOTTOMRIGHT", -10, 30 + barH)
		win:SetSize(winW, gridH + topOffset + 52 + barH)
	end

	if win._delJunkBtn then
		if live and ns.Sort and ns.Sort.listCheapJunk then
			local cheap = ns.Sort.listCheapJunk(known)
			win._delJunkBtn:Show()
			if #cheap > 0 then
				setText(win._delJunkBtn, string.format(L("Çöp Sil (%d)", "Del (%d)"), #cheap))
				if win._delJunkBtn.Enable then win._delJunkBtn:Enable() end
				win._delJunkBtn:SetAlpha(1.0)
			else
				setText(win._delJunkBtn, L("Çöp Sil", "Del Junk"))
				if win._delJunkBtn.Disable then win._delJunkBtn:Disable() end
				win._delJunkBtn:SetAlpha(0.55)
			end
		else
			win._delJunkBtn:Hide()
		end
	end
	if win._questCleanBtn then
		if live and (db and db.markStaleQuestItems ~= false) and gridW >= 340 and ns.QuestClean and ns.QuestClean.listStaleItems then
			local stale = ns.QuestClean.listStaleItems(known)
			if #stale > 0 then
				setText(win._questCleanBtn, string.format(L("Görev (%d)", "Quest (%d)"), #stale))
				win._questCleanBtn:Show()
			else
				win._questCleanBtn:Hide()
			end
		else
			win._questCleanBtn:Hide()
		end
	end

	if not win._isBank and ns.Reserve and ns.Reserve.onBagsRefreshed then ns.Reserve.onBagsRefreshed() end

	if win._isBank and (normalTotal + specTotal + reagTotal) == 0 then
		setText(win._emptyHint, L("Bu karakterle henüz banka açılmadı.\nBankacıya gidince otomatik kaydedilecek.",
			"Bank not scanned yet for this character.\nVisit a banker once to save it."))
		win._emptyHint:Show()
	else
		win._emptyHint:Hide()
	end

	win._lastGridW = gridW
	win._spaceBreakdown = {
		normalFree = normalFree,
		normalTotal = normalTotal,
		specGroups = specGroups,
		reagFree = reagFree,
		reagTotal = reagTotal,
		keyUsed = keyUsed,
		keyTotal = keyTotal,
	}
	local barBags = win._isBank and bags or ns.getInventoryBags(true)
	refreshBagBar(win, barBags, realm, charKey, cols, gridW)
	local extraBadges = 0
	local freeStr = (normalFree == 0 and normalTotal > 0) and "|cffff55550|r" or tostring(normalFree)
	local summary = string.format(L("Boş: %s / %d", "Free: %s / %d"), freeStr, normalTotal)
	for i = 1, #specGroups do
		local g = specGroups[i]
		if g.free > 0 then
			summary = summary .. "  |c" .. g.tone.hex .. "+" .. g.free .. "|r"
			extraBadges = extraBadges + 1
		end
	end
	if reagFree > 0 then
		summary = summary .. "  |c" .. ns.BAG_TONES.reagent.hex .. "+" .. reagFree .. "|r"
		extraBadges = extraBadges + 1
	end
	local compactFooter = gridW < 340 or extraBadges > 0
	if keyTotal > 0 and not win._isBank then
		if compactFooter then
			summary = summary .. "  |cffd4af37K:" .. keyUsed .. "|r"
		else
			summary = summary .. "   |cffd4af37" .. string.format(L("Anahtar: %d", "Keys: %d"), keyUsed) .. "|r"
		end
	end
	setText(win._slotSummary, summary)
	setText(win._moneyText, P.formatMoney(ch and ch.money or 0, "icons"))
	if win._mailBtn and win._mailBtn._alertDot then
		local exp = Store.getExpiringMailSummary(3)
		win._mailBtn._alertDot:SetShown(exp and exp.count > 0 or false)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Cross-Character "Tüm Karakterlerde Ara" Window (Native Blizzard PortraitFrame)

local SEARCH_ROWS = 10
local SEARCH_ROW_H = 42

local function refreshSearchResults()
	if not searchWin or not db then return end
	local q = searchWin._box:GetText() or ""
	searchQuery = q
	local results = Store.searchAllCharacters(q)
	searchWin._results = results

	local maxOff = math.max(0, #results - SEARCH_ROWS)
	local off = math.min(searchWin._offset or 0, maxOff)
	if off < 0 then off = 0 end
	searchWin._offset = off

	local curRealm = Store.current()
	local nowTs = (time and time()) or 0
	local grandTotal = 0
	for i = 1, #results do grandTotal = grandTotal + results[i].total end

	for i = 1, SEARCH_ROWS do
		local row = searchWin._rows[i]
		local item = results[off + i]
		if item then
			row._item = item
			row._icon:SetTexture(item.icon)
			local _, _, _, hex = ns.qualityColor(item.quality)
			setText(row._name, "|c" .. hex .. item.name .. "|r")
			setText(row._total, "|cffffd100x" .. tostring(item.total) .. "|r")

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
					who = who .. " |cff888888(" .. e.realm .. ")|r"
				end
				parts[#parts + 1] = who .. ": " .. locText
			end
			setText(row._owners, table.concat(parts, "  |cff777777/|r  "))
			row:Show()
		else
			row._item = nil
			row:Hide()
		end
	end

	setText(searchWin._status, string.format(L("%d eşya türü (toplam %d adet)", "%d item type(s) (%d total)"), #results, grandTotal))
	searchWin._empty:SetShown(#results == 0)
end

local function buildSearchWindow()
	searchWin = createBlizzardWindow("BagForeverSearchFrame", 520, 520, "searchPos")
	searchWin._offset = 0
	searchWin._results = {}
	searchWin._rows = {}
	setWindowTitle(searchWin, "Bag Forever - " .. L("Tüm Karakterlerde Ara", "Search All Characters"))

	local box = createSearchBox(searchWin, 420, L("Eşya adı, #ID veya etiket... (ör: boe, Silk)", "Item name, #ID, or tag... (e.g. boe, Silk)"), function()
		searchWin._offset = 0
		refreshSearchResults()
	end, L("Eşya adı, #ID veya etiket: boe, bagli, gorev, cop, yesil, mavi, mor, ekipman, malzeme, >1g",
		"Name, #ID, or tag: boe, bound, quest, junk, green, blue, epic, equip, reagent, >1g"))
	box:SetPoint("TOPLEFT", 66, -32)
	box:SetPoint("TOPRIGHT", -14, -32)
	searchWin._box = box

	local inset = createInset(searchWin)
	inset:SetPoint("TOPLEFT", 10, -60)
	inset:SetPoint("BOTTOMRIGHT", -10, 28)

	local listArea = CreateFrame("Frame", nil, inset)
	listArea:SetPoint("TOPLEFT", 6, -6)
	listArea:SetPoint("BOTTOMRIGHT", -6, 6)
	listArea:EnableMouseWheel(true)
	listArea:SetScript("OnMouseWheel", function(_, delta)
		local maxOff = math.max(0, #(searchWin._results or {}) - SEARCH_ROWS)
		searchWin._offset = math.max(0, math.min(maxOff, (searchWin._offset or 0) - delta * 2))
		refreshSearchResults()
	end)

	local empty = listArea:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("CENTER", 0, 0)
	setText(empty, L("Eşleşen eşya bulunamadı.", "No matching items found."))
	empty:Hide()
	searchWin._empty = empty

	for i = 1, SEARCH_ROWS do
		local row = CreateFrame("Button", nil, listArea)
		row:SetHeight(SEARCH_ROW_H)
		row:SetPoint("TOPLEFT", 0, -(i - 1) * SEARCH_ROW_H)
		row:SetPoint("TOPRIGHT", 0, -(i - 1) * SEARCH_ROW_H)

		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0.01)

		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")

		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetSize(30, 30)
		icon:SetPoint("LEFT", 6, 0)

		local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		nameFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -4)
		nameFs:SetPoint("RIGHT", -64, 0)
		nameFs:SetJustifyH("LEFT")

		local totalFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		totalFs:SetPoint("TOPRIGHT", -8, -4)
		totalFs:SetJustifyH("RIGHT")

		local ownersFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		ownersFs:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 4)
		ownersFs:SetPoint("RIGHT", -8, 0)
		ownersFs:SetJustifyH("LEFT")

		row._icon, row._name, row._total, row._owners = icon, nameFs, totalFs, ownersFs

		row:SetScript("OnEnter", function(self)
			if self._item and self._item.link and GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				pcall(GameTooltip.SetHyperlink, GameTooltip, self._item.link)
				GameTooltip:Show()
			end
		end)
		row:SetScript("OnLeave", function()
			if GameTooltip then GameTooltip:Hide() end
		end)
		row:SetScript("OnClick", function(self)
			local item = self._item
			if not item then return end
			if IsShiftKeyDown and IsShiftKeyDown() and HandleModifiedItemClick and item.link then
				pcall(HandleModifiedItemClick, item.link)
				return
			end
			local first = item.entries and item.entries[1]
			if first then
				viewRealm, viewCharKey = first.realm, first.charKey
				if first.bags > 0 then
					UI.showBags()
					if bagWin and bagWin._searchBox then bagWin._searchBox:SetText(item.name) end
				elseif first.bank > 0 then
					UI.showBank()
					if bankWin and bankWin._searchBox then bankWin._searchBox:SetText(item.name) end
				elseif first.mail > 0 then
					UI.openMail(item.name, false)
				end
			end
		end)

		row:Hide()
		searchWin._rows[i] = row
	end

	local status = searchWin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	status:SetPoint("BOTTOMLEFT", 14, 9)
	searchWin._status = status

	local hint = searchWin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMRIGHT", -14, 9)
	setText(hint, L("Tıkla: karakterde aç | Shift+Tıkla: linkle", "Click: open on char | Shift+Click: link"))

	restorePosition(searchWin, "searchPos", "CENTER", 0, 20)
	searchWin:Hide()
end

-- ---------------------------------------------------------------------------------------------
-- Offline Mailbox Viewer & Live Expiry Countdown Window (Native Blizzard PortraitFrame)

local MAIL_ROWS = 10
local MAIL_ROW_H = 42

local function refreshMailBadges()
	local exp = Store.getExpiringMailSummary(3)
	local show = exp and exp.count > 0 or false
	if bagWin and bagWin._mailBtn and bagWin._mailBtn._alertDot then
		bagWin._mailBtn._alertDot:SetShown(show)
	end
	if bankWin and bankWin._mailBtn and bankWin._mailBtn._alertDot then
		bankWin._mailBtn._alertDot:SetShown(show)
	end
end

local function refreshMailList()
	if not mailWin or not db then return end
	local realm, charKey, ch = getViewedChar()
	local allChars = mailWin._allChars and true or false
	local q = mailWin._box and mailWin._box:GetText() or ""

	if allChars then
		setWindowTitle(mailWin, L("Posta", "Mailbox") .. " - " .. L("Tüm Karakterler", "All Characters"))
	else
		local isCurrent = Store.isCurrentChar(realm, charKey)
		local live = isCurrent and Store.atMail
		local who = ch and ns.colorizeClass(ch.name or charKey, ch.class) or charKey
		local tag = live and (" |cff44dd88(" .. L("Canlı", "Live") .. ")|r")
			or (" |cffaaaaaa(" .. L("Çevrimdışı", "Offline") .. ")|r")
		setWindowTitle(mailWin, L("Posta", "Mailbox") .. " - " .. who .. tag)
	end

	if mailWin._scopeBtn then
		setText(mailWin._scopeBtn, allChars and L("Tek Kar.", "1 Char") or L("Tümü", "All"))
	end

	local data = Store.getMailEntries({
		allChars = allChars,
		realm = realm,
		charKey = charKey,
		query = q,
	})
	local entries = data.entries or {}
	mailWin._entries = entries

	local maxOff = math.max(0, #entries - MAIL_ROWS)
	local off = math.min(mailWin._offset or 0, maxOff)
	if off < 0 then off = 0 end
	mailWin._offset = off

	local curRealm = Store.current()
	for i = 1, MAIL_ROWS do
		local row = mailWin._rows[i]
		local e = entries[off + i]
		if e then
			row._entry = e
			row._icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

			if e.kind == "gold" then
				setText(row._name, P.formatMoney(e.amount, "icons"))
			else
				local _, _, _, hex = ns.qualityColor(e.quality)
				local cntStr = (e.count and e.count > 1) and (" |cffffd100x" .. tostring(e.count) .. "|r") or ""
				local codStr = (e.cod and e.cod > 0) and (" |cffff5555[COD " .. P.formatMoney(e.cod, false) .. "]|r") or ""
				setText(row._name, "|c" .. hex .. (e.name or "?") .. "|r" .. cntStr .. codStr)
			end

			local subParts = {}
			if allChars then
				local who = ns.colorizeClass(e.charName or e.charKey, e.class)
				if not db.sameRealmOnly and e.realm and e.realm ~= curRealm then
					who = who .. " |cff888888(" .. e.realm .. ")|r"
				end
				subParts[#subParts + 1] = who
			end
			if e.from and e.from ~= "" then
				subParts[#subParts + 1] = L("Gönderen: ", "From: ") .. "|cffffffff" .. e.from .. "|r"
			end
			if e.sub and e.sub ~= "" and e.sub ~= e.name then
				subParts[#subParts + 1] = "|cffaaaaaa" .. e.sub .. "|r"
			end
			if e.ret then
				subParts[#subParts + 1] = "|cffffaa44(" .. L("İade", "Returned") .. ")|r"
			end
			setText(row._sub, table.concat(subParts, "  |cff777777-|r  "))

			if e.secondsLeft ~= nil then
				setText(row._timer, P.formatTimeLeftColored(e.secondsLeft, L))
				setText(row._fate, P.mailFate(e.del, L))
			else
				-- Saved before Bag Forever kept mail times (0.1.0): known after that character opens the mailbox.
				setText(row._timer, "|cff888888?|r")
				setText(row._fate, "")
			end
			row:Show()
		else
			row._entry = nil
			row:Hide()
		end
	end

	local statusStr = string.format(L("%d ek (%d eşya)", "%d entry(s) (%d item(s))"), #entries, data.totalItems or 0)
	if data.totalGold and data.totalGold > 0 then
		statusStr = statusStr .. "  +  " .. P.formatMoney(data.totalGold, "icons")
	end
	setText(mailWin._status, statusStr)

	local unknownTime = false
	for i = 1, #entries do
		if entries[i].secondsLeft == nil then unknownTime = true break end
	end
	if unknownTime then
		setText(mailWin._hint, "|cffffb833" .. L("Süre yoksa: o karakterle posta kutusunu bir kez aç", "No time? Open that character's mailbox once") .. "|r")
	else
		setText(mailWin._hint, L("Süresi en yakın olan en üstte", "Soonest expiring first"))
	end

	if #entries == 0 then
		if not allChars and not data.scanned and q == "" then
			setText(mailWin._empty, L("Bu karakterle henüz posta kutusu açılmadı.\nPosta kutusunu bir kez açınca otomatik kaydedilecek.",
				"Mailbox not scanned yet for this character.\nOpen the mailbox once to cache items & timers."))
		elseif q ~= "" then
			setText(mailWin._empty, L("Eşleşen posta bulunamadı.", "No matching mail found."))
		else
			setText(mailWin._empty, L("Posta kutusu boş.", "Mailbox is empty."))
		end
		mailWin._empty:Show()
	else
		mailWin._empty:Hide()
	end
	refreshMailBadges()
end

local function buildMailWindow()
	mailWin = createBlizzardWindow("BagForeverMailFrame", 520, 520, "mailPos")
	mailWin._offset = 0
	mailWin._entries = {}
	mailWin._rows = {}
	mailWin._allChars = false
	setWindowTitle(mailWin, "Bag Forever - " .. L("Posta Kutusu", "Mailbox"))

	local scopeBtn = createButton(mailWin, 64, 22, L("Tümü", "All"), function()
		mailWin._allChars = not mailWin._allChars
		mailWin._offset = 0
		refreshMailList()
	end, L("Tek karakter / tüm karakterler arasında geç", "Switch between current character and all characters"))
	scopeBtn:SetPoint("TOPRIGHT", -14, -30)
	mailWin._scopeBtn = scopeBtn

	local charBtn = createIconButton(mailWin, 22, "Interface\\Icons\\INV_Misc_GroupLooking", function(self)
		showCharMenu(self)
	end, L("Karakterler", "Characters"), L("Diğer karakterlerin posta kutusunu seç", "Select another character's mailbox"))
	charBtn:SetPoint("RIGHT", scopeBtn, "LEFT", -5, 0)

	local box = createSearchBox(mailWin, 320, L("Eşya, gönderen veya karakter ara...", "Search item, sender, or character..."), function()
		mailWin._offset = 0
		refreshMailList()
	end)
	box:SetPoint("TOPLEFT", 66, -32)
	box:SetPoint("RIGHT", charBtn, "LEFT", -8, 0)
	mailWin._box = box

	local inset = createInset(mailWin)
	inset:SetPoint("TOPLEFT", 10, -60)
	inset:SetPoint("BOTTOMRIGHT", -10, 28)

	local listArea = CreateFrame("Frame", nil, inset)
	listArea:SetPoint("TOPLEFT", 6, -6)
	listArea:SetPoint("BOTTOMRIGHT", -6, 6)
	listArea:EnableMouseWheel(true)
	listArea:SetScript("OnMouseWheel", function(_, delta)
		local maxOff = math.max(0, #(mailWin._entries or {}) - MAIL_ROWS)
		mailWin._offset = math.max(0, math.min(maxOff, (mailWin._offset or 0) - delta * 2))
		refreshMailList()
	end)

	local empty = listArea:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("CENTER", 0, 0)
	empty:SetWidth(360)
	empty:SetJustifyH("CENTER")
	empty:Hide()
	mailWin._empty = empty

	for i = 1, MAIL_ROWS do
		local row = CreateFrame("Button", nil, listArea)
		row:SetHeight(MAIL_ROW_H)
		row:SetPoint("TOPLEFT", 0, -(i - 1) * MAIL_ROW_H)
		row:SetPoint("TOPRIGHT", 0, -(i - 1) * MAIL_ROW_H)

		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0.01)

		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")

		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetSize(30, 30)
		icon:SetPoint("LEFT", 6, 0)

		local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		nameFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -4)
		nameFs:SetPoint("RIGHT", -84, 0)
		nameFs:SetJustifyH("LEFT")

		local timerFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		timerFs:SetPoint("TOPRIGHT", -8, -4)
		timerFs:SetJustifyH("RIGHT")

		-- Under the timer: what happens when the mail runs out (returned to the sender, or deleted).
		local fateFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fateFs:SetPoint("BOTTOMRIGHT", -8, 4)
		fateFs:SetJustifyH("RIGHT")

		local subFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 4)
		subFs:SetPoint("RIGHT", -84, 0)
		subFs:SetJustifyH("LEFT")

		row._icon, row._name, row._timer, row._sub, row._fate = icon, nameFs, timerFs, subFs, fateFs

		row:SetScript("OnEnter", function(self)
			local e = self._entry
			if not (e and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if e.kind == "item" and e.link then
				pcall(GameTooltip.SetHyperlink, GameTooltip, e.link)
			else
				GameTooltip:AddLine(ns.T(L("Postadaki Altın", "Attached Mail Gold")), 1, 0.82, 0)
				GameTooltip:AddLine(P.formatMoney(e.amount or 0, "icons"), 1, 1, 1)
				if e.from then GameTooltip:AddLine(ns.T(L("Gönderen: ", "From: ") .. e.from), 0.85, 0.85, 0.85) end
			end
			GameTooltip:AddLine(" ")
			if e.secondsLeft ~= nil then
				local label = e.del and L("Silinmesine kalan:", "Deleted in:")
					or L("Gönderene iadesine kalan:", "Returned to sender in:")
				GameTooltip:AddDoubleLine(ns.T(label), ns.T(P.formatTimeLeftColored(e.secondsLeft, L)), 0.85, 0.85, 0.85)
			else
				GameTooltip:AddLine(ns.T(L("Kalan süre bilinmiyor: bu karakterle posta kutusunu bir kez aç.",
					"Time left unknown: open this character's mailbox once.")), 1, 0.72, 0.2, true)
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function()
			if GameTooltip then GameTooltip:Hide() end
		end)
		row:SetScript("OnClick", function(self)
			local e = self._entry
			if not e then return end
			if IsShiftKeyDown and IsShiftKeyDown() and HandleModifiedItemClick and e.link then
				pcall(HandleModifiedItemClick, e.link)
			end
		end)

		row:Hide()
		mailWin._rows[i] = row
	end

	local status = mailWin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	status:SetPoint("BOTTOMLEFT", 14, 9)
	mailWin._status = status

	local hint = mailWin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMRIGHT", -14, 9)
	setText(hint, L("Süresi en yakın olan en üstte", "Soonest expiring first"))
	mailWin._hint = hint

	restorePosition(mailWin, "mailPos", "CENTER", 30, 0)
	mailWin:Hide()
end

-- ---------------------------------------------------------------------------------------------
-- Stale / Completed Quest Item Cleanup Window (Native Blizzard PortraitFrame, 1 Click = 1 Delete)

local QC_ROWS = 8
local QC_ROW_H = 40

local function refreshQuestCleanList()
	if not questCleanWin or not db then return end
	local items, unsure = ns.QuestClean.listStaleItems()
	local reading = ns.QuestClean.isReading()
	questCleanWin._entries = items

	local maxOff = math.max(0, #items - QC_ROWS)
	local off = math.min(questCleanWin._offset or 0, maxOff)
	if off < 0 then off = 0 end
	questCleanWin._offset = off

	local doneCnt, checkCnt = 0, 0
	for i = 1, #items do
		if items[i].status == "completed" then doneCnt = doneCnt + 1 else checkCnt = checkCnt + 1 end
	end

	for i = 1, QC_ROWS do
		local row = questCleanWin._rows[i]
		local e = items[off + i]
		if e then
			row._entry = e
			row._icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			local _, _, _, hex = ns.qualityColor(e.quality)
			local cntStr = (e.count and e.count > 1) and (" |cffffd100x" .. tostring(e.count) .. "|r") or ""
			setText(row._name, "|c" .. hex .. (e.name or "?") .. "|r" .. cntStr)

			local qTitle = e.questName and (" — " .. e.questName) or ""
			if e.status == "completed" then
				setText(row._sub, "|cffff5555" .. L("Görev tamamlandı", "Quest completed") .. "|r|cffcccccc" .. qTitle .. "|r")
			elseif e.status == "abandoned" then
				setText(row._sub, "|cffffa033" .. L("Aktif görevde yok", "Not in quest log") .. "|r|cffcccccc" .. qTitle .. "|r")
			else
				setText(row._sub, "|cffffcc66" .. L("Aktif görevlerle eşleşmedi (kontrol edin)", "Not matched in active quests (verify)") .. "|r")
			end
			if row._delBtn then
				setText(row._delBtn, L("Sil", "Del"))
			end
			row:Show()
		else
			row._entry = nil
			row:Hide()
		end
	end

	if questCleanWin._emptyHint then
		local hint = L("Çantada tamamlanmış veya eski görev eşyası bulunamadı.", "No completed or stale quest items found in your bags.")
		if reading then
			hint = L("Questie'nin görevleri okunuyor...", "Reading Questie's quests...")
		elseif unsure > 0 then
			hint = string.format(L("%d görev eşyası belirsiz: günlüğündeki bir görev isteyebilir.",
				"%d not certain: a quest in your log may need them."), unsure)
		end
		setText(questCleanWin._emptyHint, hint)
		questCleanWin._emptyHint:SetShown(#items == 0)
	end
	if questCleanWin._status then
		local text = ""
		if #items > 0 then
			text = string.format(L("%d tamamlanmış, %d kontrol edilecek", "%d completed, %d to check"), doneCnt, checkCnt)
		elseif unsure == 0 and not reading then
			text = L("Çanta temiz", "Bags clean")
		end
		if unsure > 0 and not reading then
			text = text .. (text ~= "" and ", " or "") .. string.format(L("%d belirsiz", "%d not certain"), unsure)
		end
		setText(questCleanWin._status, text)
	end
	if questCleanWin._resetKeptBtn then
		local kept = (ns.QuestClean and ns.QuestClean.keptCount) and ns.QuestClean.keptCount() or 0
		if kept > 0 then
			setText(questCleanWin._resetKeptBtn, string.format(L("Saklananı Sıfırla (%d)", "Reset Kept (%d)"), kept))
			questCleanWin._resetKeptBtn:Show()
		else
			questCleanWin._resetKeptBtn:Hide()
		end
	end
end

local function buildQuestCleanWindow()
	questCleanWin = createBlizzardWindow("BagForeverQuestCleanFrame", 460, 446, "questCleanPos")
	questCleanWin._rows = {}
	questCleanWin._entries = {}
	questCleanWin._offset = 0
	setWindowTitle(questCleanWin, "Bag Forever - " .. L("Eski Görev Eşyaları", "Stale Quest Items"))

	local infoBar = questCleanWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	infoBar:SetPoint("TOPLEFT", 64, -30)
	infoBar:SetPoint("TOPRIGHT", -14, -30)
	infoBar:SetJustifyH("LEFT")
	setText(infoBar, "|cffbbbbbb" .. L("Sil'e basınca onay penceresi açılır. Görev ödülleri ve kalıcı araçlar korunur.",
		"Clicking Delete opens a confirmation dialog. Rewards & permanent tools are protected.") .. "|r")

	local inset = createInset(questCleanWin)
	inset:SetPoint("TOPLEFT", 10, -58)
	inset:SetPoint("BOTTOMRIGHT", -10, 34)
	inset:EnableMouseWheel(true)
	inset:SetScript("OnMouseWheel", function(_, delta)
		local maxOff = math.max(0, #(questCleanWin._entries or {}) - QC_ROWS)
		questCleanWin._offset = math.max(0, math.min(maxOff, (questCleanWin._offset or 0) - delta))
		refreshQuestCleanList()
	end)

	local emptyHint = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	emptyHint:SetPoint("CENTER", 0, 0)
	emptyHint:SetWidth(360)
	emptyHint:SetJustifyH("CENTER")
	emptyHint:Hide()
	questCleanWin._emptyHint = emptyHint

	for i = 1, QC_ROWS do
		local row = CreateFrame("Button", nil, inset)
		row:SetHeight(QC_ROW_H - 2)
		row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * QC_ROW_H)
		row:SetPoint("TOPRIGHT", -6, -6 - (i - 1) * QC_ROW_H)

		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0.015)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetSize(30, 30)
		icon:SetPoint("LEFT", 4, 0)

		local delBtn = createButton(row, 52, 20, L("Sil", "Del"), function()
			local e = row._entry
			if e and ns.Core and ns.Core.askDeleteQuestItem then
				ns.Core.askDeleteQuestItem(e)
			end
		end)
		delBtn:SetPoint("RIGHT", -4, 0)

		local keepBtn = createButton(row, 54, 20, L("Sakla", "Keep"), function()
			local e = row._entry
			if e and ns.QuestClean and ns.QuestClean.keepItem then
				ns.QuestClean.keepItem(e.itemID)
				refreshQuestCleanList()
				UI.refreshBags(false)
			end
		end)
		keepBtn:SetPoint("RIGHT", delBtn, "LEFT", -4, 0)

		local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		nameFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -3)
		nameFs:SetPoint("RIGHT", keepBtn, "LEFT", -6, 0)
		nameFs:SetJustifyH("LEFT")

		local subFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 3)
		subFs:SetPoint("RIGHT", keepBtn, "LEFT", -6, 0)
		subFs:SetJustifyH("LEFT")

		row._icon, row._name, row._sub, row._delBtn, row._keepBtn = icon, nameFs, subFs, delBtn, keepBtn

		row:SetScript("OnEnter", function(self)
			local e = self._entry
			if not (e and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if GameTooltip.SetBagItem then
				pcall(GameTooltip.SetBagItem, GameTooltip, e.bag, e.slot)
			elseif e.link and GameTooltip.SetHyperlink then
				pcall(GameTooltip.SetHyperlink, GameTooltip, e.link)
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		row:SetScript("OnClick", function(self)
			local e = self._entry
			if e and IsShiftKeyDown and IsShiftKeyDown() and HandleModifiedItemClick and e.link then
				pcall(HandleModifiedItemClick, e.link)
			end
		end)

		row:Hide()
		questCleanWin._rows[i] = row
	end

	local status = questCleanWin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	status:SetPoint("BOTTOMLEFT", 14, 10)
	questCleanWin._status = status

	local resetKeptBtn = createButton(questCleanWin, 134, 20, L("Saklananı Sıfırla", "Reset Kept"), function()
		if ns.QuestClean and ns.QuestClean.resetKept then
			ns.QuestClean.resetKept()
			refreshQuestCleanList()
			UI.refreshBags(false)
		end
	end)
	resetKeptBtn:SetPoint("BOTTOMRIGHT", -12, 7)
	resetKeptBtn:Hide()
	questCleanWin._resetKeptBtn = resetKeptBtn

	restorePosition(questCleanWin, "questCleanPos", "CENTER", -30, 0)
	questCleanWin:Hide()
end

-- ---------------------------------------------------------------------------------------------
-- Settings Window (Native Blizzard PortraitFrame)

local function createCheck(parent, x, y, key, labelText, onToggle)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetPoint("TOPLEFT", x, y)
	cb:SetSize(24, 24)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
	setText(fs, labelText)
	cb:SetChecked(db and db[key] and true or false)
	cb:SetScript("OnClick", function(self)
		local v = self:GetChecked() and true or false
		db[key] = v
		if onToggle then onToggle(v) end
	end)
	return cb
end

local CHAR_ROWS = 5

local function setButtonActive(btn, active)
	if active then btn:Enable() else btn:Disable() end
	btn:SetAlpha(active and 1.0 or 0.45)
end

local function refreshSettingsChars()
	if not settingsWin or not settingsWin._charRows then return end
	local chars = Store.listCharacters({ sameRealmOnly = false, sameFactionOnly = false })
	for i = 1, #settingsWin._charRows do settingsWin._charRows[i]:Hide() end

	local offset = math.max(0, math.min(settingsWin._charOffset or 0, #chars - CHAR_ROWS))
	settingsWin._charOffset = offset
	local maxShow = math.min(#chars, CHAR_ROWS)
	local paged = #chars > CHAR_ROWS
	settingsWin._charPrev:SetShown(paged)
	settingsWin._charNext:SetShown(paged)
	setButtonActive(settingsWin._charPrev, offset > 0)
	setButtonActive(settingsWin._charNext, offset + CHAR_ROWS < #chars)
	settingsWin._charRange:SetText(paged and string.format("%d-%d / %d", offset + 1, offset + maxShow, #chars) or "")

	for i = 1, maxShow do
		local c = chars[offset + i]
		local row = settingsWin._charRows[i]
		if not row then
			row = CreateFrame("Frame", nil, settingsWin._inset)
			row:SetSize(305, 22)
			local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("LEFT", 0, 0)
			local del = createButton(row, 48, 20, L("Sil", "Del"))
			del:SetPoint("RIGHT", 0, 0)
			row._fs, row._del = fs, del
			settingsWin._charRows[i] = row
		end
		row:SetPoint("TOPLEFT", 10, -476 - (i - 1) * 22)
		setText(row._fs, ns.colorizeClass(c.name, c.class) .. " |cff888888(" .. c.realm .. ")|r")
		row._del:SetShown(not c.isCurrent)
		row._del:SetScript("OnClick", function()
			if ns.Core and ns.Core.askDeleteCharacter then ns.Core.askDeleteCharacter(c) end
		end)
		row:Show()
	end
end

local function scrollSettingsChars(step)
	settingsWin._charOffset = (settingsWin._charOffset or 0) + step
	refreshSettingsChars()
end

function UI.onCharacterDeleted()
	refreshSettingsChars()
	UI.refreshAll()
end

local function buildSettingsWindow()
	settingsWin = createBlizzardWindow("BagForeverSettingsFrame", 410, 674, nil)
	settingsWin._charRows = {}
	settingsWin._checks = {}
	setWindowTitle(settingsWin, "Bag Forever v" .. ns.VERSION .. " - " .. L("Ayarlar (bu karakter)", "Settings (this character)"))

	local inset = createInset(settingsWin)
	inset:SetPoint("TOPLEFT", 10, -60)
	inset:SetPoint("BOTTOMRIGHT", -10, 12)
	settingsWin._inset = inset

	local y = -8
	local function addOpt(key, tr, en, fn)
		settingsWin._checks[key] = createCheck(inset, 8, y, key, L(tr, en), fn)
		y = y - 22
	end

	addOpt("showTooltips", "Eşya tooltip'inde karakter adetlerini göster", "Show cross-character counts in tooltips")
	addOpt("sameRealmOnly", "Sadece bu sunucudaki karakterleri say", "Only count characters on this realm", function()
		UI.refreshSearch()
	end)
	addOpt("sameFactionOnly", "Sadece bu taraftaki karakterler", "Same faction only", function()
		UI.refreshSearch()
	end)
	addOpt("showBagBar", "Alt çanta çubuğunu göster", "Show bottom bag bar", function()
		UI.refreshBags(true)
		UI.refreshBank(true)
	end)
	addOpt("showKeyring", "Anahtarlığı çantaya dahil et", "Include Keyring in bags", function()
		UI.refreshBags(true)
	end)
	addOpt("showMinimap", "Minimap düğmesini göster", "Show the minimap button", function(v)
		UI.setMinimapShown(v)
	end)
	addOpt("highlightNewItems", "Yeni gelen eşyaları parlat", "Highlight newly acquired items", function(v)
		if not v and Store.clearAllNewItems then Store.clearAllNewItems() end
		UI.refreshBags(false)
	end)
	addOpt("showBoEBadge", "Satılabilir BoE eşyalarda etiket göster", "Show BoE badge on unbound gear", function()
		UI.refreshBags(false)
		UI.refreshBank(false)
	end)
	addOpt("markStaleQuestItems", "Tamamlanmış / eski görev eşyalarını işaretle", "Highlight completed & stale quest items", function()
		if ns.QuestClean and ns.QuestClean.invalidate then ns.QuestClean.invalidate() end
		UI.refreshBags(false)
		UI.refreshQuestClean()
	end)
	addOpt("visualSort", "Eşyaları türüne göre sırala (Junk en altta, 0 yük)", "Visual sort by item type (Junk at bottom, zero lag)", function(v)
		local _, _, ch = getViewedChar()
		if ch and ch.visualOrder then
			ch.visualOrder.bags = nil
			ch.visualOrder.bank = nil
		end
		if v then
			if bagWin then bagWin._resortNow = true end
			if bankWin then bankWin._resortNow = true end
		end
		UI.refreshAll()
	end)
	addOpt("autoOpenAtVendor", "Satıcıda çantayı otomatik aç", "Auto-open bags at vendor")
	addOpt("autoSellJunk", "Satıcıda gri çöpleri otomatik sat", "Auto-sell gray junk at vendor")
	addOpt("autoRepair", "Satıcıda ekipmanı otomatik onar", "Auto-repair gear at vendor")
	addOpt("lootFilterEnabled", "Akıllı Loot: Eşik altındaki ucuz çöpleri alma", "Smart Loot: skip cheap junk below price limit", function()
		if ns.Sort and ns.Sort.syncAutoLoot then ns.Sort.syncAutoLoot() end
	end)
	addOpt("lootCloseSkipped", "Akıllı Loot: Boş/atlanan loot penceresini 1 sn sonra kapat", "Smart Loot: auto-close empty/skipped loot window after 1s")

	-- What reserved slots are protected from (the switch itself is the padlock on the bag window)
	local resLbl = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	resLbl:SetPoint("TOPLEFT", 12, y - 6)
	setText(resLbl, L("Rezerve slot engeli:", "Reserved slots block:"))
	local function refreshReserve()
		if ns.Reserve and ns.Reserve.refresh then ns.Reserve.refresh() end
	end
	settingsWin._checks.reserveSell = createCheck(inset, 138, y, "reserveSell", L("Satış", "Selling"), refreshReserve)
	settingsWin._checks.reserveDisenchant = createCheck(inset, 208, y, "reserveDisenchant", "Disenchant", refreshReserve)
	settingsWin._checks.reserveBank = createCheck(inset, 306, y, "reserveBank", L("Banka", "Bank"), refreshReserve)
	y = y - 24

	y = y - 6
	local colLbl = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	colLbl:SetPoint("TOPLEFT", 12, y - 4)
	setText(colLbl, L("Çanta sütunu:", "Bag columns:"))

	local colMinus = createButton(inset, 24, 20, "-", function()
		db.columns = math.max(6, (db.columns or 10) - 1)
		settingsWin._colVal:SetText(tostring(db.columns))
		UI.refreshBags(true)
	end)
	colMinus:SetPoint("LEFT", colLbl, "RIGHT", 8, 0)

	local colVal = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	colVal:SetPoint("LEFT", colMinus, "RIGHT", 8, 0)
	colVal:SetText(tostring(db.columns or 10))
	settingsWin._colVal = colVal

	local colPlus = createButton(inset, 24, 20, "+", function()
		db.columns = math.min(16, (db.columns or 10) + 1)
		settingsWin._colVal:SetText(tostring(db.columns))
		UI.refreshBags(true)
	end)
	colPlus:SetPoint("LEFT", colVal, "RIGHT", 8, 0)

	-- Cheap junk price limit presets
	y = y - 28
	local priceLbl = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	priceLbl:SetPoint("TOPLEFT", 12, y - 4)
	setText(priceLbl, L("Çöp eşik:", "Junk limit:"))

	local priceVal = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	priceVal:SetPoint("LEFT", priceLbl, "RIGHT", 6, 0)
	priceVal:SetWidth(46)
	priceVal:SetJustifyH("LEFT")
	setText(priceVal, P.formatMoney(db.lootMinPrice or 50, "icons"))
	settingsWin._priceVal = priceVal

	local presets = {
		{ label = "0c",  copper = 0 },
		{ label = "25c", copper = 25 },
		{ label = "50c", copper = 50 },
		{ label = "1s",  copper = 100 },
		{ label = "5s",  copper = 500 },
		{ label = "10s", copper = 1000 },
	}
	local prevBtn = priceVal
	for i = 1, #presets do
		local pr = presets[i]
		local pb = createButton(inset, 34, 20, pr.label, function()
			db.lootMinPrice = pr.copper
			setText(priceVal, P.formatMoney(db.lootMinPrice, "icons"))
			UI.refreshBags(false)
		end)
		pb:SetPoint("LEFT", prevBtn, "RIGHT", i == 1 and 4 or 3, 0)
		prevBtn = pb
	end

	y = y - 28
	local langLbl = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	langLbl:SetPoint("TOPLEFT", 12, y - 4)
	setText(langLbl, L("Dil:", "Language:"))

	local trBtn = createButton(inset, 68, 20, "Türkçe", function()
		if db.lang ~= "tr" then
			db.lang, ns.lang = "tr", "tr"
			ns.setBindingNames()
			if ns.Core and ns.Core.askReload then ns.Core.askReload() end
		end
	end)
	trBtn:SetPoint("LEFT", langLbl, "RIGHT", 10, 0)

	local enBtn = createButton(inset, 68, 20, "English", function()
		if db.lang ~= "en" then
			db.lang, ns.lang = "en", "en"
			ns.setBindingNames()
			if ns.Core and ns.Core.askReload then ns.Core.askReload() end
		end
	end)
	enBtn:SetPoint("LEFT", trBtn, "RIGHT", 6, 0)

	local qcBtn = createButton(inset, 108, 20, L("Görev Temizle", "Quest Clean"), function()
		UI.toggleQuestClean()
	end)
	qcBtn:SetPoint("LEFT", enBtn, "RIGHT", 14, 0)

	local charsTitle = inset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	charsTitle:SetPoint("TOPLEFT", 12, -456)
	setText(charsTitle, L("Kayıtlı Karakterler", "Saved Characters"))

	-- More characters than rows: page with the buttons or scroll with the mouse wheel
	local charNext = createButton(inset, 24, 20, ">", function() scrollSettingsChars(CHAR_ROWS) end)
	charNext:SetPoint("TOPRIGHT", inset, "TOPLEFT", 315, -452)
	local charRange = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	charRange:SetPoint("RIGHT", charNext, "LEFT", -6, 0)
	local charPrev = createButton(inset, 24, 20, "<", function() scrollSettingsChars(-CHAR_ROWS) end)
	charPrev:SetPoint("RIGHT", charRange, "LEFT", -6, 0)
	settingsWin._charPrev, settingsWin._charRange, settingsWin._charNext = charPrev, charRange, charNext
	inset:EnableMouseWheel(true)
	inset:SetScript("OnMouseWheel", function(_, delta) scrollSettingsChars(-delta) end)

	settingsWin:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	settingsWin:Hide()
end

-- ---------------------------------------------------------------------------------------------
-- Native Minimap Button

local MINIMAP_SHAPES = {
	ROUND = { true, true, true, true },
	SQUARE = { false, false, false, false },
	["CORNER-TOPLEFT"] = { false, false, false, true },
	["CORNER-TOPRIGHT"] = { false, false, true, false },
	["CORNER-BOTTOMLEFT"] = { false, true, false, false },
	["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
	["SIDE-LEFT"] = { false, true, false, true },
	["SIDE-RIGHT"] = { true, false, true, false },
	["SIDE-TOP"] = { false, false, true, true },
	["SIDE-BOTTOM"] = { true, true, false, false },
	["TRICORNER-TOPLEFT"] = { false, true, true, true },
	["TRICORNER-TOPRIGHT"] = { true, false, true, true },
	["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
	["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function updateMinimapPos()
	if not minimapBtn or not Minimap then return end
	local angle = math.rad(db.minimapPos or ns.DEFAULTS.minimapPos)
	local cosA, sinA = math.cos(angle), math.sin(angle)
	local q = 1
	if cosA < 0 then q = q + 1 end
	if sinA > 0 then q = q + 2 end

	local mw = (Minimap.GetWidth and Minimap:GetWidth()) or 0
	local mh = (Minimap.GetHeight and Minimap:GetHeight()) or 0
	if mw < 80 then mw = ns.IS_FOREVER and 198 or 140 end
	if mh < 80 then mh = ns.IS_FOREVER and 198 or 140 end
	local rx = (mw / 2) + 5
	local ry = (mh / 2) + 5

	local shape = (GetMinimapShape and GetMinimapShape()) or "ROUND"
	local quad = MINIMAP_SHAPES[shape] or MINIMAP_SHAPES.ROUND
	local x, y
	if quad[q] then
		x, y = cosA * rx, sinA * ry
	else
		local diagX = math.sqrt(2 * rx * rx) - 10
		local diagY = math.sqrt(2 * ry * ry) - 10
		x = math.max(-rx, math.min(cosA * diagX, rx))
		y = math.max(-ry, math.min(sinA * diagY, ry))
	end
	minimapBtn:ClearAllPoints()
	minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- Shows or hides the button and remembers it (the settings box, /bagf minimap and the click on the button itself).
function UI.setMinimapShown(on)
	db.showMinimap = on and true or false
	if minimapBtn then minimapBtn:SetShown(db.showMinimap) end
	if settingsWin and settingsWin._checks.showMinimap then
		settingsWin._checks.showMinimap:SetChecked(db.showMinimap)
	end
end

local function buildMinimapButton()
	if not Minimap then return end
	minimapBtn = CreateFrame("Button", "BagForeverMinimapButton", Minimap)
	minimapBtn:SetSize(31, 31)
	minimapBtn:SetFrameStrata("MEDIUM")
	minimapBtn:SetFrameLevel(8)
	minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	minimapBtn:RegisterForDrag("LeftButton")

	local icon = minimapBtn:CreateTexture(nil, "BACKGROUND")
	icon:SetSize(20, 20)
	icon:SetPoint("CENTER", 0, 0)
	icon:SetTexture(LOGO_TEX)

	local border = minimapBtn:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT", 0, 0)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	minimapBtn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

	minimapBtn:SetScript("OnDragStart", function(self)
		if GameTooltip then GameTooltip:Hide() end
		self:SetScript("OnUpdate", function()
			if not (GetCursorPosition and Minimap.GetCenter) then return end
			local mx, my = Minimap:GetCenter()
			local scale = Minimap:GetEffectiveScale() or 1
			local cx, cy = GetCursorPosition()
			if mx and my and cx and cy then
				db.minimapPos = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
				updateMinimapPos()
			end
		end)
	end)
	minimapBtn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	minimapBtn:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)

	minimapBtn:SetScript("OnClick", function(_, button)
		local shift = IsShiftKeyDown and IsShiftKeyDown()
		if shift and button == "LeftButton" then
			if GameTooltip then GameTooltip:Hide() end
			UI.setMinimapShown(false)
			if ns.Print then
				ns.Print(L("Minimap düğmesi gizlendi. Geri getirmek için: /bagf minimap ya da Ayarlar (/bagf ayar).",
					"The minimap button is hidden. To bring it back: /bagf minimap or the settings (/bagf settings)."))
			end
		elseif shift then
			UI.toggleBank()
		elseif button == "RightButton" then
			UI.toggleSearch()
		else
			UI.toggleBags()
		end
	end)
	minimapBtn:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Bag Forever v" .. ns.VERSION, 1, 0.82, 0)
		GameTooltip:AddLine(ns.T(L("Sol tık: Çantayı aç/kapat", "Left click: Toggle bags")), 1, 1, 1)
		GameTooltip:AddLine(ns.T(L("Sağ tık: Tüm karakterlerde ara", "Right click: Search all characters")), 1, 1, 1)
		GameTooltip:AddLine(ns.T(L("Shift + sağ tık: Bankayı aç/kapat (çevrimdışı dahil)", "Shift + right click: Toggle bank (offline too)")), 1, 1, 1)
		GameTooltip:AddLine(ns.T(L("Shift + sol tık: Bu düğmeyi gizle", "Shift + left click: Hide this button")), 1, 1, 1)
		GameTooltip:AddLine(ns.T(L("Sürükle: Yerini değiştir", "Drag: Move it")), 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	minimapBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

	if Minimap.HookScript then
		pcall(Minimap.HookScript, Minimap, "OnSizeChanged", updateMinimapPos)
	end
	updateMinimapPos()
	minimapBtn:SetShown(db.showMinimap ~= false)
end

-- ---------------------------------------------------------------------------------------------
-- Public UI API

function UI.init(savedDb)
	db = savedDb
	if initialized then return end
	initialized = true

	viewRealm, viewCharKey = Store.current()

	bagWin = createContainerWindow("BagForeverBagFrame", false, "bagPos")
	restorePosition(bagWin, "bagPos", "BOTTOMRIGHT", -40, 80)

	bankWin = createContainerWindow("BagForeverBankFrame", true, "bankPos")
	restorePosition(bankWin, "bankPos", "TOPLEFT", 40, -100)

	buildSearchWindow()
	buildMailWindow()
	buildQuestCleanWindow()
	buildSettingsWindow()
	buildMinimapButton()
	refreshMailBadges()

	-- Pre-allocate bag slots outside combat so opening bags in combat stays taint-free.
	if not inCombat() then
		local ok, err = pcall(UI.refreshContainerWindow, bagWin, true)
		if not ok and ns.Core and ns.Core.log then
			ns.Core.log("UI.init pre-alloc error: " .. tostring(err))
		end
	end

	if ns.Core and ns.Core.on then
		ns.Core.on("PLAYER_REGEN_ENABLED", function()
			if ns.Sort and ns.Sort.onCombatEnd then ns.Sort.onCombatEnd() end
			if layoutPendingAfterCombat then
				layoutPendingAfterCombat = false
				UI.refreshBags(true)
				UI.refreshBank(true)
			end
		end)
	end
end

function UI.showBags()
	if not bagWin then return end
	if not bagWin:IsShown() then
		UI.refreshContainerWindow(bagWin, true)
		bagWin:Show()
	else
		UI.refreshContainerWindow(bagWin, false)
	end
end

-- Returns true when the window was open.
function UI.hideBags()
	if not (bagWin and bagWin:IsShown()) then return false end
	bagWin:Hide()
	return true
end

function UI.toggleBags()
	if not bagWin then return end
	if bagWin:IsShown() then UI.hideBags() else UI.showBags() end
end

function UI.showBank()
	if not bankWin then return end
	UI.refreshContainerWindow(bankWin, true)
	bankWin:Show()
end

function UI.hideBank()
	if bankWin and bankWin:IsShown() then bankWin:Hide() end
end

function UI.toggleBank()
	if not bankWin then return end
	if bankWin:IsShown() then UI.hideBank() else UI.showBank() end
end

-- Back to the current character (at a vendor, the bags must never show an alt's saved items).
function UI.viewCurrent()
	local r, k = Store.current()
	if viewRealm == r and viewCharKey == k then return end
	viewRealm, viewCharKey = r, k
	if bagWin and bagWin:IsShown() then UI.refreshBags(true) end
	if bankWin and bankWin:IsShown() then UI.refreshBank(true) end
end

function UI.onBankOpened()
	viewRealm, viewCharKey = Store.current()
	if db and db.replaceBank then
		UI.showBank()
		if db.autoOpenAtBank then UI.showBags() end
	end
end

function UI.onBankClosed()
	if bankWin and bankWin:IsShown() then
		UI.hideBank()
	end
	if db and db.replaceBank and db.autoOpenAtBank then
		UI.hideBags()
	end
end

function UI.openSearch(initialQuery)
	if not searchWin then return end
	if type(initialQuery) == "string" then
		searchWin._box:SetText(initialQuery)
	end
	searchWin._offset = 0
	refreshSearchResults()
	searchWin:Show()
	if searchWin._box and searchWin._box.SetFocus then searchWin._box:SetFocus() end
end

function UI.toggleSearch()
	if not searchWin then return end
	if searchWin:IsShown() then searchWin:Hide() else UI.openSearch(searchQuery) end
end

function UI.openMail(initialQuery, allChars)
	if not mailWin then return end
	if allChars ~= nil then
		mailWin._allChars = allChars and true or false
	end
	if type(initialQuery) == "string" and mailWin._box then
		mailWin._box:SetText(initialQuery)
	end
	mailWin._offset = 0
	refreshMailList()
	mailWin:Show()
end

function UI.toggleMail(initialQuery)
	if not mailWin then return end
	if mailWin:IsShown() and (not initialQuery or initialQuery == "") then
		mailWin:Hide()
	else
		local word = P.foldText(initialQuery or "")
		local showAll = (word == "all" or word == "tumu" or word == "hepsi")
		local q = showAll and "" or (initialQuery or "")
		UI.openMail(q, showAll or mailWin._allChars)
	end
end

function UI.refreshMail()
	refreshMailBadges()
	if mailWin and mailWin:IsShown() then
		refreshMailList()
	end
end

function UI.openQuestClean()
	if not questCleanWin then return end
	if ns.QuestClean and ns.QuestClean.invalidate then ns.QuestClean.invalidate() end
	questCleanWin._offset = 0
	refreshQuestCleanList()
	ns.QuestClean.logState()
	questCleanWin:Show()
end

function UI.toggleQuestClean()
	if not questCleanWin then return end
	if questCleanWin:IsShown() then
		questCleanWin:Hide()
	else
		UI.openQuestClean()
	end
end

function UI.refreshQuestClean()
	if questCleanWin and questCleanWin:IsShown() then
		refreshQuestCleanList()
	end
end

function UI.toggleSettings()
	if not settingsWin then return end
	if settingsWin:IsShown() then
		settingsWin:Hide()
	else
		if settingsWin._priceVal and db then
			setText(settingsWin._priceVal, P.formatMoney(db.lootMinPrice or 50, "icons"))
		end
		settingsWin._charOffset = 0
		refreshSettingsChars()
		settingsWin:Show()
	end
end

function UI.refreshBags(relayout)
	if bagWin and (bagWin:IsShown() or relayout) then
		UI.refreshContainerWindow(bagWin, relayout)
	end
end

function UI.refreshBank(relayout)
	if bankWin and (bankWin:IsShown() or relayout) then
		UI.refreshContainerWindow(bankWin, relayout)
	end
end

function UI.refreshSearch()
	if searchWin and searchWin:IsShown() then
		refreshSearchResults()
	end
end

function UI.resortWindow(isBank)
	local win = isBank and bankWin or bagWin
	if not win then return end
	win._resortNow = true
	if win:IsShown() then
		UI.refreshContainerWindow(win, true)
	end
end

function UI.refreshMoney()
	local realm, charKey, ch = getViewedChar()
	local txt = P.formatMoney(ch and ch.money or 0, "icons")
	if bagWin and bagWin._moneyText then setText(bagWin._moneyText, txt) end
	if bankWin and bankWin._moneyText then setText(bankWin._moneyText, txt) end
	if bankWin and bankWin:IsShown() then
		updateBankBuyControls(bankWin, realm, charKey)
	end
end

-- Fast lock updater: NEVER triggers full relayout during SortBags() event storms!
local function updateWinLock(win, bag, slot)
	if not (win and win:IsShown() and win._slotsByBag) then return end
	local realm, charKey = getViewedChar()
	local live = Store.isCurrentChar(realm, charKey) and (not win._isBank or Store.atBank)
	if not live then return end

	if type(bag) == "number" and type(slot) == "number" then
		local btn = win._slotsByBag[bag] and win._slotsByBag[bag][slot]
		if btn and SetItemButtonDesaturated then
			local _, _, _, _, _, locked = Store.getLiveContainerItem(bag, slot)
			local matched = (btn:GetAlpha() or 1) > 0.5
			pcall(SetItemButtonDesaturated, btn, (not matched) or (locked and true or false))
		end
	end
end

function UI.refreshLocks(bag, slot)
	updateWinLock(bagWin, bag, slot)
	updateWinLock(bankWin, bag, slot)
end

-- Fast cooldown updater: ONLY updates cooldown spirals, NEVER re-sorts or re-layouts!
local function updateWinCooldowns(win)
	if not (win and win:IsShown() and win._slotsByBag and CooldownFrame_Set) then return end
	local realm, charKey = getViewedChar()
	local live = Store.isCurrentChar(realm, charKey) and (not win._isBank or Store.atBank)
	if not live then return end
	local fn = (C_Container and C_Container.GetContainerItemCooldown) or GetContainerItemCooldown
	if not fn then return end
	for bag, map in pairs(win._slotsByBag) do
		for slot, btn in pairs(map) do
			if btn._cooldown and btn.hasItem then
				local ok, start, dur, enable = pcall(fn, bag, slot)
				if ok then pcall(CooldownFrame_Set, btn._cooldown, start, dur, enable) end
			end
		end
	end
end

function UI.refreshCooldowns()
	updateWinCooldowns(bagWin)
	updateWinCooldowns(bankWin)
end

function UI.onItemInfoReceived()
	UI.refreshBags(false)
	UI.refreshBank(false)
	UI.refreshSearch()
	UI.refreshMail()
	UI.refreshQuestClean()
end

function UI.refreshAll()
	UI.refreshBags(true)
	UI.refreshBank(true)
	UI.refreshSearch()
	UI.refreshMail()
	UI.refreshQuestClean()
end

function UI.resetPositions()
	if bagWin then restorePosition(bagWin, "bagPos", "BOTTOMRIGHT", -40, 80) end
	if bankWin then restorePosition(bankWin, "bankPos", "TOPLEFT", 40, -100) end
	if searchWin then restorePosition(searchWin, "searchPos", "CENTER", 0, 20) end
	if mailWin then restorePosition(mailWin, "mailPos", "CENTER", 30, 0) end
	if questCleanWin then restorePosition(questCleanWin, "questCleanPos", "CENTER", -30, 0) end
end
