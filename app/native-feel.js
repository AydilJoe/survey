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
      app. iPhone has no Back button; the web keeps the browser's own. */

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
    const ev = new Event("cancel", { cancelable: true });
    dlg.dispatchEvent(ev);
    if (!ev.defaultPrevented && dlg.open) dlg.close();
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
