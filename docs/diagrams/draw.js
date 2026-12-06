// Draws the Excalidraw-style SVG diagrams for the README with rough.js.
// Run from the repo root:
//   npm i --prefix "$TMPDIR/rough" roughjs@4.6.6
//   NODE_PATH="$TMPDIR/rough/node_modules" node docs/diagrams/draw.js docs/diagrams
const fs = require('fs');
const rough = require('roughjs/bundled/rough.cjs.js');
const out = process.argv[2];

const C = {
  ink: '#1e1e1e', blue: '#a5d8ff', green: '#b2f2bb', yellow: '#ffec99',
  red: '#ffc9c9', violet: '#d0bfff', grey: '#e9ecef', orange: '#ffd8a8',
};
const FONT = `Excalifont, Virgil, 'Comic Sans MS', 'Segoe Print', 'Chalkboard SE', cursive`;

function diagram(w, h) {
  const g = rough.generator();
  let seed = 7;
  const parts = [];
  const opt = (o = {}) => ({ seed: seed++, roughness: 1.1, bowing: 1, stroke: C.ink, strokeWidth: 1.6, ...o });
  const draw = (d) => {
    for (const p of g.toPaths(d)) {
      parts.push(`<path d="${p.d.replace(/-?\d+\.\d+/g, (n) => (+n).toFixed(1))}" stroke="${p.stroke}" stroke-width="${p.strokeWidth}" fill="${p.fill || 'none'}" stroke-linecap="round" stroke-linejoin="round"/>`);
    }
  };
  const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const api = {
    text(x, y, s, { size = 18, anchor = 'middle', color = C.ink, weight = 'normal' } = {}) {
      const lines = s.split('\n');
      const lh = size * 1.25;
      const y0 = y - ((lines.length - 1) * lh) / 2;
      lines.forEach((l, i) => parts.push(
        `<text x="${x}" y="${y0 + i * lh}" font-family="${FONT}" font-size="${size}" font-weight="${weight}" fill="${color}" text-anchor="${anchor}" dominant-baseline="central">${esc(l)}</text>`));
    },
    box(x, y, bw, bh, label, fill = C.blue, { size = 18, dashed = false } = {}) {
      draw(g.rectangle(x, y, bw, bh, opt({ fill, fillStyle: 'hachure', hachureGap: 6, fillWeight: 1.2, strokeLineDash: dashed ? [8, 6] : undefined })));
      if (label) api.text(x + bw / 2, y + bh / 2, label, { size });
      return { x, y, w: bw, h: bh, cx: x + bw / 2, cy: y + bh / 2, r: x + bw, b: y + bh };
    },
    ellipse(cx, cy, ew, eh, label, fill = C.yellow, size = 18) {
      draw(g.ellipse(cx, cy, ew, eh, opt({ fill, fillStyle: 'hachure', hachureGap: 6 })));
      if (label) api.text(cx, cy, label, { size });
    },
    diamond(cx, cy, dw, dh, label, fill = C.yellow, size = 17) {
      draw(g.polygon([[cx, cy - dh / 2], [cx + dw / 2, cy], [cx, cy + dh / 2], [cx - dw / 2, cy]], opt({ fill, fillStyle: 'hachure', hachureGap: 6 })));
      if (label) api.text(cx, cy, label, { size });
    },
    line(pts, o = {}) { draw(g.linearPath(pts, opt(o))); },
    arrow(pts, { label, lx, ly, size = 15, dashed = false } = {}) {
      const o = dashed ? { strokeLineDash: [8, 6] } : {};
      draw(g.linearPath(pts, opt(o)));
      const [a, b] = [pts[pts.length - 2], pts[pts.length - 1]];
      const ang = Math.atan2(b[1] - a[1], b[0] - a[0]);
      const L = 14, s = 0.45;
      draw(g.linearPath([[b[0] - L * Math.cos(ang - s), b[1] - L * Math.sin(ang - s)], b, [b[0] - L * Math.cos(ang + s), b[1] - L * Math.sin(ang + s)]], opt({ roughness: 0.6 })));
      if (label) api.text(lx ?? (a[0] + b[0]) / 2, ly ?? (a[1] + b[1]) / 2 - 12, label, { size, color: '#495057' });
    },
    save(name, title) {
      const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" role="img" aria-label="${esc(title)}">
<title>${esc(title)}</title>
<rect x="0" y="0" width="${w}" height="${h}" rx="16" fill="#ffffff"/>
${parts.join('\n')}
</svg>\n`;
      fs.writeFileSync(`${out}/${name}`, svg);
    },
  };
  return api;
}

// 1. Overview: two halves, with you and without you.
{
  const d = diagram(1040, 420);
  d.text(30, 36, 'You + agent (design)', { size: 22, anchor: 'start', weight: 'bold' });
  const y1 = 70, bh = 70;
  const a = d.box(30, y1, 170, bh, 'Brainstorm', C.yellow);
  const b = d.box(250, y1, 170, bh, 'grill-with-docs', C.yellow);
  const c = d.box(470, y1, 140, bh, 'to-spec', C.yellow);
  const e = d.box(660, y1, 150, bh, 'to-tickets', C.yellow);
  const f = d.box(860, y1, 150, bh, 'Agree tickets\n+ order', C.orange);
  for (const [p, q] of [[a, b], [b, c], [c, e], [e, f]]) d.arrow([[p.r + 4, p.cy], [q.x - 6, q.cy]]);
  d.line([[20, 190], [1020, 190]], { strokeLineDash: [6, 8], roughness: 0.5, stroke: '#868e96' });
  d.text(30, 222, 'Factory (no human)', { size: 22, anchor: 'start', weight: 'bold' });
  const y2 = 300;
  const g1 = d.box(30, y2, 215, 90, 'Build tickets\n(tdd, 1 worktree each)', C.blue, { size: 17 });
  const g2 = d.box(290, y2, 215, 90, 'Review the set\n(5 lenses, fix loop)', C.violet, { size: 17 });
  const g3 = d.box(550, y2, 215, 90, 'Final proof\n(tests, verify, interrogate)', C.red, { size: 15 });
  const g4 = d.box(810, y2, 215, 90, 'Land on\nlocal main', C.green, { size: 18 });
  for (const [p, q] of [[g1, g2], [g2, g3], [g3, g4]]) d.arrow([[p.r + 4, p.cy], [q.x - 6, q.cy]]);
  d.arrow([[f.cx, f.b + 6], [f.cx, 262], [137, 262], [137, g1.y - 8]], { label: 'factory run .scratch/<feature>', lx: 620, ly: 246, size: 16 });
  d.save('overview.svg', 'Software factory overview: design with you, then build, review, prove and land without you');
}

// 2. Ticket stage: build in worktrees, merge into the integration branch.
{
  const d = diagram(1040, 360);
  const yb = 250;
  d.text(30, 30, 'Ticket stage', { size: 22, anchor: 'start', weight: 'bold' });
  d.line([[40, yb], [960, yb]], { strokeWidth: 3, stroke: '#1971c2' });
  d.arrow([[950, yb], [990, yb]]);
  d.text(40, yb + 34, 'integration/<feature>', { size: 18, anchor: 'start', color: '#1971c2' });
  d.ellipse(70, yb, 40, 40, '', C.grey);
  d.text(70, yb - 40, 'main', { size: 16 });
  const tickets = [
    { x: 150, label: '01', note: 'ready' },
    { x: 400, label: '02', note: 'blocked by 01\nstarts after 01 merges' },
    { x: 650, label: '03', note: 'ready' },
  ];
  for (const t of tickets) {
    const bx = d.box(t.x, 70, 170, 80, `Ticket ${t.label}\nbuild with tdd`, C.blue, { size: 17 });
    d.arrow([[t.x + 20, yb - 8], [t.x + 20, bx.b + 8]], { label: 'branch', lx: t.x - 10, ly: 200, size: 14 });
    d.arrow([[bx.r - 20, bx.b + 8], [bx.r - 20, yb - 8]], { label: 'merge', lx: bx.r + 12, ly: 200, size: 14 });
    d.ellipse(bx.r - 20, yb, 22, 22, '', C.green);
  }
  d.text(485, 320, 'No ticket review. Merge conflict → the ticket\'s builder session fixes it.', { size: 16, color: '#495057' });
  d.box(850, 70, 170, 80, 'Then:\nreview the set', C.violet, { size: 17, dashed: true });
  d.save('tickets.svg', 'Each ticket builds in its own worktree and merges into the integration branch');
}

// 3. Lens rounds.
{
  const d = diagram(1040, 560);
  d.text(30, 30, 'Set review loop', { size: 22, anchor: 'start', weight: 'bold' });
  const lenses = [['Spec', 'code-review'], ['Defects', 'thermo-nuclear-review'], ['Quality', 'thermo-nuclear-\ncode-quality-review'], ['Performance', 'performance-\noptimization'], ['Tests', 'principle-test-behavior-\nnot-implementation']];
  const lw = 185, gap = 16, x0 = 30, ly = 70;
  const boxes = lenses.map(([n, s], i) => {
    const bx = d.box(x0 + i * (lw + gap), ly, lw, 100, '', i === 2 ? C.orange : C.violet);
    d.text(bx.cx, ly + 26, n, { size: 19, weight: 'bold' });
    d.text(bx.cx, ly + 66, s, { size: 13 });
    return bx;
  });
  d.text(520, 196, 'All 5 read git diff main...HEAD in parallel, same commit', { size: 16, color: '#495057' });
  d.diamond(520, 290, 300, 110, 'Verdict?', C.yellow, 20);
  d.arrow([[520, 212], [520, 232]]);
  // CLEAN
  const proof = d.box(800, 255, 210, 70, 'Final proof', C.red, { size: 19 });
  d.arrow([[672, 290], [proof.x - 6, 290]], { label: 'CLEAN', size: 16 });
  // NITS
  const nits = d.box(30, 255, 220, 70, 'Log as follow-up\n(no fix)', C.grey, { size: 16 });
  d.arrow([[368, 290], [nits.r + 6, 290]], { label: 'NITS only', size: 16 });
  d.arrow([[nits.cx, nits.b + 6], [nits.cx, 380], [proof.cx, 380], [proof.cx, proof.b + 8]], { dashed: true, label: 'then proof', lx: 700, ly: 366, size: 14 });
  // FINDINGS
  const fix = d.box(410, 430, 220, 80, 'Builder session\nfixes required ones', C.blue, { size: 17 });
  d.arrow([[520, 347], [520, fix.y - 6]], { label: 'FINDINGS', lx: 572, ly: 400, size: 16 });
  d.arrow([[fix.x - 6, fix.cy], [10, fix.cy], [10, 120], [x0 - 4, 120]], { label: '', size: 14 });
  d.text(840, 470, 'Check round: only lenses with a\nrequired finding run again.\nMax 15 rounds, then the set fails.', { size: 15, color: '#495057' });
  d.save('lenses.svg', 'Five lenses review the set; required findings are fixed and checked until clean');
}

// 4. Final proof and landing.
{
  const d = diagram(1040, 310);
  d.text(30, 30, 'Final proof → landing', { size: 22, anchor: 'start', weight: 'bold' });
  const y = 80, h = 90;
  const a = d.box(30, y, 200, h, 'Full test suite', C.red, { size: 18 });
  const b = d.box(280, y, 200, h, 'Verify skill\non a real instance', C.red, { size: 17 });
  const c = d.box(530, y, 210, h, 'Judge runs\ninterrogate\n(2 reviewer seats)', C.red, { size: 16 });
  const e = d.box(800, y, 210, h, 'Fast-forward\nlocal main', C.green, { size: 18 });
  for (const [p, q] of [[a, b], [b, c], [c, e]]) d.arrow([[p.r + 4, p.cy], [q.x - 6, q.cy]]);
  d.arrow([[c.cx, c.b + 6], [c.cx, 250], [408, 250]], { label: 'code changed by a fix', lx: 640, ly: 236, size: 15 });
  d.box(130, 220, 270, 60, 'Lenses review that diff', C.violet, { size: 17 });
  d.text(905, 220, 'One commit marks\ntickets done + adds\ninterrogate reports', { size: 15, color: '#495057' });
  d.save('proof.svg', 'Final proof runs tests, verification and interrogate, then lands on local main');
}

// 5. Where to run.
{
  const d = diagram(1040, 400);
  d.text(30, 30, 'Where to run', { size: 22, anchor: 'start', weight: 'bold' });
  d.diamond(520, 110, 340, 120, 'Berry project?', C.yellow, 20);
  const berry = d.box(60, 230, 420, 130, '', C.blue);
  d.text(berry.cx, 258, 'Run on Berry', { size: 20, weight: 'bold' });
  d.text(berry.cx, 312, 'Checkout under\n/srv/appdata/berry/projects\nRun viewer lists it', { size: 15 });
  const mac = d.box(560, 230, 420, 130, '', C.green);
  d.text(mac.cx, 258, 'Run on the Mac', { size: 20, weight: 'bold' });
  d.text(mac.cx, 312, 'Mac-only repositories only\nNot in the viewer:\nuse factory status', { size: 15 });
  d.arrow([[350, 110], [berry.cx, 110], [berry.cx, berry.y - 8]], { label: 'yes', lx: 300, ly: 94, size: 17 });
  d.arrow([[690, 110], [mac.cx, 110], [mac.cx, mac.y - 8]], { label: 'no', lx: 740, ly: 94, size: 17 });
  d.text(520, 385, 'The factory refuses a Syncthing copy of a Berry project, and a Berry checkout outside the project root.', { size: 14, color: '#c92a2a' });
  d.save('where.svg', 'Run Berry projects on Berry; run Mac-only repositories on the Mac');
}
