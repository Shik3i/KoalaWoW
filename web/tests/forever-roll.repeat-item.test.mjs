// ForeverRoll: two rolls for the same item. The client does that (two copies from one boss, the same token twice in a
// run) and a chat line names only the item, never the roll. A line that lands on the wrong roll settles it or marks it as
// "already chosen" — and then the card has no Need/Greed/Pass buttons on a roll the player could still answer.
import test from "node:test";
import assert from "node:assert/strict";
import { CLIENTS, LOCALES, createWowEnv, fengariAvailable, SKIP_REASON } from "./helpers/wow-env.mjs";

const skip = fengariAvailable ? false : SKIP_REASON;

function withEnv(opts, fn) {
  const env = createWowEnv(opts);
  try {
    return fn(env);
  } finally {
    env.close();
  }
}

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

for (const client of CLIENTS) {
  for (const locale of LOCALES) {
    test(`a line for an item with two open rolls answers neither of them [${client}/${locale}]`, { skip }, () => {
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run(`
          Party(1)
          -- the same item twice in one go: both rolls are open, both cards offer the choice
          local r1 = StartRoll("Bronze Bar", { id = 2841 })
          local r2 = StartRoll("Bronze Bar", { id = 2841 })
          CK("both cards", CardsFor(r1) + CardsFor(r2), 2)
          CK("two open", ADDON.RollEngine:CountOpenRolls() >= 2, true)

          -- a line that says the local player chose: it belongs to one of the two, and the addon cannot know which
          local function SelfLine(r)
            local link = ItemLink(r)
            local id = FOREVER and LOOTHISTORY_ID or r
            Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_NEED_SELF, id, link))
          end
          SelfLine(r1)
          if FOREVER then
            -- the loot id is the encounter id here: the line names the item, not the roll, so it must not answer either
            CK("first not answered", Session(r1).localRolled, false)
            CK("second not answered", Session(r2).localRolled, false)
            CK("first card keeps its buttons", CardsFor(r1), 1)
            CK("second card keeps its buttons", CardsFor(r2), 1)

            -- a result line may still land on the wrong roll (as before): that one is settled early, releases its Blizzard
            -- frame and the player can still click there — the history keeps its entry, which the drops table needs
            Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r1)))
            CK("the result went somewhere", (Session(r1).settled or Session(r2).settled), true)
            CK("and the open one still offers its buttons", (CardsFor(r1) + CardsFor(r2)) > 0, true)

            -- the trace says why a line was dropped, so the next report can be read instead of guessed
            local dropped = false
            for _, line in ipairs(ADDON.RollEngine.trace) do
              if line:find("line dropped", 1, true) then dropped = true end
            end
            CK("the drop is on the trace", dropped, true)
          else
            -- the classic client puts the roll id in the line: it answers exactly that roll
            CK("the named roll is answered", Session(r1).localRolled, true)
            CK("the other is untouched", Session(r2).localRolled, false)
            CK("the other keeps its buttons", CardsFor(r2), 1)
            Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, r1, ItemLink(r1)))
            CK("only the named one is settled", Session(r1).settled, true)
            CK("the other is still open", Session(r2).settled, false)
          end

          -- one roll only: the same line is applied as before
          local r3 = StartRoll("Linen Cloth", { id = 2589 })
          CK("one card", CardsFor(r3), 1)
          SelfLine(r3)
          CK("the single roll is answered", Session(r3).localRolled, true)
        `);
        noFails(env);
      });
    });

    test(`/fr trace says what happened to a roll and which switches decided it [${client}/${locale}]`, { skip }, () => {
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run(`
          local before = #PRINTS
          SlashCmdList["FOREVERROLL"]("trace")
          CK("empty trace is said", #PRINTS, before + 2)

          local r = StartRoll("Bronze Bar", { id = 2841 })
          local trace = ADDON.RollEngine.trace
          local start = trace[#trace] or ""
          CK("the start is recorded", start:find("card=yes", 1, true) ~= nil, true)
          CK("with the item", start:find("2841", 1, true) ~= nil, true)

          before = #PRINTS
          SlashCmdList["FOREVERROLL"]("trace")
          CK("settings, header and the line", #PRINTS, before + 3)
          CK("the last printed line is the event", (PRINTS[#PRINTS] or ""):find(start, 1, true) ~= nil, true)

          -- a roll without a card says so as well
          ADDON:GetConfig().contextModes.WORLD = "BLIZZARD"
          local r2 = StartRoll("Linen Cloth", { id = 2589 })
          local last = ADDON.RollEngine.trace[#ADDON.RollEngine.trace] or ""
          CK("no card is recorded", last:find("noCard", 1, true) ~= nil, true)
          CK("and card=no", last:find("card=no", 1, true) ~= nil, true)
          ADDON:GetConfig().contextModes.WORLD = "FULL"
        `);
        noFails(env);
      });
    });
  }
}
