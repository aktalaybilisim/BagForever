// Lists global names each Lua file reads or writes: a typo'd local shows up here as a global.
// Pass --strict to fail (exit 1) if any global is outside Lua 5.1 / common WoW globals + optional globals.allow.json.
const fs = require("fs");
const path = require("path");
const luaparse = require("luaparse");
const luaFiles = require("./toc");

const args = process.argv.slice(2);
const strict = args.includes("--strict");
const dir = args.find((a) => !a.startsWith("-"));

const KNOWN = new Set([
	// Lua 5.1 base & libs
	"_G", "assert", "error", "ipairs", "next", "pairs", "pcall", "print", "select", "tonumber", "tostring", "type",
	"unpack", "xpcall", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal",
	"math", "string", "table", "os", "bit", "date", "time", "format", "wipe", "tinsert", "tremove",
	"strtrim", "strsplit", "strjoin", "strmatch", "strfind", "strsub", "strlower", "strupper",
	// Common WoW API & globals
	"CreateFrame", "CreateFont", "UIParent", "GameTooltip", "Minimap", "WorldFrame", "DEFAULT_CHAT_FRAME",
	"ChatFrame1", "UISpecialFrames", "StaticPopupDialogs", "StaticPopup_Show", "StaticPopup_Hide",
	"SlashCmdList", "ReloadUI", "GetTime", "InCombatLockdown", "RegisterStateDriver", "UnregisterStateDriver",
	"BackdropTemplateMixin", "C_Timer", "C_Spell", "C_SpellBook", "C_Container", "C_Map", "UiMapPoint",
	"SendChatMessage", "Ambiguate", "InviteUnit", "UninviteUnit", "InitiateTrade", "CancelTrade", "TradeFrame",
	"UnitName", "UnitClass", "UnitLevel", "UnitFactionGroup", "UnitExists", "UnitIsUnit", "UnitIsGroupLeader",
	"IsInGroup", "IsInRaid", "GetNumGroupMembers", "GetRealZoneText", "GetMoney", "GetItemCount", "GetItemInfo",
	"GetSpellInfo", "IsSpellKnown", "IsPlayerSpell", "CheckInteractDistance", "PlaySound", "SOUNDKIT",
	"RaidNotice_AddMessage", "RaidWarningFrame", "UIErrorsFrame", "ChatTypeInfo", "NUM_BAG_SLOTS",
	"ChatFrame_AddMessageEventFilter", "hooksecurefunc", "issecretvalue", "debugstack",
]);

const allowFile = path.join(__dirname, "globals.allow.json");
if (fs.existsSync(allowFile)) {
	for (const g of JSON.parse(fs.readFileSync(allowFile, "utf8"))) KNOWN.add(g);
}

function walk(n, g) {
	if (!n || typeof n !== "object") return;
	if (Array.isArray(n)) { n.forEach((x) => walk(x, g)); return; }
	if (n.type === "Identifier" && n.isLocal === false) g.add(n.name);
	for (const k in n) if (k !== "loc" && k !== "range") walk(n[k], g);
}

let unknownCount = 0;
for (const f of luaFiles(dir)) {
	const g = new Set();
	const src = fs.readFileSync(path.join(dir, f), "latin1");
	walk(luaparse.parse(src, { luaVersion: "5.1", encodingMode: "pseudo-latin1", scope: true }), g);
	const all = [...g].sort();
	const unknown = all.filter((name) => !KNOWN.has(name) && !/^SLASH_|^BINDING_|^ERR_/.test(name));
	unknownCount += unknown.length;
	console.log(f + ": " + all.join(" "));
	if (unknown.length) console.log("  [unlisted] " + unknown.join(" "));
	console.log("");
}

if (strict && unknownCount > 0) {
	console.log("FAIL: " + unknownCount + " unlisted global(s). Add intentional ones to tools/test/globals.allow.json.");
	process.exit(1);
}
