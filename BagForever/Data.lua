local ADDON, ns = ...

ns.VERSION = "0.5.6"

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

-- kit: a key of the game's SOUNDKIT table.
function ns.playSound(kit)
	local id = SOUNDKIT and SOUNDKIT[kit]
	if id and PlaySound then pcall(PlaySound, id) end
end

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

local function hasBit(val, mask)
	if type(val) ~= "number" or type(mask) ~= "number" or val <= 0 or mask <= 0 then return false end
	if bit and bit.band then
		return bit.band(val, mask) ~= 0
	end
	return math.floor(val / mask) % 2 == 1
end

function ns.isKeyBag(bag, family)
	if bag == ns.KEYRING_BAG then return true end
	if Enum and Enum.BagIndex and Enum.BagIndex.Keyring and bag == Enum.BagIndex.Keyring then return true end
	if family == 9 or family == 0x0100 then return true end
	if hasBit(family, 0x0100) then return true end
	return false
end

function ns.isReagentBag(bag, family)
	if ns.isKeyBag(bag, family) then return false end
	if REAGENTBANK_CONTAINER and bag == REAGENTBANK_CONTAINER then return true end
	if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag and bag == Enum.BagIndex.ReagentBag then return true end
	if type(bag) == "number" and bag > ns.REGULAR_BAG_SLOTS and bag <= ns.NUM_BAG_SLOTS then return true end
	if family == 0x00080000 or hasBit(family, 0x00080000) then return true end
	return false
end

function ns.isSpecialBag(bag, family)
	if ns.isKeyBag(bag, family) or ns.isReagentBag(bag, family) then return false end
	return type(family) == "number" and family > 0
end

function ns.getBagKind(bag, family)
	if ns.isKeyBag(bag, family) then return "key" end
	if ns.isReagentBag(bag, family) then return "reagent" end
	if ns.isSpecialBag(bag, family) then return "special" end
	return "normal"
end

-- Does this game have a keyring? HasKey() is no answer: it only says whether there is a key in it, and the game shows
-- an empty keyring too.
function ns.hasKeyring()
	local fn = (C_ActionBar and C_ActionBar.ShouldShowKeyring) or IsKeyRingEnabled
	if fn then
		local ok, has = pcall(fn)
		if ok then return has and true or false end
	end
	return not HasKey or (HasKey() and true or false)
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
		if not already and ns.hasKeyring() then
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

-- Distinct WoW-native slot tones for Reagent, Keyring, and every profession/specialty bag type.
-- wash = translucent empty-slot tint; rim = outer NormalTexture frame & bag-bar border tint; hex = chat/footer color.
ns.BAG_TONES = {
	reagent     = { key = "reagent",     tr = "Malzeme Çantası",            en = "Reagent Bag",                   hex = "ff6beac2", wash = { 0.14, 0.72, 0.55, 0.28 }, rim = { 0.42, 0.92, 0.76 } },
	key         = { key = "key",         tr = "Anahtarlık",                 en = "Keyring",                       hex = "ffffd657", wash = { 0.92, 0.68, 0.14, 0.28 }, rim = { 1.00, 0.84, 0.34 } },
	quiver      = { key = "quiver",      tr = "Ok Kılıfı",                  en = "Quiver (Arrows)",               hex = "fff0e061", wash = { 0.78, 0.72, 0.22, 0.30 }, rim = { 0.94, 0.88, 0.38 } },
	ammo        = { key = "ammo",        tr = "Mermi Kesesi",               en = "Ammo Pouch (Bullets)",          hex = "ffebbd5c", wash = { 0.78, 0.58, 0.22, 0.30 }, rim = { 0.92, 0.74, 0.36 } },
	soul        = { key = "soul",        tr = "Ruh Çantası",                en = "Soul Bag",                      hex = "ffd180ff", wash = { 0.62, 0.26, 0.90, 0.32 }, rim = { 0.82, 0.50, 1.00 } },
	leather     = { key = "leather",     tr = "Derici / Yüzme Çantası",     en = "Skinning / Leatherworking Bag", hex = "fff5a857", wash = { 0.82, 0.46, 0.18, 0.32 }, rim = { 0.96, 0.66, 0.34 } },
	inscription = { key = "inscription", tr = "Yazıt Çantası",              en = "Inscription Bag",               hex = "ffa899ff", wash = { 0.44, 0.38, 0.92, 0.30 }, rim = { 0.66, 0.60, 1.00 } },
	herb        = { key = "herb",        tr = "Bitki Çantası",              en = "Herb Bag",                      hex = "ff6bf570", wash = { 0.20, 0.80, 0.22, 0.32 }, rim = { 0.42, 0.96, 0.44 } },
	enchant     = { key = "enchant",     tr = "Büyüleme Çantası",           en = "Enchanting Bag",                hex = "ff7ac7ff", wash = { 0.24, 0.56, 0.98, 0.32 }, rim = { 0.48, 0.78, 1.00 } },
	engineering = { key = "engineering", tr = "Mühendislik Çantası",        en = "Engineering Bag",               hex = "ffffa342", wash = { 0.92, 0.46, 0.12, 0.32 }, rim = { 1.00, 0.64, 0.26 } },
	gem         = { key = "gem",         tr = "Mücevher Çantası",           en = "Gem Bag",                       hex = "ffff75c2", wash = { 0.86, 0.24, 0.58, 0.32 }, rim = { 1.00, 0.46, 0.76 } },
	mining      = { key = "mining",      tr = "Madencilik Çantası",         en = "Mining Bag",                    hex = "ffb8d6f5", wash = { 0.50, 0.62, 0.76, 0.32 }, rim = { 0.72, 0.84, 0.96 } },
	fishing     = { key = "fishing",     tr = "Balıkçılık Çantası",         en = "Tackle Box (Fishing)",          hex = "ff5cd6ff", wash = { 0.10, 0.66, 0.88, 0.32 }, rim = { 0.36, 0.84, 1.00 } },
	cooking     = { key = "cooking",     tr = "Aşçılık Çantası",            en = "Cooking Bag",                   hex = "ffff8066", wash = { 0.86, 0.30, 0.22, 0.32 }, rim = { 1.00, 0.50, 0.40 } },
	special     = { key = "special",     tr = "Meslek Çantası",             en = "Profession Bag",                hex = "ffebb866", wash = { 0.76, 0.56, 0.26, 0.30 }, rim = { 0.92, 0.72, 0.40 } },
}

ns.BAG_KIND_TONES = {
	reagent = ns.BAG_TONES.reagent,
	key     = ns.BAG_TONES.key,
}

-- Standard WoW GetContainerNumFreeSlots family bitmasks + WoW Forever custom profession masks.
ns.BAG_FAMILY_TONES = {
	[0x0001]     = ns.BAG_TONES.quiver,      -- Arrows (Quiver)
	[0x0002]     = ns.BAG_TONES.ammo,        -- Bullets (Ammo Pouch)
	[0x0004]     = ns.BAG_TONES.soul,        -- Soul Shards
	[0x0008]     = ns.BAG_TONES.leather,     -- Leatherworking Supplies
	[0x0010]     = ns.BAG_TONES.inscription, -- Inscription Supplies
	[0x0020]     = ns.BAG_TONES.herb,        -- Herbs
	[0x0040]     = ns.BAG_TONES.enchant,     -- Enchanting Supplies
	[0x0080]     = ns.BAG_TONES.engineering, -- Engineering Supplies
	[0x0200]     = ns.BAG_TONES.gem,         -- Gems / Jewelcrafting
	[0x0400]     = ns.BAG_TONES.mining,      -- Mining Supplies
	[0x0800]     = ns.BAG_TONES.fishing,     -- Tackle / Fishing (legacy/custom cores)
	[0x1000]     = ns.BAG_TONES.cooking,     -- Cooking (custom cores)
	[0x8000]     = ns.BAG_TONES.fishing,     -- Tackle Box (Fishing, MoP+)
	[0x10000]    = ns.BAG_TONES.cooking,     -- Cooking Bag (MoP+)
	[0x02000000] = ns.BAG_TONES.leather,     -- WoW Forever Skinning Satchel (33554432)
}

-- Deterministic order for bitmask matching if a container carries combined family flags.
local BAG_FAMILY_MASK_ORDER = {
	0x02000000, 0x0020, 0x0400, 0x0008, 0x0004, 0x0040, 0x0080,
	0x0200, 0x0010, 0x8000, 0x0800, 0x10000, 0x1000, 0x0001, 0x0002,
}

-- Keyword fallback for any custom server high-bit profession bag (e.g. WoW Forever Apprentice packs).
local BAG_NAME_TONES = {
	{ "herb",    ns.BAG_TONES.herb },
	{ "botan",   ns.BAG_TONES.herb },
	{ "bitki",   ns.BAG_TONES.herb },
	{ "mining",  ns.BAG_TONES.mining },
	{ "miner",   ns.BAG_TONES.mining },
	{ "maden",   ns.BAG_TONES.mining },
	{ "skin",    ns.BAG_TONES.leather },
	{ "leather", ns.BAG_TONES.leather },
	{ "hide",    ns.BAG_TONES.leather },
	{ "trapper", ns.BAG_TONES.leather },
	{ "deri",    ns.BAG_TONES.leather },
	{ "soul",    ns.BAG_TONES.soul },
	{ "felcloth", ns.BAG_TONES.soul },
	{ "abyssal", ns.BAG_TONES.soul },
	{ "enchant", ns.BAG_TONES.enchant },
	{ "spellfire", ns.BAG_TONES.enchant },
	{ "engin",   ns.BAG_TONES.engineering },
	{ "toolbox", ns.BAG_TONES.engineering },
	{ "gem",     ns.BAG_TONES.gem },
	{ "jewel",   ns.BAG_TONES.gem },
	{ "inscrib", ns.BAG_TONES.inscription },
	{ "scribe",  ns.BAG_TONES.inscription },
	{ "fish",    ns.BAG_TONES.fishing },
	{ "tackle",  ns.BAG_TONES.fishing },
	{ "lure",    ns.BAG_TONES.fishing },
	{ "cook",    ns.BAG_TONES.cooking },
	{ "refrig",  ns.BAG_TONES.cooking },
	{ "quiver",  ns.BAG_TONES.quiver },
	{ "arrow",   ns.BAG_TONES.quiver },
	{ "ammo",    ns.BAG_TONES.ammo },
	{ "bullet",  ns.BAG_TONES.ammo },
	{ "bandolier", ns.BAG_TONES.ammo },
	{ "reagent", ns.BAG_TONES.reagent },
}

function ns.getBagTone(bag, family, bagName)
	local kind = ns.getBagKind(bag, family)
	if ns.BAG_KIND_TONES[kind] then return ns.BAG_KIND_TONES[kind] end
	if type(family) == "number" and family > 0 then
		if ns.BAG_FAMILY_TONES[family] then return ns.BAG_FAMILY_TONES[family] end
		for i = 1, #BAG_FAMILY_MASK_ORDER do
			local mask = BAG_FAMILY_MASK_ORDER[i]
			if hasBit(family, mask) then return ns.BAG_FAMILY_TONES[mask] end
		end
		if type(bagName) == "string" and bagName ~= "" then
			local low = bagName:lower()
			for i = 1, #BAG_NAME_TONES do
				if low:find(BAG_NAME_TONES[i][1], 1, true) then
					return BAG_NAME_TONES[i][2]
				end
			end
		end
		return ns.BAG_TONES.special
	end
	return nil
end

-- Saved once for the whole account, in BagForeverDB itself.
ns.SHARED_DEFAULTS = {
	lang = "en",
	realLetters = false,
	realms = {}, -- every character: what it owns, its reserved slots and its settings
	items = {},
	log = {},
}

-- Keys that are not a setting of one character: the ones above, and notes about the account's saved file.
ns.SHARED = {
	glyphFixV1 = true,
	keyringDefaultOffV1 = true,
	lootClose2sV1 = true,
	lootCloseFixV1 = true,
	lootAutoLootRestore = true, -- WoW Forever keeps the game's auto loot once for all characters
}
for key in pairs(ns.SHARED_DEFAULTS) do ns.SHARED[key] = true end

-- Settings, saved with each character (filled recursively at PLAYER_LOGIN).
ns.DEFAULTS = {
	replaceBags = true,
	replaceBank = true,
	showTooltips = true,
	sameRealmOnly = true,
	sameFactionOnly = false,
	showBagBar = true,
	showKeyring = false,
	highlightNewItems = true,
	showBoEBadge = true,
	markStaleQuestItems = true,
	visualSort = true,
	reserveEnabled = true,
	reserveSell = true,
	reserveDisenchant = true,
	reserveBank = true,
	columns = 10,
	bankColumns = 12,
	slotSize = 37,
	minimapPos = 230, -- between Navigator Forever (215) and Reagent Forever (245), so the buttons do not start on top of each other
	showMinimap = true,
	autoOpenAtVendor = true,
	autoOpenAtBank = true,
	autoOpenAtMail = true,
	autoOpenAtTrade = false,
	lootFilterEnabled = false,
	lootMinPrice = 50,
	lootFilterIncludeCommon = false,
	lootCloseSkipped = true,
	deleteCheapNotify = true,
	autoSellJunk = false,
	autoRepair = false,
	bagPos = nil,
	bankPos = nil,
	searchPos = nil,
	mailPos = nil,
	questCleanPos = nil,
	questKeepItems = {},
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
	BINDING_NAME_BAGFOREVER_QUESTCLEAN = ns.T(ns.L("Eski / tamamlanmış görev eşyalarını temizle", "Open stale quest item cleanup"))
end
ns.setBindingNames()
