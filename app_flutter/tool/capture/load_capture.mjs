// Loads app/capture.js in a vm with the few browser stubs its top level
// needs, and returns the context (the rules, parsers and queue functions).
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');

export function loadCapture(extra = {}) {
  let n = 0;
  const ctx = {
    console,
    document: { getElementById: () => null, addEventListener() {}, querySelectorAll: () => [] },
    navigator: {},
    window: {},
    state: { pendingTxns: [], income: [], ownAccounts: [] },
    uid: () => `id${++n}`,
    save() {},
    renderAll() {},
    toast() {},
    tr: (s, v) => (v ? s.replace(/\{(\w+)\}/g, (_, k) => (k in v ? v[k] : `{${k}}`)) : s),
    trn: (n2, one, other) => (n2 === 1 ? one : other).replace('{n}', n2),
    fmtMoney: (a) => `RM ${Number(a).toFixed(2)}`,
    ...extra,
  };
  ctx.resetIds = () => { n = 0; };
  vm.createContext(ctx);
  const src = fs.readFileSync(path.join(root, 'app/capture.js'), 'utf8');
  // Top-level consts become context properties so the harness can read them.
  const names = [...src.matchAll(/^(?:const|let)\s+([A-Za-z_$][\w$]*)\s*=/gm)].map((m) => m[1]);
  vm.runInContext(`${src}\n;Object.assign(globalThis, {${names.join(',')}});`, ctx);
  return ctx;
}
export { root };
