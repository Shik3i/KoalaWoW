# Contributing to KoalaWoW

Issues and pull requests are welcome. For the technical background (layout, test harness, conventions,
product rules) read [AGENTS.md](AGENTS.md); it is written for coding agents but is the best map for
people, too.

## Before you start

- Open an issue for anything bigger than a fix, especially a new feature: some things are deliberately
  *not* in the project (auto-rolling, inspecting other players, group sync, any network access,
  automation of play). See "Rules that are product decisions" in AGENTS.md.
- Keep the shape of the project: **one folder per addon**, no dependency on the other addons, no new
  globals beyond the addon's saved variable, slash entries and named frames, no runtime dependencies in `web/`.
- English in code, comments and docs; user-visible strings in German **and** English.

## Setup

A current Node.js (tested with 25). `npm install` once (pulls `fengari`, the Lua VM the tests use).
To try an addon in the game copy its folder to `<WoW>/_forever_/Interface/AddOns/` (`_classic_era_`
for Era) and `/reload`.

## Making a change

1. Read the code and the tests around what you change; every ForeverRoll file begins with a comment
   about its purpose and rules.
2. Make the smallest change that does the job; follow the style of the file.
3. Add or adapt tests that assert what a player would see. New TOC files go into the TOC and the
   file lists the tests assert; new texts go into both languages.
4. Run the tests of the area and then the full suite:

   ```bash
   node --test --test-concurrency=1 web/tests/<area>.test.mjs
   npm test
   ```

5. Say in the PR what you could **not** check (anything that needs the real client: frame names of the
   Retail-style windows, data of price addons, layout, taint). Put open checks on the addon's list
   (ForeverRoll: `addon/ForeverRoll/ROADMAP.md`, "Open in-game checks").
6. Update the docs you touched: [README](README.md), the addon's own README/ROADMAP, AGENTS.md if the
   conventions or layout changed.

## Commits and pull requests

- One logical change per commit, message `type(scope): subject` — `feat`, `fix`, `docs`, `refactor`,
  `test`, `chore`; scope is the addon or area (`feat(GoldClock): ...`). The body says why.
- Do not commit secrets, real character names or other personal data; test data uses invented names.
- Please do not add GitHub Actions workflows; checks run locally.

## Reporting a bug

Say which addon and version (`.toc`), which client (Forever or Era) and language, what you did, what
you expected and what happened. A Lua error text (BugSack/`/console scriptErrors 1`) or a screenshot
helps most. For ForeverRoll `/fr status` prints the mode and the detected loot addons.

## License

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
