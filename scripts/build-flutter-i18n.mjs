// Builds the Flutter app's translation tables (app_flutter/assets/i18n/<code>.json)
// from the web's rows (scripts/i18n/locales/<code>/*.json) plus the rows only the
// Flutter app needs (app_flutter/i18n/<code>.json, which win on a clash).
// English is the key, as in the web app. Run after changing either:
//   node scripts/build-flutter-i18n.mjs
// app_flutter/test/i18n_test.dart fails when the built tables are stale.
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const codes = ["ms", "zh"];

for (const code of codes) {
  const table = {};
  const dir = join(root, "scripts/i18n/locales", code);
  for (const f of readdirSync(dir).filter((f) => f.endsWith(".json")).sort()) {
    Object.assign(table, JSON.parse(readFileSync(join(dir, f), "utf8")));
  }
  Object.assign(table, JSON.parse(readFileSync(join(root, "app_flutter/i18n", `${code}.json`), "utf8")));
  const sorted = Object.fromEntries(Object.keys(table).sort().filter((k) => typeof table[k] === "string" && table[k]).map((k) => [k, table[k]]));
  writeFileSync(join(root, "app_flutter/assets/i18n", `${code}.json`), JSON.stringify(sorted, null, 0) + "\n");
  console.log(`${code}: ${Object.keys(sorted).length} rows`);
}
