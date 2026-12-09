local ADDON, ns = ...

ns.VERSION = "0.1.0"

-- Game fonts (Friz Quadrata, Arial Narrow) lack ş, ğ, ı, Ş, Ğ, İ and show boxes.
-- Every displayed string passes through ns.T; ns.realLetters = true keeps native glyphs (/bagf harf).
local LETTERS = {
	["\196\177"] = "i", ["\196\176"] = "I", -- ı İ
	["\196\159"] = "g", ["\196\158"] = "G", -- ğ Ğ
	["\197\159"] = "s", ["\197\158"] = "S", -- ş Ş
}
function ns.T(s)
	if type(s) ~= "string" or ns.realLetters then return s end
	return (s:gsub("[\196\197][\128-\191]", LETTERS))
end

-- Interface language: "tr" or "en" (default "en" for CurseForge; switchable in Settings or /bagf lang tr|en).
ns.lang = "en"
function ns.L(tr, en)
	if ns.lang == "tr" or en == nil then return tr end
	return en
end
function ns.isTr() return ns.lang == "tr" end

-- Client detection and bag container constants (WoW Forever 1.60.x & Classic Era 1.15.x).
-- Note: On WoW Forever (1.60.x), KEYRING_CONTAINER can be -1 while BANK_CONTAINER is nil (bank uses tab IDs).
ns.IS_FOREVER = (WOW_PROJECT_ID == 18)
ns.BACKPACK_BAG = BACKPACK_CONTAINER or 0
ns.KEYRING_BAG = KEYRING_CONTAINER or -2
ns.BANK_BAG = (BANK_CONTAINER and BANK_CONTAINER ~= ns.KEYRING_BAG) and BANK_CONTAINER or nil
ns.REGULAR_BAG_SLOTS = NUM_BAG_SLOTS or 4
ns.NUM_BAG_SLOTS = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
ns.NUM_BANK_BAGS = NUM_BANKBAGSLOTS
	or (Constants and Constants.InventoryConstants and Constants.InventoryConstants.NumCharacterBankSlots)
	or 6
ns.MAX_EQUIP_SLOT = INVSLOT_LAST_EQUIPPED or 19
ns.HEARTHSTONE_ID = HEARTHSTONE_ITEM_ID or 6948

function ns.isBankBag(bag)
	if type(bag) ~= "number" then return false end
	if ns.BANK_BAG and bag == ns.BANK_BAG then return true end
	return bag > ns.NUM_BAG_SLOTS and bag <= (ns.NUM_BAG_SLOTS + ns.NUM_BANK_BAGS)
end

-- Only the bags we show are saved. Other containers that send BAG_UPDATE (Forever's account bank tabs,
-- Classic Era's bank-bag container) would otherwise be saved as inventory bags and counted twice.
function ns.isTrackedBag(bag)
	if type(bag) ~= "number" then return false end
	if bag >= ns.BACKPACK_BAG and bag <= ns.NUM_BAG_SLOTS then return true end
	if bag == ns.KEYRING_BAG then return true end
	return ns.isBankBag(bag)
end

function ns.isKeyBag(bag, family)
	if bag == ns.KEYRING_BAG then return true end
	if Enum and Enum.BagIndex and Enum.BagIndex.Keyring and bag == Enum.BagIndex.Keyring then return true end
	if family == 9 or family == 0x0100 then return true end
	if bit and bit.band and type(family) == "number" and bit.band(family, 0x0100) ~= 0 then return true end
	return false
end

function ns.isReagentBag(bag, family)
	if ns.isKeyBag(bag, family) then return false end
	if REAGENTBANK_CONTAINER and bag == REAGENTBANK_CONTAINER then return true end
	if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag and bag == Enum.BagIndex.ReagentBag then return true end
	if type(bag) == "number" and bag > ns.REGULAR_BAG_SLOTS and bag <= ns.NUM_BAG_SLOTS then return true end
	if family == 0x0080000 then return true end
	if bit and bit.band and type(family) == "number" and bit.band(family, 0x0800) ~= 0 then return true end
	return false
end

function ns.getBagKind(bag, family)
	if ns.isKeyBag(bag, family) then return "key" end
	if ns.isReagentBag(bag, family) then return "reagent" end
	return "normal"
end

function ns.getInventoryBags(includeKeyring)
	local regular, reagent, keys = {}, {}, {}
	for i = ns.BACKPACK_BAG, ns.NUM_BAG_SLOTS do
		if ns.isKeyBag(i, 0) then
			keys[#keys + 1] = i
		elseif ns.isReagentBag(i, 0) then
			reagent[#reagent + 1] = i
		else
			regular[#regular + 1] = i
		end
	end
	if includeKeyring and ns.KEYRING_BAG then
		local already = false
		for i = 1, #keys do
			if keys[i] == ns.KEYRING_BAG then already = true end
		end
		if not already and (not HasKey or HasKey()) then
			keys[#keys + 1] = ns.KEYRING_BAG
		end
	end

	-- Order: regular bags first, Reagent bag next, Keyring ALWAYS last (bottom).
	local list = {}
	for i = 1, #regular do list[#list + 1] = regular[i] end
	for i = 1, #reagent do list[#list + 1] = reagent[i] end
	for i = 1, #keys do list[#list + 1] = keys[i] end
	return list
end

function ns.getBankBags()
	local list = {}
	if ns.BANK_BAG then
		list[#list + 1] = ns.BANK_BAG
	end
	for i = ns.NUM_BAG_SLOTS + 1, ns.NUM_BAG_SLOTS + ns.NUM_BANK_BAGS do
		list[#list + 1] = i
	end
	return list
end

-- Item quality RGB colors (fallback when GetItemQualityColor is unavailable).
ns.QUALITY_COLORS = {
	[0] = { 0.62, 0.62, 0.62, "ff9d9d9d" }, -- Poor
	[1] = { 1.00, 1.00, 1.00, "ffffffff" }, -- Common
	[2] = { 0.12, 1.00, 0.00, "ff1eff00" }, -- Uncommon
	[3] = { 0.00, 0.44, 0.87, "ff0070dd" }, -- Rare
	[4] = { 0.64, 0.21, 0.93, "ffa335ee" }, -- Epic
	[5] = { 1.00, 0.50, 0.00, "ffff8000" }, -- Legendary
	[6] = { 0.90, 0.80, 0.50, "ffe6cc80" }, -- Artifact
}

function ns.qualityColor(quality)
	quality = tonumber(quality) or 1
	if GetItemQualityColor then
		local ok, r, g, b, hex = pcall(GetItemQualityColor, quality)
		if ok and r and g and b then
			if type(hex) == "string" then hex = hex:gsub("^|c", "") end
			return r, g, b, hex or "ffffffff"
		end
	end
	local c = ns.QUALITY_COLORS[quality] or ns.QUALITY_COLORS[1]
	return c[1], c[2], c[3], c[4]
end

-- Class colors (fallback when RAID_CLASS_COLORS is unavailable).
ns.CLASS_COLORS = {
	WARRIOR = "ffc79c6e",
	PALADIN = "fff58cba",
	HUNTER  = "ffabd473",
	ROGUE   = "fffff569",
	PRIEST  = "ffffffff",
	SHAMAN  = "ff0070de",
	MAGE    = "ff69ccf0",
	WARLOCK = "ff9482c9",
	DRUID   = "ffff7d0a",
}

function ns.classHex(classToken)
	if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
		local c = RAID_CLASS_COLORS[classToken]
		if c.colorStr then return c.colorStr end
		return string.format("ff%02x%02x%02x", math.floor((c.r or 1) * 255), math.floor((c.g or 1) * 255), math.floor((c.b or 1) * 255))
	end
	return (classToken and ns.CLASS_COLORS[classToken]) or "ffffffff"
end

function ns.colorizeClass(name, classToken)
	return "|c" .. ns.classHex(classToken) .. tostring(name) .. "|r"
end

-- Distinct WoW-native slot tones for Reagent, Keyring, and profession bags.
-- wash = subtle translucent empty-slot tint; rim = outer NormalTexture frame tint.
ns.BAG_KIND_TONES = {
	reagent = { wash = { 0.14, 0.72, 0.55, 0.28 }, rim = { 0.42, 0.92, 0.76 } }, -- Emerald / teal
	key     = { wash = { 0.92, 0.68, 0.14, 0.28 }, rim = { 1.00, 0.84, 0.34 } }, -- Warm antique gold
}

ns.BAG_FAMILY_TONES = {
	[0x0001] = { wash = { 0.82, 0.66, 0.28, 0.22 }, rim = { 0.92, 0.78, 0.40 } }, -- Quiver
	[0x0002] = { wash = { 0.82, 0.66, 0.28, 0.22 }, rim = { 0.92, 0.78, 0.40 } }, -- Ammo
	[0x0004] = { wash = { 0.62, 0.30, 0.86, 0.24 }, rim = { 0.78, 0.48, 0.98 } }, -- Soul
	[0x0008] = { wash = { 0.74, 0.48, 0.26, 0.22 }, rim = { 0.88, 0.62, 0.38 } }, -- Leather
	[0x0020] = { wash = { 0.22, 0.76, 0.32, 0.24 }, rim = { 0.45, 0.92, 0.52 } }, -- Herb
	[0x0040] = { wash = { 0.30, 0.58, 0.94, 0.24 }, rim = { 0.52, 0.76, 1.00 } }, -- Enchant
	[0x0080] = { wash = { 0.84, 0.52, 0.22, 0.22 }, rim = { 0.95, 0.66, 0.34 } }, -- Engineering
	[0x0400] = { wash = { 0.62, 0.54, 0.44, 0.22 }, rim = { 0.78, 0.70, 0.58 } }, -- Mining
}

function ns.getBagTone(bag, family)
	local kind = ns.getBagKind(bag, family)
	if ns.BAG_KIND_TONES[kind] then return ns.BAG_KIND_TONES[kind] end
	if type(family) == "number" and family > 0 then
		if ns.BAG_FAMILY_TONES[family] then return ns.BAG_FAMILY_TONES[family] end
		if bit and bit.band then
			for mask, tone in pairs(ns.BAG_FAMILY_TONES) do
				if bit.band(family, mask) ~= 0 then return tone end
			end
		end
	end
	return nil
end

-- Account-wide SavedVariables defaults (filled recursively at PLAYER_LOGIN).
ns.DEFAULTS = {
	lang = "en",
	realLetters = false,
	replaceBags = true,
	replaceBank = true,
	showTooltips = true,
	sameRealmOnly = true,
	sameFactionOnly = false,
	showBagBar = true,
	showKeyring = false,
	visualSort = true,
	columns = 10,
	bankColumns = 12,
	slotSize = 37,
	minimapPos = 225,
	showMinimap = true,
	autoOpenAtVendor = true,
	autoOpenAtBank = true,
	autoOpenAtMail = true,
	autoOpenAtTrade = false,
	lootFilterEnabled = false,
	lootMinPrice = 50,
	lootFilterIncludeCommon = false,
	lootCloseSkipped = true,
	lootAutoLootRestore = nil,
	deleteCheapNotify = true,
	autoSellJunk = false,
	bagPos = nil,
	bankPos = nil,
	searchPos = nil,
	mailPos = nil,
	realms = {},
	items = {},
	log = {},
}

-- Key binding labels (Esc > Key Bindings > Bag Forever).
BINDING_HEADER_BAGFOREVER = "Bag Forever"
function ns.setBindingNames()
	BINDING_NAME_BAGFOREVER_TOGGLE = ns.T(ns.L("Çantayı aç / kapat", "Toggle unified bags"))
	BINDING_NAME_BAGFOREVER_BANK = ns.T(ns.L("Bankayı aç / kapat (çevrimdışı dahil)", "Toggle bank (including offline)"))
	BINDING_NAME_BAGFOREVER_MAIL = ns.T(ns.L("Posta kutusunu aç / kapat (çevrimdışı dahil)", "Toggle mailbox viewer (including offline)"))
	BINDING_NAME_BAGFOREVER_SEARCH = ns.T(ns.L("Tüm karakterlerde eşya ara", "Search items across all characters"))
	BINDING_NAME_BAGFOREVER_SORT = ns.T(ns.L("Çantayı eşya türüne göre düzenle", "Sort bags by item type"))
	BINDING_NAME_BAGFOREVER_DELJUNK = ns.T(ns.L("Eşik altındaki ucuz çöpü sil", "Delete cheapest junk below price limit"))
end
ns.setBindingNames()
