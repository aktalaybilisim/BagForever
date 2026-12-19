local ADDON, ns = ...
local L = ns.L
local P = ns.Parser
local Store = ns.Store

-- 3-layer completed / abandoned quest item detector and hardware-safe 1-click deletion.
-- Works standalone on WoW Forever (1.60.x) & Classic Era (1.15.x), and automatically enriches
-- item-to-quest resolution when QuestieDB / Questie is installed (zero required dependencies).
local QuestClean = {}
ns.QuestClean = QuestClean

local db
local snapshot = nil
local slotCache = {}
local tooltipStarterCache = {}
local questieAdapter = nil -- nil = unchecked, false = unavailable, table = adapter
local itemQuests = nil -- [itemID] = { questID, ... }: the quests Questie knows for each item, once they are read
local questReader = nil -- the pass that reads them, while it runs

local QUEST_FLAGS_DAILY = 0x1000
local QUEST_FLAGS_WEEKLY = 0x8000
local QUEST_FLAGS_MONTHLY = 0x2000000

-- Iconic permanent/reusable Quest-class items in Classic / Forever that players keep even after completing their quests.
local PERMANENT_QUEST_ITEMS = {
	[5396]  = true, -- Key to Searing Gorge
	[5462]  = true, -- Dartol's Rod of Transformation
	[6893]  = true, -- Workshop Key (Gnomeregan)
	[7146]  = true, -- The Scarlet Key
	[9173]  = true, -- Goblin Transponder (Booty Bay -> Gnomeregan teleporter)
	[9240]  = true, -- Mallet of Zul'Farrak
	[10699] = true, -- Yeh'kinya's Bramble
	[11000] = true, -- Shadowforge Key (BRD)
	[11078] = true, -- Relic Coffer Key (BRD)
	[11140] = true, -- Prison Cell Key (BRD)
	[11197] = true, -- Dark Keeper Key (BRD)
	[11511] = true, -- Cenarion Beacon (Felwood)
	[12344] = true, -- Seal of Ascension (UBRS)
	[12382] = true, -- Key to the City (Stratholme)
	[12846] = true, -- Argent Dawn Commission
	[13209] = true, -- Seal of the Dawn
	[13289] = true, -- Egan's Blaster
	[13544] = true, -- Spectral Essence (Scholomance)
	[13704] = true, -- Skeleton Key (Scholomance)
	[13873] = true, -- Viewing Room Key (Scholomance)
	[16309] = true, -- Drakefire Amulet (Onyxia)
	[17191] = true, -- Scepter of Celebras (Maraudon)
	[17333] = true, -- Aqual Quintessence (Molten Core)
	[18249] = true, -- Crescent Key (Dire Maul)
	[18250] = true, -- Gordok Shackle Key
	[18258] = true, -- Gordok Courtyard Key
	[18266] = true, -- Gordok Inner Door Key
	[18268] = true, -- Gordok Shackle Key (alt)
	[18563] = true, -- Bindings of the Windseeker (Left)
	[18564] = true, -- Bindings of the Windseeker (Right)
	[18608] = true, -- Benediction quest item
	[18609] = true, -- Anathema quest item
	[18703] = true, -- Ancient Petrified Leaf
	[19812] = true, -- Rune of the Dawn
	[21761] = true, -- Scarab Coffer Key
	[21762] = true, -- Greater Scarab Coffer Key
	[21986] = true, -- Banner of Provocation
	[22057] = true, -- Brazier of Invocation
	[22754] = true, -- Eternal Quintessence
}

local SAFE_UTILITY_KEYWORDS = {
	"transponder", "teleporter", "scepter", "mallet", "quintessence",
	"beacon", "commission", "insignia", "amulet", " key", "anahtar",
}

local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

local function inCombat()
	return InCombatLockdown and InCombatLockdown()
end

local function hasSafeUtilityKeyword(name)
	if type(name) ~= "string" or name == "" then return false end
	local f = " " .. P.foldText(name)
	for i = 1, #SAFE_UTILITY_KEYWORDS do
		if f:find(SAFE_UTILITY_KEYWORDS[i], 1, true) then
			return true
		end
	end
	return false
end

local function hasUseSpell(itemID, link)
	local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
	if not fn then return false end
	local ok, spellName, spellID = pcall(fn, link or itemID)
	if ok and not isSecret(spellName) and (spellName ~= nil or (type(spellID) == "number" and spellID > 0)) then
		return true
	end
	return false
end

local function hasBit(val, mask)
	if type(val) ~= "number" or type(mask) ~= "number" or val <= 0 or mask <= 0 then return false end
	if bit and bit.band then
		return bit.band(val, mask) ~= 0
	end
	return math.floor(val / mask) % 2 == 1
end

function QuestClean.init(savedDb)
	db = savedDb
	if db and type(db.questKeepItems) ~= "table" then
		db.questKeepItems = {}
	end
end

function QuestClean.invalidate()
	snapshot = nil
	wipe(slotCache)
end

-- Optional zero-dependency QuestieDB / Questie bridge (never warns or errors when absent).
local function getQuestieAdapter()
	if questieAdapter ~= nil then return questieAdapter end

	local getLib = _G and _G.GetLibQuestieDB
	if type(getLib) == "function" then
		local silent = function() end
		for _, contract in ipairs({ 6, 5 }) do
			local ok, lib = pcall(getLib, contract, ADDON, silent)
			if ok and type(lib) == "table" and lib.Item and lib.Item.Get and lib.Quest and lib.Quest.Get then
				questieAdapter = {
					itemGet = function(id, key)
						local okI, v = pcall(lib.Item.Get, id, key)
						return okI and v or nil
					end,
					questGet = function(qid, key)
						local okQ, v = pcall(lib.Quest.Get, qid, key)
						return okQ and v or nil
					end,
					questIDs = function()
						local okA, v = pcall(lib.Quest.GetAllIds)
						return okA and type(v) == "table" and v or nil
					end,
				}
				return questieAdapter
			end
		end
	end

	local loader = _G and _G.QuestieLoader
	if type(loader) == "table" and type(loader.ImportModule) == "function" then
		local ok, qdb = pcall(loader.ImportModule, loader, "QuestieDB")
		if ok and type(qdb) == "table" and type(qdb.QueryItemSingle) == "function" and type(qdb.QueryQuestSingle) == "function" then
			questieAdapter = {
				itemGet = function(id, key)
					local okI, v = pcall(qdb.QueryItemSingle, id, key)
					return okI and v or nil
				end,
				questGet = function(qid, key)
					local okQ, v = pcall(qdb.QueryQuestSingle, qid, key)
					return okQ and v or nil
				end,
				questIDs = function()
					if type(qdb.QuestPointers) ~= "table" then return nil end
					local ids = {}
					for qid in pairs(qdb.QuestPointers) do ids[#ids + 1] = qid end
					return ids
				end,
			}
			return questieAdapter
		end
	end

	questieAdapter = false
	return false
end

-- Allow tests to reset cached adapter when mocking QuestieDB.
function QuestClean.resetAdapters()
	questieAdapter, itemQuests, questReader = nil, nil, nil
	wipe(tooltipStarterCache)
	QuestClean.invalidate()
end

-- Questie names the quests of an item almost only on the quests' side (what a quest asks for, uses or hands out), so the
-- items of all its quests are collected once: the first time a quest item needs it, a few milliseconds in each frame.
local READ_MS, READ_BATCH = 4, 20

local function collectQuestItems(qid, qAdapter, found)
	local function add(itemID)
		itemID = tonumber(itemID)
		if not itemID or itemID <= 0 then return end
		local quests = found[itemID]
		if not quests then
			found[itemID] = { qid }
		elseif quests[#quests] ~= qid then
			quests[#quests + 1] = qid
		end
	end
	-- objectives: { creatures, objects, items, reputation, kill credits, spells }; a spell row names the item to cast it with.
	local objectives = qAdapter.questGet(qid, "objectives")
	if type(objectives) == "table" then
		for group, field in pairs({ [3] = 1, [6] = 3 }) do
			if type(objectives[group]) == "table" then
				for _, row in pairs(objectives[group]) do
					if type(row) == "table" then add(row[field]) end
				end
			end
		end
	end
	local uses = qAdapter.questGet(qid, "requiredSourceItems")
	if type(uses) == "table" then
		for _, itemID in pairs(uses) do add(itemID) end
	end
	add(qAdapter.questGet(qid, "sourceItemId"))
end

local function readQuestItems(run)
	if questReader ~= run then return end
	local function later(delay) C_Timer.After(delay, function() readQuestItems(run) end) end
	if inCombat() then return later(1) end
	local clock = debugprofilestop
	local started = clock and clock()
	repeat
		for _ = 1, READ_BATCH do
			run.at = run.at + 1
			local qid = run.ids[run.at]
			if not qid then
				itemQuests, questReader = run.found, nil
				QuestClean.invalidate()
				if ns.UI and ns.UI.refreshBags then ns.UI.refreshBags(false) end
				if ns.UI and ns.UI.refreshQuestClean then ns.UI.refreshQuestClean() end
				QuestClean.logState()
				return
			end
			collectQuestItems(qid, run.adapter, run.found)
		end
	until not started or clock() - started >= READ_MS
	later(0)
end

-- "ready", "reading", or nil when this Questie cannot list its quests.
local function questItemsState(qAdapter)
	if itemQuests then return "ready" end
	if questReader then return "reading" end
	local ids = C_Timer and C_Timer.After and qAdapter.questIDs()
	if not ids or #ids == 0 then return nil end
	local run = { ids = ids, at = 0, found = {}, adapter = qAdapter }
	questReader = run
	C_Timer.After(0, function() readQuestItems(run) end)
	return "reading"
end

function QuestClean.isReading()
	return questReader ~= nil
end

-- What Questie knows about an item. quests: the quests that ask for it, use it or hand it out. sure: that list is complete,
-- so a quest Questie knows does not need the item when it is not in it. reading: the quests are still being read.
local function questieItem(itemID, qAdapter)
	local state = questItemsState(qAdapter)
	local item = { quests = {}, startQuest = tonumber(qAdapter.itemGet(itemID, "startQuest")), reading = state == "reading" }
	local seen = {}
	local function add(list)
		for i = 1, type(list) == "table" and #list or 0 do
			local qid = tonumber(list[i])
			if qid and qid > 0 and not seen[qid] then
				seen[qid] = true
				item.quests[#item.quests + 1] = qid
			end
		end
	end
	add(qAdapter.itemGet(itemID, "relatedQuests"))
	add(itemQuests and itemQuests[itemID])
	item.sure = #item.quests > 0 or (item.startQuest or 0) > 0
		or (state == "ready" and qAdapter.itemGet(itemID, "name") ~= nil)
	return item
end

local function isQuestCompleted(questID)
	if type(questID) ~= "number" or questID <= 0 then return false end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
		if ok and not isSecret(v) then return v == true end
	end
	if IsQuestFlaggedCompleted then
		local ok, v = pcall(IsQuestFlaggedCompleted, questID)
		if ok and not isSecret(v) then return v == true end
	end
	return false
end

local function isQuestInLog(questID, snap)
	if type(questID) ~= "number" or questID <= 0 then return false end
	if snap and snap.activeQuestIDs[questID] then return true end
	if C_QuestLog and C_QuestLog.IsOnQuest then
		local ok, v = pcall(C_QuestLog.IsOnQuest, questID)
		if ok and not isSecret(v) and v == true then return true end
	end
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
		if ok and not isSecret(idx) and type(idx) == "number" and idx > 0 then return true end
	end
	if GetQuestLogIndexByID then
		local ok, idx = pcall(GetQuestLogIndexByID, questID)
		if ok and not isSecret(idx) and type(idx) == "number" and idx > 0 then return true end
	end
	return false
end

local function isQuestRepeatable(questID, qAdapter)
	if type(questID) ~= "number" or questID <= 0 then return false end
	if C_QuestLog and C_QuestLog.IsRepeatableQuest then
		local ok, v = pcall(C_QuestLog.IsRepeatableQuest, questID)
		if ok and not isSecret(v) and v == true then return true end
	end
	if qAdapter and qAdapter.questGet then
		local sFlags = qAdapter.questGet(questID, "specialFlags")
		if type(sFlags) == "number" and hasBit(sFlags, 1) then return true end
		local qFlags = qAdapter.questGet(questID, "questFlags")
		if type(qFlags) == "number" then
			if hasBit(qFlags, QUEST_FLAGS_DAILY) or hasBit(qFlags, QUEST_FLAGS_WEEKLY) or hasBit(qFlags, QUEST_FLAGS_MONTHLY) then
				return true
			end
		end
	end
	return false
end

local function getQuestTitle(questID, qAdapter, snap)
	if type(questID) ~= "number" or questID <= 0 then return nil end
	if snap and snap.activeQuestIDs[questID] and snap.activeQuestIDs[questID] ~= true then
		return snap.activeQuestIDs[questID]
	end
	if C_QuestLog and C_QuestLog.GetTitleForQuestID then
		local ok, t = pcall(C_QuestLog.GetTitleForQuestID, questID)
		if ok and not isSecret(t) and type(t) == "string" and t ~= "" then return t end
	end
	if qAdapter and qAdapter.questGet then
		local t = qAdapter.questGet(questID, "name")
		if type(t) == "string" and t ~= "" then return t end
	end
	return nil
end

-- An objective line the client has not filled in yet (": 0/8") names no item.
local function objectiveText(text)
	if isSecret(text) or type(text) ~= "string" or not text:find("[%a\128-\255]") then return nil end
	return P.foldText(text)
end

-- snap.incomplete: not every quest could be read. snap.blindQuests: quests without objective lines ("deliver this
-- letter") or without a readable text, whose items cannot be recognised. Both mean that an unknown item may still be needed.
local function buildQuestLogSnapshot()
	if snapshot then return snapshot end
	local snap = {
		activeQuestIDs = {},
		specialItemIDs = {},
		objectiveTexts = {},
		titleTexts = {},
		blindQuests = {},
		quests = {},
		incomplete = false,
	}

	local numEntries, numQuests, questsSeen, collapsed = nil, nil, 0, false
	local countFn = (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) or GetNumQuestLogEntries
	if countFn then
		local ok, n, q = pcall(countFn)
		if ok and not isSecret(n) and type(n) == "number" then numEntries = n end
		if ok and not isSecret(q) and type(q) == "number" then numQuests = q end
	end

	for i = 1, numEntries or 0 do
		local title, isHeader, qid
		if C_QuestLog and C_QuestLog.GetInfo then
			local ok, info = pcall(C_QuestLog.GetInfo, i)
			if ok and type(info) == "table" and not isSecret(info.questID) then
				title = (not isSecret(info.title)) and info.title or nil
				isHeader = info.isHeader
				if isHeader and info.isCollapsed then collapsed = true end
				qid = tonumber(info.questID)
			end
		elseif GetQuestLogTitle then
			local ok, t, _, _, hdr, shut, _, _, id = pcall(GetQuestLogTitle, i)
			if ok and not isSecret(t) then
				title = t
				isHeader = hdr
				if isHeader and shut then collapsed = true end
				qid = (not isSecret(id)) and tonumber(id) or nil
			end
		end

		if not isHeader then
			questsSeen = questsSeen + 1
			snap.quests[questsSeen] = { index = i, id = qid or 0 }
			if qid and qid > 0 then
				snap.activeQuestIDs[qid] = title or true
			end
			if type(title) == "string" and title ~= "" then
				snap.titleTexts[#snap.titleTexts + 1] = P.foldText(title)
			end

			local gotObjs, objLines, objRead = false, 0, 0
			local function addObjective(text)
				objLines = objLines + 1
				local folded = objectiveText(text)
				if folded then
					objRead = objRead + 1
					snap.objectiveTexts[#snap.objectiveTexts + 1] = folded
				end
			end
			if qid and qid > 0 and C_QuestLog and C_QuestLog.GetQuestObjectives then
				local okO, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
				if okO and type(objs) == "table" then
					gotObjs = true
					for j = 1, #objs do
						addObjective(type(objs[j]) == "table" and objs[j].text or nil)
					end
				end
			end
			if not gotObjs and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
				local okN, nObj = pcall(GetNumQuestLeaderBoards, i)
				if okN and not isSecret(nObj) and type(nObj) == "number" then
					for j = 1, nObj do
						local okL, desc = pcall(GetQuestLogLeaderBoard, j, i)
						addObjective(okL and desc or nil)
					end
				end
			end
			if objLines == 0 or objRead < objLines then
				snap.blindQuests[#snap.blindQuests + 1] = qid or 0
			end

			if GetQuestLogSpecialItemInfo then
				local okS, link = pcall(GetQuestLogSpecialItemInfo, i)
				if okS and not isSecret(link) and type(link) == "string" then
					local sid = P.parseItemLink(link)
					if sid then snap.specialItemIDs[sid] = qid or true end
				end
			end
		end
	end

	-- Quests under a collapsed header are missing from the list on Classic Era.
	if numEntries == nil then
		snap.incomplete = true
	elseif numQuests then
		snap.incomplete = questsSeen < numQuests
	else
		snap.incomplete = collapsed
	end

	snapshot = snap
	return snap
end

-- The texts of the quests in the log, read once an item would be called stale. A quest whose text cannot be read is blind.
-- So are quests with one and the same text: the game may give the selected quest's text whatever quest it is asked for.
local function readQuestTexts(snap)
	if snap.questTexts then return snap.questTexts end
	local texts, readFrom, blind = {}, {}, snap.blindQuests
	for i = 1, #snap.quests do
		local quest = snap.quests[i]
		local ok, story, summary
		if GetQuestLogQuestText then ok, story, summary = pcall(GetQuestLogQuestText, quest.index) end
		story, summary = ok and objectiveText(story), ok and objectiveText(summary)
		if story and summary then
			local text = story .. "\n" .. summary
			if readFrom[text] then
				blind[#blind + 1] = readFrom[text]
				blind[#blind + 1] = quest.id
			else
				readFrom[text] = quest.id
				texts[#texts + 1] = text
			end
		else
			blind[#blind + 1] = quest.id
		end
	end
	snap.questTexts = texts
	return texts
end

-- Could a quest in the log need an item that none of the checks recognised? In doubt the item is never called stale.
-- Quests Questie knows are no doubt for an item whose quests Questie knows too (qAdapter given).
local function mayBeNeeded(itemName, snap, qAdapter)
	-- An item without a name yet cannot be looked up.
	if snap.incomplete or type(itemName) ~= "string" or itemName == "" then return true end
	local folded, texts = P.foldText(itemName), readQuestTexts(snap)
	for i = 1, #texts do
		if texts[i]:find(folded, 1, true) then return true end
	end
	for i = 1, #snap.blindQuests do
		local qid = snap.blindQuests[i]
		if not (qAdapter and qid > 0 and qAdapter.questGet(qid, "name")) then return true end
	end
	return false
end

-- Simple singular/plural stem matching so "Zhevra Hoof" matches "Zhevra Hooves: 2/4" and "Goretusk Snout" matches "Goretusk Snouts: 3/8".
local function matchesActiveObjective(itemName, snap)
	if type(itemName) ~= "string" or itemName == "" or not snap then return false end
	local folded = P.foldText(itemName)
	if #folded < 3 then return false end

	-- Build candidate stems: full name, trimmed plural/singular forms for the final word.
	local stems = { folded }
	local base = folded:gsub("s$", "")
	if #base >= 4 and base ~= folded then stems[#stems + 1] = base end
	if folded:match("f$") and #folded >= 4 then
		stems[#stems + 1] = folded:sub(1, -2) .. "ves"
	elseif folded:match("fe$") and #folded >= 5 then
		stems[#stems + 1] = folded:sub(1, -3) .. "ves"
	elseif folded:match("y$") and #folded >= 4 then
		stems[#stems + 1] = folded:sub(1, -2) .. "ies"
	end

	for i = 1, #snap.objectiveTexts do
		local line = snap.objectiveTexts[i]
		for j = 1, #stems do
			if line:find(stems[j], 1, true) then
				return true
			end
		end
	end
	for i = 1, #snap.titleTexts do
		local title = snap.titleTexts[i]
		if title:find(folded, 1, true) then
			return true
		end
	end
	return false
end

-- Does a quest in the log lead to this one? Its items may already be in the bags for the next step.
local function isNextQuest(questID, snap, qAdapter)
	if isQuestCompleted(questID) then return false end
	for _, key in ipairs({ "preQuestSingle", "preQuestGroup" }) do
		local before = qAdapter.questGet(questID, key)
		for i = 1, type(before) == "table" and #before or 0 do
			if isQuestInLog(before[i], snap) then return true end
		end
	end
	return false
end

-- "active" when a quest in the log asks for the item, "unsure" when one may, else nil. qItem: what Questie knows about it.
local function wantedBy(itemID, itemName, snap, qAdapter, qItem)
	if snap.specialItemIDs[itemID] or matchesActiveObjective(itemName, snap) then return "active" end
	if qItem then
		for i = 1, #qItem.quests do
			if isQuestInLog(qItem.quests[i], snap) then return "active" end
		end
		if qItem.reading then return "unsure" end
		for i = 1, #qItem.quests do
			if isNextQuest(qItem.quests[i], snap, qAdapter) then return "unsure" end
		end
	end
	return mayBeNeeded(itemName, snap, qItem and qItem.sure and qAdapter) and "unsure" or nil
end

local function isTooltipStarter(bag, slot, itemID)
	if itemID and tooltipStarterCache[itemID] ~= nil then
		return tooltipStarterCache[itemID]
	end
	if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
	local ok, tipData = pcall(C_TooltipInfo.GetBagItem, bag, slot)
	if not ok or type(tipData) ~= "table" or type(tipData.lines) ~= "table" then return false end

	local needle1 = (type(ITEM_STARTS_QUEST) == "string" and ITEM_STARTS_QUEST ~= "") and P.foldText(ITEM_STARTS_QUEST) or nil
	local needle2 = "this item begins a quest"
	local found = false
	for i = 1, #tipData.lines do
		local line = tipData.lines[i]
		local txt = type(line) == "table" and not isSecret(line.leftText) and line.leftText or nil
		if type(txt) == "string" and txt ~= "" then
			local f = P.foldText(txt)
			if (needle1 and f:find(needle1, 1, true)) or f:find(needle2, 1, true) then
				found = true
				break
			end
		end
	end
	if itemID then tooltipStarterCache[itemID] = found end
	return found
end

function QuestClean.isKept(itemID)
	itemID = tonumber(itemID)
	if not itemID then return false end
	if PERMANENT_QUEST_ITEMS[itemID] then return true end
	return db and type(db.questKeepItems) == "table" and db.questKeepItems[itemID] == true
end

function QuestClean.keepItem(itemID)
	itemID = tonumber(itemID)
	if not itemID or not db then return end
	if type(db.questKeepItems) ~= "table" then db.questKeepItems = {} end
	db.questKeepItems[itemID] = true
	QuestClean.invalidate()
end

function QuestClean.keptCount()
	if not db or type(db.questKeepItems) ~= "table" then return 0 end
	local n = 0
	for _ in pairs(db.questKeepItems) do n = n + 1 end
	return n
end

function QuestClean.resetKept()
	if not db then return end
	db.questKeepItems = {}
	QuestClean.invalidate()
end

local function makeResult(status, stale, certain, qid, qName, rTr, rEn)
	return {
		status = status,
		stale = stale and true or false,
		certain = certain and true or false,
		questID = qid,
		questName = qName,
		reasonTr = rTr,
		reasonEn = rEn,
	}
end

-- Core 3-layer analyzer for a single live container slot, see QuestClean.analyzeSlot.
local function analyze(bag, slot, info, isQuestItem, nativeQuestID, nativeActive)
	if not info or not info.itemID then return nil end

	local itemID = tonumber(info.itemID)
	if not itemID or itemID <= 0 then return nil end

	local cacheKey = tostring(bag) .. ":" .. tostring(slot) .. ":" .. tostring(itemID)
	if slotCache[cacheKey] ~= nil then
		return slotCache[cacheKey] or nil
	end

	local isQuestClass = (info.classID == 12) or (info.type == "Quest")
	if not (isQuestItem or nativeQuestID or isQuestClass) then
		slotCache[cacheKey] = false
		return nil
	end

	-- Never flag keys, Epic/Legendary quest items, or permanently kept / user-protected quest tools.
	if info.classID == 13 or ns.isKeyBag(bag, 0) or (tonumber(info.quality) or 1) >= 4 then
		local res = makeResult("permanent", false, true, nativeQuestID, nil, nil, nil)
		slotCache[cacheKey] = res
		return res
	end

	local itemName = not info.unnamed and info.name or nil
	local snap = buildQuestLogSnapshot()
	local qAdapter = getQuestieAdapter()

	if QuestClean.isKept(itemID) then
		local qn = nativeQuestID and getQuestTitle(nativeQuestID, qAdapter, snap) or nil
		local res = makeResult("permanent", false, true, nativeQuestID, qn, nil, nil)
		slotCache[cacheKey] = res
		return res
	end

	local qItem = qAdapter and questieItem(itemID, qAdapter) or nil

	-- Layer 1: Native questID from GetContainerItemQuestInfo.
	if nativeQuestID then
		local qn = getQuestTitle(nativeQuestID, qAdapter, snap)
		if nativeActive or isQuestInLog(nativeQuestID, snap) then
			local res = makeResult("active", false, true, nativeQuestID, qn, nil, nil)
			slotCache[cacheKey] = res
			return res
		end
		if isQuestRepeatable(nativeQuestID, qAdapter) then
			local res = makeResult("repeatable", false, true, nativeQuestID, qn, nil, nil)
			slotCache[cacheKey] = res
			return res
		end
		if isQuestCompleted(nativeQuestID) then
			local wanted = wantedBy(itemID, itemName, snap, qAdapter, qItem)
			local res = wanted and makeResult(wanted, false, wanted == "active", nativeQuestID, qn, nil, nil)
				or makeResult("completed", true, true, nativeQuestID, qn, "Görev tamamlandı", "Quest completed")
			slotCache[cacheKey] = res
			return res
		end
		-- Quest starter whose quest is neither active nor completed -> unread starter ("!").
		local res = makeResult("starter", false, true, nativeQuestID, qn, nil, nil)
		slotCache[cacheKey] = res
		return res
	end

	-- Layer 2: Optional QuestieDB / Questie lookup (the quest it starts + the quests that need it).
	if qItem then
		local startQ = qItem.startQuest
		if startQ and startQ > 0 then
			local qn = getQuestTitle(startQ, qAdapter, snap)
			if isQuestInLog(startQ, snap) then
				local res = makeResult("active", false, true, startQ, qn, nil, nil)
				slotCache[cacheKey] = res
				return res
			end
			if isQuestRepeatable(startQ, qAdapter) then
				local res = makeResult("repeatable", false, true, startQ, qn, nil, nil)
				slotCache[cacheKey] = res
				return res
			end
			if isQuestCompleted(startQ) then
				local wanted = wantedBy(itemID, itemName, snap, qAdapter, qItem)
				local res = wanted and makeResult(wanted, false, wanted == "active", startQ, qn, nil, nil)
					or makeResult("completed", true, true, startQ, qn, "Görev tamamlandı", "Quest completed")
				slotCache[cacheKey] = res
				return res
			end
			local res = makeResult("starter", false, true, startQ, qn, nil, nil)
			slotCache[cacheKey] = res
			return res
		end

		local related = qItem.quests
		local rewards = qAdapter.itemGet(itemID, "questRewards")
		local isReward = type(rewards) == "table" and #rewards > 0
		-- Quest reward items that no quest needs (e.g. Goblin Transponder, Cenarion Beacon,
		-- Scepter of Celebras, custom Forever utility rewards) are permanent rewards and must NEVER be flagged stale.
		if isReward and #related == 0 then
			local res = makeResult("permanent", false, true, tonumber(rewards[1]), nil, nil, nil)
			slotCache[cacheKey] = res
			return res
		end
		if #related > 0 then
			local anyRepeatable = false
			local openQID = nil -- the first one not completed: that is the quest to name
			for i = 1, #related do
				local rq = related[i]
				if isQuestInLog(rq, snap) then
					local res = makeResult("active", false, true, rq, getQuestTitle(rq, qAdapter, snap), nil, nil)
					slotCache[cacheKey] = res
					return res
				end
				if isQuestRepeatable(rq, qAdapter) then
					anyRepeatable = true
				end
				if not openQID and not isQuestCompleted(rq) then
					openQID = rq
				end
			end
			local allCompleted, firstQID = openQID == nil, openQID or related[1]
			local qn = getQuestTitle(firstQID, qAdapter, snap)
			if anyRepeatable then
				local res = makeResult("repeatable", false, true, firstQID, qn, nil, nil)
				slotCache[cacheKey] = res
				return res
			end
			-- A quest-rewarded utility/usable tool (or item rewarded by a completed quest for an upcoming chain step) is kept safe,
			-- and so is a Rare item whose quest is still to be done, such as a raid token.
			local rare = (tonumber(info.quality) or 1) >= 3
			if (isReward and (not allCompleted or hasUseSpell(itemID, info.link))) or (rare and not allCompleted) then
				local res = makeResult("permanent", false, true, firstQID, qn, nil, nil)
				slotCache[cacheKey] = res
				return res
			end
			-- A custom Forever quest that Questie does not know may also require this item.
			local wanted = wantedBy(itemID, itemName, snap, qAdapter, qItem)
			if wanted then
				local res = makeResult(wanted, false, wanted == "active", firstQID, qn, nil, nil)
				slotCache[cacheKey] = res
				return res
			end
			if allCompleted then
				local res = makeResult("completed", true, true, firstQID, qn,
					"Görev tamamlandı", "Quest completed")
				slotCache[cacheKey] = res
				return res
			end
			local res = makeResult("abandoned", true, true, firstQID, qn,
				"Aktif görev günlüğünde yok", "Not in active quest log")
			slotCache[cacheKey] = res
			return res
		end
	end

	-- Layer 3: Pure native fallback (tooltip starter check + active quest log objective & special-item scan).
	if isTooltipStarter(bag, slot, itemID) then
		local res = makeResult("starter", false, true, nil, nil, nil, nil)
		slotCache[cacheKey] = res
		return res
	end
	-- Protect usable tools, teleporters/keys by name, and Rare+ unknown Quest items when no quest mapping exists.
	if (tonumber(info.quality) or 1) >= 3 or hasUseSpell(itemID, info.link) or hasSafeUtilityKeyword(info.name) then
		local res = makeResult("permanent", false, false, nil, nil, nil, nil)
		slotCache[cacheKey] = res
		return res
	end
	local wanted = wantedBy(itemID, itemName, snap, qAdapter, qItem)
	if wanted then
		local res = makeResult(wanted, false, false, nil, nil, nil, nil)
		slotCache[cacheKey] = res
		return res
	end

	local res = makeResult("unmatched", true, false, nil, nil,
		"Aktif görevlerle eşleşmedi (kontrol edin)", "Not matched in active quests (verify)")
	slotCache[cacheKey] = res
	return res
end

-- isQuestItem, nativeQuestID and nativeActive are the game's own answer for the slot (Store.getSlotQuestInfo). Returns nil
-- for non-quest items, or a status record for quest items. What the player keeps in a reserved slot is never stale.
function QuestClean.analyzeSlot(bag, slot, ...)
	local res = analyze(bag, slot, ...)
	if res and res.stale and ns.Reserve and ns.Reserve.protects and ns.Reserve.protects(bag, slot) then
		return makeResult("reserved", false, true, res.questID, res.questName, nil, nil)
	end
	return res
end

-- List all stale quest items currently in the player's bags (never includes bank, keyring, active quests, or unread starters).
-- known[bag][slot]: slots the caller has just read (false = empty); the others are read here.
-- The second value counts the quest items left out because a quest in the log may need them.
function QuestClean.listStaleItems(known)
	local list, unsure = {}, 0
	local bags = ns.getInventoryBags(false)
	local realm, charKey = Store.current()
	for i = 1, #bags do
		local bag = bags[i]
		local size = Store.getBagNumSlots(bag)
		for slot = 1, size do
			local info = known and known[bag] and known[bag][slot]
			if info == nil then info = Store.getSlotInfo(realm, charKey, false, bag, slot) end
			if info and info.questStatus == "unsure" then unsure = unsure + 1 end
			if info and info.itemID and not info.isLocked and info.questStale then
				list[#list + 1] = {
					bag = bag,
					slot = slot,
					itemID = info.itemID,
					name = info.name or ("Item #" .. tostring(info.itemID)),
					link = info.link,
					icon = info.icon,
					count = info.count or 1,
					quality = info.quality or 1,
					status = info.questStatus,
					certain = info.questCertain and true or false,
					questID = info.questID,
					questName = info.questName,
					reasonTr = info.questReasonTr,
					reasonEn = info.questReasonEn,
				}
			end
		end
	end

	local rank = { completed = 1, abandoned = 2, unmatched = 3 }
	table.sort(list, function(a, b)
		local ra, rb = rank[a.status] or 9, rank[b.status] or 9
		if ra ~= rb then return ra < rb end
		return (a.name or "") < (b.name or "")
	end)
	return list, unsure
end

-- One line in the action log: how the quest log was read and what became of every quest item, for bug reports.
function QuestClean.logState()
	if not (ns.Core and ns.Core.log) then return end
	local snap, items = buildQuestLogSnapshot(), {}
	local realm, charKey = Store.current()
	for _, bag in ipairs(ns.getInventoryBags(false)) do
		for slot = 1, Store.getBagNumSlots(bag) do
			local info = Store.getSlotInfo(realm, charKey, false, bag, slot)
			if info and info.questStatus then
				items[#items + 1] = info.itemID .. "=" .. info.questStatus .. (info.questID and (":" .. info.questID) or "")
			end
		end
	end
	ns.Core.log(string.format("QuestClean: %d quests%s, %d blind, Questie %s | %s", #snap.quests,
		snap.incomplete and " (incomplete)" or "", #snap.blindQuests,
		itemQuests and "read" or questReader and "reading" or questieAdapter and "yes" or "no", table.concat(items, " ")))
end

-- Quick lookup for tooltip annotation when hovering an item that sits in the player's bags.
function QuestClean.getStaleInfoForItem(itemID)
	itemID = tonumber(itemID)
	if not itemID or itemID <= 0 then return nil end
	local bags = ns.getInventoryBags(false)
	local realm, charKey = Store.current()
	for i = 1, #bags do
		local bag = bags[i]
		local size = Store.getBagNumSlots(bag)
		for slot = 1, size do
			local liveID = Store.getLiveContainerItem(bag, slot)
			if liveID and tonumber(liveID) == itemID then
				local info = Store.getSlotInfo(realm, charKey, false, bag, slot)
				if info and info.questStale then
					return {
						status = info.questStatus,
						certain = info.questCertain,
						questID = info.questID,
						questName = info.questName,
						reasonTr = info.questReasonTr,
						reasonEn = info.questReasonEn,
					}
				end
			end
		end
	end
	return nil
end

-- Hardware-safe single-item delete (1 physical click = 1 PickupContainerItem + DeleteCursorItem).
-- Re-verifies exact itemID and stale status right before deleting so it can never delete the wrong slot.
function QuestClean.deleteSlot(bag, slot, expectedItemID)
	if inCombat() then
		if ns.Print then ns.Print(L("Savaş sırasında eşya silinemez.", "Cannot delete items during combat.")) end
		return false
	end
	if CursorHasItem and CursorHasItem() then
		if ns.Print then ns.Print(L("Önce imleçteki eşyayı bırakın.", "Drop the item on your cursor first.")) end
		return false
	end
	if not DeleteCursorItem then return false end

	expectedItemID = tonumber(expectedItemID)
	if not expectedItemID then return false end

	QuestClean.invalidate()
	local realm, charKey = Store.current()
	local info = Store.getSlotInfo(realm, charKey, false, bag, slot)
	if not info or tonumber(info.itemID) ~= expectedItemID or info.isLocked then
		if ns.Print then ns.Print(L("Eşya artık bu slotta değil; liste yenilendi.", "Item is no longer in that slot; list refreshed.")) end
		return false
	end
	if ns.Reserve and ns.Reserve.protects and ns.Reserve.protects(bag, slot) then
		if ns.Print then ns.Print(L("Bu eşya rezerve bir slotta; silinmedi.", "This item is in a reserved slot; not deleted.")) end
		return false
	end
	if not info.questStale then
		if ns.Print then ns.Print(L("Bu eşya artık aktif veya korunan bir görev eşyası; silinmedi.", "This item is now active or protected; not deleted.")) end
		return false
	end

	local pickup = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
	if not pickup then return false end
	pcall(pickup, bag, slot)

	local held = CursorHasItem and CursorHasItem()
	if held and GetCursorInfo then
		local okC, kind, cursorID = pcall(GetCursorInfo)
		if not okC or kind ~= "item" or tonumber(cursorID) ~= expectedItemID then held = false end
	end
	if not held then
		if CursorHasItem and CursorHasItem() and ClearCursor then pcall(ClearCursor) end
		return false
	end

	local ok = pcall(DeleteCursorItem)
	if ok then
		if ns.Core and ns.Core.log then
			ns.Core.log("QuestClean.delete: " .. tostring(info.name) .. " (#" .. tostring(expectedItemID) .. ", " .. tostring(info.questStatus) .. ")")
		end
		if ns.Print then
			ns.Print(string.format(L("Eski görev eşyası silindi: %s", "Deleted stale quest item: %s"),
				info.link or info.name or ("Item #" .. tostring(expectedItemID))))
		end
		QuestClean.invalidate()
		return true
	end
	return false
end
