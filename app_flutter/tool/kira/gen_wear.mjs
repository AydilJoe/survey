// Flattens wear_art.mjs into lib/kira/kira_wear.g.dart: for each drawing a
// list of shapes with every transform already applied, in absolute M L Q C Z
// only, so Flutter, the Android pictures and the iPhone widget can all draw
// the same thing with a very small reader.
//   node tool/kira/gen_wear.mjs
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { ART as RAW, BITS, FACES, HULL, ONE_HAND, PAPER, TWO_HANDS } from "./wear_art.mjs";

// Held things are drawn about the hand; here they take their place in the frame.
const ART = Object.fromEntries(Object.entries(RAW).map(([id, svg]) => [id,
  ONE_HAND.includes(id) ? `<g transform="translate(66 36)">${svg}</g>`
  : TWO_HANDS.includes(id) ? `<g transform="translate(32 59)">${svg}</g>` : svg]));

const mul = (a, b) => [
  a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1],
  a[0] * b[2] + a[2] * b[3], a[1] * b[2] + a[3] * b[3],
  a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5],
];
const at = (m, x, y) => [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]];
const nums = (s) => (s.match(/[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?/gi) || []).map(Number);

function transform(t) {
  let m = [1, 0, 0, 1, 0, 0];
  for (const [, name, args] of (t || "").matchAll(/(\w+)\(([^)]*)\)/g)) {
    const v = nums(args);
    if (name === "translate") m = mul(m, [1, 0, 0, 1, v[0], v[1] || 0]);
    else if (name === "scale") m = mul(m, [v[0], 0, 0, v[1] ?? v[0], 0, 0]);
    else if (name === "rotate") {
      const a = (v[0] * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a);
      const [x, y] = [v[1] || 0, v[2] || 0];
      m = mul(mul(mul(m, [1, 0, 0, 1, x, y]), [c, s, -s, c, 0, 0]), [1, 0, 0, 1, -x, -y]);
    } else throw new Error(`transform ${name}`);
  }
  return m;
}

// SVG arc → cubics (the standard centre form).
function arc(x1, y1, rx, ry, rot, large, sweep, x2, y2) {
  if (!rx || !ry) return [["L", x2, y2]];
  const f = (rot * Math.PI) / 180, cf = Math.cos(f), sf = Math.sin(f);
  const dx = (x1 - x2) / 2, dy = (y1 - y2) / 2;
  const x = cf * dx + sf * dy, y = -sf * dx + cf * dy;
  rx = Math.abs(rx); ry = Math.abs(ry);
  const big = (x * x) / (rx * rx) + (y * y) / (ry * ry);
  if (big > 1) { rx *= Math.sqrt(big); ry *= Math.sqrt(big); }
  const n = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x;
  const q = (large === sweep ? -1 : 1) * Math.sqrt(Math.max(0, n / (rx * rx * y * y + ry * ry * x * x)));
  const cx0 = (q * rx * y) / ry, cy0 = (-q * ry * x) / rx;
  const cx = cf * cx0 - sf * cy0 + (x1 + x2) / 2, cy = sf * cx0 + cf * cy0 + (y1 + y2) / 2;
  const a1 = Math.atan2((y - cy0) / ry, (x - cx0) / rx);
  let da = Math.atan2((-y - cy0) / ry, (-x - cx0) / rx) - a1;
  if (sweep && da < 0) da += 2 * Math.PI;
  if (!sweep && da > 0) da -= 2 * Math.PI;
  const parts = Math.ceil(Math.abs(da) / (Math.PI / 2) - 1e-9), d = da / parts;
  const t = (4 / 3) * Math.tan(d / 4), out = [];
  const pt = (u, v) => [cx + rx * u * cf - ry * v * sf, cy + rx * u * sf + ry * v * cf];
  for (let i = 0; i < parts; i++) {
    const a = a1 + i * d, b = a + d;
    const [c1x, c1y] = pt(Math.cos(a) - t * Math.sin(a), Math.sin(a) + t * Math.cos(a));
    const [c2x, c2y] = pt(Math.cos(b) + t * Math.sin(b), Math.sin(b) - t * Math.cos(b));
    const [ex, ey] = pt(Math.cos(b), Math.sin(b));
    out.push(["C", c1x, c1y, c2x, c2y, ex, ey]);
  }
  return out;
}

const need = { M: 2, L: 2, H: 1, V: 1, C: 6, S: 4, Q: 4, T: 2, A: 7, Z: 0 };
function segments(d) {
  const tok = d.match(/[a-zA-Z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?/g);
  const out = [];
  let i = 0, cmd = "", x = 0, y = 0, sx = 0, sy = 0, px = 0, py = 0, last = "";
  // Flags in arcs may be glued together ("0 01.5"): none are in our art.
  while (i < tok.length) {
    if (/[a-zA-Z]/.test(tok[i])) cmd = tok[i++];
    const up = cmd.toUpperCase(), rel = cmd !== up;
    const v = [];
    for (let k = 0; k < need[up]; k++) v.push(Number(tok[i++]));
    if (v.some(Number.isNaN)) throw new Error(`path ${d}`);
    const ox = rel ? x : 0, oy = rel ? y : 0;
    if (up === "Z") { out.push(["Z"]); x = sx; y = sy; }
    else if (up === "M") { x = v[0] + ox; y = v[1] + oy; sx = x; sy = y; out.push(["M", x, y]); cmd = rel ? "l" : "L"; }
    else if (up === "L") { x = v[0] + ox; y = v[1] + oy; out.push(["L", x, y]); }
    else if (up === "H") { x = v[0] + ox; out.push(["L", x, y]); }
    else if (up === "V") { y = v[0] + oy; out.push(["L", x, y]); }
    else if (up === "C" || up === "S") {
      const w = up === "S" ? [last === "C" ? 2 * x - px : x, last === "C" ? 2 * y - py : y, ...v.map((n, k) => n + (k % 2 ? oy : ox))]
        : v.map((n, k) => n + (k % 2 ? oy : ox));
      out.push(["C", ...w]); [px, py] = [w[2], w[3]]; [x, y] = [w[4], w[5]];
    } else if (up === "Q" || up === "T") {
      const w = up === "T" ? [last === "Q" ? 2 * x - px : x, last === "Q" ? 2 * y - py : y, v[0] + ox, v[1] + oy]
        : v.map((n, k) => n + (k % 2 ? oy : ox));
      out.push(["Q", ...w]); [px, py] = [w[0], w[1]]; [x, y] = [w[2], w[3]];
    } else if (up === "A") {
      out.push(...arc(x, y, v[0], v[1], v[2], v[3], v[4], v[5] + ox, v[6] + oy));
      x = v[5] + ox; y = v[6] + oy;
    }
    last = up === "S" ? "C" : up === "T" ? "Q" : up;
  }
  return out;
}

const K = 0.5522847498;
const oval = (x, y, a, b) => [["M", x + a, y],
  ["C", x + a, y + b * K, x + a * K, y + b, x, y + b], ["C", x - a * K, y + b, x - a, y + b * K, x - a, y],
  ["C", x - a, y - b * K, x - a * K, y - b, x, y - b], ["C", x + a * K, y - b, x + a, y - b * K, x + a, y], ["Z"]];
const box = (x, y, w, h, q) => {
  q = Math.min(q, w / 2, h / 2);
  if (!q) return [["M", x, y], ["L", x + w, y], ["L", x + w, y + h], ["L", x, y + h], ["Z"]];
  const k = q * (1 - K);
  return [["M", x + q, y], ["L", x + w - q, y], ["C", x + w - k, y, x + w, y + k, x + w, y + q],
    ["L", x + w, y + h - q], ["C", x + w, y + h - k, x + w - k, y + h, x + w - q, y + h],
    ["L", x + q, y + h], ["C", x + k, y + h, x, y + h - k, x, y + h - q],
    ["L", x, y + q], ["C", x, y + k, x + k, y, x + q, y], ["Z"]];
};

/** A dashed line as separate short lines. */
function dashed(segs, on, off) {
  const pts = [];
  let cur = [0, 0], start = cur;
  const out = [];
  for (const [c, ...v] of segs) {
    if (c === "M") { cur = start = v; pts.push([cur]); continue; }
    const run = pts[pts.length - 1], end = c === "Z" ? start : v.slice(-2);
    for (let i = 1; i <= 24; i++) {
      const t = i / 24, u = 1 - t;
      run.push([0, 1].map((k) =>
        c === "C" ? u ** 3 * cur[k] + 3 * u * u * t * v[k] + 3 * u * t * t * v[k + 2] + t ** 3 * v[k + 4]
        : c === "Q" ? u * u * cur[k] + 2 * u * t * v[k] + t * t * v[k + 2]
        : u * cur[k] + t * end[k]));
    }
    cur = end;
  }
  for (const run of pts) {
    let left = on, draw = true;
    out.push(["M", ...run[0]]);
    for (let i = 1; i < run.length; i++) {
      let [ax, ay] = run[i - 1];
      const [bx, by] = run[i];
      let len = Math.hypot(bx - ax, by - ay);
      while (len > 1e-6) {
        const s = Math.min(left, len), t = s / len;
        ax += (bx - ax) * t; ay += (by - ay) * t; len -= s; left -= s;
        if (draw) out.push(["L", ax, ay]);
        if (left <= 1e-6) { draw = !draw; left = draw ? on : off; if (draw) out.push(["M", ax, ay]); }
      }
    }
  }
  return out;
}

const hex = (s) => {
  if (!s || s === "none") return null;
  let h = s.slice(1);
  if (h.length === 3) h = [...h].map((x) => x + x).join("");
  if (!/^[0-9a-f]{6}$/i.test(h)) throw new Error(`colour ${s}`);
  return parseInt(h, 16);
};
const argb = (rgb, a) => (rgb === null || a <= 0 ? 0 : (Math.round(a * 255) * 0x1000000 + rgb));
const n2 = (v) => { const t = (Math.round(v * 100) / 100).toString(); return t === "-0" ? "0" : t; };

function flatten(svg) {
  const out = [], stack = [{ m: [1, 0, 0, 1, 0, 0], a: 1 }];
  for (const [tag, close, name, attrs] of svg.matchAll(/<(\/?)(\w+)((?:\s+[\w-]+="[^"]*")*)\s*\/?>/g)) {
    if (close) { stack.pop(); continue; }
    const q = Object.fromEntries([...attrs.matchAll(/([\w-]+)="([^"]*)"/g)].map((x) => [x[1], x[2]]));
    const up = stack[stack.length - 1];
    const m = mul(up.m, transform(q.transform)), a = up.a * Number(q.opacity ?? 1);
    if (name === "g") { stack.push({ m, a }); continue; }
    const v = (k) => Number(q[k] || 0);
    let segs;
    if (name === "path") segs = segments(q.d);
    else if (name === "circle") segs = oval(v("cx"), v("cy"), v("r"), v("r"));
    else if (name === "ellipse") segs = oval(v("cx"), v("cy"), v("rx"), v("ry"));
    else if (name === "rect") segs = box(v("x"), v("y"), v("width"), v("height"), v("rx"));
    else throw new Error(tag);
    if (q["stroke-dasharray"]) segs = dashed(segs, ...nums(q["stroke-dasharray"]));
    const w = q.stroke && q.stroke !== "none" ? Number(q["stroke-width"] ?? 1) * Math.sqrt(Math.abs(m[0] * m[3] - m[1] * m[2])) : 0;
    const abs = segs.map(([c, ...p]) => {
      const r = [];
      for (let i = 0; i < p.length; i += 2) r.push(...at(m, p[i], p[i + 1]));
      return [c, ...r];
    });
    const fill = argb(hex(q.fill ?? "#000000"), a * Number(q["fill-opacity"] ?? 1));
    const line = w ? argb(hex(q.stroke), a) : 0;
    if (!fill && !line) continue;
    out.push({ d: abs.map(([c, ...p]) => c + p.map(n2).join(" ")).join(""), fill, line, w: Number(n2(w)), pts: abs });
  }
  return out;
}
const bounds = (shapes) => {
  let b = [1e9, 1e9, -1e9, -1e9];
  for (const s of shapes) for (const [, ...p] of s.pts) for (let i = 0; i < p.length; i += 2)
    b = [Math.min(b[0], p[i] - s.w / 2), Math.min(b[1], p[i + 1] - s.w / 2), Math.max(b[2], p[i] + s.w / 2), Math.max(b[3], p[i + 1] + s.w / 2)];
  return b.map((x) => (Math.round(x * 10) / 10).toFixed(1));
};
const c8 = (n) => (n ? `0x${n.toString(16).toUpperCase().padStart(8, "0")}` : "0");
const list = (shapes, pad) => shapes.map((s) => `${pad}('${s.d}', ${c8(s.fill)}, ${c8(s.line)}, ${s.w.toFixed(2).replace(/0$/, "")}),`).join("\n");

let o = `// GENERATED by tool/kira/gen_wear.mjs from tool/kira/wear_art.mjs. Do not
// edit by hand.
// ignore_for_file: lines_longer_than_80_chars

/// (path in absolute M L Q C Z, fill ARGB, line ARGB, line width). A colour
/// of 0 is not drawn.
typedef KiraShape = (String, int, int, double);

/// What Kira can wear, hold or have on the boat.
const Map<String, List<KiraShape>> kKiraWear = {
`;
for (const [id, svg] of Object.entries(ART)) o += `  '${id}': [\n${list(flatten(svg), "    ")}\n  ],\n`;
o += `};\n\n/// How far each reaches: left, top, right, bottom.\nconst Map<String, (double, double, double, double)> kKiraReach = {\n`;
for (const [id, svg] of Object.entries(ART)) o += `  '${id}': (${bounds(flatten(svg)).join(", ")}),\n`;
o += `};\n\n/// Papers: (fill, outline, what is printed on it).\nconst Map<String, (int, int, List<KiraShape>)> kKiraPapers = {\n`;
for (const [id, q] of Object.entries(PAPER)) o += `  '${id}': (\n    ${c8(argb(hex(q.f), 1))},\n    ${c8(argb(hex(q.s), 1))},\n    [\n${list(flatten(q.m(q)), "      ")}\n    ],\n  ),\n`;
o += `};\n\n/// Boats: (near side, inside, outline, what is printed on it).\nconst Map<String, (int, int, int, List<KiraShape>)> kKiraHulls = {\n`;
for (const [id, q] of Object.entries(HULL)) o += `  '${id}': (\n    ${c8(argb(hex(q.f), 1))},\n    ${c8(argb(hex(q.i), 1))},\n    ${c8(argb(hex(q.s), 1))},\n    [\n${list(flatten(q.d), "      ")}\n    ],\n  ),\n`;
o += `};\n\n/// Bits round the boat, about their own middle.\nconst Map<String, List<KiraShape>> kKiraBits = {\n`;
for (const [id, svg] of Object.entries(BITS)) o += `  '${id}': [\n${list(flatten(svg), "    ")}\n  ],\n`;
o += "};\n\n/// Kira's face on the boat, by mood, without the cheeks.\nconst Map<String, List<KiraShape>> kKiraFaces = {\n";
for (const [id, svg] of Object.entries(FACES)) o += `  '${id}': [\n${list(flatten(svg), "    ")}\n  ],\n`;
o += "};\n";
const here = dirname(fileURLToPath(import.meta.url));
writeFileSync(join(here, "../../lib/kira/kira_wear.g.dart"), o);
console.log(`${Object.keys(ART).length} things, ${Object.keys(PAPER).length} papers, ${Object.keys(HULL).length} boats, ${(o.length / 1024).toFixed(0)} KB`);
