// ForeverRoll M9: the player's own words on the card and on the die. Every field is empty by default (the shipped text),
// and a text the player typed wins without ever breaking the card — a missing or wrong placeholder is shown as typed.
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
    test(`card and die speak the player's words, an empty field keeps the shipped text [${client}/${locale}]`, { skip }, () => {
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run(`
          local cfg = ADDON:GetConfig()
          local r = StartRoll("Bronze Bar", { id = 2841 })
          local function Card() return ADDON.RollStageUI:FindActiveCard(Session(r).id) end
          local function Sub() return Card().subText._t or "" end

          -- shipped behaviour
          CK("the die says d100", Card().dice:GetNumber(), "d100")
          CK("the line says rolling", Sub():find(ADDON:L("ROLL_PENDING"), 1, true) ~= nil, true)

          -- own words for the die and the running roll
          cfg.dieIdleText = "W6"
          cfg.cardTextPending = "laeuft ..."
          ADDON.RollStageUI:RefreshTexts()
          CK("own die text", Card().dice:GetNumber(), "W6")
          CK("own pending text", Sub():find("laeuft ...", 1, true) ~= nil, true)
          CK("the shipped text is gone", Sub():find(ADDON:L("ROLL_PENDING"), 1, true), nil)

          -- a winner line with both placeholders
          cfg.cardTextWon = "%s holt es (%s)"
          ADDON.RollEngine:SettleItemSession(Session(r), "WON", "Mira Wald", "NEED", 84)
          ADDON.RollStageUI:RefreshTexts()
          CK("winner in the line", Sub():find("Mira Wald", 1, true) ~= nil, true)
          CK("the choice too", Sub():find(ADDON:L("ROLL_NEED"), 1, true) ~= nil, true)

          -- a text without placeholders is shown exactly as typed
          cfg.cardTextWon = "gewonnen!"
          ADDON.RollStageUI:RefreshTexts()
          CK("typed text wins", Sub():find("gewonnen!", 1, true) ~= nil, true)

          -- a placeholder that does not fit the arguments must not throw: the text is shown as typed
          cfg.cardTextWon = "%d Punkte"
          ADDON.RollStageUI:RefreshTexts()
          CK("mismatched placeholder survives", Sub():find("%d Punkte", 1, true) ~= nil, true)

          -- empty means the shipped text again (on a fresh roll: the die of a settled card shows the result)
          cfg.cardTextWon = ""
          cfg.cardTextPending = ""
          cfg.cardTextTimer = ""
          cfg.cardTextAllPassed = ""
          local r3 = StartRoll("Muster", { id = 777 })
          local card3 = ADDON.RollStageUI:FindActiveCard(Session(r3).id)
          cfg.dieIdleText = ""
          ADDON.RollStageUI:RefreshTexts()
          CK("empty die text is d100 again", card3.dice:GetNumber(), "d100")
          CK("empty pending text is shipped", (card3.subText._t or ""):find(ADDON:L("ROLL_PENDING"), 1, true) ~= nil, true)

          -- the countdown line: the card's own update writes it
          local r2 = StartRoll("Linen Cloth", { id = 2589 })
          cfg.cardTextTimer = "noch %d"
          local card2 = ADDON.RollStageUI:FindActiveCard(Session(r2).id)
          local step = card2.GetScript and card2:GetScript("OnUpdate")
          if step then step(card2, 0.25) end
          CK("own countdown", ((card2.subText._t or ""):match("noch %d+") ~= nil), true)
          cfg.cardTextAllPassed = "alles weg"
          ADDON.RollEngine:SettleItemSession(Session(r2), "ALL_PASSED", nil, nil, nil)
          ADDON.RollStageUI:RefreshTexts()
          CK("own all-passed", (ADDON.RollStageUI:FindActiveCard(Session(r2).id).subText._t or ""):find("alles weg", 1, true) ~= nil, true)

          -- the die's ink and size
          cfg.dieInk = "GOLD"
          cfg.dieScale = 120
          ADDON.RollStageUI:ApplyLook()
          local ink = Card().dice:GetInk()
          CK("gold ink", (ink and ink[1] > 0.9 and ink[2] > 0.7 and ink[3] < 0.4) and true or false, true)
          CK("the die is bigger", Card().dice:GetScale() > 1.15, true)
          cfg.dieInk = "SKIN"
          cfg.dieScale = 100
          ADDON.RollStageUI:ApplyLook()
          CK("the skin's ink again", Card().dice:GetInk(), nil)
          CK("and its own size", Card().dice:GetScale() > 0.99 and Card().dice:GetScale() < 1.01, true)

          -- a very long text must not throw on the card
          cfg.dieIdleText = "Wuerfelbecher"
          ADDON.RollStageUI:RefreshTexts()
          CK("long die text is set", (Card().dice:GetNumber() or "") ~= "", true)
        `);
        noFails(env);
      });
    });

    test(`the options window offers a field for every own text [${client}/${locale}]`, { skip }, () => {
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run(`
          ADDON.ConfigUI:Toggle()
          local keys = {}
          for _, c in ipairs(ADDON.ConfigUI.controls) do
            if c.kind == "INPUT" then keys[c.key] = true end
          end
          CK("die face", keys.dieIdleText, true)
          CK("running roll", keys.cardTextPending, true)
          CK("winner", keys.cardTextWon, true)
          CK("all passed", keys.cardTextAllPassed, true)
          CK("countdown", keys.cardTextTimer, true)
          -- every label exists in this language, none falls back to its key
          for _, k in ipairs({ "SEC_CARD_TEXT", "CFG_DIE_IDLE", "CFG_DIE_INK", "CFG_DIE_SCALE", "CFG_TEXT_PENDING",
              "CFG_TEXT_WON", "CFG_TEXT_ALLPASSED", "CFG_TEXT_TIMER", "DIEINK_SKIN", "DIEINK_WHITE", "DIEINK_DARK",
              "DIEINK_GOLD", "DIEINK_GREEN", "DIEINK_RED", "DIEINK_BLUE" }) do
            CK("text for " .. k, ADDON:L(k) ~= k, true)
          end
          -- typing into the field writes the setting
          for _, c in ipairs(ADDON.ConfigUI.controls) do
            if c.key == "cardTextPending" then c.widget:SetText("brrr") c.widget._s.OnEnterPressed(c.widget) end
          end
          CK("the field writes the config", ADDON:GetConfig().cardTextPending, "brrr")
          ADDON:GetConfig().cardTextPending = ""
        `);
        noFails(env);
      });
    });
  }
}
