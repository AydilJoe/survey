/* Customisable Home cards (1.101.0).
 *
 * Home keeps its notices where they are (banners, the festive greeting, the
 * first-run welcome, pending captures, recurring splits due, the statement /
 * reminders / capture / tax / AI intros). The dashboard cards between them
 * can be added, removed and reordered:
 *   - built in, already in the markup: the balance (`hero`, never removed),
 *     Today, Upcoming and Top spending; their own render functions keep
 *     running, a removed one only gets `.home-off`;
 *   - optional, drawn here only while they are on Home: Tax relief, Debts,
 *     a Savings goal (one card per goal), This month's report, Wallets,
 *     Budget pools, the check-in streak, Who owes you and Net worth.
 * Every figure comes from the function its own tab uses and goes through
 * amt(), so hidden-amount mode hides it. No Kira on these cards (one Kira per
 * screen) and no forms on Home: a tap opens the tab.
 *
 * state.homeLayout (vault, cloud backup, CSV `setting,homeLayout,<json>`):
 * null = the default glance, untouched DOM; else { v: 1, cards: [{ id, opts? }] }.
 * Free and Pro get every card.
 */

const HOME_LAYOUT_V = 1;
const HOME_DEFAULT_IDS = ["hero", "today", "upcoming", "cats"];
const HOME_LONG_PRESS_MS = 500;
const HOME_LONG_PRESS_SLOP = 10;
const HOME_BUILTIN_EL = { hero: "home-hero", today: "today-card", upcoming: "upcoming-card", cats: "home-cats" };
// Order of the "Add a card" list.
const HOME_CARD_IDS = ["hero", "today", "upcoming", "cats", "tax", "debts", "goal", "report", "wallets", "pools", "streak", "owed", "networth"];

function homeCardLabel(id) {
  switch (id) {
    case "hero": return tr("Balance left this month");
    case "today": return tr("Today");
    case "upcoming": return tr("Upcoming");
    case "cats": return tr("Top spending");
    case "tax": return tr("Tax relief");
    case "debts": return tr("Debts");
    case "goal": return tr("Savings goal");
    case "report": return tr("This month's report");
    case "wallets": return tr("Wallets");
    case "pools": return tr("Budget pools");
    case "streak": return tr("Daily check-in streak");
    case "owed": return tr("Who owes you");
    case "networth": return tr("Net worth");
    default: return id;
  }
}

function homeCardKey(c) { return c.id === "goal" ? `goal:${(c.opts && c.opts.goalId) || ""}` : c.id; }

function homeDefaultCards() { return HOME_DEFAULT_IDS.map((id) => ({ id })); }

// Unknown ids and repeats dropped, the balance always there (first if it was
// missing), anything unreadable = the default (null).
function coerceHomeLayout(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw) || !Array.isArray(raw.cards)) return null;
  const seen = new Set();
  const cards = [];
  for (const c of raw.cards.slice(0, 40)) {
    if (!c || typeof c !== "object" || typeof c.id !== "string" || !HOME_CARD_IDS.includes(c.id)) continue;
    const out = { id: c.id };
    if (c.id === "goal") {
      const g = c.opts && typeof c.opts.goalId === "string" && c.opts.goalId.length <= 80 ? c.opts.goalId : "";
      if (g) out.opts = { goalId: g };
    }
    const key = homeCardKey(out);
    if (seen.has(key)) continue;
    seen.add(key);
    cards.push(out);
  }
  if (!seen.has("hero")) cards.unshift({ id: "hero" });
  return { v: HOME_LAYOUT_V, cards };
}

function homeLayoutCards() {
  const l = typeof state !== "undefined" && state && state.homeLayout;
  return l && Array.isArray(l.cards) ? l.cards : homeDefaultCards();
}

/* ---------- figures (each from its own tab's function) ---------- */

function homeTaxOn() {
  return typeof taxState === "function" && typeof TAX_OK !== "undefined" && TAX_OK
    && taxReady() && !!taxState().enabled && !taxVaultMode();
}

function homeNetWorth() {
  const savings = typeof savingsTotals === "function" ? savingsTotals().current : 0;
  const investments = typeof investmentsTotals === "function" ? (Number(investmentsTotals().total) || 0) : 0;
  const wallets = typeof activeWallets === "function"
    ? activeWallets().reduce((s, w) => s + (Number(walletBalance(w)) || 0), 0) : 0;
  const debts = debtTotals(state.debts || []).total;
  const r = (n) => Math.round(n * 100) / 100;
  return { savings: r(savings), investments: r(investments), wallets: r(wallets), debts: r(debts), net: r(savings + investments + wallets - debts) };
}

function homePoolsList() {
  const pools = (state.budgetPools || []).filter((p) => p.system !== "debt" || state.debts.length > 0);
  return pools.slice().sort((a, b) => {
    if (a.system === "debt") return -1;
    if (b.system === "debt") return 1;
    return (a.createdAt || 0) - (b.createdAt || 0);
  });
}

// The goal a card shows: its own, else (deleted, or added before any goal
// existed) the first goal. Add a card, the picker and the row name all use
// this, so the first goal is never offered twice.
function homeGoalFor(c) {
  const list = state.savings || [];
  const id = c.opts && c.opts.goalId;
  return (id && list.find((g) => g.id === id)) || list[0] || null;
}

/* ---------- drawing the optional cards ---------- */

const HC_TAB = { tax: "tax", debts: "debts", goal: "savings", report: "reports", wallets: "savings", pools: "flow", owed: "debts", networth: "savings" };

function hcLink(id) {
  if (id === "streak") return `<button type="button" class="ghost" data-home-open="streak">${tr("Open streak")}</button>`;
  const tab = HC_TAB[id];
  const label = { tax: tr("Tax"), debts: tr("Debts"), goal: tr("Savings"), report: tr("Reports"), wallets: tr("Wallets"), pools: tr("Monthly"), owed: tr("Debts"), networth: tr("Savings") }[id];
  return `<button type="button" class="ghost" data-go-tab="${tab}">${escapeHtml(label)}</button>`;
}

function hcShell(key, id, title, sub, body, link) {
  const hid = `home-card-${key.replace(/[^a-z0-9]/gi, "-")}-title`;
  return `<div class="card-head">
      <h2 id="${hid}"${id === "goal" || id === "report" ? ' translate="no"' : ""}>${title}</h2>
      ${sub ? `<span class="mini-stats home-card-sub">${sub}</span>` : ""}
    </div>
    ${body}
    <div class="today-links">${link || hcLink(id)}</div>`;
}

function hcRow(name, value, bar, cls) {
  return `<li class="home-card-row${cls ? " " + cls : ""}">
      <span class="home-card-name" translate="no">${escapeHtml(name)}</span>
      <span class="home-card-val">${value}</span>
      ${bar == null ? "" : `<span class="home-cat-bar" aria-hidden="true"><span style="width:${Math.max(0, Math.min(100, bar)).toFixed(1)}%"></span></span>`}
    </li>`;
}

function hcEmpty(text) { return `<p class="home-card-empty">${escapeHtml(text)}</p>`; }

function hcBody(c) {
  const id = c.id;
  if (id === "tax") {
    if (!homeTaxOn()) {
      return { title: escapeHtml(homeCardLabel("tax")), sub: "", body: `<p class="home-card-empty">${tr("Not tracking tax relief yet.")}</p>`, link: `<button type="button" class="ghost" data-go-tab="tax">${tr("Start tracking tax")}</button>` };
    }
    const year = taxYear();
    const s = taxSummary(year);
    const fd = taxFilingFor(year);
    const claimedLine = s.overallCap > 0
      ? `${amt(s.claimedTotal)} <span class="home-card-meta">${tr("of {cap}", { cap: escapeHtml(taxCap(s.overallCap)) })}</span>`
      : amt(s.claimedTotal);
    const reliefs = taxReliefsFor(year).filter((r) => (s.used[r.id] || 0) > 0)
      .sort((a, b) => s.used[b.id] - s.used[a.id]).slice(0, 3);
    const rows = reliefs.map((r) => {
      const used = s.used[r.id] || 0;
      const pct = r.pctOfIncomeCap > 0 || !(r.cap > 0) ? null : (used / r.cap) * 100;
      const val = pct == null ? amt(used) : `${amt(used)} <span class="home-card-meta">${tr("of {cap}", { cap: escapeHtml(taxCap(r.cap)) })}</span>`;
      return hcRow(taxShort(r.label), val, pct);
    }).join("");
    const refund = s.inputs.income > 0
      ? `<p class="home-card-line">${escapeHtml(s.balance < 0 ? tr("Tax still to pay") : tr("Estimated refund"))} ${amt(Math.abs(s.balance))}</p>` : "";
    return {
      title: escapeHtml(homeCardLabel("tax")), sub: escapeHtml(taxYearLabel(year)),
      body: `<p class="home-card-fig-line"><span class="home-card-cap">${tr("Claimed")}</span> <strong class="home-card-fig" data-home-fig="tax">${claimedLine}</strong></p>
        ${rows ? `<ul class="home-card-rows">${rows}</ul>` : ""}
        ${refund}
        <p class="home-card-line home-card-meta">${tr("Filing deadline {date}", { date: escapeHtml(taxDateLabel(fd.deadline)) })}</p>`,
    };
  }
  if (id === "debts") {
    const n = (state.debts || []).length;
    if (!n) return { title: escapeHtml(homeCardLabel("debts")), sub: "", body: hcEmpty(tr("No debts yet")) };
    const total = debtTotals(state.debts).total;
    return {
      title: escapeHtml(tr("Total debt")), sub: "",
      body: `<p class="home-card-fig-line"><strong class="home-card-fig" data-home-fig="debts">${amt(total)}</strong></p>
        <p class="home-card-line" translate="no">${escapeHtml(`${trn(n, "{n} debt", "{n} debts")} · ${debtFreeEtaText()}`)}</p>`,
    };
  }
  if (id === "goal") {
    const g = homeGoalFor(c) || (state.savings || [])[0];
    if (!g) return { title: escapeHtml(homeCardLabel("goal")), sub: "", body: hcEmpty(tr("No savings goals yet")) };
    return { title: escapeHtml(homeCardLabel("goal")), sub: "", body: `<div class="home-card-goal" data-home-fig="goal">${renderSavingCard(g, { mini: true })}</div>` };
  }
  if (id === "report") {
    const f = typeof recapFacts === "function" ? recapFacts() : null;
    if (!f) return { title: escapeHtml(homeCardLabel("report")), sub: "", body: hcEmpty(tr("Nothing spent this month yet.")) };
    const title = f.full ? tr("{month} recap", { month: formatMonthLabel(f.month) }) : tr("{month} so far", { month: formatMonthLabel(f.month) });
    // The template only: Home never asks the on-device AI.
    return { title: escapeHtml(title), sub: "", body: `<p class="recap-text home-card-recap" data-home-fig="report">${escapeHtml(recapTemplate(f))}</p>` };
  }
  if (id === "wallets") {
    const list = typeof activeWallets === "function" ? activeWallets() : [];
    if (!list.length) return { title: escapeHtml(homeCardLabel("wallets")), sub: "", body: hcEmpty(tr("No wallets yet")) };
    const shown = list.slice(0, 5);
    const rows = shown.map((w) => hcRow(w.name, amt(walletBalance(w)), null)).join("");
    const more = list.length > shown.length ? `<p class="home-card-line home-card-meta">${tr("+{n} more", { n: list.length - shown.length })}</p>` : "";
    return { title: escapeHtml(homeCardLabel("wallets")), sub: "", body: `<ul class="home-card-rows" data-home-fig="wallets">${rows}</ul>${more}` };
  }
  if (id === "pools") {
    const pools = homePoolsList();
    if (!pools.length) return { title: escapeHtml(homeCardLabel("pools")), sub: "", body: hcEmpty(tr("No budget pools yet")) };
    const m = currentMonthISO();
    const rows = pools.map((p) => {
      const usage = poolUsageInMonth(p.id, m);
      const limit = effectiveLimit(p, m);
      const over = limit > 0 && usage > limit;
      const val = over ? tr("over by {a}", { a: amt(usage - limit) }) : tr("{a} left", { a: amt(Math.max(0, limit - usage)) });
      return hcRow(p.system === "debt" ? tr(p.name) : p.name, val, limit > 0 ? (usage / limit) * 100 : 0, over ? "is-over" : "");
    }).join("");
    return { title: escapeHtml(homeCardLabel("pools")), sub: escapeHtml(formatMonthLabel(m)), body: `<ul class="home-card-rows" data-home-fig="pools">${rows}</ul>` };
  }
  if (id === "streak") {
    const info = computeStreak(state);
    if (!info.enabled) return { title: escapeHtml(homeCardLabel("streak")), sub: "", body: hcEmpty(tr("Streaks are off.")) };
    return {
      title: escapeHtml(homeCardLabel("streak")), sub: "",
      body: `<p class="home-card-fig-line"><strong class="home-card-fig" data-home-fig="streak">${escapeHtml(trn(info.current, "{n} day", "{n} days"))}</strong></p>
        <p class="home-card-line">${escapeHtml(tr("Longest streak: {d}", { d: trn(info.best, "{n} day", "{n} days") }))}</p>`,
    };
  }
  if (id === "owed") {
    const t = typeof splitTotals === "function" ? splitTotals() : { owedToYou: 0, openOut: 0 };
    if (!t.openOut) return { title: escapeHtml(homeCardLabel("owed")), sub: "", body: hcEmpty(tr("Nobody owes you right now.")) };
    return {
      title: escapeHtml(homeCardLabel("owed")), sub: "",
      body: `<p class="home-card-fig-line"><strong class="home-card-fig" data-home-fig="owed">${amt(t.owedToYou)}</strong></p>
        <p class="home-card-line">${escapeHtml(trn(t.openOut, "{n} open request", "{n} open requests"))}</p>`,
    };
  }
  if (id === "networth") {
    const w = homeNetWorth();
    const rows = [
      hcRow(tr("Savings goals"), amt(w.savings), null),
      hcRow(tr("Investments"), amt(w.investments), null),
      hcRow(tr("Wallets"), amt(w.wallets), null),
      hcRow(tr("Debts"), `− ${amt(w.debts)}`, null),
    ].join("");
    return {
      title: escapeHtml(homeCardLabel("networth")), sub: "",
      body: `<p class="home-card-fig-line"><strong class="home-card-fig${w.net < 0 ? " is-neg" : ""}" data-home-fig="networth">${amt(w.net)}</strong></p>
        <p class="home-card-line home-card-meta">${tr("Savings, investments and wallets, minus debts.")}</p>
        <ul class="home-card-rows">${rows}</ul>`,
    };
  }
  return { title: "", sub: "", body: "" };
}

function homeDrawCard(el, c) {
  const key = homeCardKey(c);
  const b = hcBody(c);
  el.innerHTML = hcShell(key, c.id, b.title, b.sub, b.body, b.link);
  el.setAttribute("aria-labelledby", `home-card-${key.replace(/[^a-z0-9]/gi, "-")}-title`);
}

/* ---------- placing the cards ---------- */

let homeLayoutApplied = false; // true once the DOM has been moved off the default

function renderHomeLayout() {
  const tab = document.getElementById("tab-dashboard");
  const pending = document.getElementById("pending-card");
  const end = document.getElementById("rs-home");
  if (!tab || !pending || !end || typeof state === "undefined" || !state) return;
  const custom = !!state.homeLayout;
  // The default glance on a vault nobody edited: leave the markup alone.
  if (!custom && !homeLayoutApplied) return;
  const cards = homeLayoutCards();
  const want = new Set(cards.map(homeCardKey));
  // Optional cards no longer on Home go away; built-in ones are only hidden.
  tab.querySelectorAll("[data-home-dyn]").forEach((el) => { if (!want.has(el.dataset.homeKey)) el.remove(); });
  const els = [];
  for (const c of cards) {
    const key = homeCardKey(c);
    let el;
    if (HOME_BUILTIN_EL[c.id]) {
      el = document.getElementById(HOME_BUILTIN_EL[c.id]);
      if (!el) continue;
      el.classList.remove("home-off");
    } else {
      el = tab.querySelector(`[data-home-dyn][data-home-key="${CSS.escape(key)}"]`);
      if (!el) {
        el = document.createElement("section");
        el.className = `card home-card home-card-${c.id}`;
        el.dataset.homeKey = key;
        el.dataset.homeDyn = "";
      }
      homeDrawCard(el, c);
    }
    els.push(el);
  }
  const off = Object.entries(HOME_BUILTIN_EL).filter(([id]) => !want.has(id))
    .map(([, elId]) => document.getElementById(elId)).filter(Boolean);
  off.forEach((el) => el.classList.add("home-off"));
  // The first card sits where the balance does (above pending captures),
  // the rest under it, removed built-ins after them, all before the notices.
  // Elements already in place are not touched (no lost focus, no replayed
  // animation).
  const after = [...els.slice(1), ...off];
  let ref = end;
  for (let i = after.length - 1; i >= 0; i--) {
    if (after[i].nextElementSibling !== ref) tab.insertBefore(after[i], ref);
    ref = after[i];
  }
  if (els[0] && els[0].nextElementSibling !== pending) tab.insertBefore(els[0], pending);
  homeLayoutApplied = custom;
}

function homeSetCards(cards, say) {
  state.homeLayout = coerceHomeLayout({ v: HOME_LAYOUT_V, cards });
  homeLayoutApplied = true;
  save();
  renderHomeLayout();
  renderHomeEditSheet();
  if (say) homeEditSay(say);
}

/* ---------- the Edit Home sheet ---------- */

function homeEditSay(text) {
  const live = document.getElementById("home-edit-live");
  if (live) { live.textContent = ""; setTimeout(() => { live.textContent = text; }, 30); }
}

function homeCanDrag() {
  try { return window.matchMedia("(prefers-reduced-motion: no-preference)").matches; } catch { return false; }
}

function homeRowName(c) {
  if (c.id !== "goal") return homeCardLabel(c.id);
  const g = homeGoalFor(c);
  return g ? `${homeCardLabel("goal")}: ${g.name}` : homeCardLabel("goal");
}

// Cards that can still be added: one of each, a goal card per goal not shown
// (or one, as an empty card, while there are no goals).
function homeAddable() {
  const cards = homeLayoutCards();
  const keys = new Set(cards.map(homeCardKey));
  const out = [];
  for (const id of HOME_CARD_IDS) {
    if (id === "goal") {
      const goals = state.savings || [];
      const shownGoals = new Set(cards.filter((c) => c.id === "goal").map((c) => (homeGoalFor(c) || {}).id));
      const next = goals.find((g) => !shownGoals.has(g.id));
      if (next) out.push({ id: "goal", opts: { goalId: next.id } });
      else if (!goals.length && !cards.some((c) => c.id === "goal")) out.push({ id: "goal" });
      continue;
    }
    if (!keys.has(id)) out.push({ id });
  }
  return out;
}

const HE_ICON = {
  up: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 19V5M6 11l6-6 6 6"/></svg>',
  down: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 5v14M6 13l6 6 6-6"/></svg>',
  remove: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 12h12"/></svg>',
  add: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>',
  grip: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="9" cy="7" r="1.5"/><circle cx="15" cy="7" r="1.5"/><circle cx="9" cy="12" r="1.5"/><circle cx="15" cy="12" r="1.5"/><circle cx="9" cy="17" r="1.5"/><circle cx="15" cy="17" r="1.5"/></svg>',
};

function renderHomeEditSheet() {
  const dlg = document.getElementById("home-edit-dialog");
  const list = document.getElementById("home-edit-list");
  const add = document.getElementById("home-edit-add");
  if (!dlg || !list || !add || !dlg.open) return;
  const cards = homeLayoutCards();
  const drag = homeCanDrag();
  const goals = state.savings || [];
  list.innerHTML = cards.map((c, i) => {
    const key = homeCardKey(c);
    const name = escapeHtml(c.id === "goal" && goals.length > 1 ? homeCardLabel("goal") : homeRowName(c));
    const goalPick = c.id === "goal" && goals.length > 1
      ? `<select class="home-edit-goal" data-home-goal="${escapeHtml(key)}" aria-label="${tr("Which goal")}">${goals.map((g) => `<option value="${escapeHtml(g.id)}"${(homeGoalFor(c) || goals[0]).id === g.id ? " selected" : ""}>${escapeHtml(g.name)}</option>`).join("")}</select>` : "";
    return `<li class="home-edit-row-item" data-home-row="${escapeHtml(key)}">
        ${drag ? `<span class="home-edit-grip" data-home-grip aria-hidden="true">${HE_ICON.grip}</span>` : ""}
        <span class="home-edit-name" translate="no">${name}${c.id === "hero" ? `<span class="home-edit-fixed">${tr("Always on Home")}</span>` : ""}</span>
        ${goalPick}
        <span class="home-edit-btns">
          <button type="button" class="ghost icon-btn" data-home-act="up" data-key="${escapeHtml(key)}" aria-label="${tr("Move {name} up", { name })}"${i === 0 ? " disabled" : ""}>${HE_ICON.up}</button>
          <button type="button" class="ghost icon-btn" data-home-act="down" data-key="${escapeHtml(key)}" aria-label="${tr("Move {name} down", { name })}"${i === cards.length - 1 ? " disabled" : ""}>${HE_ICON.down}</button>
          ${c.id === "hero" ? "" : `<button type="button" class="ghost icon-btn home-edit-remove" data-home-act="remove" data-key="${escapeHtml(key)}" aria-label="${tr("Remove {name}", { name })}">${HE_ICON.remove}</button>`}
        </span>
      </li>`;
  }).join("");
  const addable = homeAddable();
  add.innerHTML = addable.map((c) => {
    const name = escapeHtml(homeRowName(c));
    return `<li><button type="button" class="ghost home-edit-addbtn" data-home-add="${c.id}" data-goal="${escapeHtml((c.opts && c.opts.goalId) || "")}" aria-label="${tr("Add {name}", { name })}">${HE_ICON.add}<span translate="no">${name}</span></button></li>`;
  }).join("");
  const none = document.getElementById("home-edit-add-none");
  if (none) none.hidden = addable.length > 0;
  const reset = document.getElementById("home-edit-reset");
  if (reset) reset.hidden = !state.homeLayout;
}

function openHomeEdit(focusKey) {
  const dlg = document.getElementById("home-edit-dialog");
  if (!dlg || typeof dlg.showModal !== "function") return;
  if (!dlg.open) dlg.showModal();
  renderHomeEditSheet();
  const row = focusKey && document.querySelector(`#home-edit-list [data-home-row="${CSS.escape(focusKey)}"] button:not([disabled])`);
  (row || document.getElementById("home-edit-done"))?.focus();
}

function homeEditAct(act, key) {
  const cards = homeLayoutCards().map((c) => ({ ...c }));
  const i = cards.findIndex((c) => homeCardKey(c) === key);
  if (i < 0) return;
  const name = homeRowName(cards[i]);
  let say = "";
  let focusAct = act;
  if (act === "up" && i > 0) { [cards[i - 1], cards[i]] = [cards[i], cards[i - 1]]; say = tr("{name} moved up", { name }); if (i - 1 === 0) focusAct = "down"; }
  else if (act === "down" && i < cards.length - 1) { [cards[i + 1], cards[i]] = [cards[i], cards[i + 1]]; say = tr("{name} moved down", { name }); if (i + 1 === cards.length - 1) focusAct = "up"; }
  else if (act === "remove" && cards[i].id !== "hero") { cards.splice(i, 1); say = tr("{name} removed", { name }); }
  else return;
  homeSetCards(cards, say);
  // Keep the keyboard where it was: the same button on the moved row, or the
  // next row after a removal.
  const list = document.getElementById("home-edit-list");
  if (!list) return;
  let target = null;
  if (act === "remove") {
    const rows = list.querySelectorAll("[data-home-row]");
    const r = rows[Math.min(i, rows.length - 1)];
    target = r && r.querySelector("button:not([disabled])");
  } else {
    target = list.querySelector(`[data-home-row="${CSS.escape(key)}"] [data-home-act="${focusAct}"]`);
  }
  (target || document.getElementById("home-edit-done"))?.focus();
}

function homeEditAdd(id, goalId) {
  const cards = homeLayoutCards().map((c) => ({ ...c }));
  const c = id === "goal" && goalId ? { id, opts: { goalId } } : { id };
  cards.push(c);
  homeSetCards(cards, tr("{name} added", { name: homeRowName(c) }));
  const first = document.querySelector("#home-edit-add button") || document.getElementById("home-edit-done");
  first?.focus();
}

function homeEditReset() {
  state.homeLayout = null;
  homeLayoutApplied = true; // put the markup back once
  save();
  renderAll();
  renderHomeEditSheet();
  homeEditSay(tr("Home is back to the default."));
  document.getElementById("home-edit-done")?.focus();
}

/* Drag the grip (motion allowed only): the row follows the finger between
   its neighbours; the order is saved when the finger lifts. */
let homeDrag = null;
function homeDragStart(e, grip) {
  const row = grip.closest("[data-home-row]");
  const list = document.getElementById("home-edit-list");
  if (!row || !list) return;
  e.preventDefault();
  try { grip.setPointerCapture(e.pointerId); } catch {}
  homeDrag = { id: e.pointerId, row, list, grip };
  row.classList.add("is-dragging");
}
function homeDragMove(e) {
  const d = homeDrag;
  if (!d || e.pointerId !== d.id) return;
  const rows = [...d.list.querySelectorAll("[data-home-row]")];
  for (const r of rows) {
    if (r === d.row) continue;
    const box = r.getBoundingClientRect();
    const mid = box.top + box.height / 2;
    const idx = rows.indexOf(r), mine = rows.indexOf(d.row);
    if (idx < mine && e.clientY < mid) { d.list.insertBefore(d.row, r); break; }
    if (idx > mine && e.clientY > mid) { d.list.insertBefore(d.row, r.nextSibling); break; }
  }
}
function homeDragEnd(e) {
  const d = homeDrag;
  if (!d || e.pointerId !== d.id) return;
  homeDrag = null;
  d.row.classList.remove("is-dragging");
  const order = [...d.list.querySelectorAll("[data-home-row]")].map((r) => r.dataset.homeRow);
  const byKey = new Map(homeLayoutCards().map((c) => [homeCardKey(c), c]));
  const cards = order.map((k) => byKey.get(k)).filter(Boolean);
  const before = homeLayoutCards().map(homeCardKey).join("|");
  if (cards.length && order.join("|") !== before) homeSetCards(cards, tr("{name} moved", { name: homeRowName(byKey.get(d.row.dataset.homeRow)) }));
}

(function initHomeCards() {
  const dlg = document.getElementById("home-edit-dialog");
  document.getElementById("btn-edit-home")?.addEventListener("click", () => openHomeEdit());
  document.getElementById("home-edit-reset")?.addEventListener("click", homeEditReset);
  if (dlg) {
    dlg.addEventListener("click", (e) => {
      const t = e.target instanceof Element ? e.target : null;
      if (!t) return;
      if (t === dlg) { dlg.close(); return; }
      const act = t.closest("[data-home-act]");
      if (act && !act.disabled) { homeEditAct(act.dataset.homeAct, act.dataset.key); return; }
      const addBtn = t.closest("[data-home-add]");
      if (addBtn) homeEditAdd(addBtn.dataset.homeAdd, addBtn.dataset.goal);
    });
    dlg.addEventListener("change", (e) => {
      const sel = e.target instanceof HTMLSelectElement ? e.target : null;
      if (!sel || !sel.dataset.homeGoal) return;
      const cards = homeLayoutCards().map((c) => ({ ...c }));
      const c = cards.find((x) => homeCardKey(x) === sel.dataset.homeGoal);
      if (!c) return;
      // Picking a goal that already has a card swaps the two.
      const other = cards.find((x) => x !== c && x.id === "goal" && (homeGoalFor(x) || {}).id === sel.value);
      if (other) other.opts = { ...(c.opts || {}) };
      c.opts = { goalId: sel.value };
      homeSetCards(cards);
      document.querySelector(`#home-edit-list [data-home-goal="${CSS.escape(homeCardKey(c))}"]`)?.focus();
    });
    dlg.addEventListener("pointerdown", (e) => {
      const grip = e.target instanceof Element ? e.target.closest("[data-home-grip]") : null;
      if (grip && homeCanDrag()) homeDragStart(e, grip);
    });
    dlg.addEventListener("pointermove", homeDragMove);
    dlg.addEventListener("pointerup", homeDragEnd);
    dlg.addEventListener("pointercancel", homeDragEnd);
  }

  // A tap on an optional card (not on its button) opens its tab or sheet.
  const tab = document.getElementById("tab-dashboard");
  tab?.addEventListener("click", (e) => {
    const t = e.target instanceof Element ? e.target : null;
    if (!t) return;
    const open = t.closest("[data-home-open]");
    if (open && open.dataset.homeOpen === "streak" && typeof openStreakDialog === "function") { openStreakDialog(); return; }
    if (t.closest("button, a, select, input, summary")) return;
    const card = t.closest("[data-home-dyn]");
    const link = card && card.querySelector(".today-links button");
    if (link) link.click();
  });

  // Long press on a dashboard card opens Edit Home on that card. Never on
  // Kira's paper (holding Kira is Talk), never while a sheet is open, and a
  // finger that moves (a scroll) cancels it. The release click is swallowed
  // so a button under the finger doesn't fire as the sheet opens.
  let press = null;
  let swallowUntil = 0;
  const clear = () => { if (press) clearTimeout(press.timer); press = null; };
  document.addEventListener("pointerdown", (e) => {
    if (e.button) return;
    const t = e.target instanceof Element ? e.target : null;
    if (!t || !t.closest("#tab-dashboard")) return;
    if (t.closest("svg.kira, .kira-body") || document.querySelector("dialog[open]")) return;
    const card = t.closest("#tab-dashboard > [data-home-key]");
    if (!card || card.classList.contains("home-off")) return;
    clear();
    const p = { id: e.pointerId, x: e.clientX, y: e.clientY, timer: 0, fired: false };
    p.timer = setTimeout(() => {
      if (press !== p) return;
      p.fired = true;
      openHomeEdit(card.dataset.homeKey);
    }, HOME_LONG_PRESS_MS);
    press = p;
  }, { capture: true, passive: true });
  document.addEventListener("pointermove", (e) => {
    if (press && !press.fired && e.pointerId === press.id && Math.hypot(e.clientX - press.x, e.clientY - press.y) > HOME_LONG_PRESS_SLOP) clear();
  }, { capture: true, passive: true });
  const release = (e) => {
    if (!press || e.pointerId !== press.id) return;
    if (press.fired) swallowUntil = Date.now() + 400;
    clear();
  };
  document.addEventListener("pointerup", release, { capture: true, passive: true });
  document.addEventListener("pointercancel", release, { capture: true, passive: true });
  window.addEventListener("scroll", () => { if (press && !press.fired) clear(); }, { passive: true, capture: true });
  document.addEventListener("click", (e) => {
    if (Date.now() > swallowUntil) return;
    swallowUntil = 0;
    e.preventDefault();
    e.stopPropagation();
  }, { capture: true });
  document.addEventListener("contextmenu", (e) => {
    const t = e.target instanceof Element ? e.target : null;
    if ((press || Date.now() < swallowUntil) && t && t.closest("#tab-dashboard > [data-home-key]")) e.preventDefault();
  }, { capture: true });
})();
