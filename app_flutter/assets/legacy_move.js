// Moving data over from the Capacitor app. The Flutter app runs this inside
// a hidden WebView opened at the old app's own address (https://localhost
// on Android, capacitor://localhost on iPhone), where the WebView sees that
// app's localStorage and IndexedDB. It only reads: nothing there is changed
// or deleted, so a later version can read it again.
//
// window.__duitfulMoveMode picks what it reads:
//   "storage":  every localStorage key and value (the vault is
//               "duit-tracker.enc", still encrypted with the passcode);
//   "receipts": each receipt photo kept for tax (IndexedDB
//               "duitful-receipts", store "r"), still encrypted, as base64.
// Each message goes to the app as JSON text, through DuitfulMove.post on
// Android or the duitfulMove message handler on iPhone, ending with "done"
// or "failed". tool/legacy_move_check.mjs runs it against a seeded page.
(function () {
  "use strict";
  var mode = window.__duitfulMoveMode || "storage";

  function send(o) {
    var s = JSON.stringify(o);
    if (window.DuitfulMove && typeof window.DuitfulMove.post === "function") {
      window.DuitfulMove.post(s);
    } else if (window.webkit && window.webkit.messageHandlers &&
        window.webkit.messageHandlers.duitfulMove) {
      window.webkit.messageHandlers.duitfulMove.postMessage(s);
    }
  }

  function bytesOf(x) {
    if (x instanceof ArrayBuffer) return new Uint8Array(x);
    if (ArrayBuffer.isView(x)) return new Uint8Array(x.buffer, x.byteOffset, x.byteLength);
    if (Array.isArray(x)) return new Uint8Array(x);
    return null;
  }

  function b64(x) {
    var u = bytesOf(x);
    if (!u) return null;
    var s = "";
    for (var i = 0; i < u.length; i += 0x8000) {
      s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
    }
    return btoa(s);
  }

  function storage() {
    var data = {};
    for (var i = 0; i < localStorage.length; i++) {
      var k = localStorage.key(i);
      if (k !== null) data[k] = localStorage.getItem(k);
    }
    send({ kind: "storage", data: data });
    send({ kind: "done" });
  }

  function receipts() {
    var req;
    try {
      req = indexedDB.open("duitful-receipts");
    } catch (e) {
      send({ kind: "done", count: 0 });
      return;
    }
    // No such database: opening would make an empty one. Stop it.
    req.onupgradeneeded = function () {
      req.transaction.abort();
    };
    req.onerror = function () {
      send({ kind: "done", count: 0 });
    };
    req.onsuccess = function () {
      var db = req.result;
      if (!db.objectStoreNames.contains("r")) {
        db.close();
        send({ kind: "done", count: 0 });
        return;
      }
      var count = 0;
      var tx = db.transaction("r", "readonly");
      var cursor = tx.objectStore("r").openCursor();
      cursor.onsuccess = function () {
        var c = cursor.result;
        if (!c) return;
        var r = c.value || {};
        var iv = b64(r.iv), ct = b64(r.ct);
        if (r.id !== undefined && r.id !== null && iv && ct) {
          send({
            kind: "receipt",
            id: String(r.id),
            iv: iv,
            ct: ct,
            type: typeof r.type === "string" && r.type ? r.type : "image/jpeg",
            at: typeof r.at === "number" ? r.at : 0,
          });
          count++;
        }
        c.continue();
      };
      tx.oncomplete = function () {
        db.close();
        send({ kind: "done", count: count });
      };
      tx.onerror = tx.onabort = function () {
        db.close();
        send({ kind: "failed", why: String(tx.error) });
      };
    };
  }

  try {
    if (mode === "receipts") receipts();
    else storage();
  } catch (e) {
    send({ kind: "failed", why: String(e) });
  }
})();
