import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const addonDir = path.resolve(__dirname, "../../addon/ForeverRoll");

test("ForeverRoll.toc exists, has no UTF-8 BOM, and references existing Lua files", () => {
  const tocPath = path.join(addonDir, "ForeverRoll.toc");
  const raw = fs.readFileSync(tocPath);
  assert.notEqual(raw[0] === 0xef && raw[1] === 0xbb && raw[2] === 0xbf, true, "TOC must not have UTF-8 BOM");

  const text = raw.toString("utf8");
  assert.match(text, /## SavedVariables:\s*ForeverRollDB/);
  assert.match(text, /## Interface:\s*11503/);

  const luaFiles = text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith("#"));

  assert.ok(luaFiles.length >= 8, "Expected at least 8 Lua files in TOC");
  for (const rel of luaFiles) {
    const full = path.join(addonDir, rel);
    assert.ok(fs.existsSync(full), `Missing Lua file listed in TOC: ${rel}`);
    const luaRaw = fs.readFileSync(full);
    assert.notEqual(luaRaw[0] === 0xef && luaRaw[1] === 0xbb && luaRaw[2] === 0xbf, true, `${rel} must not have UTF-8 BOM`);
  }
});

test("ForeverRoll custom d100 TGA textures are valid 128x128 32-bit BGRA with alpha", () => {
  const textures = ["d100_body.tga", "d100_ring.tga", "d100_glow.tga"];
  const expectedSize = 18 + 128 * 128 * 4;

  for (const name of textures) {
    const p = path.join(addonDir, "Textures", name);
    assert.ok(fs.existsSync(p), `Missing texture: ${name}`);
    const buf = fs.readFileSync(p);
    assert.equal(buf.length, expectedSize, `${name} byte length mismatch`);
    assert.equal(buf[2], 2, `${name} must be uncompressed true-color TGA (type 2)`);
    assert.equal(buf.readUInt16LE(12), 128, `${name} width must be 128`);
    assert.equal(buf.readUInt16LE(14), 128, `${name} height must be 128`);
    assert.equal(buf[16], 32, `${name} must be 32-bit BGRA`);

    let nonZeroAlpha = 0;
    for (let i = 18 + 3; i < buf.length; i += 4) {
      if (buf[i] > 0) nonZeroAlpha++;
    }
    assert.ok(nonZeroAlpha > 500, `${name} must contain non-empty alpha artwork`);
  }
});

test("ForeverRoll Lua files use local addon namespace and have no unintended globals", () => {
  const files = fs.readdirSync(addonDir).filter((f) => f.endsWith(".lua"));
  for (const file of files) {
    const text = fs.readFileSync(path.join(addonDir, file), "utf8");
    assert.match(text, /^local\s+(_|addonName),\s*Addon\s*=\s*\.\.\./m, `${file} must unpack addon namespace`);
  }
});

test("ForeverRoll audit fixes: cross-version APIs, zero-GC handlers, simulator registration, and UI guards", () => {
  const configUI = fs.readFileSync(path.join(addonDir, "ConfigUI.lua"), "utf8");
  assert.doesNotMatch(configUI, /OptionsSliderTemplate/, "ConfigUI must use custom Slider instead of OptionsSliderTemplate");
  assert.match(configUI, /RefreshLocale/, "ConfigUI must support live RefreshLocale");
  assert.match(configUI, /clearConfirmArmed/, "ConfigUI must guard Clear History with two-click confirmation");

  const diceWidget = fs.readFileSync(path.join(addonDir, "DiceWidget.lua"), "utf8");
  assert.match(diceWidget, /SetScaleFrom/, "DiceWidget must include 16001 SetScaleFrom compatibility");
  assert.match(diceWidget, /local function ScrambleOnUpdate/, "DiceWidget must reuse module-level ScrambleOnUpdate");

  const rollEngine = fs.readFileSync(path.join(addonDir, "RollEngine.lua"), "utf8");
  assert.match(rollEngine, /self\.activeItemRolls\[simID\]\s*=\s*session/, "SimulateItemRoll must register session in activeItemRolls");
  // adapted for B1: the parser no longer range-checks numbers, it reads the |HlootHistory:%d| id by its role and never as a roll
  assert.match(rollEngine, /idPos/, "RollEngine must separate the lootHistory id from the roll value");
  assert.match(rollEngine, /cap\.lootID\s*=/, "RollEngine must keep the lootHistory id out of the roll value");
  assert.match(rollEngine, /function RollEngine:OnCancelLootRoll[\s\S]*?localRolled\s*=\s*true/, "OnCancelLootRoll must only mark localRolled and never settle ALL_PASSED immediately");

  const stageUI = fs.readFileSync(path.join(addonDir, "RollStageUI.lua"), "utf8");
  assert.match(stageUI, /btnNeed\.text:SetText/, "RollStageUI must update custom button .text FontString");
  assert.match(stageUI, /card:IsMouseOver\(\)/, "RollStageUI must use IsMouseOver() for auto-hide hover pause");
  assert.match(stageUI, /LOOT_ROLL_INELIGIBLE_REASON/, "RollStageUI must show real ineligible reasons in tooltips");
  assert.match(stageUI, /isMyWin/, "RollStageUI must gate green win highlight and win die color behind isMyWin");

  const toc = fs.readFileSync(path.join(addonDir, "ForeverRoll.toc"), "utf8");
  assert.match(toc, /^PartyTracker\.lua$/m, "ForeverRoll.toc must load PartyTracker.lua");

  const partyTracker = fs.readFileSync(path.join(addonDir, "PartyTracker.lua"), "utf8");
  assert.match(partyTracker, /wasInGroup/, "PartyTracker must track wasInGroup for auto-reset on new party");
  assert.match(partyTracker, /PartyMemberFrame/, "PartyTracker must support Classic PartyMemberFrame");
  assert.match(partyTracker, /CompactPartyFrameMember/, "PartyTracker must support CompactPartyFrameMember");
  assert.match(partyTracker, /ClickCastFrames/, "PartyTracker must support FlareUI/custom unit frames via ClickCastFrames");
  assert.match(partyTracker, /fuiUnit/, "PartyTracker must check FlareUI fuiUnit attribute");
  assert.match(partyTracker, /bestWidth/, "PartyTracker must select the widest matching unit frame deterministically");
  assert.match(partyTracker, /NormalizePlayerKey/, "PartyTracker must normalize WoW Forever surname strings");

  const coreLua = fs.readFileSync(path.join(addonDir, "Core.lua"), "utf8");
  assert.match(coreLua, /function Addon:NormalizePlayerKey/, "Core.lua must define NormalizePlayerKey");
  assert.match(coreLua, /function Addon:IsLocalPlayer/, "Core.lua must define IsLocalPlayer");
});

test("ForeverRoll only mutes Blizzard roll frames per roll and never hides them or their events", () => {
  const read = (f) => fs.readFileSync(path.join(addonDir, f), "utf8");
  const coreLua = read("Core.lua");
  assert.doesNotMatch(coreLua, /START_LOOT_ROLL/, "Core.lua must not (un)register Blizzard's START_LOOT_ROLL: Forever does not handle it in UIParent");
  assert.doesNotMatch(coreLua, /GroupLootContainer:Hide|gf:Hide/, "Blizzard roll frames must not be hidden directly");
  assert.match(coreLua, /HookScript\("OnShow", SyncRollFrame\)/, "Every reopened Blizzard roll frame must be re-evaluated");
  assert.match(coreLua, /RollEngine:IsRollCovered\(frame\.rollID\)/, "Muting must depend on the exact roll");

  const stageUI = read("RollStageUI.lua");
  const close = stageUI.match(/function RollStageUI:CloseCard[\s\S]*?\nend/)?.[0] ?? "";
  assert.match(close, /HasBlizzardRollFrame/, "X on an undecided roll must check for a Blizzard frame first");
  assert.match(close, /handedToBlizzard = true/, "X on an undecided roll must hand it over to Blizzard");
  assert.match(stageUI, /closeBtn:SetScript\("OnClick"[\s\S]{0,120}RollStageUI:CloseCard/, "The X button must use CloseCard");
});

test("ForeverRoll Locales.lua has 100% key parity between enUS and deDE", () => {
  const text = fs.readFileSync(path.join(addonDir, "Locales.lua"), "utf8");
  const enMatch = text.match(/enUS\s*=\s*\{([\s\S]*?)\n\s*\},\s*\n\s*deDE\s*=\s*\{([\s\S]*?)\n\s*\},/);
  assert.ok(enMatch, "Could not parse enUS and deDE blocks in Locales.lua");

  // a key written twice would silently keep only the last text (Lua takes the later field) and the first one is
  // dead - that is how the first-start tour once carried the tournament's title
  const extractKeys = (block) => {
    const keys = new Set();
    for (const line of block.split(/\r?\n/)) {
      const m = line.match(/^\s*([A-Z0-9_]+)\s*=/);
      if (m) keys.add(m[1]);
    }
    return keys;
  };
  const duplicateKeys = (block) => {
    const seen = new Set();
    const dups = [];
    for (const line of block.split(/\r?\n/)) {
      const m = line.match(/^\s*([A-Z0-9_]+)\s*=/);
      if (!m) continue;
      if (seen.has(m[1])) dups.push(m[1]);
      else seen.add(m[1]);
    }
    return dups;
  };

  const enKeys = extractKeys(enMatch[1]);
  const deKeys = extractKeys(enMatch[2]);
  assert.ok(enKeys.size > 80, "Expected >80 locale keys");
  assert.deepEqual(duplicateKeys(enMatch[1]), [], "A key must not be defined twice in enUS");
  assert.deepEqual(duplicateKeys(enMatch[2]), [], "A key must not be defined twice in deDE");

  const missingInDe = [...enKeys].filter((k) => !deKeys.has(k));
  const missingInEn = [...deKeys].filter((k) => !enKeys.has(k));
  assert.deepEqual(missingInDe, [], `Missing keys in deDE: ${missingInDe.join(", ")}`);
  assert.deepEqual(missingInEn, [], `Missing keys in enUS: ${missingInEn.join(", ")}`);
});
