/* ---------- Native feel (1.106.0) ----------

   Two things that made the phone app feel like a web page:

   1. The browser's confirm() box: a grey system pop-up with the page's
      address on top. duitfulConfirm(message, opts) asks the same question in
      the app's own sheet (#confirm-dialog) and resolves true / false. Escape,
      Back and a tap outside answer "no". opts: { title, ok, cancel, danger }.
      A second question waits for the first. The e2e suite answers through
      window.confirm (window.DUITFUL_CONFIRM = "native", like DUITFUL_SETUP);
      the confirm checks turn the sheet on for themselves.

   2. Android's Back button closed nothing: with no listener Capacitor leaves
      the app. nativeBack() now goes back one step at a time: an open menu,
      the topmost sheet (through its own cancel handler, exactly like Escape,
      so the radial flows back, setup goes back a page and the voice stage
      drops what it heard), the tour, a page under Home (Reports, Tax, All
      entries) back to Home, any other tab to Home, and only from Home (or
      the lock screen) does the app go to the background, like any Android
      app. iPhone has no Back button; the web keeps the browser's own.

   1.107.0: the phone shells get html.is-native plus html.is-android /
   html.is-ios (nfInitPlatform), so styles that only make sense inside the
   app (no page bounce, no long-press text selection or image menu, lighter
   blurs on Android) leave the web alone. A sheet can be swiped down to
   close (nfSwipe*: through the same cancel step as Back), and small taps
   get a light haptic through kiraHaptic, which honours Settings → Haptics. */

// Marks <html> with the shell it runs in. Returns "android", "ios" or "web".
function nfInitPlatform() {
  const cap = window.Capacitor;
  const native = !!(cap && typeof cap.isNativePlatform === "function" && cap.isNativePlatform());
  const plat = native && typeof cap.getPlatform === "function" ? String(cap.getPlatform() || "") : "";
  const root = document.documentElement;
  root.classList.toggle("is-native", native);
  root.classList.toggle("is-android", native && plat === "android");
  root.classList.toggle("is-ios", native && plat === "ios");
  return native ? plat || "native" : "web";
}
nfInitPlatform();

const nfDialogStack = [];
(function nfTrackDialogs() {
  // Which sheet is on top: the top layer can't be queried, so remember the
  // order sheets were opened in. A closed sheet drops out of the list.
  const proto = typeof HTMLDialogElement !== "undefined" ? HTMLDialogElement.prototype : null;
  if (!proto) return;
  for (const name of ["showModal", "show"]) {
    const orig = proto[name];
    if (typeof orig !== "function") continue;
    proto[name] = function nfOpen(...args) {
      const r = orig.apply(this, args);
      // Swipe to close listens on the sheet itself (not the page), so the
      // page's own scrolling never waits for a non-passive listener.
      if (this.classList && this.classList.contains("edit-dialog") && !this.nfSwipeBound) {
        this.nfSwipeBound = true;
        this.addEventListener("touchmove", (e) => nfSwipeMove(e), { passive: false });
      }
      const i = nfDialogStack.indexOf(this);
      if (i >= 0) nfDialogStack.splice(i, 1);
      nfDialogStack.push(this);
      return r;
    };
  }
})();

function nfTopDialog() {
  for (let i = nfDialogStack.length - 1; i >= 0; i--) {
    const d = nfDialogStack[i];
    if (d && d.open && d.isConnected) return d;
    nfDialogStack.splice(i, 1);
  }
  // Opened some other way (setAttribute("open")): the last one in the page.
  const open = [...document.querySelectorAll("dialog[open]")];
  return open.length ? open[open.length - 1] : null;
}

/* ---------- the confirm sheet ---------- */

let nfConfirmChain = Promise.resolve();

function duitfulConfirm(message, opts = {}) {
  const dlg = document.getElementById("confirm-dialog");
  if (window.DUITFUL_CONFIRM === "native" || !dlg || typeof dlg.showModal !== "function") {
    let ok = false;
    try { ok = !!window.confirm(message); } catch { ok = false; }
    return Promise.resolve(ok);
  }
  const run = () => nfConfirmAsk(dlg, String(message || ""), opts || {});
  const p = nfConfirmChain.then(run, run);
  nfConfirmChain = p.catch(() => false);
  return p;
}

function nfConfirmAsk(dlg, message, { title = "", ok = "", cancel = "", danger = false } = {}) {
  const t = (s) => (typeof tr === "function" ? tr(s) : s);
  const titleEl = document.getElementById("confirm-title");
  const textEl = document.getElementById("confirm-text");
  const okBtn = document.getElementById("confirm-ok");
  const noBtn = document.getElementById("confirm-cancel");
  titleEl.textContent = title;
  titleEl.hidden = !title;
  // Paragraphs are separated by a blank line, as they were in confirm().
  textEl.replaceChildren(...message.split(/\n\s*\n/).map((para) => {
    const p = document.createElement("p");
    p.textContent = para.trim();
    return p;
  }));
  okBtn.textContent = ok || t("Continue");
  noBtn.textContent = cancel || t("Cancel");
  okBtn.className = danger ? "danger confirm-danger" : "primary";
  dlg.classList.toggle("is-danger", !!danger);
  if (title) dlg.setAttribute("aria-labelledby", "confirm-title");
  else dlg.removeAttribute("aria-labelledby");
  dlg.setAttribute("aria-describedby", "confirm-text");

  return new Promise((resolve) => {
    let done = false;
    const finish = (answer) => {
      if (done) return;
      done = true;
      okBtn.removeEventListener("click", onOk);
      noBtn.removeEventListener("click", onNo);
      dlg.removeEventListener("cancel", onCancel);
      dlg.removeEventListener("close", onClose);
      dlg.removeEventListener("click", onBackdrop);
      if (dlg.open) dlg.close();
      resolve(answer);
    };
    const onOk = () => finish(true);
    const onNo = () => finish(false);
    const onCancel = (e) => { e.preventDefault(); finish(false); };
    // close events are queued: the previous question's close can arrive
    // after this one opened. Only a close that left the sheet shut counts.
    const onClose = () => { if (!dlg.open) finish(false); };
    // A tap on the dimmed area outside the sheet is "no".
    const onBackdrop = (e) => {
      if (e.target !== dlg) return;
      const r = dlg.getBoundingClientRect();
      const inside = e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom;
      if (!inside) finish(false);
    };
    okBtn.addEventListener("click", onOk);
    noBtn.addEventListener("click", onNo);
    dlg.addEventListener("cancel", onCancel);
    dlg.addEventListener("close", onClose);
    dlg.addEventListener("click", onBackdrop);
    try { dlg.showModal(); } catch { finish(false); return; }
    // Something you can't undo starts on the safe answer.
    (danger ? noBtn : okBtn).focus({ preventScroll: true });
    if (danger && typeof kiraHaptic === "function") kiraHaptic(15, "MEDIUM");
  });
}

/* ---------- Android Back ---------- */

// Closes a sheet the way Escape does: its own cancel handler first (setup
// goes back a page, the confirm sheet answers "no"), closed unless that
// handler kept it. Returns whether the sheet is now closed.
function nfDismissSheet(dlg) {
  if (!dlg || !dlg.open) return true;
  const ev = new Event("cancel", { cancelable: true });
  dlg.dispatchEvent(ev);
  if (!ev.defaultPrevented && dlg.open) dlg.close();
  return !dlg.open;
}

function nfCloseRowMenus() {
  const open = document.querySelectorAll(".row-menu:not([hidden])");
  open.forEach((menu) => {
    menu.hidden = true;
    const btn = menu.previousElementSibling;
    if (btn) btn.setAttribute("aria-expanded", "false");
  });
  return open.length > 0;
}

function nfLeaveApp() {
  const App = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.App;
  if (!App) return;
  // To the background, like every Android app at its first screen; exitApp
  // would make the next open a cold start (and ask for the passcode again).
  if (typeof App.minimizeApp === "function") App.minimizeApp().catch(() => { if (App.exitApp) App.exitApp(); });
  else if (typeof App.exitApp === "function") App.exitApp();
}

// One step back. Returns what it did (the e2e suite reads it).
function nativeBack() {
  if (nfCloseRowMenus()) return "menu";
  const dlg = nfTopDialog();
  if (dlg) {
    nfDismissSheet(dlg);
    return "sheet";
  }
  const spot = document.getElementById("guide-spotlight");
  if (spot && !spot.hidden && typeof finishGuide === "function") { finishGuide(); return "tour"; }
  const lock = document.getElementById("lock");
  if (lock && !lock.hidden) { nfLeaveApp(); return "leave"; }
  const tab = typeof currentTabName === "string" ? currentTabName : "dashboard";
  if (tab && tab !== "dashboard") {
    const btn = document.querySelector(`.tab[data-tab="${tab}"]`);
    const parent = (btn && btn.dataset.parentTab) || "dashboard";
    if (typeof switchTab === "function") switchTab(parent);
    return "tab";
  }
  nfLeaveApp();
  return "leave";
}

(function nfBindBack() {
  const cap = window.Capacitor;
  const App = cap && cap.Plugins && cap.Plugins.App;
  const native = cap && typeof cap.isNativePlatform === "function" && cap.isNativePlatform();
  if (!native || !App || typeof App.addListener !== "function") return;
  try { App.addListener("backButton", () => { try { nativeBack(); } catch (err) { console.warn("back failed", err); } }); }
  catch { /* no Back button here */ }
})();

/* ---------- Swipe down to close a sheet (1.107.0) ---------- */

// Full-screen or gesture-driven sheets keep their own touch handling.
const NF_SWIPE_SKIP = "#voice-dialog, .voice-stage, .scan-dialog, #radial-dialog, #setup-dialog, #kira-wait-dialog";
const NF_SWIPE_TOP = 56; // px from the sheet's top edge that always drags
let nfSwipe = null;

// Close after a drag of dy px (down) on a sheet `height` tall, released at
// `velocity` px/ms? Past 30% of the sheet, or a quick flick.
function nfSwipeDecision(dy, height, velocity) {
  if (!(dy > 0)) return false;
  return dy > Math.max(1, height) * 0.3 || (velocity > 0.5 && dy > 24);
}

function nfSwipeAllowed() {
  if (window.DUITFUL_SWIPE === "on") return true;
  if (window.DUITFUL_SWIPE === "off") return false;
  try { return !!(window.matchMedia && window.matchMedia("(pointer: coarse)").matches); } catch { return false; }
}

function nfReduceMotion() {
  try { return !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches); } catch { return false; }
}

function nfSwipeReset(dlg) {
  if (!dlg) return;
  dlg.classList.remove("nf-dragging", "nf-settling");
  dlg.style.removeProperty("translate");
}

// Can a downward drag starting at `target` move the sheet rather than
// scroll something inside it?
function nfSwipeCanStart(dlg, target, clientY) {
  if (!(target instanceof Element)) return false;
  if (target.closest("input, select, textarea, [contenteditable]:not([contenteditable='false']), [data-no-swipe]")) return false;
  const inTop = clientY - dlg.getBoundingClientRect().top <= NF_SWIPE_TOP;
  for (let el = target; el && el !== dlg.parentElement; el = el.parentElement) {
    const cs = getComputedStyle(el);
    if (/(auto|scroll)/.test(cs.overflowX) && el.scrollWidth > el.clientWidth + 1) return false;
    if (!inTop && el.scrollTop > 0 && /(auto|scroll)/.test(cs.overflowY)) return false;
    if (el === dlg) break;
  }
  return true;
}

function nfSwipeStart(e) {
  nfSwipe = null;
  if (!nfSwipeAllowed() || !e.touches || e.touches.length !== 1) return;
  const target = e.target instanceof Element ? e.target : null;
  const dlg = target && target.closest("dialog.edit-dialog[open]");
  if (!dlg || dlg.matches(NF_SWIPE_SKIP) || dlg.classList.contains("is-morphing")) return;
  if (nfTopDialog() !== dlg) return;
  const root = document.documentElement;
  if (root.classList.contains("kb-open") || dlg.hasAttribute("data-kb-pinned")) return;
  const t = e.touches[0];
  if (!nfSwipeCanStart(dlg, target, t.clientY)) return;
  nfSwipe = { dlg, x0: t.clientX, y0: t.clientY, dy: 0, on: false, samples: [{ y: t.clientY, t: e.timeStamp || Date.now() }] };
}

function nfSwipeMove(e) {
  const s = nfSwipe;
  if (!s || !e.touches || e.touches.length !== 1) return;
  const t = e.touches[0];
  const dx = t.clientX - s.x0, dy = t.clientY - s.y0;
  if (!s.on) {
    // Down and mostly vertical: hold the WebView's own scroll / bounce from
    // the first pixel, or later moves stop being cancelable.
    if (dy > 0 && Math.abs(dy) >= Math.abs(dx) && e.cancelable) e.preventDefault();
    if (Math.abs(dx) < 8 && Math.abs(dy) < 8) return;
    // Up, or more sideways than down: not ours (scroll, a slider, a row).
    if (dy <= 0 || Math.abs(dx) > Math.abs(dy)) { nfSwipe = null; return; }
    s.on = true;
    s.dlg.classList.remove("nf-settling");
    s.dlg.classList.add("nf-dragging");
  }
  if (e.cancelable) e.preventDefault();
  s.dy = Math.max(0, dy);
  s.samples.push({ y: t.clientY, t: e.timeStamp || Date.now() });
  if (s.samples.length > 5) s.samples.shift();
  s.dlg.style.translate = `0 ${s.dy}px`;
}

function nfSwipeEnd() {
  const s = nfSwipe;
  nfSwipe = null;
  if (!s || !s.on) return;
  const a = s.samples[0], b = s.samples[s.samples.length - 1];
  // Speed over the last few moves; too short a span says nothing.
  const velocity = b && a && b.t - a.t >= 8 ? (b.y - a.y) / (b.t - a.t) : 0;
  nfSwipeFinish(s.dlg, s.dy, velocity);
}

// The release: close (sliding the rest of the way when motion is allowed)
// or spring back. A sheet whose cancel handler keeps it open springs back.
function nfSwipeFinish(dlg, dy, velocity) {
  const height = dlg.getBoundingClientRect().height || 1;
  dlg.classList.remove("nf-dragging");
  const springBack = () => {
    if (!dlg.open || nfReduceMotion()) { nfSwipeReset(dlg); return; }
    dlg.classList.add("nf-settling");
    dlg.style.translate = "0 0";
    setTimeout(() => nfSwipeReset(dlg), 240);
  };
  if (!nfSwipeDecision(dy, height, velocity)) { springBack(); return "back"; }
  nfHaptic(10);
  if (nfReduceMotion()) {
    if (!nfDismissSheet(dlg)) nfSwipeReset(dlg);
    else nfSwipeReset(dlg);
    return "close";
  }
  dlg.classList.add("nf-settling");
  dlg.style.translate = `0 ${Math.round(height + 40)}px`;
  setTimeout(() => {
    dlg.classList.remove("nf-settling");
    if (nfDismissSheet(dlg)) nfSwipeReset(dlg);
    else springBack();
  }, 180);
  return "close";
}

(function nfBindSwipe() {
  document.addEventListener("touchstart", nfSwipeStart, { passive: true });
  document.addEventListener("touchend", nfSwipeEnd, { passive: true });
  document.addEventListener("touchcancel", () => {
    const s = nfSwipe; nfSwipe = null;
    if (s && s.on) nfSwipeFinish(s.dlg, 0, 0);
  }, { passive: true });
  // A sheet closed any other way never keeps a drag offset for next time.
  document.addEventListener("close", (e) => { if (e.target instanceof HTMLDialogElement) nfSwipeReset(e.target); }, true);
})();

/* ---------- Light haptics (1.107.0) ---------- */

// Only in the phone shells (a browser would buzz through navigator.vibrate),
// only real taps (the tour, deep links and tests click in code), and only
// through kiraHaptic, so Settings → Haptics turns every one of them off.
function nfHaptic(ms, style) {
  if (!document.documentElement.classList.contains("is-native")) return;
  if (typeof kiraHaptic === "function") kiraHaptic(ms, style || "LIGHT");
}
(function nfBindHaptics() {
  const buzz = nfHaptic;
  document.addEventListener("change", (e) => {
    const el = e.target;
    if (!e.isTrusted || !(el instanceof HTMLInputElement)) return;
    if (el.type !== "checkbox" && el.type !== "radio") return;
    if (el.id === "pref-haptics") return; // says so itself
    buzz(8);
  }, true);
  document.addEventListener("click", (e) => {
    if (!e.isTrusted || !(e.target instanceof Element)) return;
    const del = e.target.closest("button.danger, button.ghost-danger, .row-menu button.danger, [data-action='delete']");
    if (del && !del.disabled && !del.closest("#confirm-dialog")) buzz(12);
  }, true);
  // A saved form: a light tap, unless the save already played its own.
  document.addEventListener("submit", (e) => {
    if (!e.isTrusted || !(e.target instanceof Element) || !e.target.closest("main, dialog.edit-dialog")) return;
    const at = Date.now();
    setTimeout(() => { if (!(window.kiraSaveFeedbackAt >= at)) buzz(10); }, 0);
  }, true);
})();
