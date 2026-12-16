# AGENTS.md — guide for coding agents and contributors

This file is the technical orientation for anyone (human or agent) changing this repository. The
[README](README.md) says what the project is, [CONTRIBUTING.md](CONTRIBUTING.md) says how to send a
change. Rules from a parent folder's `AGENTS.md` still apply; where this file is more specific, it wins here.

## What this repository is

Four independent WoW addons for **World of Warcraft: Forever** (Classic ruleset on the modern engine;
TOC `16001`, with Classic Era `11503` as a second target), a local zero-dependency web cockpit for the
auction-house data one of them exports, and research notes. Everything is plain Lua or plain ES modules.
The only npm dependency is `fengari` (a Lua VM in JS), used by the tests.

```
addon/
  ForeverAHProfit/   AH profit, deposit risk, arbitrage, vendor learner      (~2.7k lines Lua)
  ForeverRoll/       roll stage, Deathroll, soft reserve, history, ...        (~23.7k lines Lua, 36 files)
  KoalaGold/         gold per hour + profession profit-per-hour panel         (~4.8k lines Lua)
  ShutTheClamUp/     clam shucker, bag unclogger, pearl counter                (~1.4k lines Lua)
web/                 cockpit (index.html, js/, styles/, server.mjs) and ALL tests (web/tests/)
scripts/             build-vendor-db.mjs, generate-roll-textures.mjs
research/            translate-chat: PoC, probe addon, design notes (not a shipped addon)
docs/                local analysis reports (not part of the shipped product; may be untracked)
```

Each addon is self-contained: own folder, own `.toc`, own SavedVariable, **no dependency on the other
addons**. Price addons (TSM, Auctionator, Auctioneer) and a few others are optional and only read when
present; every call into a foreign addon is guarded (`pcall`, type checks) and an answer is never
trusted blindly.

## Commands

```bash
npm install                  # once: pulls fengari, without it the behaviour tests are skipped (with a message)
npm test                     # everything: node --test --test-concurrency=1 web/tests/*.test.mjs
node --test --test-concurrency=1 web/tests/goldclock.test.mjs      # one file
node --test --test-concurrency=1 --test-name-pattern="craft" web/tests/goldclock.test.mjs   # one group
npm start                    # web cockpit on http://127.0.0.1:4173
npm run build:vendors        # regenerate web/js/vendorDatabase.js and addon/ForeverAHProfit/VendorData.lua
```

`--test-concurrency=1` is part of the contract; the headless Lua VMs are heavy. The full suite takes
a few minutes. After a change run at least the test file of the addon you touched, plus `addon`,
`data-integrity` and `audit-edge-cases` (they check the TOC file lists, locale parity and globals of
all addons). Never claim a test passed that you did not run; what only a real client can show is
"unverified in game" and should be said so.

CI: this repository has no workflows and **none may be started** (GitHub bills for them). Build and
check locally.

## How the tests work

- `web/tests/helpers/wow-mock.lua` is a mock WoW client (Lua 5.3 in fengari). `wow-env.mjs` loads the
  real addon files in TOC order on it: `createWowEnv({ client, locale, savedVariables, addonDir,
  addonName, savedVariablesName })`. Fixtures in `web/tests/fixtures/` hold the real event lists,
  GlobalStrings (`enUS`/`deDE`), global API names and SoundKit ids of both clients — the mock
  **rejects events and APIs the real client does not have**, that is deliberate.
- The matrix is `[forever, era] × [enUS, deDE]`: a test runs 4 times on a fresh VM. ForeverRoll tests
  use `matrix()` from `helpers/matrix.mjs`; `goldclock.test.mjs` has its own `gmatrix()` and mock setup
  (`PRE`, `CRAFT_PRE`).
- Test bodies are Lua strings run with `env.run(...)`. Helpers inside: `CK(label, got, want)` collects
  mismatches in `FAILS`, `noFails(env)` asserts it is empty, `Fire(event, ...)`, `Advance(sec)` /
  `Pass(n)` / `Tick` drive the fake clock and `C_Timer`, `PRINTS` / `Printed(key, ...)` read chat output.
- ForeverRoll's many `forever-roll.packageN` / `review*` files are one regression file per work package or
  review round; add new tests to the file of the area, or a new `…packageN` file for a new package.
- Environment variable `FR_ADDON_DIR` points the ForeverRoll tests at another folder (counter-checks
  against an older revision).
- Locale parity is tested: every key of the English table must exist in the German one and the reverse
  (ForeverRoll: `forever-roll.test.mjs`; GoldClock: test 8). Keep `%d`/`%s` placeholders in step by hand.
- A test that only mirrors the implementation proves nothing; assert the behaviour a player sees (text on
  a button, a number in a row, what was printed, what was *not* called).

## Conventions

- **Language**: code, comments and docs in English. User-visible strings in German **and** English
  (`Locales.lua` of the addon); the client language picks, with English as fallback.
- **Globals**: besides the SavedVariable only the `SLASH_*` entries and named frames. A new addon global
  needs a reason. Everything else lives on the addon table (`local _, ADDON = ...`). The tests list the leaked globals.
- **TOC**: `## Interface: 11503, 16001`, new files must be added to the TOC *and* to the file lists
  the tests assert (`addon.test.mjs` for ForeverAHProfit / ShutTheClamUp, test 8 in `goldclock.test.mjs`).
- **Money** is integer copper everywhere (`1g = 10000c`); round with `floor`, no float drift.
- **Never hard-code** what the client can tell: use GlobalStrings for chat patterns (positional
  `%1$s` too), `C_Item`/`C_Spell` where both clients have them, and wrap version differences in a
  small adapter (see ForeverRoll `Compat.lua`).
- **Secret values** (Forever hides chat text and some frame values from addons in instances/encounters):
  never compare, calculate with, concatenate or `string.find` such a value. Read foreign values through a
  guard that turns them into `nil` (`Safe`/`Num` in GoldClock, `Compat.lua` in ForeverRoll).
- **Taint**: no secure frames, no `hooksecurefunc` on protected functions unless there is no alternative,
  no writes into Blizzard frames. Own frames only; Blizzard frames are read or anchored to, not changed.
- **Performance**: no per-frame allocations in hot paths, no `OnUpdate` on hidden frames (they do not
  fire), long work in chunks (GoldClock's profession list is budgeted to ~4 ms per frame), lists are
  virtual (a fixed handful of rows rebound while scrolling).
- Prefer small, focused diffs and the style of the file you are in.

## Rules that are product decisions (do not "improve" them away)

- **No automation of play.** Nothing rolls, passes, buys, posts, sells, crafts or casts for the player.
  Chat is written only on a click (ForeverRoll: only through `GroupChat:Send`, one message per click).
  Shut the Clam Up! opens a clam on a click as well (HUD button, its settings button, `/stcu shuck`); its
  automatic mode exists but is an explicit opt-in (`autoOpen`, off by default) and capped per session
  (`autoOpenLimit`), with combat, busy-window and per-slot retry guards. It stays confined to that addon.
- **No inspecting other players** (that is why ForeverRoll's "upgrade for whom?" was dropped).
- **Local data only**: no network, no telemetry, no group sync, no external CDN or font. Data leaves
  the game only as the client's own `SavedVariables` file.
- **Auction house**: only queries started by a real click, behind `CanSendAuctionQuery()` and the
  15-minute `GetAll` cooldown (ForeverAHProfit). GoldClock's "update prices" button starts a plain
  Auctionator search on a click or slash command, nothing more.
- Blizzard's own roll frames are never hidden for good; with FlareUI in charge ForeverRoll steps back.

## Per addon

### ForeverAHProfit
`Core.lua` (events, slash `/fah`), `Scanner.lua` (coroutine, frame-budgeted full scan and passive
live-search hooking), `Calculator.lua` (all money math, integer copper), `TooltipAndUI.lua`,
`ConfigUI.lua`, `VendorData.lua` (**generated** by `scripts/build-vendor-db.mjs`, do not hand-edit),
`Locales.lua`. SavedVariable `ForeverAHProfitDB`; the web cockpit reads its export. The EN/DE vendor
database is mirrored in `web/js/vendorDatabase.js` (also generated).

### ForeverRoll
The big one. Load order (see the `.toc`): `Locales`, `Compat`, `Core` (profiles, options, slash `/fr`),
`Look`, `Migration` (SavedVariables schema, `schemaVersion` is the authority, newer databases are never
touched), `Integration` (FlareUI/ElvUI), `History`, feature modules (`Achievements`, `Ledger`, `Wishlist`,
`Notes`, `Drops`, `People`, `SoftRes`, `ItemRules`, `GroupChat`, `Recap`, `EditMode`, `PartyTracker`,
`LootSource`, `PriceSource`, `RollEngine`, `RaidRoll`, `MasterLoot`, `Tournament`, ...) and the UI modules
(`DiceWidget`, `WinFx`, `RollStageUI`, `ChoiceMenu`, `HistoryUI`, `AchievementsUI`, `Export`, `SoftResUI`,
`TournamentUI`, `ConfigUI`, `Extras`). Each file starts with a comment that states its purpose and its
rules — read it before editing. `RollEngine` turns GlobalStrings into patterns and is the one place that
parses roll chat; `LootSource` prefers the clients' loot-history API and falls back to chat lines.
Player data (wish list, debt book, notes, soft reserve, achievements) lives outside the history, is
never pruned by it and survives profile switches. Open features: [ROADMAP](addon/ForeverRoll/ROADMAP.md).
Textures in `Textures/` are generated by `scripts/generate-roll-textures.mjs`.

### Koala Gold (`addon/KoalaGold`)
See [addon/KoalaGold/README.md](addon/KoalaGold/README.md): `Core.lua` (counting), `UI.lua` (windows,
settings, slash, merchant tooltip), `Profession.lua` (profession panel), `Locales.lua`. The saved
variable keeps its old name `GoldClockDB`: renaming it would drop every existing install's data.

### ShutTheClamUp
`Core.lua` (events, guards, slash), `ConfigUI.lua`, `Locales.lua`. Zero globals except its saved
variable and slash entries; the interaction guards (combat, merchant/AH/bank/mail/trade/profession
frame open, double-loot deduplication) are covered by tests — keep them.

### web/
`js/engine.js` (money math, break-even, splitting), `js/luaParser.js` (client-side SavedVariables
tokenizer), `js/i18n.js`, `js/currency.js`, `js/presets.js`, `js/app.js` (UI), `server.mjs` (static
server, localhost only, path-traversal guarded). No runtime dependencies, no build step.

## Working with a game install

Copy the addon folder to `<WoW>/_forever_/Interface/AddOns/<Addon>/` and `/reload`. Compare with
`cmp` after copying; the tests cannot see what is in the install. Things only the real client can
show (frame names of the Retail-style UIs, data availability of price addons, taint, layout) are
**unverified until someone looks in game** — say so in the commit message or the hand-over and put the
check on the addon's "open in-game checks" list (ForeverRoll: `ROADMAP.md`).

## Git

- Work on `main` or a branch; commit messages are `type(scope): subject` (`feat`, `fix`, `docs`,
  `refactor`, `test`, `chore`; scope = addon or area), body explains the why.
- Look at `git status` and the diff first: there may be unrelated user changes (e.g. an untracked
  `docs/`). Stage only your own files by name, never `git add -A`.
- Do not push or deploy without being asked to. Do not start CI.
- No secrets, tokens, real character names or personal data in code, tests, fixtures or commits.
  Test data uses invented names (`Koala Bär`, `Mira Wald`, `Torben Stein`).
