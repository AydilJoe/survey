// What the usage numbers mean, in plain words (tools/usage/). Rules only:
// nothing is sent anywhere, the page reads the stats it already loaded.
//
// summarize(stats) -> { ready, lines: [{ tone, text }], caveat }
//   ready  false until there are enough installs to say anything
//   tone   "bad" | "watch" | "good" | "info", the most pressing first
// Loaded by the page as a script and by tests/usage.test.mjs with require.
(function (root) {
  // Below this many first opens the summary says only that it is waiting.
  const MIN_INSTALLS = 20;
  // A share or rate needs at least this many people behind it to be said.
  const MIN_BASE = 10;

  const STEP_WORDS = {
    name: "the name step",
    passcode: "the passcode step",
    income: "the income step",
    bills: "the bills step",
    debts: "the debts step",
    goal: "the goal step",
    wallets: "the wallets step",
    payback: "the payback plan step",
    perms: "the reminders and backup permissions step",
    kira: "the Kira step",
    plan: "the plan choice (free, trial or AI+)",
  };
  const STEPS = Object.keys(STEP_WORDS);

  const FEATURE_WORDS = {
    general: "the general Pro offer", debts: "more debts", installment: "instalments",
    savings: "savings", investments: "investments", ocr: "receipt scanning",
    statements: "statement import", wallets: "wallets", recurring_splits: "repeating splits",
    cloud_backup: "cloud backup", multi_currency: "other currencies", budget_pools: "budget pools",
    budget_pools_rollover: "budget pool rollover", budget_pools_overrides: "budget pool overrides",
    ai_plus: "Kira AI+",
  };

  const pct = (a, b) => Math.round((a / b) * 100);
  const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;

  function summarize(s) {
    const f = {};
    for (const row of s.funnel || []) f[row.key] = row.installs;
    const reach = s.reach || {};
    const installs = f.first_open || 0;
    const caveat = "These are counts from people who left counting on. They show where people stop and what they use, not why. Days are Malaysia time.";

    if (installs < MIN_INSTALLS) {
      return {
        ready: false,
        lines: [{
          tone: "info",
          text: installs === 0
            ? `No installs counted yet. The summary starts once ${MIN_INSTALLS} new installs have opened the app with counting on.`
            : `Only ${plural(installs, "install", "installs")} counted so far. The summary starts at ${MIN_INSTALLS}, so a few people don't decide what it says.`,
        }],
        caveat,
      };
    }

    const lines = [];
    const add = (tone, weight, text) => lines.push({ tone, weight, text });

    // 1. Setup: the step where the most people who saw it didn't finish it.
    const started = f["start_choice|choice=start"] || 0;
    const finished = f.setup_done || 0;
    if (started >= MIN_BASE) {
      const done = pct(finished, started);
      let worst = null;
      for (const st of STEPS) {
        const seen = f[`setup_step_view|step=${st}`] || 0;
        const ok = f[`setup_step_done|step=${st}`] || 0;
        if (seen < MIN_BASE) continue;
        const lost = pct(seen - ok, seen);
        if (!worst || lost > worst.lost) worst = { st, lost, n: seen - ok };
      }
      const tone = done < 50 ? "bad" : done < 75 ? "watch" : "good";
      let text = `${done}% of people who tapped Get started finished setup (${finished} of ${started}).`;
      if (worst && worst.lost >= 10) {
        text += ` Most are lost at ${STEP_WORDS[worst.st]}: ${worst.lost}% of those who reached it didn't get past it (${plural(worst.n, "install", "installs")}).`;
      }
      add(tone, tone === "bad" ? 100 : 60, text);
    }

    // 2. People who stopped coming back, by where they were in setup.
    const gone = s.gone || { total: 0, installs: 0, byLastStep: {} };
    if (gone.total >= MIN_BASE) {
      const top = Object.entries(gone.byLastStep).sort((a, b) => b[1] - a[1])[0];
      const share = pct(gone.total, gone.installs);
      let where;
      if (top[0] === "before_setup") {
        where = "before finishing a single setup step";
      } else {
        const next = STEPS[STEPS.indexOf(top[0]) + 1];
        where = next
          ? `right after ${STEP_WORDS[top[0]]}, so on ${STEP_WORDS[next]}`
          : `after ${STEP_WORDS[top[0]]}`;
      }
      add(share >= 50 ? "bad" : "watch", 90,
        `${share}% of counted installs haven't opened the app for ${s.goneAfterDays} days or more. The biggest group of them (${pct(top[1], gone.total)}%) stopped ${where}.`);
    }

    // 3. Do new installs come back the next day and a week later?
    let n1 = 0, b1 = 0, n7 = 0, b7 = 0;
    for (const c of s.cohorts || []) {
      if (c.day1 != null) { n1 += c.new; b1 += c.day1; }
      if (c.day7 != null) { n7 += c.new; b7 += c.day7; }
    }
    if (n1 >= MIN_BASE) {
      const r1 = pct(b1, n1);
      let text = `${r1}% of new installs open the app again the next day`;
      text += n7 >= MIN_BASE ? `, and ${pct(b7, n7)}% are still opening it a week later.` : ". It's too early to tell how many stay a week.";
      const r7 = n7 >= MIN_BASE ? pct(b7, n7) : null;
      const tone = r1 < 25 || (r7 != null && r7 < 10) ? "bad" : r1 < 40 ? "watch" : "good";
      add(tone, tone === "bad" ? 95 : 50, text);
    }

    // 4. Who uses what: Kira, scanning, backup, among people who finished setup.
    const base = Math.max(finished, 1);
    if (finished >= MIN_BASE) {
      const kira = reach.kira_ask || 0;
      const scan = reach.scan_done || 0;
      const backup = reach.backup_made || 0;
      const kp = pct(kira, base);
      add(kp < 20 ? "watch" : "good", 40,
        `${kp}% of people who finished setup have asked Kira something, ${pct(scan, base)}% have scanned a receipt and ${pct(backup, base)}% have made a backup.`);
      const debts = f.debt_added || 0;
      const entries = f.entry_logged || 0;
      if (pct(entries, base) < 50 || pct(debts, base) < 50) {
        add("watch", 55, `Only ${pct(debts, base)}% of people who finished setup have added a debt, and ${pct(entries, base)}% have logged an entry, so many set up and then don't use the app.`);
      }
      const paid = reach.debt_paid_off || 0;
      const goals = reach.goal_reached || 0;
      if (paid + goals > 0) add("good", 10, `${plural(paid, "install has", "installs have")} paid off a debt and ${plural(goals, "has", "have")} reached a savings goal.`);
    }

    // 5. Offers and buying.
    const offers = f.paywall_open || 0;
    const bought = f.purchase_done || 0;
    const tapped = f.purchase_start || 0;
    if (offers >= MIN_BASE) {
      const feat = {};
      for (const d of s.days || []) {
        for (const [k, v] of Object.entries(d.counts || {})) {
          if (k.startsWith("paywall_open|feature=")) feat[k.slice(21)] = (feat[k.slice(21)] || 0) + v;
        }
      }
      const topFeat = Object.entries(feat).sort((a, b) => b[1] - a[1])[0];
      let text = `${pct(offers, Math.max(installs, 1))}% of installs have seen a Pro or AI+ offer, and ${pct(bought, offers)}% of those bought (${bought} of ${offers}).`;
      if (tapped > bought && tapped >= 3) text += ` ${tapped - bought} tapped buy but didn't finish.`;
      if (topFeat) text += ` The offer people hit most is ${FEATURE_WORDS[topFeat[0]] || topFeat[0]}.`;
      const conv = pct(bought, offers);
      add(conv < 2 ? "bad" : conv < 5 ? "watch" : "good", conv < 2 ? 70 : 30, text);
    }
    const proPaid = reach["purchase_done|product=pro"] || 0;
    const aiPaid = reach["purchase_done|product=aiplus"] || 0;
    if (proPaid + aiPaid > 0) add("good", 20, `So far ${plural(proPaid, "install", "installs")} bought Pro and ${plural(aiPaid, "install", "installs")} bought Kira AI+.`);

    // 6. Android vs iOS, over the window.
    let android = 0, ios = 0;
    for (const d of s.days || []) { android += d.counts["platform=android"] || 0; ios += d.counts["platform=ios"] || 0; }
    if (android + ios >= MIN_BASE) {
      add("info", 5, `${pct(android, android + ios)}% of active days are on Android and ${pct(ios, android + ios)}% on iPhone or iPad.`);
    }

    lines.sort((a, b) => b.weight - a.weight);
    if (!lines.length) {
      lines.push({ tone: "info", weight: 0, text: `${installs} installs counted, but not enough people have reached setup yet to say where they stop.` });
    }
    return { ready: true, lines: lines.map(({ tone, text }) => ({ tone, text })), caveat };
  }

  const api = { summarize, MIN_INSTALLS };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.DuitfulUsageSummary = api;
})(typeof window !== "undefined" ? window : globalThis);
