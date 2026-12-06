/* ---------- first-time welcome tour ---------- */

function isStandalonePWA() {
  return (
    (window.matchMedia && window.matchMedia("(display-mode: standalone)").matches) ||
    window.navigator.standalone === true
  );
}

function detectInstallPlatform() {
  const ua = navigator.userAgent || "";
  const isIOS = /iPad|iPhone|iPod/.test(ua) && !window.MSStream;
  const isAndroid = /Android/.test(ua);
  const isChrome = /Chrome|CriOS/.test(ua) && !/Edg|OPR|Firefox/.test(ua);
  const isSafari = /Safari/.test(ua) && !/Chrome|CriOS|Edg|OPR|Firefox/.test(ua);
  if (isIOS && isSafari) return "ios-safari";
  if (isIOS && isChrome) return "ios-chrome";
  if (isIOS) return "ios-other";
  if (isAndroid) return "android";
  return "desktop";
}

function installInstructionsBody() {
  if (isStandalonePWA()) {
    return `<p>${tr("You're already using Duitful as an installed app — nice.")}</p>
      <p class="hint">${tr("Everything works offline from here on. Tap Next to continue the tour.")}</p>`;
  }
  const platform = detectInstallPlatform();
  const shareIcon = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" class="inline-ico"><path d="M12 16V4M8 8l4-4 4 4"/><rect x="4" y="10" width="16" height="11" rx="2"/></svg>`;
  const menuIcon = `<svg viewBox="0 0 24 24" fill="currentColor" class="inline-ico"><circle cx="12" cy="5" r="1.6"/><circle cx="12" cy="12" r="1.6"/><circle cx="12" cy="19" r="1.6"/></svg>`;
  const plusIcon = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" class="inline-ico"><path d="M12 5v14M5 12h14"/></svg>`;

  if (platform === "ios-safari") {
    return `<p>${tr("Install Duitful on your home screen — it opens fullscreen, runs offline, and feels like a native app.")}</p>
      <ol class="guide-steps">
        <li>${tr("Tap the <strong>Share</strong> button {icon} at the bottom of Safari.", { icon: shareIcon })}</li>
        <li>${tr("Scroll down and tap <strong>Add to Home Screen</strong>.")}</li>
        <li>${tr("Tap <strong>Add</strong> in the top-right.")}</li>
      </ol>
      <p class="hint">${tr("The Duitful wallet icon will appear on your home screen. Tap it to open.")}</p>`;
  }
  if (platform === "ios-chrome" || platform === "ios-other") {
    return `<p>${tr("iPhone installs need Safari. Open Duitful in Safari first, then follow the steps below.")}</p>
      <ol class="guide-steps">
        <li>${tr("Copy this URL: <strong>duitful.app</strong>")}</li>
        <li>${tr("Open <strong>Safari</strong> and paste the URL.")}</li>
        <li>${tr("Tap the <strong>Share</strong> button {icon} → <strong>Add to Home Screen</strong> → <strong>Add</strong>.", { icon: shareIcon })}</li>
      </ol>
      <p class="hint">${tr("iOS only lets Safari install web apps — other browsers can't.")}</p>`;
  }
  if (platform === "android") {
    return `<p>${tr("Install Duitful on your home screen — it opens fullscreen, runs offline, and feels like a native app.")}</p>
      <ol class="guide-steps">
        <li>${tr("Tap the <strong>menu</strong> {icon} in the top-right of Chrome.", { icon: menuIcon })}</li>
        <li>${tr("Tap <strong>Install app</strong> (or <strong>Add to Home screen</strong>).")}</li>
        <li>${tr("Tap <strong>Install</strong> to confirm.")}</li>
      </ol>
      <p class="hint">${tr("If you see an <strong>Install</strong> button in the address bar, you can tap that directly.")}</p>`;
  }
  return `<p>${tr("Install Duitful as a desktop app — runs in its own window, works offline.")}</p>
    <ol class="guide-steps">
      <li>${tr("Look for the <strong>install</strong> icon {icon} in the address bar.", { icon: plusIcon })}</li>
      <li>${tr("Click <strong>Install</strong>.")}</li>
    </ol>
    <p class="hint">${tr("Not seeing it? Use the browser menu → <strong>Install Duitful</strong> / <strong>Apps → Install this site</strong>.")}</p>`;
}

const GUIDE_STEPS = [
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 7a2 2 0 012-2h13v4H5a2 2 0 00-2 2v6a2 2 0 002 2h14V9"/><circle cx="17" cy="13" r="1.5" fill="currentColor" stroke="none"/></svg>`,
    title: "Welcome to Duitful",
    sub: "A quick tour so you know where everything lives.",
    body: `<p>Duitful is a private money &amp; debt tracker. Everything stays on this device, encrypted with your passcode — there's no account and no server.</p>
      <p>This tour takes about a minute. You'll learn the difference between income, recurring bills, debts, and daily spending — then you're set.</p>`,
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 5h16M4 12h16M4 19h10"/></svg>`,
    title: "How Duitful sees your money",
    sub: "Five buckets. Each one has its own tab.",
    body: `<p>Everything you track falls into one of these:</p>
      <ul>
        <li><strong>Income</strong> — money coming in. <em>Salary</em> (every month) or a <em>bonus</em> (one-off).</li>
        <li><strong>Recurring bills</strong> — fixed monthly costs that repeat. <em>Netflix, rent, internet.</em></li>
        <li><strong>Debts</strong> — money you owe that pays down and <em>ends</em>. <em>Car loan, PTPTN, credit card.</em></li>
        <li><strong>Daily spending</strong> — variable day-to-day. <em>Mamak, Grab, groceries.</em></li>
        <li><strong>Savings</strong> — goals you put money toward. <em>Emergency fund, Umrah.</em></li>
      </ul>
      <p>The key difference: a <strong>bill repeats forever</strong> (Netflix), a <strong>debt has an end</strong> (the car loan finishes once it's paid).</p>`,
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 1v22M17 5H9.5a3.5 3.5 0 000 7h5a3.5 3.5 0 010 7H6"/></svg>`,
    title: "Add your income",
    sub: "Salary repeats; a bonus doesn't.",
    body: `<p>Enter what comes in each month. The <strong>Repeat next month</strong> tick decides the type:</p>
      <ul>
        <li><strong>Salary</strong> → leave <em>Repeat next month</em> ticked, so it carries forward automatically.</li>
        <li><strong>Bonus / gift</strong> → untick it — it only counts this month.</li>
      </ul>`,
    tab: "flow",
    target: "#form-income",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 9l1-4h16l1 4M4 9h16v10a1 1 0 01-1 1H5a1 1 0 01-1-1V9zM9 13h6"/></svg>`,
    title: "Add recurring bills",
    sub: "The fixed costs that come every month.",
    body: `<p>Rent, internet, phone, Netflix, insurance — anything with a fixed monthly amount.</p>
      <p>Keep <strong>Repeat next month</strong> ticked so they reappear automatically. These never \"end\" — that's what makes them a bill and not a debt.</p>`,
    tab: "flow",
    target: "#form-expense",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="6" width="18" height="12" rx="2"/><path d="M3 10h18"/></svg>`,
    title: "Add your debts",
    sub: "A debt has a balance — and an end.",
    body: `<p>Unlike a bill, a debt has a <strong>balance that shrinks</strong> as you pay it down. Car loan, PTPTN, credit card, BNPL.</p>
      <ul>
        <li><strong>Standard</strong> — credit cards, personal/car loans (balance + APR + minimum).</li>
        <li><strong>Installment</strong> — Atome, SPayLater (fixed monthly, set number of months).</li>
      </ul>
      <p>Duitful pays the <strong>highest-APR debt first</strong> (the avalanche method) and shows your debt-free date.</p>`,
    tab: "debts",
    target: "#form-debt",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-7 9 7v9a2 2 0 01-2 2h-4v-6H9v6H5a2 2 0 01-2-2v-9z"/></svg>`,
    title: "Log daily spending",
    sub: "Spend, pay a debt, or save — in one tap.",
    body: `<p>This is your day-to-day: mamak, Grab, groceries. Pick the type, type the amount, hit Save.</p>
      <ul>
        <li><strong>Spend</strong> — a normal expense (food, transport, shopping).</li>
        <li><strong>Pay debt</strong> — a payment toward a debt you added.</li>
        <li><strong>Save</strong> — a deposit into a savings goal.</li>
      </ul>`,
    tab: "dashboard",
    // 2.0: everything you add starts at the middle bubble.
    target: "#kira-bubble",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7V5a1 1 0 011-1h3l1.5-2h5L16 4h3a1 1 0 011 1v13a1 1 0 01-1 1H5a1 1 0 01-1-1V7z"/><circle cx="12" cy="13" r="4"/></svg>`,
    title: "Scan a receipt",
    sub: "Snap it, we read the amount.",
    body: () => `<p>Tap <strong>Scan receipt</strong> to take a photo (or pick one from your gallery). Duitful reads the total on-device — the image never leaves your phone.</p>
      <p>Free includes 5 scans a month; Pro scans without a limit, and so does the optional ${TRIAL_DAYS}-day trial.</p>`,
    tab: "dashboard",
    target: "#kira-bubble",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1" fill="currentColor" stroke="none"/></svg>`,
    title: "Set a savings goal",
    sub: "Emergency fund, Umrah, a new phone.",
    body: `<p>Set a target, then log deposits from Home with <strong>Save</strong>.</p>`,
    tab: "savings",
    target: "#form-saving",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-7 9 7v9a2 2 0 01-2 2h-4v-6H9v6H5a2 2 0 01-2-2v-9z"/></svg>`,
    title: "Your balance at a glance",
    sub: "Back on Home — the number that matters.",
    body: `<p>The hero card shows <strong>balance left this month</strong>: income minus recurring bills, minimum debt payments, and daily spending.</p>
      <p>Below it, the per-day line tells you roughly how much you can spend to stay on track.</p>`,
    tab: "dashboard",
    target: ".hero-card",
  },
  {
    icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v14M5 10l7 7 7-7M4 21h16"/></svg>`,
    title: "Settings — you own the data",
    sub: "Theme, backup, reminders, passcode.",
    body: `<p>Here you can switch <strong>Light / Dark</strong> theme, export a CSV backup, set reminders, change your passcode, and manage Pro.</p>
      <p>Everything is encrypted on this device only. <strong>Losing your passcode means losing the data</strong>, so export a CSV somewhere safe.</p>`,
    tab: "data",
    target: "#btn-export",
  },
];

let guideStep = 0;
// Set while renderGuideStep / closeGuide are programmatically closing
// the <dialog> so the listener below doesn't treat that as a user
// dismiss. Without this, transitioning from a modal step into a
// spotlight step would end the whole tour the moment we closed the
// dialog (because dialog.close() fires "close" unconditionally).
let _guideInternalClose = false;
// Was a first-run lockout: the tour auto-opened after passcode setup with
// Skip hidden and Esc disabled, so a new user had to click through all ten
// steps. That is gone — the tour no longer auto-opens at all, and is always
// escapable. The flag is kept because openGuide() takes it, but nothing
// sets it true any more.
let guideFirstRun = false;

function guideDialog() { return document.getElementById("guide-dialog"); }
// A tour step's HTML, whitespace collapsed, is its key.
function guideTr(html) { return html ? tr(String(html).replace(/\s+/g, " ").trim()) : ""; }

function renderGuideStep() {
  const step = GUIDE_STEPS[guideStep];
  if (!step) return;

  // Make sure the right tab is active before measuring spotlight targets.
  if (step.tab) {
    const tabBtn = document.querySelector(`.tab[data-tab="${step.tab}"]`);
    if (tabBtn) tabBtn.click();
  }

  // Resolve target if the step asked for one. Multiple selectors fall
  // back in order, so a step like ['#btn-scan', '.scan-row'] still
  // works if the primary id ever gets renamed.
  let targetEl = null;
  if (step.target) {
    const list = Array.isArray(step.target) ? step.target : [step.target];
    // Add forms start closed; the tour opens the one it's about to point at.
    for (const sel of list) {
      const el = document.querySelector(sel);
      if (el && el.classList.contains("add-form")) openAddForm(el, { focus: false });
    }
    for (const sel of list) {
      const el = document.querySelector(sel);
      if (el && el.offsetParent !== null) { targetEl = el; break; }
    }
  }

  if (targetEl) {
    // Step is a spotlight one. Close the modal dialog if it was open
    // (entering spotlight mode), then position the spotlight after a
    // short layout-settle delay. _guideInternalClose tells the dialog's
    // "close" listener that this isn't a user dismiss — without it,
    // closing the dialog to switch into spotlight mode would end the
    // whole tour immediately.
    const dlg = guideDialog();
    if (dlg && dlg.open) {
      guideCloseDialogInternally(dlg);
    }
    showGuideSpotlight(targetEl, step);
  } else {
    // Step is a dialog one (intro / outro). Hide spotlight, render the
    // dialog with the same data the spotlight tooltip would have used,
    // and show it.
    hideGuideSpotlight();
    const mark = document.getElementById("guide-mark");
    const title = document.getElementById("guide-title");
    const sub = document.getElementById("guide-sub");
    const body = document.getElementById("guide-body");
    const dots = document.getElementById("guide-dots");
    const prev = document.getElementById("guide-prev");
    const next = document.getElementById("guide-next");
    const skip = document.getElementById("guide-skip");
    const lastStep = guideStep === GUIDE_STEPS.length - 1;
    // Kira in the mark (kira.js): happy, and party with a burst on the last step.
    if (mark && typeof kiraSvg === "function") {
      mark.classList.add("has-kira");
      if (lastStep && typeof kiraCelebrate === "function") kiraCelebrate(mark);
      else { mark.dataset.mood = "happy"; mark.innerHTML = kiraSvg("happy", { moment: true }); }
    } else if (mark) mark.innerHTML = step.icon;
    if (title) title.innerHTML = guideTr(step.title);
    if (sub) sub.textContent = guideTr(step.sub || "");
    if (body) body.innerHTML = step.install ? installInstructionsBody() : guideTr(typeof step.body === "function" ? step.body() : step.body);
    if (dots) {
      dots.innerHTML = GUIDE_STEPS.map((_, i) => `<span class="${i === guideStep ? "active" : ""}" role="tab" aria-selected="${i === guideStep ? "true" : "false"}"></span>`).join("");
    }
    const isLast = guideStep === GUIDE_STEPS.length - 1;
    if (prev) prev.hidden = guideStep === 0;
    if (next) next.textContent = isLast ? tr("Got it") : tr("Next");
    if (skip) skip.hidden = isLast || guideFirstRun;
    const dlg = guideDialog();
    if (dlg && !dlg.open) {
      try { dlg.showModal(); } catch { dlg.setAttribute("open", ""); }
    }
  }
}

/* ---------- Spotlight overlay (guided tour mode) ---------- */
let _spotlightTargetEl = null;
let _spotlightStep = null;
let _spotlightRaf = null;

function showGuideSpotlight(targetEl, step) {
  const root = document.getElementById("guide-spotlight");
  if (!root) return;
  _spotlightTargetEl = targetEl;
  _spotlightStep = step;
  // Render content first so we can measure tooltip dimensions correctly.
  const title = document.getElementById("guide-tooltip-title");
  const body = document.getElementById("guide-tooltip-body");
  const dots = document.getElementById("guide-spot-dots");
  if (title) title.innerHTML = guideTr(step.title || "");
  if (body) body.innerHTML = guideTr((typeof step.body === "function" ? step.body() : step.body) || "");
  if (dots) {
    dots.innerHTML = GUIDE_STEPS.map((_, i) => `<span class="${i === guideStep ? "active" : ""}"></span>`).join("");
  }
  // A tiny Kira peeks over the tooltip's edge (positionGuideSpotlight points
  // her eyes at the highlighted element): happy, and party with a burst on
  // the tour's last step.
  const peek = document.getElementById("guide-tooltip-kira");
  const peekMood = guideStep === GUIDE_STEPS.length - 1 ? "party" : "happy";
  if (peek && peek.dataset.mood !== peekMood && typeof kiraSvg === "function") {
    peek.dataset.mood = peekMood;
    peek.innerHTML = kiraSvg(peekMood, { moment: peekMood === "party" });
    if (peekMood === "party" && typeof kiraBurst === "function") kiraBurst(document.getElementById("guide-tooltip"));
  }
  // Skip/Back/Next labels mirror the dialog logic.
  const isLast = guideStep === GUIDE_STEPS.length - 1;
  const nextBtn = root.querySelector(".guide-action-next");
  const prevBtn = root.querySelector(".guide-action-prev");
  const skipBtn = root.querySelector(".guide-action-skip");
  if (nextBtn) nextBtn.textContent = isLast ? tr("Got it") : tr("Next");
  if (prevBtn) prevBtn.hidden = guideStep === 0;
  if (skipBtn) skipBtn.hidden = isLast || guideFirstRun;
  root.hidden = false;
  root.classList.remove("is-ready");
  // Scroll target into view if it's off-screen, then position next frame
  // so the scroll has actually applied. The 'is-ready' class fades the
  // tooltip in once layout is settled.
  scrollTargetIntoView(targetEl);
  requestAnimationFrame(() => requestAnimationFrame(() => {
    positionGuideSpotlight();
    root.classList.add("is-ready");
  }));
  // Re-position on resize and on scroll (the target rect moves with
  // scroll because we use viewport-relative getBoundingClientRect).
  window.addEventListener("resize", scheduleSpotlightReposition, { passive: true });
  window.addEventListener("scroll", scheduleSpotlightReposition, { passive: true });
}

function hideGuideSpotlight() {
  const root = document.getElementById("guide-spotlight");
  if (root) { root.hidden = true; root.classList.remove("is-ready"); }
  _spotlightTargetEl = null;
  _spotlightStep = null;
  window.removeEventListener("resize", scheduleSpotlightReposition);
  window.removeEventListener("scroll", scheduleSpotlightReposition);
  if (_spotlightRaf != null) { cancelAnimationFrame(_spotlightRaf); _spotlightRaf = null; }
}

function scheduleSpotlightReposition() {
  if (_spotlightRaf != null) return;
  _spotlightRaf = requestAnimationFrame(() => { _spotlightRaf = null; positionGuideSpotlight(); });
}

function scrollTargetIntoView(el) {
  if (!el) return;
  const r = el.getBoundingClientRect();
  const vh = window.innerHeight;
  // If the target is more than half off-screen, scroll its container so
  // it sits in the upper third of the viewport (leaves room for the
  // tooltip to sit comfortably below).
  if (r.top < 0 || r.bottom > vh - 160) {
    el.scrollIntoView({ behavior: "smooth", block: "center" });
  }
}

function positionGuideSpotlight() {
  if (!_spotlightTargetEl) return;
  const root = document.getElementById("guide-spotlight");
  const tooltip = document.getElementById("guide-tooltip");
  const ring = document.getElementById("guide-spot-ring");
  if (!root || !tooltip || !ring) return;
  const r = _spotlightTargetEl.getBoundingClientRect();
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  const PAD = 6;
  const x1 = Math.max(0, r.left - PAD);
  const y1 = Math.max(0, r.top - PAD);
  const x2 = Math.min(vw, r.right + PAD);
  const y2 = Math.min(vh, r.bottom + PAD);
  const w = Math.max(0, x2 - x1);
  const h = Math.max(0, y2 - y1);
  // Four dim rectangles framing the cutout.
  const top = root.querySelector(".guide-spot-dim-top");
  const right = root.querySelector(".guide-spot-dim-right");
  const bottom = root.querySelector(".guide-spot-dim-bottom");
  const left = root.querySelector(".guide-spot-dim-left");
  if (top) { top.style.cssText = `top:0;left:0;width:100%;height:${y1}px;`; }
  if (right) { right.style.cssText = `top:${y1}px;left:${x2}px;width:${Math.max(0, vw - x2)}px;height:${h}px;`; }
  if (bottom) { bottom.style.cssText = `top:${y2}px;left:0;width:100%;height:${Math.max(0, vh - y2)}px;`; }
  if (left) { left.style.cssText = `top:${y1}px;left:0;width:${x1}px;height:${h}px;`; }
  // Pulsing ring on top of the cutout.
  ring.style.cssText = `top:${y1}px;left:${x1}px;width:${w}px;height:${h}px;`;
  // Tooltip placement: below the target if there's room, otherwise above.
  const ttRect = tooltip.getBoundingClientRect();
  const ttW = ttRect.width || 320;
  const ttH = ttRect.height || 200;
  const margin = 14;
  const below = y2 + margin + ttH + 12 <= vh;
  const placeY = below ? y2 + margin : Math.max(12, y1 - margin - ttH);
  // Centre tooltip horizontally on the target, clamp to viewport edges.
  let placeX = r.left + r.width / 2 - ttW / 2;
  placeX = Math.max(12, Math.min(vw - ttW - 12, placeX));
  tooltip.style.top = `${placeY}px`;
  tooltip.style.left = `${placeX}px`;
  tooltip.classList.toggle("arrow-top", !below);
  tooltip.classList.toggle("arrow-bottom", below);
  // Arrow horizontal offset (points at the centre of the target).
  const arrow = document.getElementById("guide-tooltip-arrow");
  if (arrow) {
    const arrowX = Math.max(14, Math.min(ttW - 14, r.left + r.width / 2 - placeX));
    arrow.style.left = `${arrowX - 6}px`;
    // Kira peeks from the corner away from the arrow and looks at the ring.
    tooltip.classList.toggle("kira-peek-left", arrowX > ttW / 2);
  }
  // Kira peeks over the top edge only when that edge faces away from the
  // highlighted element (the tooltip sits above it) and there is room on
  // screen; otherwise she sits inside the tooltip's top corner, never over
  // the element being explained.
  tooltip.classList.toggle("kira-peek-inside", below || placeY < 32);
  guideKiraLook(r.left + r.width / 2, r.top + r.height / 2);
}

// The tooltip glides to its new place (0.32s), so look again once it lands.
let _guideKiraLookTimer = null;
function guideKiraLook(x, y) {
  const svg = document.querySelector("#guide-tooltip-kira svg.kira");
  if (!svg || typeof kiraLookAt !== "function") return;
  kiraLookAt(svg, x, y, true);
  clearTimeout(_guideKiraLookTimer);
  _guideKiraLookTimer = setTimeout(() => {
    if (_spotlightTargetEl && svg.isConnected) kiraLookAt(svg, x, y, true);
  }, 380);
}

function openGuide(opts) {
  guideFirstRun = !!(opts && opts.firstRun);
  guideStep = 0;
  // renderGuideStep dispatches between dialog and spotlight based on
  // whether the step has a `target` selector. Don't show the dialog
  // pre-emptively here, or the first spotlight step will flash a modal.
  renderGuideStep();
}

// Closes the welcome dialog WITHOUT ending the tour. dialog.close()
// queues its "close" event asynchronously (it's a queued element task,
// not a synchronous dispatch), so we set the guard flag and leave it
// set — the "close" listener resets it whenever the event fires. We
// guard on dlg.open so close() always dispatches exactly one event;
// the only path where no event fires is the ancient-browser catch
// fallback, which resets the flag inline. No timer — a setTimeout
// reset would race the queued close event (different task sources have
// no ordering guarantee) and could clear the flag first, re-breaking
// the guard.
function guideCloseDialogInternally(dlg) {
  if (!dlg || !dlg.open) return;
  _guideInternalClose = true;
  try {
    dlg.close();
  } catch {
    dlg.removeAttribute("open");
    _guideInternalClose = false;
  }
}

function closeGuide() {
  const dlg = guideDialog();
  if (dlg && dlg.open) guideCloseDialogInternally(dlg);
  hideGuideSpotlight();
}

function finishGuide() {
  // Same reasoning as closeOnboard(): the flag is free, only the write costs.
  if (!state.guideSeen) {
    state.guideSeen = true;
    if (aesKey) save();
  }
  guideFirstRun = false;
  closeGuide();
}

/* ---------- Day-3 reminders ask (phone app) ----------

   Android's permission prompt used to fire the instant a passcode was
   created, over the first-run setup, with no reason given. People say no to
   that, and on Android a second no is permanent. Now nothing asks on day
   one. On day 3, when there's something worth reminding about, a card on
   Home says what a reminder here is and asks; only a yes reaches the OS
   prompt. A yes then asks for due dates, because first-run records have
   none and a reminder with no date never fires. */

const REMINDER_ASK_AFTER_DAYS = 2; // calendar days after setup: day 3
let reminderAskPhase = "offer";    // offer | dates | blocked | closed
let reminderAskGranted = null;     // cached OS answer; null until checked

function reminderAskDue() {
  return isNative()
    && !!state
    && !state.reminderAskDone
    && !!state.firstRunAt
    && calendarDaysSince(state.firstRunAt) >= REMINDER_ASK_AFTER_DAYS
    && state.reminders?.enabled !== false
    && (state.debts.length > 0 || state.expenses.length > 0);
}

// Things that could remind but can't yet: no due day recorded. This month's
// bills only — older months' rows are history, not upcoming.
function reminderAskUndated() {
  const m = currentMonthISO();
  const rows = [];
  for (const d of state.debts) {
    if (!d.dueDay && (Number(d.balance) || 0) > 0) rows.push({ kind: "debt", id: d.id, name: d.name });
  }
  for (const e of state.expenses) {
    if (e.month === m && !e.day) rows.push({ kind: "expense", id: e.id, name: e.name });
  }
  return rows.slice(0, 6);
}

async function nativeNotificationsGranted() {
  const LN = window.Capacitor?.Plugins?.LocalNotifications;
  if (!LN || typeof LN.checkPermissions !== "function") return false;
  try { return (await LN.checkPermissions()).display === "granted"; } catch { return false; }
}

function reminderAskFinish() {
  reminderAskPhase = "closed";
  if (!state.reminderAskDone) { state.reminderAskDone = true; save(); }
  renderReminderAsk();
  renderTrialBanner();
}

function renderReminderAsk() {
  const card = document.getElementById("reminder-ask");
  if (!card) return;
  if (reminderAskPhase === "closed" || (reminderAskPhase === "offer" && !reminderAskDue())) {
    card.hidden = true;
    return;
  }
  if (reminderAskPhase === "offer" && reminderAskGranted === null) {
    // Someone who already allowed notifications (an older install, or via
    // Settings) has nothing to be asked. Check once, then render for real.
    card.hidden = true;
    nativeNotificationsGranted().then((granted) => {
      reminderAskGranted = granted;
      if (granted) reminderAskFinish();
      else renderReminderAsk();
    });
    return;
  }
  card.hidden = false;
  const trial = document.getElementById("trial-banner");
  if (trial) trial.hidden = true;
  document.getElementById("reminder-ask-offer").hidden = reminderAskPhase !== "offer";
  document.getElementById("reminder-ask-dates").hidden = reminderAskPhase !== "dates";
  document.getElementById("reminder-ask-blocked").hidden = reminderAskPhase !== "blocked";
  const title = document.getElementById("reminder-ask-title");
  if (title) {
    title.textContent = tr(reminderAskPhase === "dates"
      ? "Reminders are on. When is each one due?"
      : reminderAskPhase === "blocked"
        ? "Reminders can't reach you yet"
        : "Want a nudge on the day payments are due?");
  }
}

function reminderAskShowDates(rows) {
  const host = document.getElementById("reminder-ask-rows");
  if (!host) return;
  host.innerHTML = rows.map((r, i) => `
    <label class="reminder-ask-row">
      <span class="reminder-ask-name">${escapeHtml(r.name)}</span>
      <input type="number" min="1" max="31" step="1" inputmode="numeric" placeholder="${tr("Day")}"
        data-kind="${r.kind}" data-id="${escapeHtml(r.id)}" aria-label="${tr("Day of the month {name} is due", { name: escapeHtml(r.name) })}" />
    </label>`).join("");
  reminderAskPhase = "dates";
  renderReminderAsk();
  setTimeout(() => host.querySelector("input")?.focus(), 60);
}

document.getElementById("reminder-ask-yes")?.addEventListener("click", async (e) => {
  const btn = e.currentTarget;
  btn.disabled = true;
  const ok = await scheduleNativeReminders({ ask: true });
  btn.disabled = false;
  reminderAskGranted = ok;
  if (!ok) {
    reminderAskPhase = "blocked";
    state.reminderAskDone = true;
    save();
    renderReminderAsk();
    renderReminderPrefs();
    return;
  }
  renderReminderPrefs();
  const rows = reminderAskUndated();
  if (!rows.length) {
    reminderAskFinish();
    toast(tr("Reminders are on — 9am on each due date."));
    return;
  }
  reminderAskShowDates(rows);
});

document.getElementById("reminder-ask-no")?.addEventListener("click", () => {
  reminderAskFinish();
  toast(tr("No reminders. You can turn them on in Settings → Reminders."));
});
document.getElementById("reminder-ask-later")?.addEventListener("click", reminderAskFinish);
document.getElementById("reminder-ask-ok")?.addEventListener("click", reminderAskFinish);

document.getElementById("reminder-ask-dates")?.addEventListener("submit", (e) => {
  e.preventDefault();
  let set = 0;
  e.currentTarget.querySelectorAll("input[data-id]").forEach((input) => {
    const day = Math.round(Number(input.value));
    if (!Number.isFinite(day) || day < 1 || day > 31) return;
    const list = input.dataset.kind === "debt" ? state.debts : state.expenses;
    const row = list.find((x) => x.id === input.dataset.id);
    if (!row) return;
    if (input.dataset.kind === "debt") row.dueDay = day;
    else row.day = day;
    set += 1;
  });
  reminderAskFinish(); // saves, which reschedules with the new dates
  renderAll();
  toast(set
    ? trn(set, "{n} reminder set — 9am on the day.", "{n} reminders set — 9am on the day.")
    : tr("Reminders are on. Add a due day to a bill or debt any time."));
});

/* ---------- First-run setup (1.103.0) ----------

   A brand-new vault gets a full-page setup, one question per page, right
   after the passcode screen (which is its step 1). It replaced a skippable
   three-question popup. There is no Skip and it can't be closed — Escape and
   Android's back go back one page — but every page takes a one-tap "none"
   answer ("No fixed income", "No fixed bills", "I don't owe anything",
   "Not now"), so it is never a wall. Only three things need typing: the
   passcode, a name, and what comes in (or "No fixed income").

   What you type becomes ordinary records the moment a page is confirmed: an
   income row, Monthly bills, debts, a savings goal, wallets, the split
   name and transfer details. The ids each page made live in state.onboard,
   so going Back and changing an answer replaces those records instead of
   adding twins, and closing the app mid-way resumes on the same page. No
   scratch format, nothing to reconcile.

   state.onboard (vault, never CSV: it is this device's setup progress):
     null              a vault from before 1.103.0, or a restored one: never
                       sees the setup; may get the "Finish setting up" card
     { done: false }   a fresh vault mid-setup: resumes after unlock
     { done: true }    finished (or restored over): nothing more to show

   Permissions are asked here with a reason and never block: each card is
   Allow / Not now, and an OS refusal is an answer too. Bank account details
   are optional (App Store 5.1.1). Setup never starts the Pro trial. */

const ONBOARD_DEBT_MAX = 5;

// Two numbers per debt instead of the Debts tab's seven. Everything else
// comes from the type, modelled the way the contract actually works:
//   - cards, personal loans and PTPTN are balances that accrue on what's left,
//     at the same typical rates the Debts form's "Not sure of your rate?"
//     picker offers (card at the 18% cap, so the first date is never rosier
//     than the truth);
//   - BNPL and car hire purchase are fixed instalments with the charge already
//     inside them (BNPL is 0%; Malaysian HP interest is flat and baked into
//     the instalment), so what's left to pay is simply instalments × months.
const ONBOARD_DEBTS = {
  card:     { name: "Credit card",   kind: "standard",    apr: 18,  owe: "Statement balance", note: "18% assumed" },
  bnpl:     { name: "BNPL",          kind: "installment", apr: 0,   owe: "Left to pay",       note: "0% instalments" },
  ptptn:    { name: "PTPTN",         kind: "standard",    apr: 1,   owe: "Still owe",         note: "1% ujrah assumed" },
  car:      { name: "Car loan",      kind: "installment", apr: 0,   owe: "Left to pay",       note: "Fixed instalments" },
  personal: { name: "Personal loan", kind: "standard",    apr: 10,  owe: "Still owe",         note: "10% assumed" },
};
const SETUP_BILLS = {
  rent: "Rent", tnb: "TNB", water: "Water", phone: "Phone", internet: "Internet",
  astro: "Astro", insurance: "Insurance", other: "",
};
const SETUP_GOALS = { emergency: "Emergency fund", raya: "Raya", travel: "Travel", wedding: "Wedding", own: "" };
const SETUP_PAGES_ALL = ["name", "passcode", "income", "bills", "debts", "goal", "wallets", "payback", "perms", "kira", "plan"];
const SETUP_ANSWERS = ["passcode", "income", "bills", "debts", "goal", "wallets", "payback", "reminders", "alerts", "backup", "kira"];

// The e2e suite sets this false so the hundreds of fresh vaults it makes
// aren't held behind the setup; its own setup checks turn it back on.
function setupEnabled() { return window.DUITFUL_SETUP !== false; }
function setupDialog() { return document.getElementById("setup-dialog"); }
function setupActive() { const d = setupDialog(); return !!(d && d.open); }

function emptyOnboard() {
  return { step: "name", done: false, ids: { income: "", bills: [], debts: [], goal: "", wallets: [] }, a: {} };
}
function coerceOnboard(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const ids = raw.ids && typeof raw.ids === "object" ? raw.ids : {};
  const one = (v) => (typeof v === "string" ? v.slice(0, 60) : "");
  const list = (v) => (Array.isArray(v) ? v.filter((x) => typeof x === "string" && x).map((x) => x.slice(0, 60)).slice(0, 40) : []);
  const a = {};
  if (raw.a && typeof raw.a === "object") {
    for (const k of SETUP_ANSWERS) if (typeof raw.a[k] === "string" && raw.a[k]) a[k] = raw.a[k].slice(0, 12);
  }
  return {
    step: SETUP_PAGES_ALL.includes(raw.step) ? raw.step : "name",
    done: !!raw.done,
    ids: { income: one(ids.income), bills: list(ids.bills), debts: list(ids.debts), goal: one(ids.goal), wallets: list(ids.wallets) },
    a,
  };
}

/* Which helpers this device can offer on the permissions page. */
function setupBackupId() {
  const p = typeof nativePlatform === "function" ? nativePlatform() : "";
  if (p === "ios") {
    const ic = window.ICloudSync;
    return ic && ic.isConfigured() && !(ic.isWeb && ic.isWeb()) ? "icloud" : "";
  }
  const ds = window.DriveSync;
  return ds && ds.isConfigured() && !(ds.isHidden && ds.isHidden()) ? "drive" : "";
}
function setupPermKinds() {
  const out = [];
  if (typeof isNative === "function" && isNative()) out.push("reminders");
  if (typeof captureShareAllowed === "function" && captureShareAllowed()) out.push("alerts");
  if (setupBackupId()) out.push("backup");
  return out;
}
// "Get started" leaves the vault open (no passcode): the setup then asks for
// one right after the name. Someone who chose "Set a passcode" on the lock
// screen never sees that page; once set, it stays in the list so the step
// count holds after a resume.
function setupNeedsPasscodePage() {
  const open = typeof vaultIsOpen === "function" && vaultIsOpen();
  return open || !!(state && state.onboard && state.onboard.a && state.onboard.a.passcode === "set");
}
// "Get more with Kira" is for people on Free: anyone who already has Pro, a
// trial or AI+ (a restored purchase, say) never sees it. Once answered it
// stays in the list, so a trial started there doesn't shrink the count.
function setupNeedsKiraPage() {
  const tier = typeof kiraTier === "function" ? kiraTier() : "free";
  return tier === "free" || !!(state && state.onboard && state.onboard.a && state.onboard.a.kira);
}
function setupPages({ passcode } = {}) {
  const withPass = passcode === undefined ? setupNeedsPasscodePage() : !!passcode;
  const withKira = setupNeedsKiraPage();
  return SETUP_PAGES_ALL.filter((p) => (p !== "perms" || setupPermKinds().length) && (p !== "passcode" || withPass) && (p !== "kira" || withKira));
}
// The lock screen is step 1.
function setupTotalSteps(opts) { return setupPages(opts).length + 1; }
function setupProgressHtml(el, fill, x, n) {
  if (el) el.textContent = tr("Step {x} of {n}", { x, n });
  if (fill) fill.style.width = `${Math.round((x / n) * 1000) / 10}%`;
}

let setupList = [];
let setupPage = "";
let setupHydrated = {};
let setupClosing = false;
let setupBackHandle = null;
let setupGoal = "";
let setupWalletSel = [];
let setupPay = "duitnow";
let setupBillRowN = 0;
let onboardDebtRows = 0;

function setupState() { return state && state.onboard; }
function setupShouldResume() {
  return setupEnabled() && !!state && !!state.onboard && !state.onboard.done;
}
function setupCur() { return typeof currentCurrency === "function" ? currentCurrency() : "RM"; }
function setupCurLabel() { const c = setupCur(); return c === "MYR" ? "RM" : c; }
function setupMoney(v) {
  const n = Math.round((Number(v) || 0) * 100) / 100;
  return Number.isFinite(n) && n > 0 && n <= 100000000 ? n : 0;
}
function setupDay(v) {
  const d = Math.round(Number(v));
  return Number.isFinite(d) && d >= 1 && d <= 31 ? d : null;
}
function setupSplit() {
  if (!state.split && typeof emptySplit === "function") state.split = emptySplit();
  return state.split;
}
function setupText(v, max) { return String(v == null ? "" : v).replace(/\s+/g, " ").trim().slice(0, max); }

/* ---------- open, close, resume ---------- */

function openSetup() {
  if (!setupShouldResume() || typeof aesKey === "undefined" || !aesKey) return false;
  const dlg = setupDialog();
  if (!dlg) return false;
  setupList = setupPages();
  setupHydrated = {};
  // A saved page that has since dropped out of the list (the Kira page once
  // Pro was restored, say) resumes on the next page still listed.
  const step = state.onboard.step;
  const at = SETUP_PAGES_ALL.indexOf(step);
  const resume = setupList.includes(step) ? step
    : setupList.find((p) => SETUP_PAGES_ALL.indexOf(p) >= at) || setupList[0];
  setupShow(resume, { restore: true });
  if (!dlg.open) dlg.showModal();
  document.body.classList.add("setup-open");
  setupBindBack();
  return true;
}
// Fires only after a fresh start (Get started / Create passcode). Checked
// again when the timer fires: a restore in the meantime marks it done.
function maybeOpenGuideAfterSetup() {
  if (!setupShouldResume()) return;
  setTimeout(() => { if (setupShouldResume() && !setupActive()) openSetup(); }, 250);
}
function setupCloseQuiet() {
  const dlg = setupDialog();
  setupUnbindBack();
  document.body.classList.remove("setup-open");
  if (dlg && dlg.open) { setupClosing = true; dlg.close(); }
}
// The app relocked (away > 10 s with a passcode): the page goes with the
// key and comes back on the same step after unlock.
function setupCloseForLock() { setupCloseQuiet(); }
// A restore replaced the vault: someone bringing data back is not new.
function setupMarkRestored() {
  if (state && state.onboard && !state.onboard.done) state.onboard.done = true;
  setupCloseQuiet();
}

function setupBindBack() {
  const App = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.App;
  if (!App || typeof App.addListener !== "function" || setupBackHandle) return;
  try { setupBackHandle = App.addListener("backButton", () => setupGoBack()); } catch { setupBackHandle = null; }
}
function setupUnbindBack() {
  const h = setupBackHandle;
  setupBackHandle = null;
  if (!h) return;
  Promise.resolve(h).then((x) => { if (x && typeof x.remove === "function") x.remove(); }).catch(() => {});
}

(function wireSetupDialog() {
  const dlg = setupDialog();
  if (!dlg) return;
  // Escape and the browser's back gesture: one page back, never closed.
  dlg.addEventListener("cancel", (e) => { e.preventDefault(); setupGoBack(); });
  // Chrome lets a second cancel through without a fresh user action; any
  // close we didn't ask for puts the page straight back.
  dlg.addEventListener("close", () => {
    if (setupClosing) { setupClosing = false; return; }
    setTimeout(() => {
      if (!dlg.open && typeof aesKey !== "undefined" && aesKey && setupShouldResume()) {
        try { dlg.showModal(); document.body.classList.add("setup-open"); } catch {}
      }
    }, 0);
  });
})();

/* ---------- pages ---------- */

const SETUP_KIRA = { name: "happy", passcode: "happy", income: "happy", bills: "proud", debts: "happy", goal: "proud", wallets: "happy", payback: "happy", perms: "proud", kira: "happy" };

function setupKira(page) {
  if (typeof kiraSvg !== "function") return;
  const slot = document.querySelector(`#setup-dialog [data-setup-page="${page}"] .setup-kira`);
  if (!slot) return;
  if (page === "plan") {
    const free = document.getElementById("onboard-free");
    const party = !!free && !free.hidden && !free.classList.contains("is-stuck");
    if (party && typeof kiraCelebrate === "function") { kiraCelebrate(slot); return; }
    slot.dataset.mood = "proud";
    slot.innerHTML = kiraSvg("proud", { moment: true });
    return;
  }
  const mood = SETUP_KIRA[page] || "happy";
  slot.dataset.mood = mood;
  slot.innerHTML = kiraSvg(mood, { moment: true, wave: page === "name" });
}

const SETUP_NONE = {
  income: "No fixed income",
  bills: "No fixed bills",
  debts: "I don't owe anything",
  goal: "Not now",
  payback: "Not now",
};

function setupError(msg, focusEl) {
  const err = document.getElementById("setup-error");
  if (err) { err.textContent = msg; err.hidden = !msg; }
  if (msg && focusEl && typeof focusEl.focus === "function") setTimeout(() => focusEl.focus(), 30);
  return false;
}

function setupSyncFoot() {
  const next = document.getElementById("setup-next");
  const none = document.getElementById("setup-none");
  if (next) {
    next.textContent = setupPage === "plan" ? tr("Start using Duitful")
      : setupPage === "kira" && setupTier() === "free" ? tr("Continue with Free") : tr("Continue");
  }
  if (none) {
    // The "none" answer shows while nothing has been entered on the page;
    // once something is, Continue is the answer.
    const label = SETUP_NONE[setupPage];
    none.hidden = !label || setupPageHasInput();
    if (label) none.textContent = tr(label);
  }
}
function setupPageHasInput() {
  const v = (id) => (document.getElementById(id)?.value || "").trim();
  if (setupPage === "income") return !!v("setup-income");
  if (setupPage === "bills") return !!document.querySelector("#setup-bill-rows .setup-bill");
  if (setupPage === "debts") return !!document.querySelector("#onboard-debt-rows .onboard-debt");
  if (setupPage === "goal") return !!setupGoal;
  if (setupPage === "payback") return !!(v("setup-duitnow") || v("setup-acct") || v("setup-acct-name"));
  return false;
}

function setupShow(page, { restore = false } = {}) {
  const idx = Math.max(0, setupList.indexOf(page));
  setupPage = setupList[idx];
  document.querySelectorAll("#setup-dialog .setup-page").forEach((el) => {
    el.hidden = el.dataset.setupPage !== setupPage;
  });
  setupProgressHtml(document.getElementById("setup-step-text"), document.getElementById("setup-bar-fill"), idx + 2, setupList.length + 1);
  const back = document.getElementById("setup-back");
  if (back) back.hidden = idx === 0;
  setupError("");
  document.querySelectorAll("#setup-dialog [data-setup-cur]").forEach((el) => { el.textContent = setupCurLabel(); });
  if (!setupHydrated[setupPage]) { setupHydrate(setupPage); setupHydrated[setupPage] = true; }
  if (setupPage === "plan") setupRenderPlan();
  if (setupPage === "passcode") setupSyncPasscode();
  if (setupPage === "perms") setupRenderPerms();
  if (setupPage === "kira") setupRenderKiraPage();
  if (setupPage === "wallets") setupRenderWallets();
  if (setupPage === "debts") onboardSyncDebtStep();
  setupSyncFoot();
  setupKira(setupPage);
  const dlg = setupDialog();
  if (dlg) dlg.setAttribute("aria-labelledby", `setup-title-${setupPage}`);
  const body = document.getElementById("setup-body");
  if (body) body.scrollTop = 0;
  const o = setupState();
  if (o && o.step !== setupPage) { o.step = setupPage; save(); }
  // A typed answer gets the keyboard; every other page starts on its title so
  // a screen reader reads the question first.
  const focusId = setupPage === "name" ? "setup-name" : setupPage === "income" ? "setup-income"
    : setupPage === "passcode" && vaultIsOpen() ? "setup-pass" : `setup-title-${setupPage}`;
  setTimeout(() => {
    const el = document.getElementById(focusId);
    if (el && setupActive()) { try { el.focus({ preventScroll: true }); } catch { el.focus(); } }
  }, restore ? 120 : 60);
}

function setupGoBack() {
  if (!setupActive()) return;
  const idx = setupList.indexOf(setupPage);
  if (idx > 0) setupShow(setupList[idx - 1]);
}
function setupGoNext() {
  const idx = setupList.indexOf(setupPage);
  if (idx >= 0 && idx < setupList.length - 1) setupShow(setupList[idx + 1]);
}

/* Each page starts from what is already saved, so Back shows the answer
   given and a resumed setup shows what was typed before the app closed. */
function setupHydrate(page) {
  const o = setupState();
  if (!o) return;
  if (page === "name") {
    const el = document.getElementById("setup-name");
    if (el) el.value = setupText(state.split && state.split.me, 40);
    setupRenderLang();
    // Starts on what this device already uses (System unless changed).
    if (typeof applyTheme === "function" && typeof currentThemeChoice === "function") applyTheme(currentThemeChoice());
  } else if (page === "income") {
    const sel = document.getElementById("setup-payday");
    if (sel) {
      sel.innerHTML = `<option value="">${escapeHtml(tr("Not sure"))}</option>`
        + Array.from({ length: 31 }, (_, i) => `<option value="${i + 1}">${i + 1}</option>`).join("");
    }
    const row = o.ids.income && state.income.find((r) => r.id === o.ids.income);
    const amt = document.getElementById("setup-income");
    if (amt) amt.value = row ? String(row.amount) : "";
    if (sel) sel.value = row && row.day ? String(row.day) : "";
  } else if (page === "bills") {
    const wrap = document.getElementById("setup-bill-rows");
    if (wrap) wrap.innerHTML = "";
    for (const id of o.ids.bills) {
      const e = state.expenses.find((x) => x.id === id);
      if (e) setupAddBillRow("", { name: e.name, amount: e.amount, day: e.day });
    }
    setupSyncBillChips();
  } else if (page === "debts") {
    const wrap = document.getElementById("onboard-debt-rows");
    if (wrap) wrap.innerHTML = "";
    for (const id of o.ids.debts) {
      const d = state.debts.find((x) => x.id === id);
      if (!d) continue;
      // The type isn't stored on the debt (it is an ordinary record); the
      // rate and the instalment shape say which chip made it.
      const type = d.kind === "installment" ? (d.name === tr("Car loan") ? "car" : "bnpl")
        : Number(d.apr) === 18 ? "card" : Number(d.apr) === 1 ? "ptptn" : "personal";
      onboardAddDebtRow(type, { name: d.name, balance: d.balance, monthly: d.minPayment, day: d.dueDay, focus: false });
    }
  } else if (page === "goal") {
    const g = o.ids.goal && state.savings.find((x) => x.id === o.ids.goal);
    setupGoal = g ? (Object.keys(SETUP_GOALS).find((k) => SETUP_GOALS[k] && tr(SETUP_GOALS[k]) === g.name) || "own") : "";
    setupSyncGoal({ name: g ? g.name : "", target: g ? g.target : "" });
  } else if (page === "wallets") {
    const mine = o.ids.wallets.map((id) => (typeof walletById === "function" ? walletById(id) : null)).filter(Boolean);
    setupWalletSel = mine
      .map((w) => ({ key: w.provider || (w.type === "cash" ? "cash" : ""), opening: w.opening ? String(w.opening) : "" }))
      .filter((x) => x.key && setupWalletInfo(x.key));
    // Cash is picked to begin with: most people carry some.
    if (!setupWalletSel.length) setupWalletSel = [{ key: "cash", opening: "" }];
  } else if (page === "payback") {
    setupFillBanks();
    const rows = typeof coerceSplitPayRows === "function" ? coerceSplitPayRows(state.split && state.split.payTo) : [];
    const duit = rows.find((r) => /duitnow/i.test(r.label));
    const v = (id, x) => { const el = document.getElementById(id); if (el) el.value = x || ""; };
    if (duit || !rows.length) {
      setupPay = "duitnow";
      v("setup-duitnow", duit ? duit.value : "");
    } else {
      setupPay = "bank";
      const bank = rows[0];
      const nameRow = rows[1];
      v("setup-acct", bank.value);
      v("setup-acct-name", nameRow ? nameRow.value : "");
      const sel = document.getElementById("setup-bank");
      if (sel) {
        const opt = [...sel.options].find((op) => op.textContent === bank.label);
        sel.value = opt ? opt.value : "other";
      }
    }
    setupSyncPay();
  }
}

/* ---------- 1. Name (and language) ---------- */

function setupRenderLang() {
  const host = document.getElementById("setup-lang");
  if (!host || !window.I18N || !Array.isArray(I18N.langs)) return;
  const cur = I18N.lang;
  host.innerHTML = I18N.langs.map((l) => `<button type="button" class="onboard-chip setup-lang-chip" data-setup-lang="${escapeHtml(l.code)}" aria-pressed="${l.code === cur ? "true" : "false"}" translate="no" lang="${escapeHtml(l.htmlLang || l.code)}">${escapeHtml(l.nativeName)}</button>`).join("");
}
function setupConfirmName() {
  const el = document.getElementById("setup-name");
  const name = setupText(el && el.value, 40);
  if (!name) return setupError(tr("Type a first name or nickname."), el);
  const s = setupSplit();
  if (s) { s.me = name; s.meAsked = true; }
  return true;
}

/* ---------- 1b. Passcode (only after "Get started") ---------- */

function setupSyncPasscode() {
  const open = vaultIsOpen();
  const fields = document.getElementById("setup-pass-fields");
  const done = document.getElementById("setup-pass-done");
  if (fields) fields.hidden = !open;
  if (done) done.hidden = open;
  ["setup-pass", "setup-pass2"].forEach((id) => { const el = document.getElementById(id); if (el) el.value = ""; });
}
// The same rules and words as the lock screen's own setup, then Settings'
// re-key (new salt, new key, no-passcode flag cleared). Never a second path.
async function setupConfirmPasscode() {
  if (!vaultIsOpen()) return true;
  const a = document.getElementById("setup-pass");
  const b = document.getElementById("setup-pass2");
  const pass = a ? a.value : "";
  if (pass === OPEN_PASSCODE) return setupError(tr("0000 can't be a passcode. Pick another."), a);
  if (!/^\d+$/.test(pass)) return setupError(tr("Numbers only"), a);
  if (pass.length < 4) return setupError(tr("Min 4 digits"), a);
  if (pass !== (b ? b.value : "")) return setupError(tr("Passcodes don't match"), b);
  try {
    await rekeyVault(pass);
  } catch {
    return setupError(tr("Couldn't do that just now. You can try again in Settings."), a);
  }
  setupState().a.passcode = "set";
  if (a) a.value = "";
  if (b) b.value = "";
  if (typeof maybeOfferBiometric === "function") maybeOfferBiometric(pass);
  return true;
}

/* ---------- 2. Income ---------- */

function setupConfirmIncome(none) {
  const o = setupState();
  const prior = o.ids.income ? state.income.find((r) => r.id === o.ids.income) : null;
  if (none) {
    if (prior) state.income = state.income.filter((r) => r.id !== prior.id);
    o.ids.income = "";
    o.a.income = "none";
    return true;
  }
  const el = document.getElementById("setup-income");
  const amount = setupMoney(el && el.value);
  if (!amount) return setupError(tr("Type what comes in each month, or tap No fixed income."), el);
  const day = setupDay(document.getElementById("setup-payday")?.value);
  if (prior) Object.assign(prior, { amount, day });
  else {
    // The same shape as a Monthly income row, repeating next month like the
    // Monthly form's default.
    const row = { id: uid(), name: tr("Salary"), amount, month: currentMonthISO(), day, repeatNext: true };
    state.income.push(row);
    o.ids.income = row.id;
  }
  o.a.income = "set";
  return true;
}

/* ---------- 3. Monthly bills ---------- */

function setupAddBillRow(type, fill) {
  const wrap = document.getElementById("setup-bill-rows");
  if (!wrap) return;
  const n = ++setupBillRowN;
  const name = fill ? fill.name : (SETUP_BILLS[type] ? tr(SETUP_BILLS[type]) : "");
  const row = document.createElement("div");
  row.className = "onboard-debt setup-bill";
  row.dataset.bill = type || "";
  row.innerHTML = `
    <div class="onboard-debt-head">
      <input type="text" class="onboard-debt-name setup-bill-name" aria-label="${escapeHtml(tr("Bill name"))}" placeholder="${escapeHtml(tr("Bill name"))}" value="${escapeHtml(name)}" maxlength="60" autocomplete="off" />
      <button type="button" class="onboard-debt-remove" data-setup-remove aria-label="${escapeHtml(tr("Remove {name}", { name: name || tr("Bill") }))}">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>
      </button>
    </div>
    <div class="onboard-debt-fields">
      <label class="onboard-debt-field">
        <span class="onboard-debt-label" id="sb-amt-${n}">${escapeHtml(tr("Monthly amount"))}</span>
        <span class="onboard-field onboard-field-sm">
          <span class="onboard-cur">${escapeHtml(setupCurLabel())}</span>
          <input type="number" class="setup-bill-amount" aria-labelledby="sb-amt-${n}" inputmode="decimal" step="0.01" min="0" placeholder="0.00" autocomplete="off" value="${fill && fill.amount ? escapeHtml(String(fill.amount)) : ""}" />
        </span>
      </label>
      <label class="onboard-debt-field">
        <span class="onboard-debt-label" id="sb-day-${n}">${escapeHtml(tr("Due day (optional)"))}</span>
        <input type="number" class="setup-day" aria-labelledby="sb-day-${n}" inputmode="numeric" min="1" max="31" step="1" placeholder="1–31" autocomplete="off" value="${fill && fill.day ? escapeHtml(String(fill.day)) : ""}" />
      </label>
    </div>`;
  wrap.appendChild(row);
  if (!fill) setTimeout(() => row.querySelector(type === "other" ? ".setup-bill-name" : ".setup-bill-amount")?.focus(), 60);
  setupSyncBillChips();
}
function setupSyncBillChips() {
  const have = new Set([...document.querySelectorAll("#setup-bill-rows .setup-bill")].map((r) => r.dataset.bill));
  document.querySelectorAll("#setup-dialog [data-setup-bill]").forEach((b) => {
    const t = b.dataset.setupBill;
    b.disabled = t !== "other" && have.has(t);
  });
}
function setupConfirmBills(none) {
  const o = setupState();
  const drop = new Set(o.ids.bills);
  if (none) {
    state.expenses = state.expenses.filter((e) => !drop.has(e.id));
    o.ids.bills = [];
    o.a.bills = "none";
    const wrap = document.getElementById("setup-bill-rows");
    if (wrap) wrap.innerHTML = "";
    return true;
  }
  const rows = [...document.querySelectorAll("#setup-bill-rows .setup-bill")];
  if (!rows.length) return setupError(tr("Tap a bill you pay, or tap No fixed bills."), document.querySelector("#setup-dialog [data-setup-bill]"));
  const bills = [];
  for (const row of rows) {
    const amountEl = row.querySelector(".setup-bill-amount");
    const amount = setupMoney(amountEl?.value);
    if (!amount) return setupError(tr("Add an amount to each bill, or remove it."), amountEl);
    const nameEl = row.querySelector(".setup-bill-name");
    const name = setupText(nameEl?.value, 60);
    if (!name) return setupError(tr("Give the bill a name."), nameEl);
    bills.push({ name, amount, day: setupDay(row.querySelector(".setup-day")?.value) });
  }
  state.expenses = state.expenses.filter((e) => !drop.has(e.id));
  const m = currentMonthISO();
  o.ids.bills = bills.map((b) => {
    const e = { id: uid(), name: b.name, amount: b.amount, month: m, day: b.day, repeatNext: true };
    state.expenses.push(e);
    return e.id;
  });
  o.a.bills = "set";
  return true;
}

/* ---------- 4. Debts ---------- */

function onboardAddDebtRow(type, fill) {
  const spec = ONBOARD_DEBTS[type];
  const wrap = document.getElementById("onboard-debt-rows");
  if (!spec || !wrap) return;
  if (wrap.children.length >= ONBOARD_DEBT_MAX) return;
  const n = ++onboardDebtRows;
  const row = document.createElement("div");
  row.className = "onboard-debt";
  row.dataset.type = type;
  const name = fill && fill.name ? fill.name : tr(spec.name);
  const val = (x) => (x ? escapeHtml(String(x)) : "");
  // Visible labels: two amounts side by side are easy to swap, and swapping
  // them is the difference between a 3-year and a 30-year answer.
  row.innerHTML = `
    <div class="onboard-debt-head">
      <input type="text" class="onboard-debt-name" aria-label="${escapeHtml(tr("Debt name"))}" value="${escapeHtml(name)}" maxlength="60" autocomplete="off" />
      <span class="onboard-debt-rate">${escapeHtml(tr(spec.note))}</span>
      <button type="button" class="onboard-debt-remove" data-onboard="remove-debt" aria-label="${escapeHtml(tr("Remove {name}", { name }))}">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>
      </button>
    </div>
    <div class="onboard-debt-fields">
      <label class="onboard-debt-field">
        <span class="onboard-debt-label" id="od-owe-${n}">${escapeHtml(tr(spec.owe))}</span>
        <span class="onboard-field onboard-field-sm">
          <span class="onboard-cur">${escapeHtml(setupCurLabel())}</span>
          <input type="number" class="onboard-debt-balance" aria-labelledby="od-owe-${n}" inputmode="decimal" step="0.01" min="0" placeholder="0.00" autocomplete="off" value="${val(fill && fill.balance)}" />
        </span>
      </label>
      <label class="onboard-debt-field">
        <span class="onboard-debt-label" id="od-pay-${n}">${escapeHtml(tr("Pay monthly"))}</span>
        <span class="onboard-field onboard-field-sm">
          <span class="onboard-cur">${escapeHtml(setupCurLabel())}</span>
          <input type="number" class="onboard-debt-monthly" aria-labelledby="od-pay-${n}" inputmode="decimal" step="0.01" min="0" placeholder="0.00" autocomplete="off" value="${val(fill && fill.monthly)}" />
        </span>
      </label>
      <label class="onboard-debt-field">
        <span class="onboard-debt-label" id="od-day-${n}">${escapeHtml(tr("Due day (optional)"))}</span>
        <input type="number" class="setup-day onboard-debt-day" aria-labelledby="od-day-${n}" inputmode="numeric" min="1" max="31" step="1" placeholder="1–31" autocomplete="off" value="${val(fill && fill.day)}" />
      </label>
    </div>`;
  wrap.appendChild(row);
  if (!fill || fill.focus !== false) setTimeout(() => row.querySelector(".onboard-debt-balance")?.focus(), 60);
  onboardSyncDebtStep();
}

function onboardSyncDebtStep() {
  const wrap = document.getElementById("onboard-debt-rows");
  const count = wrap ? wrap.children.length : 0;
  const note = document.getElementById("onboard-debt-note");
  if (note) note.hidden = !wrap || !wrap.querySelector('[data-type="card"], [data-type="ptptn"], [data-type="personal"]');
  const full = count >= ONBOARD_DEBT_MAX;
  document.querySelectorAll("#setup-dialog [data-onboard-debt]").forEach((b) => { b.disabled = full; });
  if (setupPage === "debts") setupSyncFoot();
}

function setupConfirmDebts(none) {
  const o = setupState();
  const drop = new Set(o.ids.debts);
  if (none) {
    state.debts = state.debts.filter((d) => !drop.has(d.id));
    o.ids.debts = [];
    o.a.debts = "none";
    const wrap = document.getElementById("onboard-debt-rows");
    if (wrap) wrap.innerHTML = "";
    onboardSyncDebtStep();
    return true;
  }
  const rows = [...document.querySelectorAll("#onboard-debt-rows .onboard-debt")];
  if (!rows.length) return setupError(tr("Tap a debt to add it, or tap I don't owe anything."), document.querySelector("#setup-dialog [data-onboard-debt]"));
  const made = [];
  for (const row of rows) {
    const spec = ONBOARD_DEBTS[row.dataset.type];
    if (!spec) continue;
    const balEl = row.querySelector(".onboard-debt-balance");
    const balance = setupMoney(balEl?.value);
    if (!balance) return setupError(tr("Add what you still owe, or remove it."), balEl);
    const monthly = setupMoney(row.querySelector(".onboard-debt-monthly")?.value);
    const name = setupText(row.querySelector(".onboard-debt-name")?.value, 60) || tr(spec.name);
    const dueDay = setupDay(row.querySelector(".onboard-debt-day")?.value);
    let debt;
    if (spec.kind === "installment" && monthly > 0) {
      const monthsLeft = Math.max(1, Math.ceil(balance / monthly));
      debt = {
        id: uid(), name, balance, apr: 0, minPayment: monthly, dueDay,
        kind: "installment", installment: monthly, monthsLeft, termMonths: monthsLeft,
      };
    } else {
      // An instalment plan with no instalment is not one; keep what was typed
      // as an ordinary balance so the payoff maths flags it rather than
      // inventing a payment.
      debt = { id: uid(), name, balance, apr: spec.apr, minPayment: monthly, dueDay, kind: "standard" };
    }
    // Same brand guess the Debts form makes from a typed name ("Atome",
    // "Maybank card"), so the row gets its logo tile like any other.
    try { Object.assign(debt, debtBrandFromForm({ get: () => "" }, name)); } catch {}
    made.push(debt);
  }
  state.debts = state.debts.filter((d) => !drop.has(d.id));
  state.debts.push(...made);
  o.ids.debts = made.map((d) => d.id);
  o.a.debts = "set";
  return true;
}

/* ---------- 5. Savings goal ---------- */

// Three months of the bills just entered: the usual first emergency fund.
function setupEmergencySuggestion() {
  const o = setupState();
  const bills = o ? o.ids.bills.reduce((s, id) => s + (Number(state.expenses.find((e) => e.id === id)?.amount) || 0), 0) : 0;
  return bills > 0 ? Math.round(bills * 3) : 0;
}
function setupSyncGoal(fill) {
  document.querySelectorAll("#setup-dialog [data-setup-goal]").forEach((b) => {
    b.setAttribute("aria-pressed", b.dataset.setupGoal === setupGoal ? "true" : "false");
  });
  const fields = document.getElementById("setup-goal-fields");
  if (fields) fields.hidden = !setupGoal;
  const nameEl = document.getElementById("setup-goal-name");
  const targetEl = document.getElementById("setup-goal-target");
  const hint = document.getElementById("setup-goal-hint");
  const suggest = setupGoal === "emergency" ? setupEmergencySuggestion() : 0;
  if (fill) {
    if (nameEl) nameEl.value = fill.name || (SETUP_GOALS[setupGoal] ? tr(SETUP_GOALS[setupGoal]) : "");
    if (targetEl) targetEl.value = fill.target ? String(fill.target) : (suggest ? String(suggest) : "");
  }
  if (hint) {
    hint.hidden = !suggest;
    if (suggest) hint.textContent = tr("Three months of your bills: {a}.", { a: fmtMoney(suggest) });
  }
}
function setupPickGoal(key) {
  // Tapping the picked goal again un-picks it, so "Not now" comes back.
  if (key === setupGoal) {
    setupGoal = "";
    setupSyncGoal(null);
    setupSyncFoot();
    return;
  }
  const prevAuto = SETUP_GOALS[setupGoal] ? tr(SETUP_GOALS[setupGoal]) : "";
  const nameEl = document.getElementById("setup-goal-name");
  const targetEl = document.getElementById("setup-goal-target");
  const typedName = nameEl && nameEl.value.trim() && nameEl.value !== prevAuto ? nameEl.value : "";
  const prevSuggest = setupGoal === "emergency" ? String(setupEmergencySuggestion()) : "";
  const typedTarget = targetEl && targetEl.value && targetEl.value !== prevSuggest ? targetEl.value : "";
  setupGoal = key;
  setupSyncGoal({ name: typedName, target: typedTarget });
  setupSyncFoot();
  setTimeout(() => document.getElementById(key === "own" && !typedName ? "setup-goal-name" : "setup-goal-target")?.focus(), 60);
}
function setupConfirmGoal(none) {
  const o = setupState();
  const prior = o.ids.goal ? state.savings.find((g) => g.id === o.ids.goal) : null;
  if (none) {
    if (prior) state.savings = state.savings.filter((g) => g.id !== prior.id);
    o.ids.goal = "";
    o.a.goal = "none";
    setupGoal = "";
    setupSyncGoal(null);
    return true;
  }
  if (!setupGoal) return setupError(tr("Pick a goal, or tap Not now."), document.querySelector("#setup-dialog [data-setup-goal]"));
  const nameEl = document.getElementById("setup-goal-name");
  const name = setupText(nameEl?.value, 60);
  if (!name) return setupError(tr("Give the goal a name."), nameEl);
  const targetEl = document.getElementById("setup-goal-target");
  const target = setupMoney(targetEl?.value);
  if (!target) return setupError(tr("How much do you want to save?"), targetEl);
  if (prior) Object.assign(prior, { name, target });
  else {
    // The same shape the Savings tab's form writes.
    const g = { id: uid(), createdAt: Date.now(), name, target, current: 0 };
    state.savings.push(g);
    o.ids.goal = g.id;
  }
  o.a.goal = "set";
  return true;
}

/* ---------- 6. Wallets ---------- */

function setupWalletLimit() {
  const pro = typeof isPro === "function" && isPro();
  return pro ? Infinity : (typeof FREE_WALLET_LIMIT === "number" ? FREE_WALLET_LIMIT : 3);
}
function setupWalletInfo(key) {
  if (key === "cash") return { name: tr("Cash"), type: "cash" };
  const b = typeof walletBrandById === "function" ? walletBrandById(key) : null;
  return b ? { name: b.name, type: b.type } : null;
}
function setupRenderWallets() {
  const rowsEl = document.getElementById("setup-wallet-rows");
  const chipsEl = document.getElementById("setup-wallet-chips");
  if (!rowsEl || !chipsEl) return;
  const focused = document.activeElement && document.activeElement.dataset ? (document.activeElement.dataset.setupWalletOpen || document.activeElement.dataset.setupWallet || "") : "";
  const limit = setupWalletLimit();
  const full = setupWalletSel.length >= limit;
  rowsEl.innerHTML = setupWalletSel.map((w, i) => {
    const info = setupWalletInfo(w.key) || { name: w.name || w.key };
    return `<div class="setup-wallet-row">
      <label class="setup-wallet-name" for="sw-open-${i}">${escapeHtml(info.name)}</label>
      <span class="onboard-field onboard-field-sm">
        <span class="onboard-cur">${escapeHtml(setupCurLabel())}</span>
        <input type="number" id="sw-open-${i}" data-setup-wallet-open="${escapeHtml(w.key)}" aria-label="${escapeHtml(tr("{name} balance (optional)", { name: info.name }))}" inputmode="decimal" step="0.01" placeholder="${escapeHtml(tr("Balance"))}" autocomplete="off" value="${escapeHtml(w.opening || "")}" />
      </span>
      <button type="button" class="onboard-debt-remove" data-setup-wallet-remove="${escapeHtml(w.key)}" aria-label="${escapeHtml(tr("Remove {name}", { name: info.name }))}">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>
      </button>
    </div>`;
  }).join("");
  const picked = new Set(setupWalletSel.map((w) => w.key));
  const brands = typeof walletBrands === "function" ? walletBrands() : [];
  const chip = (key, name) => {
    const on = picked.has(key);
    return `<button type="button" class="onboard-chip setup-wallet-chip" data-setup-wallet="${escapeHtml(key)}" aria-pressed="${on ? "true" : "false"}"${!on && full ? " disabled" : ""} translate="no">${escapeHtml(name)}</button>`;
  };
  const group = (type, label) => {
    const list = brands.filter((b) => b.type === type);
    return list.length
      ? `<div class="setup-wallet-group"><h3 class="setup-label" id="swg-${type}">${escapeHtml(tr(label))}</h3><div class="onboard-chips" role="group" aria-labelledby="swg-${type}">${list.map((b) => chip(b.id, b.name)).join("")}</div></div>`
      : "";
  };
  chipsEl.innerHTML = `<div class="setup-wallet-group"><div class="onboard-chips" role="group" aria-label="${escapeHtml(tr("Cash"))}">${chip("cash", tr("Cash"))}</div></div>`
    + group("bank", "Banks") + group("ewallet", "E-wallets");
  const count = document.getElementById("setup-wallet-count");
  if (count) {
    const pro = limit === Infinity;
    count.hidden = pro;
    // The limit shows before the wall: the same words as the Wallets card.
    if (!pro) count.textContent = tr("{u} of {l} free wallets used", { u: setupWalletSel.length, l: limit });
  }
  if (focused) {
    const back = chipsEl.querySelector(`[data-setup-wallet="${CSS.escape(focused)}"]`) || rowsEl.querySelector(`[data-setup-wallet-open="${CSS.escape(focused)}"]`);
    if (back) back.focus();
  }
}
function setupToggleWallet(key) {
  const i = setupWalletSel.findIndex((w) => w.key === key);
  if (i >= 0) setupWalletSel.splice(i, 1);
  else if (setupWalletSel.length < setupWalletLimit()) setupWalletSel.push({ key, opening: "" });
  setupError("");
  setupRenderWallets();
}
function setupConfirmWallets() {
  const o = setupState();
  if (!setupWalletSel.length) return setupError(tr("Pick at least one place your money sits."), document.querySelector("#setup-wallet-chips [data-setup-wallet]"));
  const drop = new Set(o.ids.wallets);
  state.wallets = (state.wallets || []).filter((w) => !drop.has(w.id));
  if (state.walletLast && drop.has(state.walletLast)) state.walletLast = "";
  const made = [];
  for (const w of setupWalletSel) {
    const info = setupWalletInfo(w.key);
    if (!info || typeof walletSave !== "function") continue;
    const opening = Number(w.opening);
    const res = walletSave({ name: info.name, type: info.type, provider: w.key, opening: Number.isFinite(opening) ? opening : 0, openingDate: todayISO() });
    if (res && res.wallet) made.push(res.wallet.id);
  }
  o.ids.wallets = made;
  o.a.wallets = made.length ? "set" : "none";
  return true;
}

/* ---------- 7. Get paid back ---------- */

function setupFillBanks() {
  const sel = document.getElementById("setup-bank");
  if (!sel) return;
  const banks = (typeof walletBrands === "function" ? walletBrands() : []).filter((b) => b.type === "bank");
  // The first bank picked on the wallets page leads.
  const o = setupState();
  const mine = (o ? o.ids.wallets : []).map((id) => (typeof walletById === "function" ? walletById(id) : null)).find((w) => w && w.type === "bank");
  sel.innerHTML = banks.map((b) => `<option value="${escapeHtml(b.id)}" translate="no">${escapeHtml(b.name)}</option>`).join("")
    + `<option value="other">${escapeHtml(tr("Other bank"))}</option>`;
  if (mine && mine.provider && banks.some((b) => b.id === mine.provider)) sel.value = mine.provider;
}
function setupSyncPay() {
  document.querySelectorAll("#setup-dialog [data-setup-pay]").forEach((b) => {
    const on = b.dataset.setupPay === setupPay;
    b.classList.toggle("active", on);
    b.setAttribute("aria-checked", on ? "true" : "false");
    b.tabIndex = on ? 0 : -1;
  });
  const d = document.getElementById("setup-pay-duitnow");
  const k = document.getElementById("setup-pay-bank");
  if (d) d.hidden = setupPay !== "duitnow";
  if (k) k.hidden = setupPay !== "bank";
}
function setupConfirmPayback(none) {
  const s = setupSplit();
  if (!s) return true;
  if (none) {
    s.payTo = [];
    s.payToEnabled = false;
    setupState().a.payback = "none";
    return true;
  }
  const v = (id) => setupText(document.getElementById(id)?.value, 40);
  let rows;
  if (setupPay === "duitnow") {
    const id = v("setup-duitnow");
    if (!id) return setupError(tr("Type your DuitNow ID, or tap Not now."), document.getElementById("setup-duitnow"));
    rows = [{ label: "DuitNow", value: id }];
  } else {
    const acct = v("setup-acct");
    if (!acct) return setupError(tr("Type your account number, or tap Not now."), document.getElementById("setup-acct"));
    const sel = document.getElementById("setup-bank");
    const label = sel && sel.value !== "other" ? sel.options[sel.selectedIndex]?.textContent || "" : tr("Bank");
    rows = [{ label: setupText(label, 20), value: acct }];
    const holder = v("setup-acct-name");
    if (holder) rows.push({ label: tr("Account name"), value: holder });
  }
  // Typing it is the opt-in, as with the split composer's once-only block.
  s.payTo = coerceSplitPayRows(rows);
  s.payToEnabled = s.payTo.length > 0;
  setupState().a.payback = "set";
  return true;
}

/* ---------- 8. Permissions ---------- */

function setupPermStatus(kind, text) {
  const card = document.querySelector(`#setup-dialog [data-setup-perm="${kind}"]`);
  const el = card && card.querySelector(".setup-perm-status");
  if (!el) return;
  el.textContent = text || "";
  el.hidden = !text;
}
function setupRenderPerms() {
  const kinds = setupPermKinds();
  const o = setupState();
  document.querySelectorAll("#setup-dialog [data-setup-perm]").forEach((card) => {
    const kind = card.dataset.setupPerm;
    card.hidden = !kinds.includes(kind);
    const ans = o.a[kind] || "";
    card.dataset.answer = ans;
  });
  const backup = setupBackupId();
  const title = document.getElementById("setup-backup-title");
  const body = document.getElementById("setup-backup-body");
  if (title) title.textContent = backup === "icloud" ? tr("Back up to iCloud") : tr("Back up to Google Drive");
  if (body) {
    body.textContent = typeof isPro === "function" && isPro()
      ? tr("Encrypted before it leaves the phone. Pro backs up after every change.")
      : tr("Encrypted before it leaves the phone. Backing up now is free; automatic backup comes with Pro.");
  }
  setupPermStatus("reminders", { on: tr("On. 9am on due days, 8:30pm for the check-in."), blocked: tr("Notifications are off for Duitful. Turn them on in your phone's Settings."), later: tr("Not now. Settings → Reminders turns them on.") }[o.a.reminders] || "");
  setupPermStatus("alerts", { on: tr("On. Alerts with an amount wait for you to check."), asked: tr("Turn on Duitful in the list Android opened, then come back."), later: tr("Not now. Settings → Bank alerts turns it on.") }[o.a.alerts] || "");
  setupPermStatus("backup", { on: tr("Backed up."), found: tr("This account already has a Duitful backup, so nothing was replaced. Settings → Cloud backup can restore it."), blocked: tr("Sign in to iCloud in the Settings app first."), later: tr("Not now. Settings → Cloud backup has it.") }[o.a.backup] || "");
  if (o.a.alerts === "asked" && typeof refreshCaptureAccess === "function") {
    refreshCaptureAccess().then((on) => {
      if (on && setupState() && setupState().a.alerts !== "on") { setupState().a.alerts = "on"; save(); if (setupPage === "perms") setupRenderPerms(); }
    }).catch(() => {});
  }
}
async function setupAllow(kind, btn) {
  const o = setupState();
  const endWork = btn && typeof beginWork === "function" ? beginWork(btn) : null;
  try {
    if (kind === "reminders") {
      state.reminders = { ...(state.reminders || {}), enabled: true };
      if (typeof coerceStreak === "function") {
        const st = coerceStreak(state.streak);
        st.enabled = true;
        st.reminder = true;
        state.streak = st;
      }
      state.reminderAskDone = true;
      const ok = typeof scheduleNativeReminders === "function" ? await scheduleNativeReminders({ ask: true }) : false;
      o.a.reminders = ok ? "on" : "blocked";
      if (typeof renderReminderPrefs === "function") renderReminderPrefs();
    } else if (kind === "alerts") {
      const NL = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.NotificationListener;
      try { if (NL && typeof NL.openSettings === "function") NL.openSettings(); } catch {}
      o.a.alerts = "asked";
    } else if (kind === "backup") {
      const id = setupBackupId();
      const api = id === "icloud" ? window.ICloudSync : window.DriveSync;
      if (!api) return;
      if (id === "icloud" && !api.isSignedIn()) { o.a.backup = "blocked"; return; }
      if (id === "drive" && !api.isSignedIn()) await api.signIn();
      // Never write over a backup that is already there: it is someone's data.
      let meta = null;
      try { meta = await api.getRemoteMeta(); } catch {}
      if (meta) { o.a.backup = "found"; return; }
      await runDriveUpload(id);
      o.a.backup = "on";
    }
  } catch (err) {
    setupError(tr("Couldn't do that just now. You can try again in Settings.") + (err && err.message ? ` ${err.message}` : ""));
  } finally {
    if (endWork) endWork();
    save();
    if (setupPage === "perms") setupRenderPerms();
  }
}
function setupLater(kind) {
  const o = setupState();
  o.a[kind] = "later";
  if (kind === "reminders") state.reminderAskDone = true;
  // The Home card asks once; this was that once.
  if (kind === "alerts") { try { localStorage.setItem("duitful-capture-intro-later", "1"); } catch {} }
  save();
  setupRenderPerms();
}
function setupConfirmPerms() {
  const o = setupState();
  // Not answering a card is "Not now".
  for (const k of setupPermKinds()) if (!o.a[k]) o.a[k] = "later";
  return true;
}
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && setupActive() && setupPage === "perms") setupRenderPerms();
});

/* ---------- 8b. Get more with Kira (Free only, 1.104.0) ----------
   What Pro and Kira AI+ add (kiraBenefits, the same list as the welcome's
   last card), then the same offer as the welcome (welcome2Offer): "Try
   free for 14 days" only where a trial is really on offer (phone app,
   never trialled, the server hasn't said it's used), started only by the
   tap; and a quiet "See Kira AI+" with the store's price. "Continue
   with Free" (the page's main button) is always the easy way on. */
function setupTier() { return typeof kiraTier === "function" ? kiraTier() : "free"; }
const SETUP_PLAN_NAMES = { free: "Free", trial: "Trial", pro_taste: "Pro", aiplus: "Kira AI+" };
function setupPlanName() {
  const t = setupTier();
  return t === "pro_taste" || t === "aiplus" ? SETUP_PLAN_NAMES[t] : tr(SETUP_PLAN_NAMES[t] || "Free");
}
function setupRenderKiraPage() {
  const free = setupTier() === "free";
  const offer = free && typeof welcome2Offer === "function" ? welcome2Offer() : "";
  const list = document.getElementById("setup-benefits");
  if (list) list.innerHTML = typeof kiraBenefitsHtml === "function" ? kiraBenefitsHtml() : "";
  const show = (id, on) => { const el = document.getElementById(id); if (el) el.hidden = !on; return el; };
  const days = typeof TRIAL_DAYS === "number" ? TRIAL_DAYS : 14;
  const trial = show("setup-kira-trial", offer === "try");
  if (trial) trial.textContent = tr("Try free for {n} days", { n: days });
  const note = show("setup-kira-note", offer === "try");
  if (note) note.textContent = tr("Pro and Kira chat for {n} days. Nothing is charged, and it ends by itself.", { n: days });
  // The AI+ link shows beside the trial too: AI+ is its own subscription.
  const price = free && typeof kiraAiPriceText === "function" ? kiraAiPriceText() : "";
  show("setup-kira-ai", !!price);
  const priceEl = document.getElementById("setup-kira-price");
  if (priceEl) priceEl.textContent = price ? tr("From {price}", { price }) : "";
  // Already on a plan (a trial started here, then Back): say which.
  const status = show("setup-kira-status", !free);
  if (status) status.textContent = tr("You're on {plan}.", { plan: setupPlanName() });
  setupSyncFoot();
}
// Set while the AI+ sheet's close moves the setup on; Continue with Free
// itself always records "free".
let setupKiraViaAi = false;
function setupConfirmKira() {
  const o = setupState();
  const tier = setupTier();
  if (setupKiraViaAi) o.a.kira = "ai";
  else if (tier === "free") o.a.kira = "free";
  else if (!o.a.kira) o.a.kira = tier === "trial" ? "trial" : "ai";
  setupKiraViaAi = false;
  return true;
}
// The paywall's own opt-in path; nothing starts without this tap.
function setupKiraTrial() {
  if (typeof startProTrial !== "function" || !startProTrial()) { setupRenderKiraPage(); return; }
  setupState().a.kira = "trial";
  save();
  setupConfirm(false);
}
// The AI+ sheet opens over the setup; whatever happens there, closing it
// moves the setup on.
function setupKiraAi() {
  const dlg = document.getElementById("ai-plus-dialog");
  if (typeof openAiPaywall !== "function" || !dlg) return;
  setupState().a.kira = "ai";
  save();
  openAiPaywall();
  if (!dlg.open) return;
  dlg.addEventListener("close", () => {
    if (!setupActive() || setupPage !== "kira") return;
    setupKiraViaAi = true;
    setupConfirm(false);
  }, { once: true });
}

/* ---------- 9. Your plan ---------- */

// A round, affordable nudge: about a tenth of what's left, in RM 50 steps,
// between RM 50 and RM 500. Enough to move the date visibly, small enough
// to be believable on a first day.
function onboardExtraSuggestion(left) {
  if (!(left >= 100)) return 0;
  return Math.min(500, Math.max(50, Math.round((left * 0.1) / 50) * 50));
}

let onboardResult = null;

function onboardDebtFreeLabel(months) {
  return formatMonthLabel(shiftMonth(currentMonthISO(), months - 1));
}

function setupFigures() {
  const o = setupState();
  const income = o.ids.income ? Number(state.income.find((r) => r.id === o.ids.income)?.amount) || 0 : 0;
  const bills = o.ids.bills.reduce((s, id) => s + (Number(state.expenses.find((e) => e.id === id)?.amount) || 0), 0);
  const debts = o.ids.debts.map((id) => state.debts.find((d) => d.id === id)).filter(Boolean);
  return { income, bills, debts };
}

function setupRenderPlan() {
  const { income, bills, debts } = setupFigures();
  const minSum = debts.reduce((s, d) => s + (Number(d.minPayment) || 0), 0);
  const extra = onboardExtraSuggestion(income - bills - minSum);
  onboardResult = { income, bills, debts, extra, extraOn: extra > 0 && Number(state.extraMonthly) === extra };
  onboardRenderResult();
  setupRenderChecklist();
}

function onboardRenderResult() {
  const r = onboardResult;
  if (!r) return;
  const extra = r.extraOn ? r.extra : 0;
  const minSum = r.debts.reduce((s, d) => s + (Number(d.minPayment) || 0), 0);
  const left = Math.max(0, r.income - r.bills - minSum - extra);
  const daysLeft = daysRemainingInMonth();
  const perDay = left > 0 ? tr("about {a} a day", { a: fmtMoney(left / daysLeft) }) : "";

  const freeWrap = document.getElementById("onboard-free");
  const leftWrap = document.getElementById("onboard-left-wrap");
  const explainEl = document.getElementById("onboard-explain");
  const hasDebts = r.debts.length > 0;
  if (freeWrap) freeWrap.hidden = !hasDebts;
  if (leftWrap) leftWrap.hidden = hasDebts;

  if (hasDebts) {
    const sim = simulateAvalanche(r.debts, extra);
    const owed = r.debts.reduce((s, d) => s + (Number(d.balance) || 0), 0);
    const dateEl = document.getElementById("onboard-free-date");
    const metaEl = document.getElementById("onboard-free-meta");
    const lever = document.getElementById("onboard-lever");
    const leverText = document.getElementById("onboard-lever-text");
    const spendEl = document.getElementById("onboard-spend");
    const n = r.debts.length;
    const across = trn(n, "{a} across {n} debt", "{a} across {n} debts", { a: fmtMoney(owed) });
    if (sim.infeasible) {
      freeWrap.classList.add("is-stuck");
      if (dateEl) dateEl.textContent = tr("Not at these payments");
      if (metaEl) metaEl.textContent = `${across}. ${tr(minSum > 0 ? "The monthly payments don't outpace the interest. The Debts tab shows what it takes." : "The monthly payments don't outpace the balance — add what you pay each month. The Debts tab shows what it takes.")}`;
    } else {
      freeWrap.classList.remove("is-stuck");
      if (dateEl) dateEl.textContent = onboardDebtFreeLabel(sim.months);
      if (metaEl) {
        metaEl.textContent = `${tr("{t} from now.", { t: formatMonths(sim.months) })} ${across}${sim.totalInterest > 0.5 ? `, ${tr("plus {a} interest", { a: fmtMoney(sim.totalInterest) })}` : ""}.`;
      }
    }
    // The lever is the point of the screen: the date is not fixed, and here
    // is what moves it. It's a real setting (Debts → extra per month), not a
    // demo, and it's off until they choose it.
    if (lever && leverText) {
      const base = r.extraOn ? simulateAvalanche(r.debts, 0) : sim;
      const boosted = r.extraOn ? sim : simulateAvalanche(r.debts, r.extra);
      const saved = base.infeasible ? 0 : base.months - boosted.months;
      const show = r.extra > 0 && !boosted.infeasible && (base.infeasible || saved > 0);
      lever.hidden = !show;
      lever.setAttribute("aria-pressed", r.extraOn ? "true" : "false");
      if (show) {
        const when = onboardDebtFreeLabel(boosted.months);
        const gain = base.infeasible
          ? tr("and it clears")
          : `${trn(saved, "{n} month sooner", "{n} months sooner")}${base.totalInterest - boosted.totalInterest > 0.5 ? `, ${tr("{a} less interest", { a: fmtMoney(base.totalInterest - boosted.totalInterest) })}` : ""}`;
        leverText.innerHTML = r.extraOn
          ? `<strong>${tr("Paying {a} extra a month", { a: fmtMoney(r.extra) })}</strong><span>${tr("Moved from {from} — {gain}", { from: escapeHtml(base.infeasible ? tr("never") : onboardDebtFreeLabel(base.months)), gain: escapeHtml(gain) })}</span>`
          : `<strong>${tr("Pay {a} extra a month?", { a: fmtMoney(r.extra) })}</strong><span>${tr("Debt-free by {when} — {gain}", { when: escapeHtml(when), gain: escapeHtml(gain) })}</span>`;
      }
    }
    if (spendEl) {
      spendEl.innerHTML = r.income > 0
        ? `<span>${tr("Left to spend this month")}</span><strong>${escapeHtml(fmtMoney(left))}</strong>${perDay ? `<em>${escapeHtml(perDay)}</em>` : ""}`
        : "";
      spendEl.hidden = !(r.income > 0);
    }
    if (explainEl) {
      explainEl.textContent = tr(r.income > 0
        ? "Highest rate gets paid first."
        : "Add your income on the Monthly tab to see this.");
    }
  } else {
    const leftEl = document.getElementById("onboard-left");
    const perDayEl = document.getElementById("onboard-perday");
    if (leftEl) leftEl.textContent = fmtMoney(left);
    if (perDayEl) perDayEl.textContent = perDay ? tr("{perDay} for the rest of the month.", { perDay: perDay[0].toUpperCase() + perDay.slice(1) }) : "";
    if (explainEl) {
      explainEl.textContent = tr(r.income > 0
        ? "Every spend you log comes off this."
        : "Add your income on the Monthly tab to see this.");
    }
  }
}

function onboardToggleExtra() {
  const r = onboardResult;
  if (!r || !r.extra) return;
  r.extraOn = !r.extraOn;
  state.extraMonthly = r.extraOn ? r.extra : 0;
  save();
  renderAll();
  onboardRenderResult();
}

function setupRenderChecklist() {
  const host = document.getElementById("setup-checklist");
  const o = setupState();
  if (!host || !o) return;
  const s = state.split || {};
  const later = tr("Later");
  const rows = [];
  const add = (on, label, value) => rows.push({ on, label, value });
  add(true, tr("Name"), setupText(s.me, 40));
  if (setupList.includes("passcode")) add(!vaultIsOpen(), tr("Passcode"), vaultIsOpen() ? tr("Later") : tr("On"));
  add(setupTier() !== "free", tr("Plan"), setupPlanName());
  const { income, bills, debts } = setupFigures();
  add(o.a.income === "set", tr("Income"), o.a.income === "set" ? fmtMoney(income) : tr("No fixed income"));
  add(o.a.bills === "set", tr("Monthly bills"), o.a.bills === "set" ? `${trn(o.ids.bills.length, "{n} bill", "{n} bills")} · ${fmtMoney(bills)}` : tr("No fixed bills"));
  add(o.a.debts === "set", tr("Debts"), o.a.debts === "set" ? trn(debts.length, "{n} debt", "{n} debts") : tr("None"));
  const goal = o.ids.goal ? state.savings.find((g) => g.id === o.ids.goal) : null;
  add(!!goal, tr("Savings goal"), goal ? `${goal.name} · ${fmtMoney(goal.target)}` : later);
  add(o.ids.wallets.length > 0, tr("Wallets"), trn(o.ids.wallets.length, "{n} wallet", "{n} wallets"));
  const pay = typeof coerceSplitPayRows === "function" ? coerceSplitPayRows(s.payTo) : [];
  add(pay.length > 0, tr("Get paid back"), pay.length ? pay[0].label || tr("On") : later);
  if (setupList.includes("perms")) {
    const kinds = setupPermKinds();
    if (kinds.includes("reminders")) add(o.a.reminders === "on", tr("Reminders"), o.a.reminders === "on" ? tr("On") : later);
    if (kinds.includes("alerts")) add(o.a.alerts === "on", tr("Bank alerts"), o.a.alerts === "on" ? tr("On") : later);
    if (kinds.includes("backup")) add(o.a.backup === "on" || o.a.backup === "found", tr("Backup"), o.a.backup === "on" ? tr("Backed up") : o.a.backup === "found" ? tr("Connected") : later);
  }
  host.innerHTML = rows.map((r) => `<li class="${r.on ? "is-on" : "is-later"}">
      <span class="setup-check-mark" aria-hidden="true">${r.on ? '<svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>' : '<svg viewBox="0 0 24 24"><path d="M7 12h10"/></svg>'}</span>
      <span class="setup-check-label">${escapeHtml(r.label)}</span>
      <span class="setup-check-value" translate="no">${escapeHtml(r.value)}</span>
    </li>`).join("");
}

function setupFinish() {
  const o = setupState();
  if (!o) return;
  o.done = true;
  o.step = "plan";
  state.guideSeen = true;
  // Milestones earned by the answers themselves (a first goal, a first debt)
  // stay on the Reports card instead of bursting out the moment Home shows.
  if (typeof milestonePending !== "undefined" && Array.isArray(milestonePending)) milestonePending.length = 0;
  save();
  setupCloseQuiet();
  renderAll();
  if (typeof flushQuickAction === "function") flushQuickAction();
  if (typeof drainSharedFiles === "function") drainSharedFiles().catch(() => {});
  if (typeof kiraHop === "function") kiraHop();
}

/* ---------- moving between pages ---------- */

let setupBusy = false;
async function setupConfirm(none) {
  if (!setupState() || setupBusy) return;
  setupError("");
  const page = setupPage;
  let ok = true;
  if (page === "passcode") {
    const btn = document.getElementById("setup-next");
    setupBusy = true;
    const end = btn && typeof beginWork === "function" ? beginWork(btn) : null;
    try { ok = await setupConfirmPasscode(); } finally { setupBusy = false; if (end) end(); }
    if (!ok || setupPage !== page) return;
  } else if (page === "name") ok = setupConfirmName();
  else if (page === "income") ok = setupConfirmIncome(none);
  else if (page === "bills") ok = setupConfirmBills(none);
  else if (page === "debts") ok = setupConfirmDebts(none);
  else if (page === "goal") ok = setupConfirmGoal(none);
  else if (page === "wallets") ok = setupConfirmWallets();
  else if (page === "payback") ok = setupConfirmPayback(none);
  else if (page === "perms") ok = setupConfirmPerms();
  else if (page === "kira") ok = setupConfirmKira();
  else if (page === "plan") { setupFinish(); return; }
  if (!ok) return;
  // Each page lands as real records the moment it is answered.
  save();
  renderAll();
  setupGoNext();
}

document.addEventListener("click", (e) => {
  const t = e.target instanceof Element ? e.target : null;
  if (!t || !t.closest("#setup-dialog")) return;
  const btn = t.closest("button");
  if (!btn || btn.disabled) return;
  if (btn.id === "setup-next") { setupConfirm(false); return; }
  if (btn.id === "setup-none") { setupConfirm(true); return; }
  if (btn.id === "setup-back") { setupGoBack(); return; }
  if (btn.id === "onboard-lever") { onboardToggleExtra(); return; }
  if (btn.dataset.setupTheme) {
    // Settings' own setter: device-only, shows at once, Settings follows.
    if (typeof setThemeChoice === "function") setThemeChoice(btn.dataset.setupTheme);
    return;
  }
  if (btn.dataset.setupLang) {
    if (window.I18N && typeof I18N.set === "function") Promise.resolve(I18N.set(btn.dataset.setupLang)).catch(() => {});
    return;
  }
  if (btn.dataset.setupBill) { setupAddBillRow(btn.dataset.setupBill); setupSyncFoot(); return; }
  if (btn.hasAttribute("data-setup-remove")) {
    btn.closest(".setup-bill")?.remove();
    setupSyncBillChips();
    setupSyncFoot();
    (document.querySelector("#setup-bill-rows .setup-bill:last-child .setup-bill-amount") || document.querySelector("#setup-dialog [data-setup-bill]"))?.focus();
    return;
  }
  if (btn.dataset.onboardDebt) { onboardAddDebtRow(btn.dataset.onboardDebt); return; }
  if (btn.dataset.onboard === "remove-debt") {
    const row = btn.closest(".onboard-debt");
    const wrap = row?.parentElement;
    row?.remove();
    onboardSyncDebtStep();
    (wrap?.querySelector(".onboard-debt:last-child .onboard-debt-balance")
      || document.querySelector("#setup-dialog [data-onboard-debt]"))?.focus();
    return;
  }
  if (btn.dataset.setupGoal) { setupPickGoal(btn.dataset.setupGoal); return; }
  if (btn.dataset.setupWallet) { setupToggleWallet(btn.dataset.setupWallet); return; }
  if (btn.dataset.setupWalletRemove) {
    setupToggleWallet(btn.dataset.setupWalletRemove);
    document.querySelector("#setup-wallet-chips [data-setup-wallet]")?.focus();
    return;
  }
  if (btn.dataset.setupPay) { setupPay = btn.dataset.setupPay; setupSyncPay(); setupError(""); return; }
  if (btn.dataset.setupAllow) { setupAllow(btn.dataset.setupAllow, btn); return; }
  if (btn.id === "setup-kira-trial") { setupKiraTrial(); return; }
  if (btn.id === "setup-kira-ai") { setupKiraAi(); return; }
  if (btn.dataset.setupLater) { setupLater(btn.dataset.setupLater); return; }
});

document.addEventListener("input", (e) => {
  const t = e.target instanceof Element ? e.target : null;
  if (!t || !t.closest("#setup-dialog")) return;
  if (t.dataset.setupWalletOpen) {
    const w = setupWalletSel.find((x) => x.key === t.dataset.setupWalletOpen);
    if (w) w.opening = t.value;
    return;
  }
  setupSyncFoot();
});

document.addEventListener("keydown", (e) => {
  const t = e.target instanceof Element ? e.target : null;
  if (!t || !t.closest("#setup-dialog")) return;
  // Enter in a single-answer field is Continue.
  if (e.key === "Enter" && (t.id === "setup-name" || t.id === "setup-income" || t.id === "setup-pass2")) { e.preventDefault(); setupConfirm(false); return; }
  if (e.key === "Enter" && t.id === "setup-pass") { e.preventDefault(); document.getElementById("setup-pass2")?.focus(); return; }
  // The look tiles are a radio group: arrows pick the next one.
  if (t.dataset.setupTheme && ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"].includes(e.key)) {
    e.preventDefault();
    const tiles = [...document.querySelectorAll("#setup-dialog [data-setup-theme]")];
    const i = tiles.indexOf(t);
    const n = tiles[(i + (e.key === "ArrowLeft" || e.key === "ArrowUp" ? tiles.length - 1 : 1)) % tiles.length];
    if (n) { n.click(); n.focus(); }
    return;
  }
  // The DuitNow / Bank pills are a radio group: arrows move between them.
  if (t.dataset.setupPay && (e.key === "ArrowLeft" || e.key === "ArrowRight" || e.key === "ArrowUp" || e.key === "ArrowDown")) {
    e.preventDefault();
    setupPay = setupPay === "duitnow" ? "bank" : "duitnow";
    setupSyncPay();
    document.querySelector(`#setup-dialog [data-setup-pay="${setupPay}"]`)?.focus();
  }
});

window.addEventListener("duitful:lang", () => {
  if (!setupActive()) return;
  setupRenderLang();
  const sel = document.getElementById("setup-payday");
  if (sel && sel.options[0]) sel.options[0].textContent = tr("Not sure");
  setupProgressHtml(document.getElementById("setup-step-text"), document.getElementById("setup-bar-fill"), setupList.indexOf(setupPage) + 2, setupList.length + 1);
  setupSyncFoot();
  if (setupPage === "wallets") setupRenderWallets();
  if (setupPage === "perms") setupRenderPerms();
  if (setupPage === "plan") setupRenderPlan();
});

/* ---------- "Finish setting up" (Home) ----------
   For vaults that never saw this setup: one quiet card listing what's
   missing, each opening the sheet that adds it. Closing it is for good, and
   so is having everything. */
function setupHasData() {
  return !!state && ((state.income?.length || 0) + (state.expenses?.length || 0) + (state.dailyExpenses?.length || 0)
    + (state.debts?.length || 0) + (state.savings?.length || 0)) > 0;
}
function setupFinishMissing() {
  const s = state.split || {};
  const out = [];
  if (!setupText(s.me, 40)) out.push("name");
  if (!(typeof coerceSplitPayRows === "function" ? coerceSplitPayRows(s.payTo) : []).length) out.push("payto");
  if (!(typeof activeWallets === "function" ? activeWallets() : []).length) out.push("wallet");
  if (!(state.savings || []).length) out.push("goal");
  return out;
}
function renderSetupFinish() {
  const card = document.getElementById("setup-finish");
  if (!card) return;
  const eligible = setupEnabled() && !!state && typeof aesKey !== "undefined" && !!aesKey
    && state.onboard === null && !state.setupCardOff && setupHasData();
  const missing = eligible ? setupFinishMissing() : [];
  if (eligible && !missing.length) { state.setupCardOff = true; save(); }
  const quiet = typeof welcome2Active === "function" && welcome2Active();
  card.hidden = !eligible || !missing.length || quiet;
  if (card.hidden) return;
  const title = document.getElementById("setup-finish-title");
  if (title) title.textContent = trn(missing.length, "Finish setting up · {n} left", "Finish setting up · {n} left");
  const labels = { name: tr("Add your name"), payto: tr("Add how friends pay you back"), wallet: tr("Add a wallet"), goal: tr("Add a savings goal") };
  const list = document.getElementById("setup-finish-list");
  if (list) {
    list.innerHTML = missing.map((k) => `<li><button type="button" class="setup-finish-item" data-setup-finish="${k}">
      <span>${escapeHtml(labels[k])}</span>
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg>
    </button></li>`).join("");
  }
}
document.getElementById("setup-finish-close")?.addEventListener("click", () => {
  if (!state) return;
  state.setupCardOff = true;
  save();
  renderSetupFinish();
});
document.getElementById("setup-finish-list")?.addEventListener("click", (e) => {
  const btn = e.target instanceof Element ? e.target.closest("[data-setup-finish]") : null;
  if (!btn) return;
  const k = btn.dataset.setupFinish;
  if (k === "name" || k === "payto") {
    if (typeof splitRenderPayTo === "function" && typeof splitShowDialog === "function") {
      splitRenderPayTo();
      splitShowDialog(document.getElementById("split-payto-dialog"));
      setTimeout(() => document.querySelector(k === "name" ? "#split-payto-body [data-payto-me]" : "#split-payto-body [data-payto-value]")?.focus(), 60);
    }
  } else if (k === "wallet") {
    if (typeof openWalletEdit === "function") openWalletEdit();
  } else if (k === "goal") {
    if (typeof goAddForm === "function") goAddForm("savings", "form-saving");
  }
});

// Counts today. The home screen uses the same helper, so the day rate on the
// result screen and the one on the hero card are the same number.
function daysRemainingInMonth() {
  const now = new Date();
  const last = new Date(now.getFullYear(), now.getMonth() + 1, 0).getDate();
  return Math.max(1, last - now.getDate() + 1);
}

/* ---------- PWA install banner (one-tap on Android, iOS modal fallback) ---------- */

const INSTALL_DISMISS_KEY = "duit-tracker.install-dismissed-at";
const INSTALL_DISMISS_DAYS = 14;
let deferredInstallPrompt = null;

window.addEventListener("beforeinstallprompt", (e) => {
  e.preventDefault();
  deferredInstallPrompt = e;
  // If the user is already unlocked, surface the banner now.
  if (!document.getElementById("lock")?.hidden === false && aesKey) {
    maybeShowInstallBanner();
  }
});

window.addEventListener("appinstalled", () => {
  deferredInstallPrompt = null;
  hideInstallBanner();
  localStorage.removeItem(INSTALL_DISMISS_KEY);
});

function installDismissedRecently() {
  const ts = Number(localStorage.getItem(INSTALL_DISMISS_KEY) || 0);
  if (!ts) return false;
  return Date.now() - ts < INSTALL_DISMISS_DAYS * 24 * 60 * 60 * 1000;
}

function canOfferInstall() {
  if (isStandalonePWA()) return false;
  if (installDismissedRecently()) return false;
  const platform = detectInstallPlatform();
  return !!deferredInstallPrompt || platform === "ios-safari";
}

function showInstallBanner() {
  const el = document.getElementById("pwa-install-banner");
  if (el) el.hidden = false;
}

function hideInstallBanner() {
  const el = document.getElementById("pwa-install-banner");
  if (el) el.hidden = true;
}

function maybeShowInstallBanner() {
  if (canOfferInstall()) {
    // Wait a beat so it doesn't land on top of the welcome tour.
    setTimeout(() => {
      if (document.getElementById("guide-dialog")?.open) return;
      showInstallBanner();
    }, 600);
  }
}

async function triggerInstall() {
  if (deferredInstallPrompt) {
    try {
      deferredInstallPrompt.prompt();
      await deferredInstallPrompt.userChoice;
    } catch { /* user cancelled */ }
    deferredInstallPrompt = null;
    hideInstallBanner();
    return;
  }
  if (detectInstallPlatform() === "ios-safari") {
    const dlg = document.getElementById("pwa-install-ios");
    if (dlg) { try { dlg.showModal(); } catch { dlg.setAttribute("open", ""); } }
  }
}

document.getElementById("pwa-install-accept")?.addEventListener("click", () => { triggerInstall(); });
document.getElementById("pwa-install-dismiss")?.addEventListener("click", () => {
  localStorage.setItem(INSTALL_DISMISS_KEY, String(Date.now()));
  hideInstallBanner();
});
document.getElementById("pwa-ios-close")?.addEventListener("click", () => {
  const dlg = document.getElementById("pwa-install-ios");
  if (dlg) { try { dlg.close(); } catch { dlg.removeAttribute("open"); } }
  localStorage.setItem(INSTALL_DISMISS_KEY, String(Date.now()));
  hideInstallBanner();
});

function guideAdvance() {
  if (guideStep >= GUIDE_STEPS.length - 1) { finishGuide(); return; }
  guideStep += 1;
  renderGuideStep();
}
function guideRewind() {
  if (guideStep === 0) return;
  guideStep -= 1;
  renderGuideStep();
}
// Modal-dialog buttons.
document.getElementById("guide-next")?.addEventListener("click", guideAdvance);
document.getElementById("guide-prev")?.addEventListener("click", guideRewind);
document.getElementById("guide-skip")?.addEventListener("click", () => { finishGuide(); });
// Spotlight-tooltip buttons (live inside #guide-spotlight, separate
// from the dialog so the tooltip can travel with the highlighted target).
document.addEventListener("click", (e) => {
  const t = e.target instanceof Element ? e.target : null;
  if (!t) return;
  if (t.closest(".guide-tooltip .guide-action-next")) guideAdvance();
  else if (t.closest(".guide-tooltip .guide-action-prev")) guideRewind();
  else if (t.closest(".guide-tooltip .guide-action-skip")) finishGuide();
});
document.getElementById("btn-show-guide")?.addEventListener("click", () => { openGuide(); });

// Only treat the close as a user dismiss when we didn't trigger it
// ourselves (transitioning into a spotlight step). The listener resets
// the flag itself — the dialog's "close" event can fire ASYNChronously,
// so the close call-site must NOT reset the flag synchronously or the
// guard would already be false by the time this runs.
guideDialog()?.addEventListener("close", () => {
  if (_guideInternalClose) { _guideInternalClose = false; return; }
  finishGuide();
});
// First-run users can't bail with Esc — the "cancel" event fires before
// "close", so preventing it keeps the modal open. They have to reach the
// end (Got it). Replay sessions (guideFirstRun false) keep Esc working.
guideDialog()?.addEventListener("cancel", (e) => {
  if (guideFirstRun) e.preventDefault();
});

/* ---------- "New" feature spotlight with motion (v1.65.0) ----------
   When a release adds a feature, returning users who updated past that
   version see a single calm "New" chip on Home. Tapping it switches to the
   relevant tab, smooth-scrolls to the target, and pulses a highlight ring
   (or jumps with a static ring when prefers-reduced-motion is set). Brand-new
   installs never see it (they have the tour); dismissed once seen or tapped. */
const NEW_FEATURES_SEEN_KEY = "duitful.newFeaturesSeen";
const NEW_FEATURES_FROM_KEY = "duitful.newFeaturesFrom";
const NEW_FEATURES = [
  { id: "edit-home", version: "1.101.0", tab: "dashboard", target: ["#btn-edit-home"], label: () => tr("Edit Home") },
  // The chat is AI+ / Pro taste / trial: Free never gets this chip.
  { id: "kira-chat", version: "1.99.0", tab: "dashboard", target: ["#kira-bubble"], label: () => tr("Chat with Kira"), when: () => typeof kiraTier === "function" && kiraTier() !== "free" },
  { id: "money-out-savings", version: "1.95.0", tab: "dashboard", target: ["#kira-bubble"], label: () => tr("To savings in Money out") },
  { id: "daily-streaks", version: "1.66.0", tab: "dashboard", target: ["#streak-pill", "#today-card"], label: () => tr("Daily check-in streak") },
  { id: "pastel-theme", version: "1.62.0", tab: "data", target: [".theme-pills"], label: () => tr("Pastel theme") },
  { id: "wallets", version: "1.61.0", tab: "savings", target: ["#wallets-card"], label: () => tr("Wallets") },
  { id: "recurring-splits", version: "1.59.0", tab: "debts", target: ["#rs-card", "[data-action='rs-new']", ".split-start-card"], label: () => tr("Recurring splits") },
  { id: "statement-import", version: "1.57.0", tab: "data", target: ["#btn-stmt-import"], label: () => tr("Import bank statement") },
];

let _featureSpotTimer = null;
let _featureSpotEl = null;

function readNewFeaturesSeen() {
  try {
    const raw = JSON.parse(localStorage.getItem(NEW_FEATURES_SEEN_KEY) || "{}");
    return raw && typeof raw === "object" ? raw : {};
  } catch { return {}; }
}
function markNewFeatureSeen(id) {
  if (!id) return;
  const seen = readNewFeaturesSeen();
  seen[id] = true;
  try { localStorage.setItem(NEW_FEATURES_SEEN_KEY, JSON.stringify(seen)); } catch {}
}
function markAllNewFeaturesSeen() {
  const seen = readNewFeaturesSeen();
  for (const f of NEW_FEATURES) seen[f.id] = true;
  try { localStorage.setItem(NEW_FEATURES_SEEN_KEY, JSON.stringify(seen)); } catch {}
}
function initFeatureSpotlights() {
  if (typeof state === "undefined" || !state) return;
  const hasData =
    (state.income?.length || 0) +
    (state.expenses?.length || 0) +
    (state.dailyExpenses?.length || 0) +
    (state.debts?.length || 0) +
    (state.savings?.length || 0) +
    (state.investments?.length || 0);
  const prev = state.lastSeenVersion || "";
  if (!hasData && !prev) {
    // Brand-new install: never show "New" update chips (the tour handles them).
    markAllNewFeaturesSeen();
    try { localStorage.setItem(NEW_FEATURES_FROM_KEY, APP_VERSION); } catch {}
    renderFeatureSpotlight();
    return;
  }
  if (prev && versionCompare(prev, APP_VERSION) < 0) {
    let storedFrom = "";
    try { storedFrom = localStorage.getItem(NEW_FEATURES_FROM_KEY) || ""; } catch {}
    // Keep the older baseline if an earlier update spotlight is still pending.
    if (!storedFrom || versionCompare(prev, storedFrom) < 0 || !activeNewFeature()) {
      try { localStorage.setItem(NEW_FEATURES_FROM_KEY, prev); } catch {}
    }
  }
  renderFeatureSpotlight();
}
function activeNewFeature() {
  let fromVer = "";
  try { fromVer = localStorage.getItem(NEW_FEATURES_FROM_KEY) || ""; } catch {}
  if (!fromVer || versionCompare(fromVer, APP_VERSION) >= 0) return null;
  const seen = readNewFeaturesSeen();
  const eligible = NEW_FEATURES
    .filter((f) =>
      !seen[f.id] &&
      (typeof f.when !== "function" || f.when()) &&
      versionCompare(f.version, fromVer) > 0 &&
      versionCompare(f.version, APP_VERSION) <= 0)
    .sort((a, b) => versionCompare(b.version, a.version));
  return eligible[0] || null;
}
function clearFeatureSpotHighlight() {
  if (_featureSpotTimer) { clearTimeout(_featureSpotTimer); _featureSpotTimer = null; }
  if (_featureSpotEl) {
    _featureSpotEl.classList.remove("feature-spot-highlight");
    _featureSpotEl = null;
  }
}
function renderFeatureSpotlight() {
  const bar = document.getElementById("feature-spot-bar");
  const labelEl = document.getElementById("feature-spot-label");
  if (!bar || !labelEl) return;
  const lock = document.getElementById("lock");
  const guideSpot = document.getElementById("guide-spotlight");
  const openDialog = document.querySelector("dialog[open]");
  const feat = activeNewFeature();
  // Never in the same session as the 2.0 welcome sheet (later sessions show it).
  const welcome = typeof welcome2Active === "function" && welcome2Active();
  const blocked = !feat || welcome || (lock && !lock.hidden) || !!openDialog || (guideSpot && !guideSpot.hidden);
  if (blocked) {
    bar.hidden = true;
    bar.removeAttribute("data-feature-id");
    return;
  }
  labelEl.textContent = typeof feat.label === "function" ? feat.label() : tr(feat.label);
  bar.setAttribute("data-feature-id", feat.id);
  bar.hidden = false;
}
function triggerFeatureSpotlight(feat) {
  if (!feat) return;
  markNewFeatureSeen(feat.id);
  renderFeatureSpotlight();
  clearFeatureSpotHighlight();
  if (feat.tab) {
    const tabBtn = document.querySelector(`.tab[data-tab="${feat.tab}"]`);
    if (tabBtn && !tabBtn.classList.contains("active")) tabBtn.click();
  }
  const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  requestAnimationFrame(() => {
    const list = Array.isArray(feat.target) ? feat.target : [feat.target];
    let el = null;
    for (const sel of list) {
      const cand = document.querySelector(sel);
      if (!cand) continue;
      const det = cand.closest("details");
      if (det && !det.open) det.open = true;
      if (cand.offsetParent !== null) { el = cand; break; }
    }
    if (!el) return;
    try { el.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "center" }); } catch {}
    el.classList.add("feature-spot-highlight");
    _featureSpotEl = el;
    const clearOnce = () => { clearFeatureSpotHighlight(); };
    el.addEventListener("pointerdown", clearOnce, { once: true });
    _featureSpotTimer = setTimeout(clearFeatureSpotHighlight, 2800);
  });
}
function dismissFeatureSpotlight() {
  const feat = activeNewFeature();
  if (feat) markNewFeatureSeen(feat.id);
  renderFeatureSpotlight();
}

document.getElementById("btn-feature-spot")?.addEventListener("click", () => {
  const feat = activeNewFeature();
  if (feat) triggerFeatureSpotlight(feat);
});
document.getElementById("btn-feature-spot-dismiss")?.addEventListener("click", dismissFeatureSpotlight);
// Re-check whenever any dialog opens or closes so the chip never competes with a sheet.
document.querySelectorAll("dialog").forEach((d) => {
  d.addEventListener("close", () => { renderFeatureSpotlight(); });
});
if (typeof MutationObserver !== "undefined") {
  const _fsObs = new MutationObserver(() => { renderFeatureSpotlight(); });
  document.querySelectorAll("dialog").forEach((d) => {
    _fsObs.observe(d, { attributes: true, attributeFilter: ["open"] });
  });
}

