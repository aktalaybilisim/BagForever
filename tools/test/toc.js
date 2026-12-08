// The addon's Lua files in load order, from <dir>/<folder>.toc (lines that are not "##" metadata and end in .lua).
const fs = require("fs");
const path = require("path");

module.exports = function luaFiles(dir) {
	const name = path.basename(path.resolve(dir));
	const toc = fs.readFileSync(path.join(dir, name + ".toc"), "utf8").replace(/^\uFEFF/, "");
	return toc.split(/\r?\n/)
		.map((l) => l.trim())
		.filter((l) => l && !l.startsWith("#") && /\.lua$/i.test(l))
		.map((l) => l.replace(/\\/g, "/"));
};
