// Shared test plumbing: runs a test body for every client x language combination on a fresh Lua env.
import test from "node:test";
import { CLIENTS, LOCALES, createWowEnv, fengariAvailable, SKIP_REASON } from "./wow-env.mjs";

export const skip = fengariAvailable ? false : SKIP_REASON;
const addonDir = process.env.FR_ADDON_DIR || undefined;

export function withEnv(opts, fn) {
  const env = createWowEnv({ addonDir, ...opts });
  try {
    return fn(env);
  } finally {
    env.close();
  }
}

export function matrix(name, fn, { clients = CLIENTS, locales = LOCALES, savedVariables = null, blizzOrders = [false] } = {}) {
  for (const client of clients) {
    for (const locale of locales) {
      for (const blizzLast of blizzOrders) {
        const tag = blizzOrders.length > 1 ? `/${blizzLast ? "blizzard-last" : "blizzard-first"}` : "";
        test(`${name} [${client}/${locale}${tag}]`, { skip }, () => withEnv({ client, locale, savedVariables, blizzLast }, (env) => fn(env, { client, locale, blizzLast })));
      }
    }
  }
}

export const ME = "Koala Bär";
export const MIRA = "Mira Wald";
export const TORBEN = "Torben Stein";
