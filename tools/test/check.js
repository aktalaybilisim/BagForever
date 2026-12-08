// Syntax check of every Lua file the TOC loads (Lua 5.1 grammar, the game's), UTF-8 BOM check, then unit_test.lua.
const fs = require("fs");
const path = require("path");
const luaparse = require("luaparse");
const { lua, lauxlib, lualib, to_luastring } = require("fengari");
const luaFiles = require("./toc");

const dir = process.argv[2];
let failed = false;
for (const f of luaFiles(dir)) {
	const src = fs.readFileSync(path.join(dir, f), "latin1"); // raw bytes, as the game's Lua 5.1 reads them
	if (src.startsWith("\xef\xbb\xbf")) {
		failed = true;
		console.log("FAIL " + f + ": UTF-8 BOM found (save as UTF-8 without BOM)");
		continue;
	}
	try {
		luaparse.parse(src, { luaVersion: "5.1", encodingMode: "pseudo-latin1" });
		console.log("OK   " + f);
	} catch (e) {
		failed = true;
		console.log("FAIL " + f + ": " + e.message);
	}
}

const unit = path.join(__dirname, "unit_test.lua");
if (fs.existsSync(unit)) {
	const L = lauxlib.luaL_newstate();
	lualib.luaL_openlibs(L);
	const normDir = dir.replace(/\\/g, "/");
	const src = fs.readFileSync(unit, "utf8").split('"%DIR%"').join(JSON.stringify(normDir));
	if (lauxlib.luaL_dostring(L, to_luastring(src)) !== 0) {
		failed = true;
		console.log("LUA ERROR: " + lua.lua_tojsstring(L, -1));
	}
}
process.exit(failed ? 1 : 0);
