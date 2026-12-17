// The only usage counts the native apps may send. Anything not listed here is
// dropped on arrival, and so is any property value not listed: there is no
// free text, no amount and no name anywhere in this list, so none can be kept.
//
// Each entry maps an event name to its allowed properties, and each property
// to the values it may take. An event with no properties is {}.

const SETUP_STEPS = [
  "name", "passcode", "income", "bills", "debts", "goal",
  "wallets", "payback", "perms", "kira", "plan",
];
const SETUP_ANSWERS = [
  "set", "none", "later", "on", "blocked", "found", "asked",
  "free", "trial", "ai", "skip",
];
const SCREENS = [
  "home", "monthly", "debts", "savings", "search", "kira_hub",
  "settings", "all_entries", "reports", "tax", "wallets",
];
const TIERS = ["free", "trial", "pro", "aiplus"];
const PAYWALLS = [
  "general", "debts", "installment", "savings", "investments", "ocr",
  "statements", "wallets", "recurring_splits", "cloud_backup",
  "multi_currency", "budget_pools", "budget_pools_rollover",
  "budget_pools_overrides", "ai_plus",
];
const PRODUCTS = ["pro", "aiplus"];
const PERMS = ["reminders", "alerts", "backup", "split_notify"];
const PERM_RESULTS = ["on", "blocked", "asked", "later", "found", "off"];
const WHERE = ["setup", "home_card", "settings", "split"];

const EVENTS = {
  first_open: {},
  day_active: { tier: TIERS },
  start_choice: { choice: ["start", "passcode", "restore_cloud", "restore_csv"] },
  setup_step_view: { step: SETUP_STEPS },
  setup_step_done: { step: SETUP_STEPS, a: SETUP_ANSWERS },
  setup_done: { tier: TIERS },
  welcome2_done: {},
  debt_added: {},
  entry_logged: { kind: ["out", "in"] },
  no_spend_today: {},
  debt_paid_off: {},
  goal_reached: {},
  screen_open: { screen: SCREENS },
  scan_done: {},
  statement_import: {},
  kira_ask: {},
  split_sent: {},
  split_paid_back: {},
  shared: {},
  permission: { kind: PERMS, result: PERM_RESULTS, where: WHERE },
  backup_made: {},
  paywall_open: { feature: PAYWALLS },
  trial_start: { product: PRODUCTS },
  purchase_start: { product: PRODUCTS },
  purchase_done: { product: PRODUCTS },
  purchase_fail: { product: PRODUCTS },
};

// Every "name|k=v" counter key the list allows, used to forget an install ID
// everywhere it could have been filed.
function allKeys() {
  const out = [];
  for (const [name, props] of Object.entries(EVENTS)) {
    out.push(name);
    for (const [k, values] of Object.entries(props)) {
      for (const v of values) out.push(`${name}|${k}=${v}`);
    }
  }
  return out;
}

module.exports = { EVENTS, SETUP_STEPS, allKeys };
