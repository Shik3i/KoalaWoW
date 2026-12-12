// Headless WoW environment for the addons: runs the real addon files in a Lua VM (fengari, Lua 5.3)
// on top of helpers/wow-mock.lua. Switches: client (forever | era), locale (enUS | deDE), Blizzard event order.
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
export const ADDON_DIR = path.resolve(here, "../../../addon/ForeverRoll");
const FIXTURES = path.resolve(here, "../fixtures");
const MOCK = path.join(here, "wow-mock.lua");

export const CLIENTS = ["forever", "era"];
export const LOCALES = ["enUS", "deDE"];

let fengari;
try {
  fengari = createRequire(import.meta.url)("fengari");
} catch {
  fengari = null;
}
export const fengariAvailable = fengari !== null;
export const SKIP_REASON =
  "fengari is not installed: run `npm install` (devDependency) to enable the ForeverRoll behavior tests";

export function loadGlobalStrings(client, locale) {
  return JSON.parse(fs.readFileSync(path.join(FIXTURES, `globalstrings.${client}.${locale}.json`), "utf8"));
}

function tocFiles(addonDir, addonName) {
  return fs
    .readFileSync(path.join(addonDir, `${addonName}.toc`), "utf8")
    .split(/\r?\n/)
    .map((s) => s.trim())
    .filter((s) => s && !s.startsWith("#"));
}

/**
 * @param {object} o
 * @param {"forever"|"era"} o.client
 * @param {"enUS"|"deDE"} o.locale
 * @param {boolean} [o.blizzLast] Blizzard's START_LOOT_ROLL handler runs after the addon's (default: before)
 * @param {string} [o.savedVariables] Lua table source assigned to ForeverRollDB before the addon loads
 * @param {string} [o.addonDir] other addon folder (e.g. an older revision for counter-checks)
 * @param {string} [o.addonName] the addon (its TOC name, the first argument of every file); ForeverRoll by default
 * @param {string} [o.savedVariablesName] the global of its SavedVariables
 */
export function createWowEnv({
  client,
  locale,
  blizzLast = false,
  savedVariables = null,
  addonDir = ADDON_DIR,
  addonName = "ForeverRoll",
  savedVariablesName = "ForeverRollDB",
}) {
  if (!fengari) throw new Error(SKIP_REASON);
  const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);

  const errorText = () => {
    const s = lua.lua_tostring(L, -1);
    return s ? to_jsstring(s) : "(unknown Lua error)";
  };

  // call the function at -(nargs+1) with a traceback handler; returns after leaving nres values
  const pcallTb = (nargs, nres) => {
    const base = lua.lua_gettop(L) - nargs;
    lua.lua_getglobal(L, to_luastring("debug"));
    lua.lua_getfield(L, -1, to_luastring("traceback"));
    lua.lua_remove(L, -2);
    lua.lua_insert(L, base);
    const status = lua.lua_pcall(L, nargs, nres, base);
    lua.lua_remove(L, base);
    if (status !== 0) {
      const msg = errorText();
      lua.lua_pop(L, 1);
      throw new Error(msg);
    }
  };

  const pushJS = (v) => {
    if (v === null || v === undefined) lua.lua_pushnil(L);
    else if (typeof v === "boolean") lua.lua_pushboolean(L, v);
    else if (typeof v === "number") (Number.isInteger(v) ? lua.lua_pushinteger : lua.lua_pushnumber)(L, v);
    else lua.lua_pushstring(L, to_luastring(String(v)));
  };

  const toJS = (idx, depth = 0, seen = new Set()) => {
    idx = lua.lua_absindex(L, idx);
    switch (lua.lua_type(L, idx)) {
      case lua.LUA_TNIL:
        return null;
      case lua.LUA_TBOOLEAN:
        return lua.lua_toboolean(L, idx);
      case lua.LUA_TNUMBER:
        return lua.lua_tonumber(L, idx);
      case lua.LUA_TSTRING:
        return to_jsstring(lua.lua_tostring(L, idx));
      case lua.LUA_TTABLE: {
        const ptr = lua.lua_topointer(L, idx);
        if (depth > 6 || seen.has(ptr)) return "<table>";
        seen.add(ptr);
        const out = {};
        let n = 0;
        lua.lua_pushnil(L);
        while (lua.lua_next(L, idx) !== 0) {
          const key = lua.lua_type(L, -2) === lua.LUA_TSTRING ? to_jsstring(lua.lua_tostring(L, -2)) : String(lua.lua_tonumber(L, -2));
          const v = lua.lua_type(L, -1) === lua.LUA_TFUNCTION ? "<function>" : toJS(-1, depth + 1, seen);
          out[key] = v;
          n++;
          lua.lua_pop(L, 1);
        }
        seen.delete(ptr);
        const keys = Object.keys(out);
        if (n > 0 && keys.every((k) => /^\d+$/.test(k))) {
          return keys.sort((a, b) => a - b).map((k) => out[k]);
        }
        return n === 0 ? [] : out;
      }
      default:
        return `<${to_jsstring(lua.lua_typename(L, lua.lua_type(L, idx)))}>`;
    }
  };

  const load = (source, name, argSetup) => {
    const buf = typeof source === "string" ? to_luastring(source) : source;
    if (lauxlib.luaL_loadbuffer(L, buf, buf.length, to_luastring("@" + name)) !== 0) {
      const msg = errorText();
      lua.lua_pop(L, 1);
      throw new Error(msg);
    }
    return argSetup ? argSetup() : 0;
  };

  const env = {
    client,
    locale,
    /** run a chunk; a `return` value is converted to JS */
    run(code, name = "chunk") {
      const top = lua.lua_gettop(L);
      const nargs = load(code, name);
      pcallTb(nargs, 1);
      const v = toJS(-1);
      lua.lua_settop(L, top);
      return v;
    },
    /** evaluate a Lua expression */
    eval(expr) {
      return env.run("return " + expr, "eval");
    },
    fire(event, ...args) {
      const top = lua.lua_gettop(L);
      lua.lua_getglobal(L, to_luastring("Fire"));
      pushJS(event);
      for (const a of args) pushJS(a);
      pcallTb(args.length + 1, 0);
      lua.lua_settop(L, top);
    },
    /** fire a CHAT_MSG_LOOT / CHAT_MSG_SYSTEM line built from a GlobalString key */
    msg(event, key, ...args) {
      env.run(`Fire(${JSON.stringify(event)}, Fmt(${key}, ${args.map((a) => (typeof a === "string" ? JSON.stringify(a) : a)).join(",")}))`);
    },
    /** advance timers only */
    advance: (s) => env.run(`Advance(${s})`),
    /** advance timers and OnUpdate handlers */
    pass: (s, step = 0.1) => env.run(`Pass(${s}, ${step})`),
    login: () => env.run("Login()"),
    /** Lua source of the current ForeverRollDB (to carry it into a fresh env = /reload) */
    dumpSavedVariables: () => env.run(`return Dump(${savedVariablesName})`),
    close: () => lua.lua_close(L),
  };

  // 1. globals the mock reads, GlobalStrings
  lua.lua_pushboolean(L, client === "forever");
  lua.lua_setglobal(L, to_luastring("FOREVER"));
  lua.lua_pushstring(L, to_luastring(locale));
  lua.lua_setglobal(L, to_luastring("LOCALE"));
  lua.lua_pushboolean(L, blizzLast);
  lua.lua_setglobal(L, to_luastring("BLIZZ_LAST"));
  for (const [k, v] of Object.entries(loadGlobalStrings(client, locale))) {
    lua.lua_pushstring(L, to_luastring(v));
    lua.lua_setglobal(L, to_luastring(k));
  }
  // the client's own lists: events (Events.lua), global API names (GlobalAPI.lua), SOUNDKIT keys
  for (const [global, file] of [["KNOWN_EVENTS", "events"], ["KNOWN_API", "globalapi"], ["KNOWN_SOUNDKIT", "soundkit"]]) {
    const names = JSON.parse(fs.readFileSync(path.join(FIXTURES, `${file}.${client}.json`), "utf8"));
    env.run(`${global} = {} for _, n in ipairs({ ${names.map((n) => JSON.stringify(n)).join(",")} }) do ${global}[n] = true end`, global);
  }
  // 2. mock, SavedVariables, addon files in TOC order
  env.run(fs.readFileSync(MOCK), "wow-mock.lua");
  if (savedVariables) env.run(`${savedVariablesName} = ${savedVariables}`, "savedVariables");
  for (const file of tocFiles(addonDir, addonName)) {
    const top = lua.lua_gettop(L);
    const nargs = load(new Uint8Array(fs.readFileSync(path.join(addonDir, file))), file, () => {
      lua.lua_pushstring(L, to_luastring(addonName));
      lua.lua_getglobal(L, to_luastring("ADDON"));
      return 2;
    });
    pcallTb(nargs, 0);
    lua.lua_settop(L, top);
  }
  return env;
}
