// The only shapes a crash report may have. A Dart error's own message can
// quote what the person typed (a FormatException prints the text it could not
// read), so the app never sends a message. It sends the error's type, one of
// the fixed reasons below, and stack lines that hold code names only. Anything
// that does not match is dropped here too.
//
// Keep REASONS in step with app_flutter/lib/intake/crash_shape.dart.

const crypto = require("crypto");

const REASONS = [
  "null_check", "wrong_type", "no_method", "index_range", "no_element",
  "too_many_elements", "late_not_set", "late_already_set", "bad_state",
  "bad_format", "timeout", "file", "network", "plugin_missing", "platform",
  "out_of_memory", "stack_overflow", "after_dispose", "layout_overflow",
  "concurrent_change", "unsupported", "assertion", "other",
];
const SCREENS = [
  "home", "monthly", "debts", "savings", "search", "kira_hub", "settings",
  "all_entries", "reports", "tax", "wallets", "lock", "setup", "unknown",
];

const TYPE_RE = /^[A-Za-z_$][A-Za-z0-9_$]{0,60}$/;
// "HomeScreen.build (package:duitful/home/home_screen.dart:120:7)"
const FRAME_RE = /^[A-Za-z0-9_$.<>=[\]+\-*/~%&|^ ]{1,120} \((?:package:[a-z0-9_]+\/[A-Za-z0-9_\-/.]{1,120}|dart:[a-z0-9_\-/.]{1,60})(?::\d{1,6}){0,2}\)$/;
const MAX_FRAMES = 20;

function cleanFrames(raw) {
  if (!Array.isArray(raw)) return [];
  return raw.filter((f) => typeof f === "string" && FRAME_RE.test(f)).slice(0, MAX_FRAMES);
}

const noLine = (frame) => frame.replace(/(?::\d{1,6}){1,2}\)$/, ")");

// Two reports are the same crash when the type, the reason and the first three
// of Duitful's own stack lines match. Line numbers are left out, so a fix
// elsewhere in the file does not split one crash into two.
function fingerprint({ type, reason, frames }) {
  const own = frames.filter((f) => f.includes("(package:duitful/"));
  const top = (own.length ? own : frames).slice(0, 3).map(noLine);
  return crypto.createHash("sha256").update([type, reason, ...top].join("\n")).digest("hex").slice(0, 12);
}

module.exports = { REASONS, SCREENS, TYPE_RE, FRAME_RE, cleanFrames, fingerprint, noLine };
