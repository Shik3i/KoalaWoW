// Static check of the Blizzard API the addon uses against the real client lists
// (res_*/Resources/GlobalAPI.lua, Events.lua, SoundKitConstants.lua, kept as fixtures):
//  - every global function / C_* function / event / SOUNDKIT key must exist in at least one client,
//  - what exists on only one client must be guarded (nil check or pcall).
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const dir = process.env.FR_ADDON_DIR || path.resolve(here, "../../addon/ForeverRoll");
const fx = (name, client) => new Set(JSON.parse(fs.readFileSync(path.join(here, "fixtures", `${name}.${client}.json`), "utf8")));
const API = { forever: fx("globalapi", "forever"), era: fx("globalapi", "era") };
const EVENTS = { forever: fx("events", "forever"), era: fx("events", "era") };
const SOUND = { forever: fx("soundkit", "forever"), era: fx("soundkit", "era") };

// Lua standard library and WoW's Lua extensions that are not listed in GlobalAPI.lua
const LUA_BUILTIN = new Set(`assert error getmetatable ipairs next pairs pcall rawequal rawget rawset select setmetatable tonumber tostring type unpack xpcall require
  strlower strupper strtrim strsplit strjoin strfind strmatch strsub strlen strrep strbyte strchar strformat gsub gmatch format tinsert tremove wipe tContains
  floor ceil max min abs sqrt random mod date time hooksecurefunc issecretvalue canaccessvalue CreateFrame print geterrorhandler debugstack`.split(/\s+/));

// FrameXML (Lua) functions, not in GlobalAPI.lua; checked in the sources of both clients
// (Blizzard_ItemButton/ItemButtonTemplate.lua, Blizzard_StaticPopup/StaticPopup.lua,
// Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua: HideUIPanel, line 905 Forever / 853 Era; 6c)
const FRAMEXML = new Set(["HandleModifiedItemClick", "StaticPopup_Hide", "GameTooltip_ShowCompareItem", "HideUIPanel"]);
// defined by minimap addons only (not by Blizzard): optional, always behind a nil check
const ADDON_PROVIDED = new Set(["GetMinimapShape"]);

const files = fs.readdirSync(dir).filter((f) => f.endsWith(".lua") && f !== "Locales.lua");

function stripLua(src) {
  return src
    .replace(/--\[\[[\s\S]*?\]\]/g, "")
    .replace(/--[^\n]*/g, "")
    .replace(/"(?:\\.|[^"\\\n])*"/g, '""')
    .replace(/'(?:\\.|[^'\\\n])*'/g, "''");
}

function localNames(code) {
  const names = new Set();
  for (const m of code.matchAll(/\blocal\s+function\s+([A-Za-z_]\w*)/g)) names.add(m[1]);
  for (const m of code.matchAll(/\blocal\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)/g)) m[1].split(",").forEach((n) => names.add(n.trim()));
  for (const m of code.matchAll(/\bfunction\s*[\w.:]*\s*\(([^)]*)\)/g)) m[1].split(",").forEach((n) => n.trim() && names.add(n.trim()));
  for (const m of code.matchAll(/\bfor\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s+(?:in|=)/g)) m[1].split(",").forEach((n) => names.add(n.trim()));
  return names;
}

const guarded = (code, name) => {
  const e = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(?:\\bif\\s+(?:not\\s+)?|\\band\\s+|\\bor\\s+|\\bnot\\s+|pcall\\(\\s*|\\(\\s*)${e}\\b(?!\\s*\\()|${e}\\s+(?:and|or|~=|==)\\b`).test(code);
};

test("API check: functions and C_* functions exist in the clients, one-client APIs are guarded", () => {
  const problems = [];
  const info = [];
  for (const f of files) {
    const code = stripLua(fs.readFileSync(path.join(dir, f), "utf8"));
    const locals = localNames(code);
    const seen = new Set();
    // C_Namespace.Function(...)
    for (const m of code.matchAll(/\b(C_[A-Za-z]+\.[A-Za-z_]\w*)/g)) seen.add(m[1]);
    // plain global calls: name( not preceded by . : or "function "
    for (const m of code.matchAll(/(?<![.:\w])(?<!function\s)([A-Za-z_]\w*)\s*\(/g)) {
      const n = m[1];
      if (locals.has(n) || LUA_BUILTIN.has(n) || FRAMEXML.has(n) || ADDON_PROVIDED.has(n) || /^(if|and|or|not|then|return|function|while|until|elseif|in)$/.test(n)) continue;
      seen.add(n);
    }
    // globals handed over without a call: pcall(Name, ...), x = Name or Name
    for (const m of code.matchAll(/pcall\(\s*([A-Z][A-Za-z_]\w*)\s*,/g)) if (!FRAMEXML.has(m[1])) seen.add(m[1]);
    for (const name of seen) {
      const inF = API.forever.has(name);
      const inE = API.era.has(name);
      if (!inF && !inE) {
        // addon-defined globals are fine (slash handler tables etc.); everything else is a finding
        if (/^[A-Z]/.test(name) && !code.includes(`${name} =`) && !/^(SLASH_|SlashCmdList)/.test(name)) problems.push(`${f}: ${name} is in no client's API list`);
        continue;
      }
      if (inF !== inE) {
        const only = inF ? "Forever" : "Era";
        if (guarded(code, name)) info.push(`${f}: ${name} exists only on ${only} (guarded)`);
        else problems.push(`${f}: ${name} exists only on ${only} and is not guarded`);
      }
    }
  }
  if (info.length) console.log("one-client APIs:\n  " + info.join("\n  "));
  assert.deepEqual(problems, []);
});

test("API check: every registered event exists, one-client events are registered through pcall", () => {
  const problems = [];
  for (const f of files) {
    const code = stripLua(fs.readFileSync(path.join(dir, f), "utf8").replace(/"([A-Z_0-9]+)"/g, "\u0001$1\u0002"));
    for (const m of code.matchAll(/RegisterEvent(?:,\s*\w+)?\s*[,(]\s*\u0001([A-Z_0-9]+)\u0002/g)) {
      const ev = m[1];
      const inF = EVENTS.forever.has(ev), inE = EVENTS.era.has(ev);
      const viaPcall = new RegExp(`pcall\\([^)]*RegisterEvent[^)]*\\u0001${ev}\\u0002`).test(code);
      if (!inF && !inE) problems.push(`${f}: ${ev} is no event of any client`);
      else if ((!inF || !inE) && !viaPcall) problems.push(`${f}: ${ev} exists only on ${inF ? "Forever" : "Era"} and is not registered through pcall`);
    }
  }
  assert.deepEqual(problems, []);
});

test("API check: SOUNDKIT keys exist on both clients", () => {
  const problems = [];
  for (const f of files) {
    const code = stripLua(fs.readFileSync(path.join(dir, f), "utf8"));
    for (const m of code.matchAll(/\b(?:SOUNDKIT|sk)\.([A-Z][A-Z0-9_]+)/g)) {
      if (!SOUND.forever.has(m[1]) || !SOUND.era.has(m[1])) problems.push(`${f}: SOUNDKIT.${m[1]} is missing on a client`);
    }
  }
  assert.deepEqual(problems, []);
});
