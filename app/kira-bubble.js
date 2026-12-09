/* Duitful 2.0 (stage A): the middle Jelly Bubble, its 4-bubble radial,
   hold-to-pop bubbling audio/haptics, Money out 3-tab modal, Income modal,
   Unified Kira/Docs hub sheet, Settings toggles, and the ☰ menu.

   - The Jelly Bubble sits in the middle of the bottom bar (first item of the
     side rail / sidebar on wider screens, FoldLab.navFor). Its face is Kira
     when kiraTier() is not "free" (AI+, lifetime Pro, Pro trial), else a big +
     in a dark Jelly capsule. Kira is proud and idle, wears the season's outfit
     (kiraSvg), listens while the Voice sheet's mic is open and counts on the
     sempoa only while on-device AI is working (syncAiThinkingUi in script.js
     calls kiraBubbleSync).
   - A tap plays a soft bloop + light haptic + squish and fans out the 4 Jelly
     bubbles (#radial-dialog): Scan, Money out, Income, Kira (Paid/Pro/Trial) /
     Docs (Free).
   - A hold (BUBBLE_HOLD_MS = 480ms, both Free and Paid) plays initial bloop →
     rising liquid bubbling blips synced with escalating vibration/haptics
     (cancelling immediately on early release / move / cancel) → POP! + 14
     droplets and opens #voice-dialog already listening, in slide mode while
     the finger stays down (voice.js: slide to Save or Cancel, let go to check).
   - Money out (#add-dialog, openAddEntry) is a 3-tab modal (Spend / Split /
     Pay debt) reusing #form-daily with every id kept.
   - Income (#income-dialog, openIncomeModal) shares state.income save logic
     with #form-income.
   - Kira / Docs hub (#kira-hub-dialog, openKiraHub) shows a compact Kira meter
     (when server quota is known) or "Get Kira" card (Free), accessible voice
     entry (#btn-voice), and the 4 doc import flows below.
   - ☰ (#btn-menu) opens #menu-dialog: Search, Kira & Docs, Settings, All
     entries, Reports, Tax, Wallets, Help & tour, What's new. */

const BUBBLE_HOLD_MS = 480;
const BUBBLE_HOLD_SLOP = 12;
const MENU_HINT_KEY = "duitful.menuHint";
const HOLD_TALK_DONE_KEY = "duitful.holdTalkDone";
const VOICE_NUDGE_KEY = "duitful.voiceNudgeShown";
const WELCOME2_KEY = "duitful.welcome2";
// The 2.0 shell (glance Home, the bubble, ☰) arrived in this version.
const WELCOME2_SHELL_VERSION = "1.84.0";
const SOUND_OFF_KEY = "duitful.soundOff";
const HAPTICS_OFF_KEY = "duitful.hapticsOff";
const BUBBLE_PLUS = '<svg class="bubble-plus" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 5v14M5 12h14" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/></svg>';

/* ---------- Sound & Haptics preferences (device-only, ON by default) ---------- */

function kiraSoundEnabled() {
  try { return localStorage.getItem(SOUND_OFF_KEY) !== "1"; } catch { return true; }
}

function kiraHapticsEnabled() {
  try { return localStorage.getItem(HAPTICS_OFF_KEY) !== "1"; } catch { return true; }
}

function setKiraSoundEnabled(on) {
  try {
    if (on) localStorage.removeItem(SOUND_OFF_KEY);
    else localStorage.setItem(SOUND_OFF_KEY, "1");
  } catch {}
  const el = bubbleEl("pref-bubble-sound");
  if (el && el.checked !== !!on) el.checked = !!on;
}

function setKiraHapticsEnabled(on) {
  try {
    if (on) localStorage.removeItem(HAPTICS_OFF_KEY);
    else localStorage.setItem(HAPTICS_OFF_KEY, "1");
  } catch {}
  const el = bubbleEl("pref-haptics");
  if (el && el.checked !== !!on) el.checked = !!on;
}

function initBubblePrefs() {
  const soundEl = bubbleEl("pref-bubble-sound");
  if (soundEl) {
    soundEl.checked = kiraSoundEnabled();
    soundEl.addEventListener("change", () => {
      setKiraSoundEnabled(soundEl.checked);
      if (soundEl.checked) playBloop();
    });
  }
  const hapticsEl = bubbleEl("pref-haptics");
  if (hapticsEl) {
    hapticsEl.checked = kiraHapticsEnabled();
    hapticsEl.addEventListener("change", () => {
      setKiraHapticsEnabled(hapticsEl.checked);
      if (hapticsEl.checked) kiraHaptic(12, "LIGHT");
    });
  }
}

/* ---------- Web Audio & Haptics primitives ---------- */

let bubbleAudioCtx = null;
let bubblingTimer = 0;

function ensureBubbleAudio() {
  if (!kiraSoundEnabled()) return null;
  try {
    if (!bubbleAudioCtx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC) bubbleAudioCtx = new AC();
    }
    if (bubbleAudioCtx && bubbleAudioCtx.state === "suspended") {
      bubbleAudioCtx.resume().catch(() => {});
    }
    return bubbleAudioCtx;
  } catch { return null; }
}

function playBloop() {
  const ctx = ensureBubbleAudio();
  if (!ctx) return;
  try {
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = "sine";
    osc.frequency.setValueAtTime(260, now);
    osc.frequency.exponentialRampToValueAtTime(540, now + 0.11);
    gain.gain.setValueAtTime(0.001, now);
    gain.gain.linearRampToValueAtTime(0.18, now + 0.02);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.14);
    osc.connect(gain).connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.15);
  } catch {}
}

function playBubbleBlip(step) {
  const ctx = ensureBubbleAudio();
  if (!ctx) return;
  try {
    const now = ctx.currentTime;
    const base = 240 + step * 55 + (Math.random() * 65 - 25);
    const peak = base * (1.75 + Math.random() * 0.35);
    const dur = 0.055 + Math.random() * 0.025;
    const osc = ctx.createOscillator();
    const filter = ctx.createBiquadFilter();
    const gain = ctx.createGain();
    osc.type = "sine";
    osc.frequency.setValueAtTime(base, now);
    osc.frequency.exponentialRampToValueAtTime(peak, now + dur);
    filter.type = "bandpass";
    filter.frequency.setValueAtTime(peak * 0.9, now);
    filter.Q.value = 3.2;
    gain.gain.setValueAtTime(0.001, now);
    gain.gain.linearRampToValueAtTime(0.14 + Math.min(step * 0.018, 0.09), now + 0.012);
    gain.gain.exponentialRampToValueAtTime(0.001, now + dur);
    osc.connect(filter).connect(gain).connect(ctx.destination);
    osc.start(now);
    osc.stop(now + dur + 0.01);
  } catch {}
}

function playPop() {
  const ctx = ensureBubbleAudio();
  if (!ctx) return;
  try {
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const g1 = ctx.createGain();
    osc.type = "triangle";
    osc.frequency.setValueAtTime(320, now);
    osc.frequency.exponentialRampToValueAtTime(980, now + 0.045);
    osc.frequency.exponentialRampToValueAtTime(180, now + 0.095);
    g1.gain.setValueAtTime(0.001, now);
    g1.gain.linearRampToValueAtTime(0.28, now + 0.01);
    g1.gain.exponentialRampToValueAtTime(0.001, now + 0.1);
    osc.connect(g1).connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.11);

    const buf = ctx.createBuffer(1, Math.floor(ctx.sampleRate * 0.04), ctx.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = (Math.random() * 2 - 1) * Math.exp(-i / (data.length * 0.25));
    const noise = ctx.createBufferSource();
    noise.buffer = buf;
    const filter = ctx.createBiquadFilter();
    filter.type = "bandpass";
    filter.frequency.value = 1400;
    const g2 = ctx.createGain();
    g2.gain.setValueAtTime(0.22, now);
    g2.gain.exponentialRampToValueAtTime(0.001, now + 0.04);
    noise.connect(filter).connect(g2).connect(ctx.destination);
    noise.start(now);
  } catch {}
}

function kiraHaptic(pattern, style, intensity) {
  if (!kiraHapticsEnabled()) return;
  try {
    if (pattern === 0) {
      if (navigator.vibrate) navigator.vibrate(0);
      return;
    }
    const s = style || "LIGHT";
    const kit = typeof duitfulKit === "function" ? duitfulKit("haptic") : null;
    if (kit) {
      const payload = typeof intensity === "number" ? { style: s, intensity } : { style: s };
      kit.haptic(payload).catch(() => {});
      return;
    }
    const capHaptics = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.Haptics;
    if (capHaptics && typeof capHaptics.impact === "function") {
      capHaptics.impact({ style: s }).catch(() => {});
      return;
    }
    if (navigator.vibrate) navigator.vibrate(pattern);
  } catch {}
}

function startBubbling() {
  stopBubbling();
  let step = 0;
  const tick = () => {
    playBubbleBlip(step);
    const style = step < 2 ? "SOFT" : step < 4 ? "LIGHT" : step < 6 ? "MEDIUM" : "RIGID";
    const intensity = Math.min(0.45 + step * 0.09, 1.0);
    kiraHaptic(Math.min(10 + step * 4, 30), style, intensity);
    step++;
    const nextDelay = Math.max(48, 82 - step * 6) + Math.floor(Math.random() * 14);
    bubblingTimer = setTimeout(tick, nextDelay);
  };
  bubblingTimer = setTimeout(tick, 65);
}

function stopBubbling() {
  if (bubblingTimer) {
    clearTimeout(bubblingTimer);
    bubblingTimer = 0;
  }
}

function kiraPlaySaveFeedback() {
  window.kiraSaveFeedbackAt = Date.now();
  playBloop();
  kiraHaptic([12, 40, 18], "SUCCESS", 0.9);
}

function bubbleReducedMotion() {
  try { return !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches); } catch { return false; }
}

function squishBubble(btn) {
  if (!btn || bubbleReducedMotion()) return;
  btn.classList.remove("is-squish");
  void btn.offsetWidth;
  btn.classList.add("is-squish");
  setTimeout(() => btn.classList.remove("is-squish"), 560);
}

function spawnPopDroplets(btn, originRect, host) {
  if ((!btn && !originRect) || bubbleReducedMotion()) return;
  const r = originRect || btn.getBoundingClientRect();
  if (!r || (!r.width && !r.height)) return;
  const target = host || document.body;
  const cx = Math.round(r.left + r.width / 2);
  const cy = Math.round(r.top + r.height / 2);
  const ring = document.createElement("span");
  ring.className = "pop-ring";
  ring.style.left = `${cx}px`;
  ring.style.top = `${cy}px`;
  target.appendChild(ring);
  setTimeout(() => ring.remove(), 340);
  for (let i = 0; i < 14; i++) {
    const dot = document.createElement("span");
    dot.className = "pop-particle";
    const ang = (Math.PI * 2 * i) / 14 + (Math.random() * 0.3 - 0.15);
    const dist = 42 + Math.random() * 58;
    dot.style.left = `${cx}px`;
    dot.style.top = `${cy}px`;
    dot.style.setProperty("--dx", `${Math.round(Math.cos(ang) * dist)}px`);
    dot.style.setProperty("--dy", `${Math.round(Math.sin(ang) * dist - 18)}px`);
    target.appendChild(dot);
    setTimeout(() => dot.remove(), 620);
  }
}

/* ---------- Tier, quota & bubble face ---------- */

/* Which Kira this person has. The server's quota (op=status) comes from the
   AI+ work; until then the tier is worked out here from what the vault
   already knows. AI+ beats Pro, Pro beats the trial. */
function kiraTier() {
  if (typeof state === "undefined" || !state) return "free";
  if (typeof aiSubIsActive === "function" && aiSubIsActive(state.aiSub)) return "aiplus";
  if (state.pro) return "pro_taste";
  if (typeof isTrialActive === "function" && isTrialActive()) return "trial";
  return "free";
}

/* What's left this month, only when the vault holds a real figure from the
   server (op=status / AI+ status). Unknown or stale means no meter at all,
   never a guess. Supports both the current state.aiSub fields and the
   kira-tiers.md { tier, text: { used, limit }, scan: { used, limit }, resetsAt } shape. */
function kiraQuota() {
  const tier = kiraTier();
  if (tier === "free") return null;
  const s = state.aiSub;
  if (!s || typeof s !== "object") return null;
  // For pro_taste / trial, accept server quota only if the server explicitly tagged this tier.
  if (tier !== "aiplus" && s.tier !== tier) return null;
  const limit = Number(s.text && typeof s.text.limit === "number" ? s.text.limit : s.textLimit) || 0;
  if (!limit) return null;
  const now = new Date();
  const curPeriodUtc = `${now.getUTCFullYear()}-${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
  const myNow = new Date(now.getTime() + 8 * 60 * 60 * 1000);
  const curPeriodMy = `${myNow.getUTCFullYear()}-${String(myNow.getUTCMonth() + 1).padStart(2, "0")}`;
  if (s.periodKey && s.periodKey !== curPeriodUtc && s.periodKey !== curPeriodMy) return null;
  if (!s.periodKey && !s.resetsAt && !s.expiresAt) return null;
  const used = Math.max(0, Number(s.text && typeof s.text.used === "number" ? s.text.used : s.textUsed) || 0);
  const scansLimit = Number(s.scan && typeof s.scan.limit === "number" ? s.scan.limit : s.scansLimit) || 0;
  const scansUsed = Math.max(0, Number(s.scan && typeof s.scan.used === "number" ? s.scan.used : s.scansUsed) || 0);
  const out = { left: Math.max(0, limit - used), limit };
  if (scansLimit > 0) {
    out.scansLeft = Math.max(0, scansLimit - scansUsed);
    out.scansLimit = scansLimit;
  }
  if (s.resetsAt || s.expiresAt) out.resetsAt = s.resetsAt || s.expiresAt;
  return out;
}

function bubbleEl(id) { return document.getElementById(id); }

function aiThinkingNow() {
  // On-device AI only: cloud AI+ tokens carry cloud:true and never show the sempoa.
  try {
    const localToken = typeof aiThinkTokens !== "undefined"
      && [...aiThinkTokens.values()].some((t) => !t || !t.cloud);
    return localToken || (typeof aiBatch !== "undefined" && !!aiBatch);
  } catch { return false; }
}

function kiraBubbleMood() {
  if (kiraTier() === "free") return "";
  const voice = bubbleEl("voice-dialog");
  if (voice && voice.open && voice.classList.contains("is-listening")) return "listening";
  if (aiThinkingNow()) return "ai";
  return "proud";
}

/* Redraws the face only when it changes, so the idle loop keeps running. */
function kiraBubbleSync() {
  const btn = bubbleEl("kira-bubble");
  const face = bubbleEl("kira-bubble-face");
  if (!btn || !face) return;
  const mood = kiraBubbleMood();
  if (face.dataset.mood !== mood) {
    face.dataset.mood = mood;
    if (!mood) face.innerHTML = BUBBLE_PLUS;
    // The sempoa means on-device AI and nothing else: only while
    // withAiThinking has a call in flight (aiThinkingNow).
    else if (mood === "ai") face.innerHTML = kiraSvg("counting", { ai: true, idle: true });
    else face.innerHTML = kiraSvg(mood, { idle: true });
  }
  const kira = !!mood;
  btn.classList.toggle("is-kira", kira);
  document.body.classList.toggle("bubble-kira", kira);
  const label = kira ? tr("Kira: add or ask") : tr("Add");
  if (btn.getAttribute("aria-label") !== label) btn.setAttribute("aria-label", label);

  // Sync the 4th radial bubble: Kira (sparkle) on Paid/Pro/Trial, Docs (page) on Free.
  const hubLabel = bubbleEl("radial-kira-label");
  if (hubLabel) {
    const nextText = kira ? tr("Kira") : tr("Docs");
    if (hubLabel.textContent !== nextText) hubLabel.textContent = nextText;
  }
  const kiraIcon = bubbleEl("radial-kira-icon");
  const docsIcon = bubbleEl("radial-docs-icon");
  if (kiraIcon) kiraIcon.hidden = !kira;
  if (docsIcon) docsIcon.hidden = kira;
}

/* ---------- Money out 3-tab modal (#add-dialog) ---------- */

function addEntryFresh() {
  if (typeof state === "undefined" || !state) return false;
  return !((state.income?.length || 0) + (state.expenses?.length || 0) + (state.dailyExpenses?.length || 0)
    + (state.debts?.length || 0) + (state.savings?.length || 0));
}

// kind: "expense" | "debt" | "saving" (or nothing: keep the current one).
function openAddEntry(kind, opts) {
  const o = opts || {};
  const dlg = bubbleEl("add-dialog");
  if (!dlg) return;
  radialClose();
  const menu = bubbleEl("menu-dialog");
  if (menu && menu.open) menu.close();
  if (kind) { try { setDailyType(kind); } catch {} }
  const title = bubbleEl("add-dialog-title");
  if (title) {
    title.textContent = addEntryFresh()
      ? tr("Log your first spend")
      : tr("Money out");
  }
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  if (o.focus !== false) {
    const amount = document.querySelector("#form-daily input[name='amount']");
    setTimeout(() => { try { amount && amount.focus({ preventScroll: true }); } catch {} }, 30);
  }
}

function closeAddEntry() {
  const dlg = bubbleEl("add-dialog");
  if (dlg && dlg.open) dlg.close();
}

function openSplitFromOutflow() {
  const form = bubbleEl("form-daily");
  const total = form ? Number(form.querySelector('input[name="amount"]')?.value) || 0 : 0;
  const note = form ? (form.querySelector('input[name="note"]')?.value || "").trim() : "";
  const category = form ? (form.querySelector('input[name="category"]')?.value || "").trim() : "";
  const date = form ? (form.querySelector('input[name="date"]')?.value || "") : "";
  closeAddEntry();
  if (typeof splitOpenCompose === "function") {
    splitOpenCompose({
      mode: "split",
      title: note || category,
      total,
      date,
      category,
      fromForm: true,
    });
  } else {
    bubbleEl("btn-split-quick")?.click();
  }
}

/* ---------- Income modal (#income-dialog) ---------- */

function openIncomeModal(opts) {
  const o = opts || {};
  const dlg = bubbleEl("income-dialog");
  if (!dlg) return;
  radialClose();
  const menu = bubbleEl("menu-dialog");
  if (menu && menu.open) menu.close();
  const form = bubbleEl("form-income-quick");
  if (form) {
    const monthEl = form.querySelector('input[name="month"]');
    if (monthEl && !monthEl.value) {
      const m = (typeof selectedMonth !== "undefined" && selectedMonth)
        ? selectedMonth
        : (typeof currentMonthISO === "function" ? currentMonthISO() : "");
      if (m) monthEl.value = m;
    }
  }
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  if (o.focus !== false) {
    const amount = document.querySelector("#form-income-quick input[name='amount']");
    setTimeout(() => { try { amount && amount.focus({ preventScroll: true }); } catch {} }, 30);
  }
}

function closeIncomeModal() {
  const dlg = bubbleEl("income-dialog");
  if (dlg && dlg.open) dlg.close();
}

function initIncomeModal() {
  const dlg = bubbleEl("income-dialog");
  if (!dlg) return;
  bubbleEl("income-dialog-close")?.addEventListener("click", closeIncomeModal);
  dlg.addEventListener("click", (e) => { if (e.target === dlg) closeIncomeModal(); });
  const moreBtn = bubbleEl("income-more-toggle");
  const moreWrap = bubbleEl("income-more");
  if (moreBtn && moreWrap) {
    moreBtn.addEventListener("click", () => {
      const next = moreWrap.hidden;
      moreWrap.hidden = !next;
      moreBtn.setAttribute("aria-expanded", next ? "true" : "false");
    });
  }
}

/* ---------- Unified Kira / Docs hub sheet (#kira-hub-dialog) ---------- */

function syncKiraHub() {
  const tier = kiraTier();
  const isPaid = tier !== "free";
  const aiOn = typeof aiCloudAllowed === "function" && aiCloudAllowed();

  const title = bubbleEl("kira-hub-title");
  if (title) title.textContent = isPaid ? tr("Kira") : tr("Import Docs");

  const badge = bubbleEl("kira-hub-badge");
  if (badge) {
    badge.classList.toggle("is-local", !isPaid);
    if (tier === "aiplus") badge.textContent = tr("AI+ Active");
    else if (tier === "pro_taste") badge.textContent = tr("Pro");
    else if (tier === "trial") badge.textContent = tr("Trial");
    else badge.textContent = tr("On-device");
  }

  const meter = bubbleEl("kira-hub-meter");
  const meterText = bubbleEl("kira-hub-meter-text");
  const meterBar = bubbleEl("kira-hub-meter-bar");
  const meterSub = bubbleEl("kira-hub-meter-sub");
  const q = isPaid ? kiraQuota() : null;
  const webTrialNote = tier === "trial" && !q && !(typeof isNative === "function" && isNative());
  if (meter) {
    meter.hidden = !q && !webTrialNote;
    const track = meter.querySelector(".kira-hub-meter-track");
    if (track) track.hidden = !q;
    if (q && meterText) {
      meterText.textContent = tr("Kira this month: {n} of {m} left", { n: q.left, m: q.limit });
      meterText.hidden = false;
    } else if (webTrialNote && meterText) {
      meterText.textContent = tr("Web trials use on-device AI only — install the phone app for cloud Kira.");
      meterText.hidden = false;
    }
    if (q && meterBar) {
      const pct = Math.max(0, Math.min(100, Math.round((q.left / Math.max(1, q.limit)) * 100)));
      meterBar.style.width = `${pct}%`;
    }
    if (meterSub) {
      const parts = [];
      if (q && q.scansLimit > 0) {
        parts.push(tr("{n} of {m} scans left", { n: q.scansLeft, m: q.scansLimit }));
      }
      if (q && q.resetsAt) {
        const dt = new Date(q.resetsAt);
        const dateStr = Number.isNaN(dt.getTime()) ? String(q.resetsAt) : dt.toLocaleDateString(typeof dateLocale === "function" ? dateLocale() : undefined, { day: "numeric", month: "short" });
        parts.push(tr("Resets {date}", { date: dateStr }));
      }
      if (parts.length) {
        meterSub.textContent = parts.join(" · ");
        meterSub.hidden = false;
      } else {
        meterSub.hidden = true;
      }
    }
  }

  const upsell = bubbleEl("kira-hub-upsell");
  const priceEl = bubbleEl("kira-hub-price");
  if (upsell) {
    upsell.hidden = isPaid;
    if (!isPaid && priceEl) {
      const aiPrice = typeof aiPriceLabel === "function" ? aiPriceLabel("monthly") : "";
      const proPrice = typeof proPriceLabel === "function" ? proPriceLabel() : "";
      if (proPrice && aiPrice) {
        priceEl.textContent = tr("Pro {pro} (monthly taste) · AI+ from {ai}", { pro: proPrice, ai: aiPrice });
      } else {
        priceEl.textContent = aiPrice ? tr("From {price}", { price: aiPrice }) : "";
      }
    }
  }

  const pills = document.querySelectorAll("#kira-hub-dialog [data-hub-pill]");
  pills.forEach((pill) => {
    const key = pill.dataset.hubPill;
    const isAi = key === "loan" || key === "transfer" || key === "bnpl" || key === "fund" ? true : key === "receipts" ? false : aiOn;
    pill.textContent = isAi ? tr("AI+") : tr("Local");
    pill.classList.toggle("is-local", !isAi);
  });
  if (typeof syncAiQualityPickers === "function") syncAiQualityPickers();
}

function openKiraHub() {
  const dlg = bubbleEl("kira-hub-dialog");
  if (!dlg) return;
  radialClose();
  const menu = bubbleEl("menu-dialog");
  if (menu && menu.open) menu.close();
  syncKiraHub();
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  // Silently refresh live server quota if stale (> 5 min) so the meter reflects truth.
  if (typeof aiFetchStatus === "function" && typeof state !== "undefined" && state) {
    const syncedAt = Number(state.aiSub && state.aiSub.syncedAt) || 0;
    if (Date.now() - syncedAt > 300000) {
      aiFetchStatus().then((st) => { if (st && dlg.open) syncKiraHub(); }).catch(() => {});
    }
  }
}

function closeKiraHub() {
  const dlg = bubbleEl("kira-hub-dialog");
  if (dlg && dlg.open) dlg.close();
}

function initKiraHub() {
  const dlg = bubbleEl("kira-hub-dialog");
  if (!dlg) return;
  bubbleEl("kira-hub-close")?.addEventListener("click", closeKiraHub);
  dlg.addEventListener("click", (e) => { if (e.target === dlg) closeKiraHub(); });
  // Close hub before #btn-voice's own handler (voice.js) opens #voice-dialog.
  dlg.addEventListener("click", (e) => {
    const voiceBtn = e.target instanceof Element ? e.target.closest("#btn-voice") : null;
    if (voiceBtn) closeKiraHub();
  }, { capture: true });

  bubbleEl("kira-hub-talk")?.addEventListener("click", () => {
    playBloop();
    kiraHaptic(10, "LIGHT");
    markHoldTalkDone();
    closeKiraHub();
    if (typeof openVoiceEntry === "function") openVoiceEntry("", { listen: true });
  });

  bubbleEl("kira-hub-info-btn")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openAiInfo === "function") openAiInfo("card");
  });

  bubbleEl("kira-hub-get-ai")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof aiPlusFlagOn === "function" && !aiPlusFlagOn()) {
      if (typeof openPaywall === "function") openPaywall();
    } else if (typeof openAiPaywall === "function") {
      openAiPaywall();
    } else if (typeof openPaywall === "function") {
      openPaywall();
    }
  });

  bubbleEl("hub-doc-statement")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openStatementImport === "function") openStatementImport();
  });

  bubbleEl("hub-doc-ea")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof taxOpenEa === "function") taxOpenEa();
  });

  bubbleEl("hub-doc-loan")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof aiCloudAllowed === "function" && aiCloudAllowed()) {
      if (typeof switchTab === "function") switchTab("debts");
      const formDebt = bubbleEl("form-debt");
      if (formDebt && formDebt.hidden) {
        document.querySelector('[data-add-toggle="form-debt"]')?.click();
      }
      setTimeout(() => { bubbleEl("debt-letter-file")?.click(); }, 40);
    } else if (typeof openAiPaywall === "function") {
      openAiPaywall();
    }
  });

  // 1.108.0: a payment screenshot, read by Kira AI+ (Free: the AI+ sheet).
  bubbleEl("hub-doc-transfer")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openTransferRead === "function") openTransferRead();
  });

  // 1.108.0 batch B: pay-later plans and fund statements (Kira AI+; Free
  // gets the AI+ sheet), and several receipts at once (on the phone).
  bubbleEl("hub-doc-bnpl")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openBnplRead === "function") openBnplRead();
  });
  bubbleEl("hub-doc-fund")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openFundRead === "function") openFundRead();
  });
  bubbleEl("hub-doc-receipts")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof openBatchReceipts === "function") openBatchReceipts();
  });

  bubbleEl("hub-doc-split")?.addEventListener("click", () => {
    closeKiraHub();
    if (typeof splitOpenCompose === "function") {
      splitOpenCompose({ mode: "split", method: "item" });
    }
  });
}

/* ---------- 4-Bubble Jelly Radial ---------- */

function radialItems() {
  return [...document.querySelectorAll("#radial .radial-item")].filter((b) => !b.hidden);
}

function radialSide() {
  const nav = document.querySelector(".tabs");
  return !!nav && getComputedStyle(nav).flexDirection === "column";
}

/* n points spread evenly by length along the upper half of an ellipse
   (from 166° round to 14°): the 4 Jelly bubbles sit evenly along the arc. */
function radialArc(n, rx, ry) {
  const a0 = 166 * Math.PI / 180, a1 = 14 * Math.PI / 180, steps = 280;
  const pts = [];
  let len = 0, prev = null;
  for (let k = 0; k <= steps; k++) {
    const a = a0 + (a1 - a0) * (k / steps);
    const p = { x: rx * Math.cos(a), y: ry * Math.sin(a) };
    if (prev) len += Math.hypot(p.x - prev.x, p.y - prev.y);
    pts.push({ ...p, at: len });
    prev = p;
  }
  const out = [];
  for (let i = 0; i < n; i++) {
    const want = n > 1 ? (len * i) / (n - 1) : len / 2;
    out.push(pts.find((p) => p.at >= want - 0.01) || pts[pts.length - 1]);
  }
  return out;
}

/* Lays the fan out from where the bubble is right now. Phones: an arc over
   the bubble, left to right. Rail and sidebar: a curved column opening
   sideways and down (two columns when the screen is short). */
function radialLayout() {
  const btn = bubbleEl("kira-bubble");
  const items = radialItems();
  if (!btn || !items.length) return;
  const r = btn.getBoundingClientRect();
  const cx = r.left + r.width / 2;
  const cy = r.top + r.height / 2;
  const vw = window.innerWidth || document.documentElement.clientWidth;
  const vh = window.innerHeight || document.documentElement.clientHeight;
  const side = radialSide();
  const dlg = bubbleEl("radial-dialog");
  if (dlg) dlg.classList.toggle("is-side", side);
  const n = items.length;
  const arc = side ? null : radialArc(n,
    Math.max(114, Math.min(138, cx - 42, vw - cx - 42)),
    Math.max(126, Math.min(156, cy - 84)));
  items.forEach((el, i) => {
    let x, y;
    if (!side) {
      const pt = arc[i];
      x = cx + pt.x;
      y = cy - pt.y;
    } else {
      const step = 64;
      const top = cy + r.height / 2 + 44;
      const perCol = Math.max(3, Math.min(n, Math.floor((vh - top - 24) / step) + 1));
      const col = Math.floor(i / perCol);
      const row = i % perCol;
      const inCol = Math.min(perCol, n - col * perCol);
      const bulge = inCol > 1 ? Math.sin(Math.PI * row / (inCol - 1)) * 26 : 0;
      x = cx + 34 + col * 200 + bulge;
      y = top + row * step;
    }
    // Keep the whole item (dot and label) on screen.
    if (!side && el.offsetWidth) x = Math.min(vw - el.offsetWidth / 2 - 6, Math.max(el.offsetWidth / 2 + 6, x));
    el.style.setProperty("--x", `${Math.round(x)}px`);
    el.style.setProperty("--y", `${Math.round(y)}px`);
    el.style.setProperty("--dx", `${Math.round(cx - x)}px`);
    el.style.setProperty("--dy", `${Math.round(cy - y)}px`);
    el.style.setProperty("--i", String(side ? i : Math.abs(i - (n - 1) / 2)));
    // The way it travels, so the dot stretches along it (radial-bud).
    el.style.setProperty("--ang", `${Math.round(Math.atan2(y - cy, x - cx) * 180 / Math.PI)}deg`);
  });
  const close = bubbleEl("radial-close");
  if (close) {
    close.style.setProperty("--x", `${Math.round(cx)}px`);
    close.style.setProperty("--y", `${Math.round(cy)}px`);
    close.style.setProperty("--s", `${Math.round(r.width)}px`);
  }
  const meter = bubbleEl("radial-meter");
  if (meter && !meter.hidden) {
    const topY = arc ? Math.min(...arc.map((p) => cy - p.y)) : r.top;
    meter.style.setProperty("--x", `${Math.round(side ? cx + 44 : cx)}px`);
    meter.style.setProperty("--y", `${Math.round(side ? Math.max(12, r.top) : Math.max(12, topY - 80))}px`);
  }
}

function radialSyncMeter() {
  const meter = bubbleEl("radial-meter");
  if (!meter) return;
  const q = kiraQuota();
  meter.hidden = !q;
  if (q) meter.textContent = tr("Kira this month: {n} of {m} left", { n: q.left, m: q.limit });
}

function radialFocus(i) {
  const items = radialItems();
  if (!items.length) return;
  const k = (i + items.length) % items.length;
  items.forEach((b, j) => b.setAttribute("tabindex", j === k ? "0" : "-1"));
  try { items[k].focus({ preventScroll: true }); } catch {}
}

function radialOpen() {
  const dlg = bubbleEl("radial-dialog");
  const btn = bubbleEl("kira-bubble");
  if (!dlg || dlg.open) return;
  kiraBubbleSync();
  radialSyncMeter();
  dlg.classList.remove("is-in");
  if (typeof dlg.showModal === "function") dlg.showModal();
  // Laid out once open, so each item's own width is known.
  radialLayout();
  if (btn) btn.setAttribute("aria-expanded", "true");
  // Next frame, so the items start at the bubble and spring out.
  requestAnimationFrame(() => requestAnimationFrame(() => dlg.classList.add("is-in")));
  const items = radialItems();
  const outflow = items.findIndex((b) => b.dataset.radial === "outflow");
  radialFocus(outflow < 0 ? 0 : outflow);
}

/* 1.104.2: the sheet a sub-bubble opens grows out of that bubble (a
   container transform): the sheet starts clipped to the bubble's circle,
   where the bubble was, and opens to its own shape while its content fades
   in. Clip-path and transform only, so the form is never stretched. Skipped
   under reduced motion (the sheet's own fade stays). */
const RADIAL_MORPH_MS = 440;
function radialMorphOpen(sheet, from, tint) {
  if (!sheet || !sheet.open || !from || !from.width || typeof sheet.animate !== "function") return;
  if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  const to = sheet.getBoundingClientRect();
  if (!to.width || !to.height) return;
  // The bubble's circle, kept inside the sheet; whatever is left over is
  // travelled by a translate, so the circle always starts where the bubble was.
  const size = Math.min(from.width, to.width, to.height);
  const cx = from.left + from.width / 2;
  const cy = from.top + from.height / 2;
  const left = Math.min(Math.max(cx - size / 2, to.left), to.right - size);
  const top = Math.min(Math.max(cy - size / 2, to.top), to.bottom - size);
  const dx = Math.round(cx - size / 2 - left);
  const dy = Math.round(cy - size / 2 - top);
  const inset = `inset(${Math.round(top - to.top)}px ${Math.round(to.right - left - size)}px ${Math.round(to.bottom - top - size)}px ${Math.round(left - to.left)}px round ${Math.round(size / 2)}px)`;
  const radius = getComputedStyle(sheet).borderTopLeftRadius || "0px";
  sheet.classList.add("is-morphing");
  const easing = "cubic-bezier(0.2, 0.85, 0.25, 1)";
  const anim = sheet.animate([
    Object.assign({ clipPath: inset, transform: `translate(${dx}px, ${dy}px)` }, tint && !/rgba\([^)]*,\s*0\)|transparent/.test(tint) ? { backgroundColor: tint } : {}),
    { clipPath: `inset(0px 0px 0px 0px round ${radius})`, transform: "translate(0px, 0px)", offset: 1 },
  ], { duration: RADIAL_MORPH_MS, easing });
  for (const child of sheet.children) {
    child.animate([{ opacity: 0 }, { opacity: 0, offset: 0.3 }, { opacity: 1 }], { duration: RADIAL_MORPH_MS, easing: "ease-out" });
  }
  const done = () => sheet.classList.remove("is-morphing");
  anim.onfinish = done;
  anim.oncancel = done;
}

let radialOutTimer = 0;
function radialClose() {
  const dlg = bubbleEl("radial-dialog");
  clearTimeout(radialOutTimer);
  if (dlg) dlg.classList.remove("is-out");
  if (dlg && dlg.open) dlg.close();
}

// Backdrop / X: the bubbles flow back into the bubble, then the dialog
// closes. A chosen item closes at once (radialClose) so its sheet can open.
function radialCloseBack() {
  const dlg = bubbleEl("radial-dialog");
  if (!dlg || !dlg.open) return;
  const reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (reduce || dlg.classList.contains("is-out")) { radialClose(); return; }
  dlg.classList.add("is-out");
  dlg.classList.remove("is-in");
  clearTimeout(radialOutTimer);
  radialOutTimer = setTimeout(radialClose, 260);
}

function radialRun(kind) {
  switch (kind) {
    case "outflow": openAddEntry("expense"); break;
    case "income": openIncomeModal(); break;
    case "kira": openKiraHub(); break;
    // scan (#btn-scan, ocr.js) runs its own handler after capture radialClose().
    default: break;
  }
}

/* ---------- Tap vs Hold-to-Pop ---------- */

let bubbleHold = null;
let bubbleHoldFiredAt = 0;
let bubblePointerStarted = false;

function cancelHold(keepPointer) {
  const h = bubbleHold;
  if (h) clearTimeout(h.timer);
  stopBubbling();
  if (!h || !h.fired) kiraHaptic(0);
  const btn = bubbleEl("kira-bubble");
  if (btn) btn.classList.remove("is-charging");
  bubbleHold = null;
  if (!keepPointer) bubblePointerStarted = false;
}

function initBubble() {
  const btn = bubbleEl("kira-bubble");
  const dlg = bubbleEl("radial-dialog");
  if (!btn || !dlg) return;

  btn.addEventListener("pointerdown", (e) => {
    if (e.button || dlg.open) return;
    cancelHold();
    bubblePointerStarted = true;
    // iOS turns a long press into text selection (blue boxes, handles and the
    // magnifier loupe) on whatever is under the finger. Nothing is selectable
    // until the finger lifts (styles.css "no-select-hold").
    document.documentElement.classList.add("no-select-hold");
    playBloop();
    kiraHaptic(12, "LIGHT", 0.55);
    startBubbling();
    btn.classList.add("is-charging");
    const h = { id: e.pointerId, x: e.clientX, y: e.clientY, fired: false, timer: 0 };
    h.timer = setTimeout(() => {
      if (bubbleHold !== h) return;
      h.fired = true;
      bubbleHoldFiredAt = Date.now();
      stopBubbling();
      const bubbleRect = btn.getBoundingClientRect();
      btn.classList.remove("is-charging");
      btn.classList.add("is-popped");
      playPop();
      kiraHaptic(38, "HEAVY", 1.0);
      markHoldTalkDone();
      radialClose();
      // The finger is still down: the stage opens in slide mode (voice.js
      // voiceHoldBegin — Cancel up-left, Save up-right, let go to check).
      if (typeof openVoiceEntry === "function") openVoiceEntry("", { listen: true, fromBubble: true, bubbleRect, hold: { pointerId: h.id } });
      const voiceDlg = bubbleEl("voice-dialog");
      spawnPopDroplets(btn, bubbleRect, voiceDlg && voiceDlg.open ? voiceDlg : document.body);
      setTimeout(() => btn.classList.remove("is-popped"), 340);
    }, BUBBLE_HOLD_MS);
    bubbleHold = h;
  }, { passive: true });

  document.addEventListener("pointermove", (e) => {
    const h = bubbleHold;
    if (!h || h.fired || e.pointerId !== h.id) return;
    if (Math.hypot(e.clientX - h.x, e.clientY - h.y) > BUBBLE_HOLD_SLOP) cancelHold();
  }, { capture: true, passive: true });

  btn.addEventListener("pointerleave", (e) => {
    const h = bubbleHold;
    if (!h || h.fired || e.pointerId !== h.id) return;
    cancelHold();
  }, { passive: true });

  const endNoSelect = () => {
    if (!document.documentElement.classList.contains("no-select-hold")) return;
    document.documentElement.classList.remove("no-select-hold");
    try { const sel = window.getSelection && window.getSelection(); if (sel && sel.rangeCount) sel.removeAllRanges(); } catch {}
  };
  document.addEventListener("selectstart", (e) => {
    if (document.documentElement.classList.contains("no-select-hold")) e.preventDefault();
  }, { capture: true });
  const release = (e) => {
    endNoSelect();
    const h = bubbleHold;
    if (!h || e.pointerId !== h.id) return;
    if (h.fired) bubbleHoldFiredAt = Date.now();
    // After the pop, voice.js owns the release (slide to Save / Cancel, or
    // stop and check the rows).
    cancelHold(e.type === "pointerup");
  };
  document.addEventListener("pointerup", release, { capture: true, passive: true });
  document.addEventListener("pointercancel", release, { capture: true, passive: true });
  window.addEventListener("blur", () => { endNoSelect(); cancelHold(); });
  btn.addEventListener("contextmenu", (e) => e.preventDefault());

  btn.addEventListener("click", (e) => {
    // The click that ends a hold-to-pop is not a tap.
    if (Date.now() - bubbleHoldFiredAt < 900) {
      bubbleHoldFiredAt = 0;
      bubblePointerStarted = false;
      return;
    }
    if (!bubblePointerStarted || e.detail === 0) {
      playBloop();
      kiraHaptic(10, "LIGHT");
    }
    bubblePointerStarted = false;
    squishBubble(btn);
    if (dlg.open) radialClose(); else radialOpen();
  });

  // Close first (capture), then the item's own handler opens its sheet, so
  // the next dialog never sits under this one.
  dlg.addEventListener("click", (e) => {
    const item = e.target instanceof Element ? e.target.closest(".radial-item") : null;
    if (item) {
      playBloop();
      kiraHaptic(10, "LIGHT");
      const dot = item.querySelector(".radial-dot") || item;
      const from = dot.getBoundingClientRect();
      const wasOpen = new Set(document.querySelectorAll("dialog[open]"));
      radialClose();
      radialRun(item.dataset.radial);
      // Scan's own handler runs after this one: look a frame later for
      // whichever sheet opened and grow it out of the tapped bubble.
      requestAnimationFrame(() => {
        const opened = [...document.querySelectorAll("dialog[open]")].find((d) => !wasOpen.has(d) && d !== dlg);
        if (opened) radialMorphOpen(opened, from, getComputedStyle(dot).backgroundColor);
      });
      return;
    }
    if (e.target === dlg || (e.target instanceof Element && (e.target.closest("#radial-close") || e.target.id === "radial"))) {
      playBloop();
      kiraHaptic(10, "LIGHT");
      radialCloseBack();
      setTimeout(() => squishBubble(btn), 200);
    }
  }, { capture: true });

  dlg.addEventListener("close", () => {
    dlg.classList.remove("is-in");
    btn.setAttribute("aria-expanded", "false");
    syncBubbleHoldHint();
  });

  dlg.addEventListener("keydown", (e) => {
    const items = radialItems();
    const at = items.indexOf(document.activeElement);
    if (at < 0) return;
    if (e.key === "ArrowRight" || e.key === "ArrowDown") { e.preventDefault(); radialFocus(at + 1); }
    else if (e.key === "ArrowLeft" || e.key === "ArrowUp") { e.preventDefault(); radialFocus(at - 1); }
    else if (e.key === "Home") { e.preventDefault(); radialFocus(0); }
    else if (e.key === "End") { e.preventDefault(); radialFocus(items.length - 1); }
  });
  window.addEventListener("resize", () => {
    if (dlg.open) radialLayout();
    syncBubbleHoldHint();
  });

  const add = bubbleEl("add-dialog");
  bubbleEl("add-dialog-close")?.addEventListener("click", closeAddEntry);
  // A tap on the dimmed backdrop puts the sheet away (what's typed stays).
  add?.addEventListener("click", (e) => { if (e.target === add) closeAddEntry(); });
  // Money out "Split" tab prefills from #form-daily and opens split compose.
  add?.querySelector('[data-outflow-tab="split"]')?.addEventListener("click", openSplitFromOutflow);

  kiraBubbleSync();
}

/* ---------- 2.0 Stage B: Hold-to-talk discoverability & tactile save landing ---------- */

let voiceNudgeTimer = 0;
let saveJumpTimer = 0;

function isHoldTalkDone() {
  try { return localStorage.getItem(HOLD_TALK_DONE_KEY) === "1"; } catch { return true; }
}

function markHoldTalkDone() {
  try { localStorage.setItem(HOLD_TALK_DONE_KEY, "1"); } catch {}
  const pill = bubbleEl("bubble-hold-hint");
  if (pill) pill.hidden = true;
  const nudge = bubbleEl("voice-nudge-chip");
  if (nudge) nudge.hidden = true;
}

function syncBubbleHoldHint() {
  const pill = bubbleEl("bubble-hold-hint");
  const btn = bubbleEl("kira-bubble");
  if (!pill || !btn) return;
  const lock = bubbleEl("lock");
  const blocked = isHoldTalkDone()
    || welcome2Active()
    || typeof state === "undefined" || !state
    || (lock && !lock.hidden)
    || !!document.querySelector("dialog[open]")
    || !btn.getClientRects().length;
  if (blocked) {
    pill.hidden = true;
    return;
  }
  const kira = kiraTier() !== "free";
  const textEl = bubbleEl("bubble-hold-hint-text");
  const hintLabel = kira ? tr("Hold to talk to Kira") : tr("Hold to talk");
  if (textEl) textEl.textContent = hintLabel;
  else pill.textContent = hintLabel;
  const r = btn.getBoundingClientRect();
  const side = radialSide();
  if (side) {
    pill.style.left = `${Math.round(r.right + 10)}px`;
    pill.style.top = `${Math.round(r.top + r.height / 2)}px`;
    pill.dataset.pos = "side";
  } else {
    pill.style.left = `${Math.round(r.left + r.width / 2)}px`;
    pill.style.top = `${Math.round(r.top - 10)}px`;
    pill.dataset.pos = "above";
  }
  pill.hidden = false;
}

function maybeShowVoiceNudge() {
  if (isHoldTalkDone()) return;
  // Not in the welcome's session; it may still show on a later one.
  if (welcome2Active()) return;
  try {
    if (localStorage.getItem(VOICE_NUDGE_KEY) === "1") return;
    localStorage.setItem(VOICE_NUDGE_KEY, "1");
  } catch { return; }
  const chip = bubbleEl("voice-nudge-chip");
  const textEl = bubbleEl("voice-nudge-text");
  if (!chip || !textEl) return;
  const kira = kiraTier() !== "free";
  textEl.textContent = kira
    ? tr("Faster next time — hold Kira and say it.")
    : tr("Faster next time — hold + and say it.");
  chip.hidden = false;
  clearTimeout(voiceNudgeTimer);
  voiceNudgeTimer = setTimeout(() => { chip.hidden = true; }, 6500);
}

function pulseSaveElement(el, cls, ms) {
  if (!el || bubbleReducedMotion()) return;
  el.classList.remove(cls);
  void el.offsetWidth;
  el.classList.add(cls);
  setTimeout(() => el.classList.remove(cls), ms);
}

// Highlight where a saved entry landed (row pulse + balance/total tick when on
// the destination tab, or a 1-tap jump chip when saved from another tab).
function kiraHighlightLanding(opts) {
  const o = opts || {};
  const destTab = o.tab || "dashboard";
  const activePanel = document.querySelector(".tab-panel.active");
  const activeTab = activePanel ? activePanel.id.replace(/^tab-/, "") : "dashboard";

  const pulseOnActive = (tab) => {
    if (tab === "dashboard") {
      const firstRow = document.querySelector("#today-list .today-row");
      pulseSaveElement(firstRow, "is-just-saved", 1200);
      pulseSaveElement(bubbleEl("today-total"), "is-value-tick", 900);
      pulseSaveElement(bubbleEl("dash-balance"), "is-value-tick", 900);
    } else if (tab === "flow") {
      const listId = o.kind === "income" ? "#list-income li" : "#list-expense li";
      const rows = document.querySelectorAll(listId);
      pulseSaveElement(rows[rows.length - 1], "is-just-saved", 1200);
    } else if (tab === "debts") {
      pulseSaveElement(bubbleEl("debt-total"), "is-value-tick", 900);
      pulseSaveElement(document.querySelector("#list-debts .debt-card, #list-debts li"), "is-just-saved", 1200);
    } else if (tab === "savings") {
      pulseSaveElement(document.querySelector("#list-savings li, #list-savings .saving-card"), "is-just-saved", 1200);
    }
  };

  if (activeTab === destTab) {
    pulseOnActive(destTab);
    return;
  }

  const chip = bubbleEl("save-jump-chip");
  if (!chip || !o.label) return;
  chip.textContent = o.label;
  chip.dataset.jumpTab = destTab;
  chip.hidden = false;
  clearTimeout(saveJumpTimer);
  saveJumpTimer = setTimeout(() => { chip.hidden = true; }, 4800);
}

function initStageBCues() {
  bubbleEl("bubble-hold-hint")?.addEventListener("click", () => {
    markHoldTalkDone();
    if (typeof openVoiceEntry === "function") openVoiceEntry("", { listen: true, fromBubble: true });
  });
  bubbleEl("voice-nudge-close")?.addEventListener("click", () => {
    const chip = bubbleEl("voice-nudge-chip");
    if (chip) chip.hidden = true;
    clearTimeout(voiceNudgeTimer);
  });
  bubbleEl("save-jump-chip")?.addEventListener("click", () => {
    const chip = bubbleEl("save-jump-chip");
    const tab = chip && chip.dataset.jumpTab;
    if (chip) chip.hidden = true;
    clearTimeout(saveJumpTimer);
    if (tab && typeof switchTab === "function") {
      switchTab(tab);
      setTimeout(() => kiraHighlightLanding({ tab }), 120);
    }
  });
}

/* ---------- ☰ menu ---------- */

function menuOpen() {
  const dlg = bubbleEl("menu-dialog");
  if (!dlg || dlg.open) return;
  menuHintDone();
  if (typeof dlg.showModal === "function") dlg.showModal();
  bubbleEl("btn-menu")?.setAttribute("aria-expanded", "true");
}

function initMenu() {
  const btn = bubbleEl("btn-menu");
  const dlg = bubbleEl("menu-dialog");
  if (!btn || !dlg) return;
  btn.addEventListener("click", menuOpen);
  dlg.addEventListener("close", () => btn.setAttribute("aria-expanded", "false"));
  // Close before the item acts: data-go-tab switches page underneath, Search
  // and the tour open their own dialogs.
  dlg.addEventListener("click", (e) => {
    if (e.target === dlg) { dlg.close(); return; }
    const item = e.target instanceof Element ? e.target.closest(".menu-item") : null;
    if (item) dlg.close();
  }, { capture: true });
  bubbleEl("menu-kira-hub")?.addEventListener("click", openKiraHub);
  bubbleEl("menu-tour")?.addEventListener("click", () => { if (typeof openGuide === "function") openGuide(); });
  bubbleEl("menu-whats-new")?.addEventListener("click", () => { if (typeof showWhatsNewNow === "function") showWhatsNewNow(); });
}

/* "Settings moved here": once per device, only for people who used Duitful
   before 2.0. A brand-new vault marks it done on its first look, so a new
   user never sees a hint about a move they didn't live through. */
function menuHintStore() { try { return localStorage.getItem(MENU_HINT_KEY) || ""; } catch { return "x"; } }
function menuHintDone() {
  try { localStorage.setItem(MENU_HINT_KEY, "x"); } catch {}
  const hint = bubbleEl("menu-hint");
  if (hint) hint.hidden = true;
}

function menuHintMaybe() {
  const hint = bubbleEl("menu-hint");
  if (!hint || !hint.hidden || menuHintStore()) return;
  if (typeof state === "undefined" || !state) return;
  if (addEntryFresh()) { menuHintDone(); return; }
  // The 2.0 welcome's third card says it already.
  if (welcome2Active()) { menuHintDone(); return; }
  const lock = bubbleEl("lock");
  if ((lock && !lock.hidden) || document.querySelector("dialog[open]")) return;
  const btn = bubbleEl("btn-menu");
  if (!btn || !btn.getClientRects().length) return;
  const r = btn.getBoundingClientRect();
  const vw = window.innerWidth || document.documentElement.clientWidth;
  hint.style.setProperty("--top", `${Math.round(r.bottom + (window.scrollY || 0) + 10)}px`);
  hint.style.setProperty("--right", `${Math.max(12, Math.round(vw - r.right - 6))}px`);
  hint.style.setProperty("--arrow", `${Math.round(r.width / 2) + 6}px`);
  // One Kira per screen: when the bubble is already Kira, the hint is words only.
  const kira = bubbleEl("menu-hint-kira");
  if (kira) {
    const bubbleKira = document.body.classList.contains("bubble-kira");
    kira.hidden = bubbleKira;
    if (!bubbleKira && !kira.innerHTML) kira.innerHTML = kiraSvg("happy", { moment: true });
  }
  hint.hidden = false;
}

function initMenuHint() {
  bubbleEl("menu-hint-ok")?.addEventListener("click", menuHintDone);
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && !bubbleEl("menu-hint")?.hidden) menuHintDone();
  });
}

/* ---------- "Welcome to Duitful 2.0" (1.100.0) ----------
   One sheet instead of scattered hints, once per device, for people who used
   Duitful before the 2.0 shell: their lastSeenVersion was older than 1.84.0
   (or empty) or they never saw "Settings moved here", and the vault has data.
   Decided once at unlock (welcome2Start, from handleUnlock, before What's new
   marks the version seen); a brand-new vault is marked done at setup. In that
   session the menu hint, the hold pill, the voice nudge and the "New" chips
   stay quiet and What's new is skipped (marked seen). */
let welcome2Session = false;
let welcome2Index = 0;
let welcome2Timer = 0;

function welcome2Active() { return welcome2Session; }
// "due": chosen at an unlock but not opened yet (deferred behind another
// sheet); it still shows on a later unlock. "x": seen (or a new vault).
function welcome2Store() { try { return localStorage.getItem(WELCOME2_KEY) || ""; } catch { return "x"; } }
function welcome2Mark(v = "x") { try { localStorage.setItem(WELCOME2_KEY, v); } catch {} }

function welcome2HasData(s) {
  if (!s) return false;
  return ((s.income?.length || 0) + (s.expenses?.length || 0) + (s.dailyExpenses?.length || 0)
    + (s.debts?.length || 0) + (s.savings?.length || 0) + (s.investments?.length || 0)) > 0;
}

function welcome2Due(s) {
  const stored = welcome2Store();
  if (stored === "due") return welcome2HasData(s);
  if (!s || stored || !welcome2HasData(s)) return false;
  const seen = s.lastSeenVersion || "";
  const older = !seen || (typeof versionCompare === "function" && versionCompare(seen, WELCOME2_SHELL_VERSION) < 0);
  return older || !menuHintStore();
}

// A new vault on this device: the first-run tour covers it, never the welcome.
function welcome2SetupDone(s) {
  if (!welcome2HasData(s)) welcome2Mark();
}

// From handleUnlock. True when the welcome takes this session (the caller
// then marks What's new seen instead of showing the long list).
function welcome2Start() {
  if (typeof state === "undefined" || !welcome2Due(state)) return false;
  welcome2Session = true;
  welcome2Mark("due");
  menuHintDone();
  syncBubbleHoldHint();
  const nudge = bubbleEl("voice-nudge-chip");
  if (nudge) nudge.hidden = true;
  if (typeof renderFeatureSpotlight === "function") renderFeatureSpotlight();
  clearTimeout(welcome2Timer);
  welcome2Timer = setTimeout(welcome2TryOpen, 450);
  return true;
}

function welcome2Blocked() {
  const lock = bubbleEl("lock");
  const guide = bubbleEl("guide-spotlight");
  return (lock && !lock.hidden) || !!document.querySelector("dialog[open]") || (guide && !guide.hidden);
}

// Never over another sheet or the tour: wait until they are gone.
function welcome2TryOpen(tries = 0) {
  const dlg = bubbleEl("welcome2-dialog");
  if (!dlg || dlg.open || !welcome2Session) return;
  if (welcome2Blocked()) {
    if (tries < 400) welcome2Timer = setTimeout(() => welcome2TryOpen(tries + 1), 750);
    return;
  }
  welcome2Open();
}

function welcome2Open() {
  const dlg = bubbleEl("welcome2-dialog");
  if (!dlg || dlg.open) return;
  welcome2Mark(); // seen the moment it opens, so it can never come twice
  welcome2Session = true;
  const kira = bubbleEl("welcome2-kira");
  if (kira && typeof kiraSvg === "function") kira.innerHTML = kiraSvg("happy", { moment: true });
  welcome2Fill();
  document.body.classList.add("welcome2-open");
  if (typeof kiraSyncToday === "function") kiraSyncToday();
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
  welcome2Go(0, true);
  bubbleEl("welcome2-next")?.focus();
}

/* Card 1 is truthful per person (welcome2Offer). Since 1.104.0 the "try" /
   "buy" offer sits on card 4 ("What Pro and Kira AI+ add", Free only), so
   card 1 never says it twice:
   - "aiplus": "Kira AI+ is on"; nothing to buy.
   - "pro_taste": "Kira is on", with "{n} a month included" only from a real
     server figure (kiraQuota); no upsell.
   - "trial": "Kira is on — {n} days left"; no button.
   - "try": Free, never trialled (canStartTrial, and the server hasn't said
     the trial is used), in the phone app only (a web trial has no cloud
     Kira): "Try Kira free for 14 days" runs startProTrial, as the paywall's
     button does; nothing starts without the tap.
   - "buy": Free otherwise: a quiet "Get Kira AI+ · From {price}" (the AI+
     paywall's own price) that opens the AI+ sheet. */
function welcome2TrialUsedOnServer() {
  const s = typeof state !== "undefined" && state ? state.aiSub : null;
  // An expired trial comes back from the server as tier "free" with its
  // past expiry (formatTrialStatus).
  return !!(s && s.tier === "free" && Number(s.expiresAt) > 0 && Number(s.expiresAt) <= Date.now());
}

function welcome2Offer() {
  const tier = kiraTier();
  if (tier !== "free") return tier;
  const native = typeof isNative === "function" && isNative();
  if (native && typeof canStartTrial === "function" && canStartTrial() && !welcome2TrialUsedOnServer()) return "try";
  return "buy";
}

function welcome2AiPrice() {
  if (typeof aiPriceLabel !== "function" || (typeof aiPlusFlagOn === "function" && !aiPlusFlagOn())) return "";
  const proOwner = !!(typeof state !== "undefined" && state && state.pro);
  return (typeof aiStoreLocalizedPrice === "function" && aiStoreLocalizedPrice("monthly", proOwner))
    || aiPriceLabel("monthly", { proOwner });
}

/* What Pro and Kira AI+ add, for someone on Free (the setup's "Get more
   with Kira" page and the welcome's last card). Every line is true here:
   the chat line only while AI+ is offered, automatic backup only where a
   backup service is set up. Talking and typing to log stays free, so it is
   never listed as something to pay for. */
const KIRA_BENEFIT_ICONS = {
  chat: '<svg viewBox="0 0 24 24"><path d="M5 5h14a1 1 0 011 1v9a1 1 0 01-1 1h-7l-4 3.5V16H5a1 1 0 01-1-1V6a1 1 0 011-1z"/><path d="M8.5 9.5h7M8.5 12.5h4.5"/></svg>',
  limits: '<svg viewBox="0 0 24 24"><path d="M12 12c-2-2.6-3.6-4-5.5-4a4 4 0 000 8c1.9 0 3.5-1.4 5.5-4zm0 0c2 2.6 3.6 4 5.5 4a4 4 0 000-8c-1.9 0-3.5 1.4-5.5 4z"/></svg>',
  backup: '<svg viewBox="0 0 24 24"><path d="M7 18h10.5a4 4 0 00.4-8A6 6 0 006.3 9.2 4.5 4.5 0 007 18z"/><path d="M12 15.5v-5M9.8 12.6L12 10.4l2.2 2.2"/></svg>',
  more: '<svg viewBox="0 0 24 24"><rect x="3.5" y="6.5" width="17" height="12" rx="2"/><path d="M3.5 10h17M15.5 14h2"/></svg>',
};
function kiraBenefits() {
  const rows = [];
  if (typeof aiPlusFlagOn !== "function" || aiPlusFlagOn()) rows.push({ id: "chat", text: tr("Ask Kira about your money"), tag: "Kira AI+" });
  rows.push({ id: "limits", text: tr("Unlimited debts, goals and receipt scans"), tag: "Pro" });
  if (typeof setupBackupId === "function" && setupBackupId()) rows.push({ id: "backup", text: tr("Automatic backup"), tag: "Pro" });
  rows.push({ id: "more", text: tr("More wallets and budget pools, and other currencies"), tag: "Pro" });
  return rows;
}
function kiraBenefitsHtml() {
  const esc = typeof escapeHtml === "function" ? escapeHtml : (x) => String(x);
  return `<ul class="kira-benefits">${kiraBenefits().map((r) => `<li class="kira-benefit" data-benefit="${r.id}">
      <span class="kira-benefit-icon${r.id === "chat" ? " is-ai" : ""}" aria-hidden="true">${KIRA_BENEFIT_ICONS[r.id]}</span>
      <span class="kira-benefit-text">${esc(r.text)}</span>
      <span class="kira-benefit-tag" translate="no">${esc(r.tag)}</span>
    </li>`).join("")}</ul>`;
}
// The price on "See Kira AI+": the store's own when it has one, else the
// AI+ paywall's label. Never typed in here.
function kiraAiPriceText() { return welcome2AiPrice(); }

// Whether this opening of the welcome shows card 4 (Free only, decided when
// it opens so a trial started from it doesn't pull the card away).
let welcome2Plus = false;

function welcome2Fill() {
  const offer = welcome2Offer();
  const dlg = bubbleEl("welcome2-dialog");
  if (!dlg || !dlg.open) welcome2Plus = offer === "try" || offer === "buy";
  const plusCard = bubbleEl("welcome2-card-plus");
  if (plusCard) plusCard.hidden = !welcome2Plus;
  const plusDot = document.querySelector('#welcome2-dialog [data-welcome2-dot="3"]');
  if (plusDot) plusDot.hidden = !welcome2Plus;
  const list = bubbleEl("welcome2-benefits");
  if (list && welcome2Plus) list.innerHTML = kiraBenefitsHtml();
  const n = welcome2Count();
  document.querySelectorAll("#welcome2-dialog [data-welcome2-card]").forEach((c) => {
    c.setAttribute("aria-label", tr("Card {x} of {n}", { x: Number(c.dataset.welcome2Card) + 1, n }));
  });
  document.querySelectorAll("#welcome2-dialog [data-welcome2-dot]").forEach((d) => {
    d.setAttribute("aria-label", tr("Card {x} of {n}", { x: Number(d.dataset.welcome2Dot) + 1, n }));
  });
  const paid = offer === "aiplus" || offer === "pro_taste" || offer === "trial";
  const show = (id, on) => { const el = bubbleEl(id); if (el) el.hidden = !on; return el; };
  show("welcome2-sub-paid", paid);
  show("welcome2-sub-free", !paid);
  let status = "";
  if (offer === "aiplus") status = tr("Kira AI+ is on");
  else if (offer === "pro_taste") {
    const q = kiraQuota();
    status = q && q.limit ? tr("Kira is on — {n} a month included", { n: q.limit }) : tr("Kira is on");
  } else if (offer === "trial") {
    const n = typeof trialDaysLeft === "function" ? trialDaysLeft() : 0;
    status = n > 0 ? trn(n, "Kira is on — {n} day left", "Kira is on — {n} days left") : tr("Kira is on");
  }
  const st = show("welcome2-status", !!status);
  if (st) st.textContent = status;
  // Started the trial from card 4: say so there too.
  const st4 = show("welcome2-plus-status", welcome2Plus && !!status);
  if (st4) st4.textContent = status;
  const trial = show("welcome2-trial", offer === "try");
  if (trial) trial.textContent = tr("Try Kira free for {n} days", { n: typeof TRIAL_DAYS === "number" ? TRIAL_DAYS : 14 });
  const price = offer === "buy" ? welcome2AiPrice() : "";
  show("welcome2-upsell", !!price);
  const priceEl = bubbleEl("welcome2-price");
  if (priceEl) priceEl.textContent = price ? tr("From {price}", { price }) : "";
}

function welcome2Close() {
  const dlg = bubbleEl("welcome2-dialog");
  if (dlg && dlg.open) dlg.close();
}

function welcome2Rtl() { return document.documentElement.dir === "rtl"; }

function welcome2SetActive(i) {
  welcome2Index = i;
  document.querySelectorAll("#welcome2-dialog [data-welcome2-card]").forEach((card) => {
    const on = Number(card.dataset.welcome2Card) === i;
    card.classList.toggle("is-active", on);
    if (on) card.removeAttribute("aria-hidden"); else card.setAttribute("aria-hidden", "true");
  });
  document.querySelectorAll("#welcome2-dialog [data-welcome2-dot]").forEach((dot) => {
    if (Number(dot.dataset.welcome2Dot) === i) dot.setAttribute("aria-current", "step");
    else dot.removeAttribute("aria-current");
  });
  const next = bubbleEl("welcome2-next");
  if (next) next.textContent = i >= welcome2Count() - 1 ? tr("Got it") : tr("Next");
}

function welcome2Count() { return document.querySelectorAll("#welcome2-dialog [data-welcome2-card]:not([hidden])").length || 3; }

function welcome2Go(i, instant) {
  const n = welcome2Count();
  const to = Math.max(0, Math.min(n - 1, i));
  const track = bubbleEl("welcome2-track");
  if (track) {
    const left = to * track.clientWidth * (welcome2Rtl() ? -1 : 1);
    try { track.scrollTo({ left, behavior: instant || bubbleReducedMotion() ? "auto" : "smooth" }); }
    catch { track.scrollLeft = left; }
  }
  welcome2SetActive(to);
}

function initWelcome2() {
  const dlg = bubbleEl("welcome2-dialog");
  const track = bubbleEl("welcome2-track");
  if (!dlg || !track) return;
  bubbleEl("welcome2-skip")?.addEventListener("click", welcome2Close);
  // The same opt-in path as the paywall's "Try Pro free for 14 days".
  bubbleEl("welcome2-trial")?.addEventListener("click", () => {
    if (typeof startProTrial === "function" && startProTrial()) welcome2Fill();
  });
  bubbleEl("welcome2-upsell")?.addEventListener("click", () => {
    welcome2Close();
    if (typeof openAiPaywall === "function") openAiPaywall();
  });
  bubbleEl("welcome2-next")?.addEventListener("click", () => {
    if (welcome2Index >= welcome2Count() - 1) welcome2Close();
    else welcome2Go(welcome2Index + 1);
  });
  dlg.querySelectorAll("[data-welcome2-dot]").forEach((dot) => {
    dot.addEventListener("click", () => welcome2Go(Number(dot.dataset.welcome2Dot) || 0));
  });
  dlg.addEventListener("keydown", (e) => {
    const fwd = welcome2Rtl() ? "ArrowLeft" : "ArrowRight";
    const back = welcome2Rtl() ? "ArrowRight" : "ArrowLeft";
    if (e.key === fwd) { e.preventDefault(); welcome2Go(welcome2Index + 1); }
    else if (e.key === back) { e.preventDefault(); welcome2Go(welcome2Index - 1); }
    else if (e.key === "Home") { e.preventDefault(); welcome2Go(0); }
    else if (e.key === "End") { e.preventDefault(); welcome2Go(welcome2Count() - 1); }
  });
  // A swipe scrolls the snap track; the dots and Next follow it.
  let raf = 0;
  track.addEventListener("scroll", () => {
    if (raf) return;
    raf = requestAnimationFrame(() => {
      raf = 0;
      const w = track.clientWidth || 1;
      const i = Math.round(Math.abs(track.scrollLeft) / w);
      if (i !== welcome2Index) welcome2SetActive(Math.max(0, Math.min(welcome2Count() - 1, i)));
    });
  }, { passive: true });
  // Tap outside the sheet closes it, like the other sheets.
  dlg.addEventListener("click", (e) => { if (e.target === dlg) welcome2Close(); });
  dlg.addEventListener("close", () => {
    if (dlg.open) return; // reopened before this queued event ran
    document.body.classList.remove("welcome2-open");
    if (typeof kiraSyncToday === "function") kiraSyncToday();
  });
  window.addEventListener("resize", () => { if (dlg.open) welcome2Go(welcome2Index, true); });
}

initBubblePrefs();
initBubble();
initWelcome2();
initStageBCues();
initIncomeModal();
initKiraHub();
initMenu();
initMenuHint();

window.kiraTier = kiraTier;
window.kiraQuota = kiraQuota;
window.kiraBubbleSync = kiraBubbleSync;
window.kiraSoundEnabled = kiraSoundEnabled;
window.kiraHapticsEnabled = kiraHapticsEnabled;
window.kiraPlaySaveFeedback = kiraPlaySaveFeedback;
window.kiraHaptic = kiraHaptic;
window.kiraPlayBloop = playBloop;
window.kiraSquishBubble = () => squishBubble(bubbleEl("kira-bubble"));
window.syncBubbleHoldHint = syncBubbleHoldHint;
window.markHoldTalkDone = markHoldTalkDone;
window.maybeShowVoiceNudge = maybeShowVoiceNudge;
window.kiraHighlightLanding = kiraHighlightLanding;
window.openAddEntry = openAddEntry;
window.closeAddEntry = closeAddEntry;
window.openIncomeModal = openIncomeModal;
window.closeIncomeModal = closeIncomeModal;
window.openKiraHub = openKiraHub;
window.closeKiraHub = closeKiraHub;
window.radialOpen = radialOpen;
window.radialClose = radialClose;
window.menuOpen = menuOpen;
window.menuHintMaybe = menuHintMaybe;
window.welcome2Active = welcome2Active;
window.welcome2Start = welcome2Start;
window.welcome2SetupDone = welcome2SetupDone;
window.welcome2Open = welcome2Open;
window.welcome2Offer = welcome2Offer;
window.kiraBenefits = kiraBenefits;
window.kiraBenefitsHtml = kiraBenefitsHtml;
window.kiraAiPriceText = kiraAiPriceText;
