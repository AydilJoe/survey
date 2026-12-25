// Checks every template file and runs every example and test alert.
//   node alert-templates/check.mjs            all of them
//   node alert-templates/check.mjs my/tng     one file
// Exits 1 with a list when something is wrong.
import fs from 'node:fs';
import path from 'node:path';
import { here, load, read, compile, STATUSES, KINDS } from './lib.mjs';

const only = process.argv[2];
const books = load();
const bad = [];
const say = (f, id, why) => bad.push(`${f} ${id}: ${why}`);
const pkgs = new Map(), ids = new Set();
const same = (a, b) => String(a ?? '').toLowerCase() === String(b ?? '').toLowerCase();
let alerts = 0;

function expect(where, data, want) {
  alerts++;
  const got = read(books, data);
  const dir = got?.direction ?? null;
  if ('template' in want && got?.id !== want.template) return say(where.f, where.id, `"${data.text}" was read by ${got?.id ?? 'nothing'}, not ${want.template}`);
  if (want.money === false) { if (dir && dir !== 'none') say(where.f, where.id, `"${data.title ? data.title + ' | ' : ''}${data.text}" is not money but was read as ${dir} ${got.amount} (${got.id})`); return; }
  if (want.direction !== undefined && dir !== want.direction) return say(where.f, where.id, `"${data.title ? data.title + ' | ' : ''}${data.text}" read as ${dir}, should be ${want.direction}`);
  if (!got || got.direction === 'none') return;
  for (const k of ['amount', 'currency', 'party']) {
    if (want[k] === undefined) continue;
    if (k === 'amount' ? Math.abs(got.amount - want.amount) > 0.004 : !same(got[k], want[k])) say(where.f, where.id, `${k} read as "${got[k]}", should be "${want[k]}" in "${data.text}"`);
  }
}

for (const b of books) {
  for (const k of ['provider', 'name', 'country', 'currency']) if (!b[k]) say(b.file, '', `no ${k}`);
  if (!Array.isArray(b.packages) || !b.packages.length) say(b.file, '', 'no packages');
  for (const p of b.packages ?? []) { if (pkgs.has(p)) say(b.file, '', `${p} is also in ${pkgs.get(p)}`); pkgs.set(p, b.file); }
  for (const t of b.templates ?? []) {
    const id = `${b.provider}/${t.id}`;
    if (!t.id || ids.has(id)) say(b.file, t.id, 'id missing or used twice');
    ids.add(id);
    if (!STATUSES.includes(t.status)) say(b.file, t.id, `status "${t.status}"`);
    if (!KINDS[t.direction]?.includes(t.kind)) say(b.file, t.id, `kind "${t.kind}" does not go with direction "${t.direction}"`);
    if (!t.lang) say(b.file, t.id, 'no lang');
    if (!t.source?.where) say(b.file, t.id, 'no source.where: say where the wording was seen, or why it is unproven');
    if (['seen', 'near'].includes(t.status) && !t.source?.seen) say(b.file, t.id, 'no source.seen: when it was seen or published');
    try { compile(t.text); [].concat(t.title ?? []).forEach(compile); } catch (e) { say(b.file, t.id, e.message); continue; }
    const all = [].concat(t.title ?? []).join(' ') + t.text;
    if (t.direction !== 'none' && !/\{(amount|number)\}/.test(all)) say(b.file, t.id, 'no {amount}');
    if (!t.text.replace(/\{\w+\}|\[\[|\]\]|[^\p{L}]/gu, '').length && !t.title) say(b.file, t.id, 'the pattern has no words of its own');
    if (!t.title && /^\{(any|words|party)\}/.test(t.text) && t.direction !== 'none' && !t.text.replace(/\{\w+\}|\[\[|\]\]|[^\p{L}]/gu, '').length) say(b.file, t.id, 'too open');
    if (t.status === 'guard' && t.direction !== 'none') say(b.file, t.id, 'a guard can only be direction none');
    if (!t.examples?.length) say(b.file, t.id, 'no example');
    if (only && b.file !== `${only}.json`) continue;
    for (const e of t.examples ?? []) {
      if (t.status === 'unproven') { if (new RegExp(compile(t.text), 'i').test(e.text) !== true) say(b.file, t.id, 'its own example does not fit'); continue; }
      expect({ f: b.file, id: t.id }, { package: b.packages[0], title: e.title, text: e.text }, { ...e, direction: t.direction, template: e.template ?? t.id });
    }
  }
}
const dir = path.join(here, 'tests');
for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.json') && x !== 'readings.json')) {
  for (const t of JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8')).alerts) {
    if (only && !books.find((b) => b.file === `${only}.json`)?.packages.includes(t.package)) continue;
    if (!t.note) say(`tests/${f}`, t.text, 'no note');
    expect({ f: `tests/${f}`, id: t.note }, t, t);
  }
}
if (bad.length) { console.error(bad.join('\n')); console.error(`\n${bad.length} problem(s), ${alerts} alerts read`); process.exit(1); }
const n = (s) => books.reduce((a, b) => a + b.templates.filter((t) => t.status === s).length, 0);
console.log(`${books.length} apps, ${n('seen')} seen, ${n('near')} near, ${n('guard')} guards, ${n('unproven')} unproven, ${alerts} alerts read right`);
