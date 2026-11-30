/* =====================================================================
   AVVENTURA — il gioco di ruolo della Ladder del Tempio (scheda «Avventura» di index.html)
   La pagina disegna la mappa, muove l'eroe e mostra dialoghi e battaglie; regole, missioni, battaglie e premi li decide il
   database (migrazione black-market-avventura.sql). Interfaccia: TempioAvventura.mount(radice, {rpc, toast, uid}) e .unmount().
   ===================================================================== */
window.TempioAvventura = (function () {
  'use strict';
  const T = 48, MW = 44, MH = 34;
  const SKIN = ['#f1c9a1', '#e0ac7e', '#c68a5c', '#9a6440', '#6b4428', '#9fd3a8'];
  const HAIR = ['#7a4a2a', '#2a1a12', '#e8c25a', '#c0392b', '#eeeeee', '#7a4ae0', '#2e86c1', '#3a8a4a'];
  const BODY = ['#e9e3ff', '#a8323e', '#2f8a52', '#6a4fb0', '#3a3a46', '#c8a24a', '#d8dce6', '#1f7a8a'];
  const CAPE = { viola: ['Viola', '#5b3fd1', 0], smeraldo: ['Smeraldo', '#1f8a5a', 0], cremisi: ['Cremisi', '#9b2f45', 0], notte: ['Notte', '#1c1838', 0],
    mantello_veterano: ['Mantello del veterano', '#b9801c', 1], mantello_esploratore: ['Mantello dell’esploratore', '#1f7a8a', 1], mantello_cacciatore: ['Mantello del cacciatore', '#7a1f2e', 1] };
  const RAR = { comune: 'Comune', non_comune: 'Non comune', raro: 'Raro', epico: 'Epico', leggendario: 'Leggendario' };
  const SLOT = { weapon: 'Arma', armor: 'Armatura', charm: 'Amuleto' };
  const CSS = `
#av{position:fixed;left:0;right:0;top:0;bottom:calc(var(--tab,68px) + env(safe-area-inset-bottom,0px));z-index:30;background:#0c0a1d;overflow:hidden;-webkit-user-select:none;user-select:none;touch-action:none;font:15px/1.4 Inter,system-ui,sans-serif;color:#f6f1ff}
#av canvas.m{position:absolute;inset:0;width:100%;height:100%;display:block}
#av .p{position:absolute;background:rgba(16,12,38,.9);border:1px solid rgba(245,185,66,.38);border-radius:14px;box-shadow:inset 0 0 0 3px rgba(12,10,29,.9),inset 0 0 0 4px rgba(196,179,255,.16),0 10px 30px rgba(0,0,0,.4)}
#av [hidden]{display:none!important}
#av .hero{left:12px;top:calc(10px + env(safe-area-inset-top,0px));display:flex;gap:10px;align-items:center;padding:8px 12px 8px 8px;width:min(230px,44vw)}
#av .hero .pt{flex:none;width:42px;height:42px;border-radius:50%;background:radial-gradient(circle at 35% 30%,#b59cff,#4a2fb8);display:grid;place-items:center;font:700 13px Cinzel,serif;border:2px solid #f5b942}
#av .hero .g{flex:1;min-width:0}#av .hero b{font:700 13px Cinzel,serif;display:flex;justify-content:space-between;gap:6px}#av .hero b span:first-child{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#av .hero b span+span{font:800 12px Inter;color:#f5b942;white-space:nowrap}
#av .bar{height:6px;border-radius:9px;background:rgba(255,255,255,.12);margin-top:4px;overflow:hidden}#av .bar i{display:block;height:100%;border-radius:9px;transition:width .3s}
#av .quest{right:12px;top:calc(10px + env(safe-area-inset-top,0px));max-width:min(300px,52vw)}
#av .qt{display:flex;align-items:center;gap:8px;width:100%;min-height:44px;padding:6px 12px;background:none;border:0;text-align:left;font:700 13px Inter;color:#f6f1ff;cursor:pointer}
#av .qt .ic{flex:none;width:22px;height:22px;border-radius:50%;display:grid;place-items:center;background:#f5b942;color:#2a1b02;font-size:12px}
#av .qt .tx{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#av .qt .ch{color:#f5b942}
#av .quest.new{animation:avp 1.2s ease-out 2}@keyframes avp{50%{box-shadow:0 0 0 4px rgba(245,185,66,.45)}}
#av .qx{padding:0 12px 10px}#av .qx h2{margin:2px 0 6px;font:700 13px Cinzel,serif;color:#f5b942}
#av .qx ol{margin:0;padding:0;list-style:none;font-size:13px}#av .qx li{display:flex;gap:7px;margin-top:4px;color:#beb5dd}#av .qx li.on{color:#f6f1ff;font-weight:700}#av .qx li.ok{text-decoration:line-through;opacity:.6}
#av .qx li::before{content:"";flex:none;width:9px;height:9px;margin-top:4px;transform:rotate(45deg);border:2px solid currentColor}#av .qx li.on::before{background:#f5b942;border-color:#f5b942}#av .qx li.ok::before{background:currentColor}
#av .qx .side{margin-top:8px;padding-top:7px;border-top:1px solid rgba(245,185,66,.38);font-size:12px;color:#beb5dd}
#av .btns{position:absolute;right:12px;bottom:12px;display:flex;gap:8px}
#av button{font:700 14px Inter,sans-serif;color:#f6f1ff;cursor:pointer}
#av .b{min-height:44px;padding:0 16px;border-radius:12px;border:1px solid rgba(245,185,66,.38);background:rgba(16,12,38,.9)}
#av .b.v{background:linear-gradient(135deg,#a98bff,#7a55ff);border-color:rgba(255,224,138,.5);color:#fff}#av .b.sm{min-height:36px;padding:0 12px;font-size:13px}
#av .b:disabled{opacity:.45;cursor:default}
#av .joy{position:absolute;width:110px;height:110px;margin:-55px 0 0 -55px;border-radius:50%;border:2px solid rgba(245,185,66,.55);background:radial-gradient(circle,rgba(139,107,255,.18),rgba(12,10,29,.25));pointer-events:none}
#av .joy i{position:absolute;left:50%;top:50%;width:46px;height:46px;margin:-23px 0 0 -23px;border-radius:50%;background:radial-gradient(circle at 35% 30%,#ffe08a,#f5b942 60%,#b9801c)}
#av .dlg{left:50%;transform:translateX(-50%);bottom:12px;width:min(620px,calc(100% - 24px));padding:14px 16px;display:flex;gap:12px}
#av .dlg .pt{flex:none;width:52px;height:52px;border-radius:50%;display:grid;place-items:center;font:700 20px Cinzel,serif;border:2px solid #f5b942}
#av .dlg h3{margin:0;font:700 16px Cinzel,serif;color:#f5b942}#av .dlg p{margin:4px 0 10px;font-size:15px}
#av .ov{position:absolute;inset:0;background:rgba(6,5,16,.78);display:grid;place-items:center;padding:16px;z-index:5}
#av .ov>.p{position:relative;width:min(560px,100%);max-height:100%;overflow:auto}
#av .bc{display:block;width:100%;height:clamp(190px,36vh,290px)}
#av .info{display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:10px 14px 0}#av .info b{font:700 13px Cinzel,serif;display:flex;justify-content:space-between}#av .info b span+span{font:800 12px Inter}
#av .log{padding:8px 14px 0;min-height:42px;font-size:14px;color:#c4b3ff}
#av .acts{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:8px;padding:10px 14px 14px}#av .acts .b{padding:0 6px;font-size:13px}#av .acts small{display:block;font-weight:500;font-size:11px;opacity:.8}
#av .pane{padding:14px 16px}#av .pane h3{margin:0 0 8px;font:700 16px Cinzel,serif;color:#f5b942}#av .pane h4{margin:14px 0 6px;font:700 12px Inter;letter-spacing:.08em;text-transform:uppercase;color:#beb5dd}
#av .row{display:flex;align-items:center;gap:10px;padding:8px 0;border-top:1px solid rgba(196,179,255,.14)}#av .row:first-of-type{border-top:0}#av .row .g{flex:1;min-width:0}#av .row small{display:block;color:#beb5dd;font-size:12px}
#av .sw{display:flex;flex-wrap:wrap;gap:8px}#av .sw button{width:34px;height:34px;border-radius:50%;border:2px solid rgba(255,255,255,.2)}#av .sw button[aria-pressed=true]{border-color:#f5b942;box-shadow:0 0 0 2px #f5b942}
#av .caps{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:8px}#av .caps button{display:flex;align-items:center;gap:8px;padding:8px;border-radius:10px;border:1px solid rgba(196,179,255,.2);background:rgba(255,255,255,.04);text-align:left;font-size:12px}
#av .caps button[aria-pressed=true]{border-color:#f5b942;background:rgba(245,185,66,.12)}#av .caps i{flex:none;width:18px;height:18px;border-radius:5px}
#av .tg{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px}#av select{font:14px Inter;background:#100d26;color:#f6f1ff;border:1px solid rgba(196,179,255,.3);border-radius:10px;padding:8px;width:100%}
#av .mapc{width:100%;border-radius:10px;display:block}
#av .fl{position:absolute;font:800 22px Inter;pointer-events:none;text-shadow:0 2px 0 rgba(0,0,0,.5);animation:avf 1s ease-out forwards;z-index:9}
@keyframes avf{to{transform:translateY(-46px);opacity:0}}
#av .fade{position:absolute;inset:0;background:#06050f;opacity:0;pointer-events:none;transition:opacity .35s;z-index:8}
#av .row img{flex:none}
#av .load{position:absolute;inset:0;display:grid;place-items:center;color:#beb5dd;text-align:center;padding:20px}
@media(max-width:520px){#av .hero{width:min(180px,44vw)}}
@media(prefers-reduced-motion:reduce){#av .fl,#av .quest.new{animation:none}}`;

  let root = null, api = null, raf = 0, alive = false;

  /* ---------- mappe delle regioni (uguali per tutti, generate con un seme fisso) ----------
     tipi di casella: 0 prato · 1 sentiero · 2 fiume · 3 sabbia · 4 ponte · 5 lastricato · 6 bosco · 7 acqua di palude · 8 passerella · 9 torba · 10 canneto */
  let seed = 7; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  const idx = (x, y) => y * MW + x, inb = (x, y) => x >= 0 && y >= 0 && x < MW && y < MH;
  const WET = t => t == 2 || t == 7, PATHY = t => t == 1 || t == 4 || t == 8;
  let g, solid, objs, ground, NPC, ZONES, RG = null;
  const add = (t, x, y, w = 1, h = 1, o = {}) => { const ob = Object.assign({ t, x, y, w, h }, o); objs.push(ob); if (!o.walk) for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) if (inb(x + i, y + j)) solid[idx(x + i, y + j)] = 1; return ob; };
  const free = (x, y) => inb(x, y) && !solid[idx(x, y)] && !WET(g[idx(x, y)]);
  const rv = y => 28 + Math.round(Math.sin(y * .33) * 1.3);
  const R0 = rv(17);
  const npcs = o => { Object.values(o).forEach(n => { n.t = 'npc'; objs.push(n); solid[idx(n.x, n.y)] = 1; }); return o; };
  function buildValle() {
    seed = 7; g = new Uint8Array(MW * MH); solid = new Uint8Array(MW * MH); objs = [];
    for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) { let t = 0; if (x <= 11 && y >= 2 && y <= 16) t = 6; if (x >= 33 && x <= 42 && y >= 4 && y <= 13) t = 5; g[idx(x, y)] = t; }
    for (let y = 0; y < MH; y++) { const r = rv(y); for (let x = r - 1; x <= r + 3; x++) if (inb(x, y)) g[idx(x, y)] = (x >= r && x <= r + 2) ? 2 : 3; }
    const carve = (x0, y0, x1, y1, t = 1) => { for (let y = Math.min(y0, y1); y <= Math.max(y0, y1); y++) for (let x = Math.min(x0, x1); x <= Math.max(x0, x1); x++) if (inb(x, y)) g[idx(x, y)] = g[idx(x, y)] == 2 ? 4 : t; };
    carve(12, 21, 16, 25); carve(14, 3, 15, 21); carve(4, 10, 13, 11); carve(16, 17, 34, 18); carve(34, 8, 35, 18); carve(4, 8, 9, 12, 6);
    for (let x = R0 - 1; x <= R0 + 3; x++) for (let y = 17; y <= 18; y++) g[idx(x, y)] = (x >= R0 && x <= R0 + 2) ? 4 : 1;
    const R = { id: 'valle', name: 'Valle del Tempio', bg: '#1f4a3a' };
    R.gate = add('gate', 13, 1, 4, 1);
    [[9, 20, '#9b3f63'], [17, 20, '#3f6fa8'], [9, 25, '#b8702a'], [17, 25, '#5a3fb0']].forEach(([x, y, c]) => add('house', x, y, 3, 2, { c }));
    R.well = add('well', 14, 23); for (let x = 8; x <= 20; x++) if (x < 13 || x > 16) add('fence', x, 29);
    [[11, 22], [17, 22], [11, 24], [17, 24]].forEach(([x, y]) => add('lamp', x, y));
    [[13, 6], [16, 8], [13, 11], [16, 14]].forEach(([x, y]) => add('rune', x, y));
    [[34, 6], [37, 5], [40, 6], [36, 11], [41, 10], [39, 12]].forEach(([x, y], i) => add('pillar', x, y, 1, 1, { broken: i % 2 }));
    [[33, 5], [42, 8], [40, 12], [36, 4], [33, 12]].forEach(([x, y]) => add('crystal', x, y));
    R.chest = add('chest', 38, 8);
    for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) {
      const edge = x == 0 || y <= 1 || x == MW - 1 || y == MH - 1, t = g[idx(x, y)]; if (solid[idx(x, y)] || t == 1 || t == 2 || t == 4) continue;
      if (edge) { if (!(y <= 1 && x >= 12 && x <= 17)) add(rnd() < .5 ? 'pine' : 'tree', x, y, 1, 1, { b: rnd() < .25 }); continue; }
      if (t == 6 && rnd() < .5 && !(x >= 3 && x <= 10 && y >= 7 && y <= 13)) add('pine', x, y);
      else if (t == 6 && rnd() < .25) add('shroom', x, y, 1, 1, { walk: 1, ph: rnd() * 6 });
      else if (t == 0 && rnd() < .05 && !(x >= 7 && x <= 21 && y >= 18 && y <= 30) && Math.abs(x - 14) > 2) add(rnd() < .7 ? 'tree' : 'rock', x, y, 1, 1, { b: rnd() < .35 });
      else if ((t == 0 || t == 3) && rnd() < .08) add('flower', x, y, 1, 1, { walk: 1, c: ['#ffd6e7', '#fff3a6', '#c9b8ff', '#9fe8ff'][Math.floor(rnd() * 4)] });
    }
    R.herbs = [[24, 25], [25, 30], [33, 27]].map(([x, y]) => { solid[idx(x, y)] = 0; return add('herb', x, y, 1, 1, { walk: 1 }); });
    R.NPC = npcs({ orfeo: { n: 'Anziano Orfeo', x: 12, y: 22, c: '#f0d6be', cape: '#5a3fb0', hair: '#f4f1ff', lt: 'O', staff: 1 }, mira: { n: 'Mira la pescatrice', x: R0 - 2, y: 24, c: '#ffd9b5', cape: '#2f8fa8', hair: '#a8522c', lt: 'M' }, talia: { n: 'Guardia Talia', x: 16, y: 4, c: '#e9bf98', cape: '#9b2f45', hair: '#2a2233', lt: 'T', helm: 1 } });
    R.ZONES = { forest: [2, 3, 10, 15, 'wisp'], field: [19, 20, 26, 31, 'slime'] }; R.home = [14, 25];
    R.labels = [['Bosco Sussurrante', 2, 6], ['Villaggio', 10, 31], ['Rovine di Vetro', 33, 3], ['Porta del Tempio', 17, 2], ['Fiume', R0 + 3, 24]];
    return R;
  }
  function buildPalude() {
    seed = 31; g = new Uint8Array(MW * MH).fill(7); solid = new Uint8Array(MW * MH); objs = [];
    const isl = (cx, cy, rx, ry) => { for (let y = cy - ry - 1; y <= cy + ry + 1; y++) for (let x = cx - rx - 1; x <= cx + rx + 1; x++) if (inb(x, y) && ((x - cx) / (rx + .5)) ** 2 + ((y - cy) / (ry + .5)) ** 2 + Math.sin(x * 1.7 + y * 2.3) * .12 <= 1) g[idx(x, y)] = 9; };
    const walk = (x0, y0, x1, y1) => { for (let y = Math.min(y0, y1); y <= Math.max(y0, y1); y++) for (let x = Math.min(x0, x1); x <= Math.max(x0, x1); x++) if (inb(x, y) && WET(g[idx(x, y)])) g[idx(x, y)] = 8; };
    [[23, 26, 7, 4], [22, 31, 4, 2], [7, 21, 5, 4], [9, 8, 6, 4], [22, 9, 6, 4], [37, 17, 5, 5], [36, 28, 5, 3], [37, 5, 5, 3]].forEach(a => isl(...a));
    walk(11, 24, 17, 24); walk(23, 13, 23, 22); walk(14, 9, 17, 9); walk(28, 9, 32, 9); walk(32, 6, 32, 9); walk(29, 27, 32, 27); walk(36, 21, 36, 26); walk(24, 16, 33, 16); walk(8, 12, 8, 17);
    for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (g[idx(x, y)] == 9 && rnd() < .16) g[idx(x, y)] = 10;
    for (let y = 23; y <= 29; y++) for (let x = 17; x <= 29; x++) if (g[idx(x, y)] == 10) g[idx(x, y)] = 9;
    const R = { id: 'palude', name: 'Palude delle Lanterne', bg: '#10241f' };
    R.arch = add('arch', 20, 33, 4, 1);
    [[17, 23, '#6b4f8f'], [27, 23, '#3f7a6a'], [27, 28, '#8f5a3a']].forEach(([x, y, c]) => add('stilt', x, y, 2, 2, { c }));
    [[20, 25], [26, 25], [20, 29]].forEach(([x, y]) => add('lamp', x, y));
    R.well = add('well', 23, 29);
    R.lamps = [[8, 19], [9, 6], [22, 7], [39, 15], [38, 28]].map(([x, y], i) => add('plamp', x, y, 1, 1, { i }));
    R.net = add('net', 4, 22, 1, 1, { walk: 1 });
    R.hut = add('hut', 36, 3, 3, 2);
    // un albero si pianta solo se non chiude nessun passaggio: tutto ciò che si raggiungeva dall'arrivo resta raggiungibile
    const reach = () => { const seen = new Uint8Array(MW * MH), st = [idx(22, 31)]; seen[st[0]] = 1; let n = 0; while (st.length) { const c = st.pop(), x = c % MW, y = (c - x) / MW; n++;
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { const nx = x + dx, ny = y + dy, j = idx(nx, ny); if (free(nx, ny) && !seen[j]) { seen[j] = 1; st.push(j); } } } return n; };
    let open = reach(); const tree = (k, x, y) => { solid[idx(x, y)] = 1; const n = reach(); if (n < open - 1) { solid[idx(x, y)] = 0; return; } open = n; add(k, x, y); };
    const keep = (x, y) => Math.abs(x - R.net.x) <= 1 && Math.abs(y - R.net.y) <= 1;   // niente alberi sopra o intorno alla rete di Bruno
    for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) { const t = g[idx(x, y)], k = idx(x, y); if (solid[k] || PATHY(t) || keep(x, y)) continue;
      if (t == 9 || t == 10) { if (y >= 22 && y <= 32 && x >= 16 && x <= 30) { if (rnd() < .05 && !(x >= 19 && x <= 27)) add('flower', x, y, 1, 1, { walk: 1, c: ['#c9b8ff', '#9fe8ff', '#ffe08a'][Math.floor(rnd() * 3)] }); continue; }
        const nearPath = [[1, 0], [-1, 0], [0, 1], [0, -1]].some(([dx, dy]) => inb(x + dx, y + dy) && PATHY(g[idx(x + dx, y + dy)]));
        const r = rnd(); if (!nearPath && r < .09) tree(rnd() < .6 ? 'cypress' : 'deadtree', x, y); else if (r < .2) add('reed', x, y, 1, 1, { walk: 1, ph: rnd() * 6 }); else if (r < .25) add('shroom', x, y, 1, 1, { walk: 1, ph: rnd() * 6, teal: 1 }); }
      else if (t == 7 && rnd() < .05) add('lily', x, y, 1, 1, { walk: 1, ph: rnd() * 6 }); }
    R.NPC = npcs({ ilde: { n: 'Nonna Ilde', x: 25, y: 25, c: '#ead2bc', cape: '#3f7a6a', hair: '#dcd8e8', lt: 'I', staff: 1 }, bruno: { n: 'Bruno il barcaiolo', x: 19, y: 27, c: '#c99a74', cape: '#8f5a3a', hair: '#3a2416', lt: 'B' } });
    R.ZONES = { west: [3, 5, 15, 25, 'toad'], east: [32, 13, 42, 31, 'toad'], centre: [16, 5, 28, 13, 'will'] }; R.home = [23, 27];
    R.labels = [['Borgo delle Palafitte', 16, 32], ['Canneto', 2, 17], ['Isola dei Cipressi', 3, 3], ['Capanna della Strega', 30, 1.5], ['Arco della Valle', 25, 33.5]];
    return R;
  }
  function paintGround() {
    const cnv = document.createElement('canvas'); cnv.width = MW * T; cnv.height = MH * T; const c = cnv.getContext('2d'); seed = 99; const pal = RG.id == 'palude';
    for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) { const t = g[idx(x, y)]; rnd(); c.fillStyle = t == 6 ? '#326c4c' : t == 9 || t == 10 ? '#4a6b44' : t == 7 ? '#163a3a' : '#64ab5b'; c.fillRect(x * T, y * T, T, T);
      if (t == 0 || t == 6 || t == 9 || t == 10) { c.fillStyle = t == 6 ? 'rgba(80,40,120,.16)' : t >= 9 ? 'rgba(40,30,20,.18)' : 'rgba(255,240,170,.09)'; for (let k = 0; k < 3; k++) { c.beginPath(); c.ellipse(x * T + rnd() * T, y * T + rnd() * T, 6 + rnd() * 9, 3 + rnd() * 3, 0, 0, 7); c.fill(); }
        c.strokeStyle = t == 6 ? 'rgba(160,220,170,.18)' : t >= 9 ? 'rgba(150,200,140,.2)' : 'rgba(30,80,30,.25)'; c.lineWidth = 1.5; for (let k = 0; k < 2; k++) { const gx = x * T + rnd() * T, gy = y * T + rnd() * T; c.beginPath(); c.moveTo(gx, gy); c.lineTo(gx - 2, gy - 6); c.moveTo(gx + 3, gy); c.lineTo(gx + 4, gy - 5); c.stroke(); } } }
    const blob = (ts, r, col) => { c.fillStyle = col; const on = (x, y) => inb(x, y) && ts.includes(g[idx(x, y)]); for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (on(x, y)) { c.beginPath(); c.arc(x * T + T / 2, y * T + T / 2, r, 0, 7); c.fill(); if (on(x + 1, y)) c.fillRect(x * T + T / 2, y * T + T / 2 - r, T, 2 * r); if (on(x, y + 1)) c.fillRect(x * T + T / 2 - r, y * T + T / 2, 2 * r, T); if (on(x + 1, y) && on(x, y + 1) && on(x + 1, y + 1)) c.fillRect(x * T + T / 2, y * T + T / 2, T, T); } };
    if (pal) { blob([7, 8], T * .74, '#0f2e30'); blob([7, 8], T * .6, '#1d4a45'); blob([7, 8], T * .36, '#2a5f55');
      c.fillStyle = 'rgba(160,230,200,.35)'; for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (g[idx(x, y)] == 7 && rnd() < .3) { c.beginPath(); c.arc(x * T + rnd() * T, y * T + rnd() * T, 1.5, 0, 7); c.fill(); }
      for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (g[idx(x, y)] == 8) { const hz = inb(x - 1, y) && g[idx(x - 1, y)] == 8 || inb(x + 1, y) && g[idx(x + 1, y)] == 8; c.fillStyle = 'rgba(0,0,0,.3)'; c.fillRect(x * T + 2, y * T + 6, T - 4, T - 4);
        c.fillStyle = '#7a5a36'; if (hz) c.fillRect(x * T, y * T + 8, T, T - 16); else c.fillRect(x * T + 8, y * T, T - 16, T); c.fillStyle = '#5a3f22'; for (let k = 0; k < 4; k++) hz ? c.fillRect(x * T + k * 12 + 4, y * T + 8, 2, T - 16) : c.fillRect(x * T + 8, y * T + k * 12 + 4, T - 16, 2);
        c.fillStyle = '#3a2814'; if (hz) { c.fillRect(x * T + 4, y * T + T - 10, 4, 8); c.fillRect(x * T + T - 8, y * T + T - 10, 4, 8); } else { c.fillRect(x * T + 6, y * T + 4, 4, 6); c.fillRect(x * T + T - 10, y * T + 24, 4, 6); } }
      blob([1], T * .5, '#7a6a4a'); }
    else { blob([3, 2], T * .8, '#e6cf93'); blob([2], T * .76, '#1d5f8f'); blob([2], T * .62, '#2f86b8'); blob([2], T * .38, '#3c9ac9'); blob([1, 4], T * .64, '#c9a46e'); blob([1], T * .54, '#d8b77f');
      for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (g[idx(x, y)] == 1 && rnd() < .55) { const sx = x * T + 8 + rnd() * 28, sy = y * T + 8 + rnd() * 28; c.fillStyle = 'rgba(120,90,60,.25)'; c.beginPath(); c.roundRect(sx, sy, 10 + rnd() * 8, 7 + rnd() * 5, 4); c.fill(); }
      c.fillStyle = 'rgba(255,255,255,.5)'; for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) if (g[idx(x, y)] == 2 && rnd() < .4) { c.beginPath(); c.arc(x * T + rnd() * T, y * T + rnd() * T, 1.5, 0, 7); c.fill(); }
      for (let y = 0; y < MH; y++) for (let x = 0; x < MW; x++) { const t = g[idx(x, y)];
        if (t == 5) { c.fillStyle = rnd() < .5 ? '#aba8cf' : '#b6b3d8'; c.fillRect(x * T + 1, y * T + 1, T - 2, T - 2); c.fillStyle = 'rgba(60,50,110,.2)'; c.fillRect(x * T + 1, y * T + T - 6, T - 2, 5); if (rnd() < .35) { c.fillStyle = 'rgba(90,160,90,.55)'; c.beginPath(); c.ellipse(x * T + rnd() * T, y * T + rnd() * T, 8, 4, 0, 0, 7); c.fill(); } }
        if (t == 4) { c.fillStyle = '#8f6236'; c.fillRect(x * T, y * T + 2, T, T - 4); c.fillStyle = '#6e4520'; for (let k = 0; k < 4; k++) c.fillRect(x * T + k * 12 + 10, y * T + 2, 2, T - 4); c.fillStyle = '#4f2f16'; c.fillRect(x * T, y * T, T, 5); c.fillRect(x * T, y * T + T - 5, T, 5); } } }
    seed = 7; return cnv;
  }
  const REGIONS = {};
  function useRegion(id) { if (!REGIONS[id]) { RG = (id == 'palude' ? buildPalude : buildValle)(); RG.g = g; RG.solid = solid; RG.objs = objs; RG.ground = paintGround(); REGIONS[id] = RG; }
    RG = REGIONS[id]; g = RG.g; solid = RG.solid; objs = RG.objs; ground = RG.ground; NPC = RG.NPC; ZONES = RG.ZONES; }
  useRegion('valle');

  /* ---------- stato (dal server) ---------- */
  const V = REGIONS.valle, chest = V.chest, herbs = V.herbs;
  let ST = null, H = null, PR = {}, foes = [], B = null, ally = null;
  const P = { x: 14, y: 25, way: [], dir: 1, walk: 0, act: null, vx: 0, vy: 0, mark: null };
  const q = () => PR['valle.main'] || 0, side = () => PR['valle.mira'] || 0, herbTaken = i => PR['valle.herb.' + i] == 1;
  const pq = () => PR['palude.main'] || 0, bq = () => PR['palude.bruno'] || 0, lit = i => PR['palude.lamp.' + i] == 1, litN = () => [0, 1, 2, 3, 4].filter(lit).length, shards = () => PR['palude.shards'] || 0;
  const pal = () => RG.id == 'palude';
  const STEPS = ['Parla con l’Anziano Orfeo in piazza', 'Sconfiggi 3 Spiritelli d’ombra nel Bosco Sussurrante', 'Apri lo scrigno nelle Rovine di Vetro, oltre il ponte', 'Riporta il Sigillo a Orfeo', 'Apri la Porta del Tempio a nord'];
  const PSTEPS = ['Parla con Nonna Ilde al Borgo delle Palafitte', 'Accendi le 5 lanterne della palude', 'Sconfiggi i fuochi fatui e raccogli 3 frammenti di luce', 'Affronta la Strega nella sua capanna, a nord-est', 'Torna da Nonna Ilde'];
  const near = list => list.reduce((b, o) => !b || Math.hypot(o.x - P.x, o.y - P.y) < Math.hypot(b.x - P.x, b.y - P.y) ? o : b, null);
  const goal = () => pal() ? (pq() == 0 || pq() == 4 ? NPC.ilde : pq() == 1 ? near(RG.lamps.filter(l => !lit(l.i))) : pq() == 2 ? { x: 22, y: 10 } : pq() == 3 ? { x: 37, y: 5 } : null)
    : (q() == 0 || q() == 3 ? NPC.orfeo : q() == 1 ? { x: 6, y: 9 } : q() == 2 ? chest : q() == 4 || (q() >= 5 && pq() < 5) ? { x: 14.5, y: 1 } : null);
  const objective = () => { const o = goal(); return o ? o : null; };
  let el = {};
  function apply(s) { ST = s; H = s.hero; PR = s.progress || {}; chest.open = q() >= 3; hud(); }
  let lastQ = '';
  function hud() {
    if (!H || !el.lv) return;
    el.lv.textContent = H.level; el.bc.textContent = (H.title || 'Eroe'); el.bcv.textContent = H.potions + ' 🧪';
    el.hp.style.width = 100 * H.hp / H.max_hp + '%'; el.mp.style.width = 100 * H.mp / H.max_mp + '%'; el.xp.style.width = 100 * H.xp / H.need + '%';
    const cnt = i => pal() ? (i == 1 ? ` (${litN()}/5)` : i == 2 ? ` (${shards()}/3)` : '') : (i == 1 ? ` (${PR['valle.kills'] || 0}/3)` : '');
    const st = pal() ? PSTEPS : STEPS, n = pal() ? pq() : q();
    el.qh.textContent = pal() ? 'Capitolo 2 · Le Lanterne della Palude' : 'Capitolo 1 · Il sentiero del Tempio';
    el.qcur.textContent = n < 5 ? st[n] + cnt(n) : pal() ? 'Capitolo 2 completato' : pq() < 5 ? 'Attraversa la Porta: la Palude ti aspetta' : 'Capitolo 1 completato';
    el.ql.innerHTML = st.map((x, i) => `<li class="${i < n ? 'ok' : i == n ? 'on' : ''}">${x}${i == n ? cnt(i) : ''}</li>`).join('');
    el.side.textContent = pal() ? (bq() == 0 ? 'Secondaria: parla con Bruno il barcaiolo' : bq() == 1 ? 'Bruno: ritrova la sua rete nel Canneto, a ovest' : bq() == 2 ? 'Bruno: riportagli la rete' : 'Bruno: completata ✓')
      : side() == 0 ? 'Secondaria: parla con Mira al fiume' : side() == 1 ? `Mira: raccogli 3 erbe lunari (${[0, 1, 2].filter(herbTaken).length}/3)` : side() == 2 ? 'Mira: torna da lei con le erbe' : 'Mira: completata ✓';
    const k = RG.id + n; if (lastQ && lastQ != k && lastQ[0] == k[0]) { el.quest.classList.remove('new'); void el.quest.offsetWidth; el.quest.classList.add('new'); } lastQ = k;
  }
  const toast = m => api.toast(m);
  const err = e => toast(e.message || String(e));
  const gainToast = gn => { if (!gn) return; const p = []; if (gn.xp) p.push('+' + gn.xp + ' XP'); if (gn.bc) p.push('+' + gn.bc + ' BC'); if (gn.levels) p.push('livello ' + gn.level + '!'); if (gn.potion) p.push('una pozione'); if (p.length) toast(p.join(' · ')); };
  async function refresh() { apply(await api.rpc('adv_state')); }

  /* ---------- dialoghi ---------- */
  function say(n, lines, end) { let i = 0; el.dlg.hidden = false; el.dnm.textContent = n.n; el.dpt.textContent = n.lt || '✦'; el.dpt.style.background = n.cape || '#5b3fd1';
    const show = () => { el.dtx.textContent = lines[i]; el.dbt.innerHTML = `<button class="b v" data-av="next">${i < lines.length - 1 ? 'Continua' : 'Va bene'}</button>`; el.dbt.firstChild.onclick = () => { i++; if (i < lines.length) show(); else { el.dlg.hidden = true; end && end(); } }; }; show(); }
  const LINES = {
    'orfeo:quest:1': ['Ah, finalmente sei arrivato. La Porta del Tempio è sigillata da cent’anni.', 'Gli spiriti d’ombra si sono svegliati nel Bosco Sussurrante, a ovest. Scacciane tre e torna più forte.', 'Poi cerca il Sigillo nelle Rovine di Vetro, oltre il ponte a est.'],
    'orfeo:quest:4': ['Il Sigillo di Vetro! Lo sento vibrare tra le tue mani.', 'Portalo alla Porta del Tempio, a nord. Talia ti farà passare.'],
    'mira:side:1': ['Le erbe lunari crescono lungo il fiume, a sud. Brillano di azzurro.', 'Me ne porti tre? Ti preparo delle pozioni.'],
    'mira:side:3': ['Sono perfette! Ecco tre pozioni e qualche BC.'],
    'ilde:pquest:1': ['Un viaggiatore della Valle! Non se ne vedevano da quando è calata la nebbia.', 'La Strega del Canneto ha spento le cinque lanterne della palude, e senza luce la nebbia si mangia i sentieri.', 'Riaccendile: sono sparse sulle isole intorno al Borgo. Segui le passerelle.'],
    'ilde:pquest:5': ['La nebbia si è alzata… vedo di nuovo l’acqua brillare.', 'Il Borgo non lo dimenticherà. Da oggi per noi sei la Lanterna della Palude.', 'Oltre la palude il viaggio continua: nuove terre si apriranno nelle prossime stagioni.'],
    'bruno:bruno:1': ['Ehi, tu. Hai l’aria di chi non ha paura del fango.', 'La mia rete buona è rimasta impigliata nel Canneto, a ovest, quando è arrivata la nebbia. Me la riporti?'],
    'bruno:bruno:3': ['La mia rete! Ancora intera, guarda qua.', 'Prendi queste pozioni, me le ha fatte Ilde. E qualche BC per il disturbo.']
  };
  const idle = id => ({ orfeo: [q() == 1 ? 'Il bosco è a ovest, oltre le case. Gli spiriti brillano di viola.' : q() == 2 ? 'Le rovine sono oltre il ponte, a est. Attento al loro custode.' : q() >= 5 ? 'Il Tempio ti ha riconosciuto. Oltre la Porta c’è la Palude delle Lanterne.' : 'La Porta è a nord: segui le pietre runiche.'],
    mira: [side() == 3 ? 'Grazie ancora! Il fiume è tranquillo oggi.' : 'Ne mancano ancora: cercale lungo l’acqua, a sud.'],
    talia: [q() < 4 ? 'Nessuno passa la Porta senza il Sigillo di Vetro.' : q() == 4 ? 'Il Sigillo! Avvicinalo alla Porta.' : 'La Porta è aperta: buon viaggio, eroe.'],
    ilde: [pq() == 1 ? `Hai acceso ${litN()} lanterne su 5. Le altre brillano appena, nella nebbia.` : pq() == 2 ? 'Con le lanterne accese i fuochi fatui escono allo scoperto, sull’isola a nord. Portami tre frammenti della loro luce.' : pq() == 3 ? 'I frammenti tremano: sentono la Strega. La sua capanna è a nord-est, oltre la passerella.' : 'Riposati al pozzo, se ne hai bisogno. L’acqua qui è ancora buona.'],
    bruno: [bq() == 1 ? 'La rete è nel Canneto, a ovest: segui la passerella oltre le canne.' : bq() == 3 ? 'Con la rete buona stasera si mangia anguilla!' : 'Il Borgo è piccolo, ma non lo lasciamo alla Strega.'] }[id] || ['…']);
  async function talk(id) { try { const r = await api.rpc('adv_event', { p_kind: 'talk', p_ref: id }); apply(r.state); say(NPC[id], LINES[id + ':' + r.msg] || idle(id), () => { gainToast(r.gain); if (r.msg == 'quest:1') toast('Nuova missione: il Bosco Sussurrante'); if (r.msg == 'pquest:1') toast('Nuova missione: le cinque lanterne'); if (r.msg == 'bruno:1') toast('Missione secondaria: la rete di Bruno'); }); } catch (e) { err(e); } }
  async function useChest() { try { const r = await api.rpc('adv_event', { p_kind: 'chest' }); apply(r.state); toast('Hai trovato il Sigillo di Vetro e l’Amuleto della lucciola!'); setTimeout(() => gainToast(r.gain), 2600); }
    catch (e) { if (/Custode/.test(e.message)) startBattle('guard', null); else err(e); } }
  async function useGate() { if (q() >= 5) return travel('palude');
    try { const r = await api.rpc('adv_event', { p_kind: 'gate' }); apply(r.state); if (r.msg == 'quest:5') say({ n: 'Porta del Tempio', lt: '✦', cape: '#b9801c' }, ['Il Sigillo si accende: la Porta si apre su una scala di luce.', 'Hai completato il Capitolo 1. Oltre la scala, la nebbia della Palude delle Lanterne.'], () => { gainToast(r.gain); setTimeout(() => alive && travel('palude'), 1200); }); else toast('La Porta è aperta.'); } catch (e) { err(e); } }
  async function useWell() { try { const r = await api.rpc('adv_event', { p_kind: 'well' }); apply(r.state); toast(pal() ? 'Bevi al pozzo del Borgo: vita ed energia al massimo' : 'Bevi al pozzo: vita ed energia al massimo'); } catch (e) { err(e); } }
  async function pickHerb(i) { try { const r = await api.rpc('adv_event', { p_kind: 'herb', p_ref: String(i) }); apply(r.state); toast(r.msg == 'side:2' ? 'Hai tutte e tre le erbe: torna da Mira' : 'Erba lunare raccolta'); } catch (e) { err(e); } }
  async function lightLamp(i) { if (lit(i)) return toast('Questa lanterna è già accesa');
    try { const r = await api.rpc('adv_event', { p_kind: 'lamp', p_ref: String(i) }); apply(r.state); flash = { x: RG.lamps[i].x, y: RG.lamps[i].y, t: 0 };
      if (r.msg == 'pquest:2') say({ n: 'Lanterna', lt: '✦', cape: '#b9801c' }, ['L’ultima lanterna si accende e la nebbia arretra.', 'Nella luce, sull’isola a nord del Borgo, danzano i fuochi fatui. Ilde ha bisogno di tre frammenti della loro luce.'], () => gainToast(r.gain));
      else toast(`Lanterna accesa (${litN()}/5) · +${(r.gain && r.gain.xp) || 10} XP`); } catch (e) { err(e); } }
  async function takeNet() { try { const r = await api.rpc('adv_event', { p_kind: 'net' }); apply(r.state); toast('Hai ritrovato la rete di Bruno: riportagliela al Borgo'); } catch (e) { toast(/vecchia rete/.test(e.message) ? 'Una vecchia rete impigliata tra le canne. Di chi sarà?' : e.message); } }
  function useHut() { if (pq() == 3) return startBattle('witch', null);
    toast(pq() < 3 ? 'La capanna è chiusa da un incantesimo. Prima servono le lanterne e i frammenti di luce.' : 'La capanna è vuota: della Strega resta solo un cappello.'); }
  let fade = 0;
  async function travel(to) { if (fade) return; stopInput();
    try { fade = 1; el.fade.style.opacity = 1; await wait(380); const r = await api.rpc('adv_travel', { p_region: to }); enterRegion(r.state);
      if (r.first && to == 'palude') setTimeout(() => alive && say({ n: 'Palude delle Lanterne', lt: '✦', cape: '#3f7a6a' }, ['La scala di luce ti porta in una palude avvolta dalla nebbia.', 'Poco lontano brillano le finestre di un borgo su palafitte. Forse lì sanno cosa è successo.']), 500);
      else toast(to == 'palude' ? 'Palude delle Lanterne' : 'Valle del Tempio');
    } catch (e) { err(e); } finally { el.fade.style.opacity = 0; setTimeout(() => fade = 0, 400); } }
  function enterRegion(s) { useRegion(s.hero.region == 'palude' ? 'palude' : 'valle'); apply(s); P.way = []; P.act = null; P.vx = P.vy = 0; P.mark = null;
    P.x = +H.x; P.y = +H.y; if (!free(Math.round(P.x), Math.round(P.y))) [P.x, P.y] = RG.home; camInit = 0; ally = null; syncAlly(); savedPos = '';
    if (el.cvm) el.cvm.setAttribute('aria-label', 'Mappa: ' + RG.name + '. Tocca per andare, tieni premuto e trascina per camminare');
    foes = []; for (const [z, Zn] of Object.entries(ZONES)) for (let i = 0; i < (pal() ? 3 : 4); i++) spawn(Zn[4], z); }

  /* ---------- movimento ---------- */
  const RAD = .3, SPD = 4.4;
  const blockedAt = (px, py) => { for (const [ox, oy] of [[-RAD, -RAD], [RAD, -RAD], [-RAD, RAD], [RAD, RAD]]) if (!free(Math.round(px + ox), Math.round(py + oy))) return true; return false; };
  const clear = (ax, ay, bx, by) => { const n = Math.ceil(Math.hypot(bx - ax, by - ay) / .15); for (let i = 1; i <= n; i++) { const k = i / n; if (blockedAt(ax + (bx - ax) * k, ay + (by - ay) * k)) return false; } return true; };
  function route(tx, ty, adj) {
    const sx = Math.round(P.x), sy = Math.round(P.y), N = MW * MH, dist = new Float32Array(N).fill(1e9), prev = new Int32Array(N).fill(-1), done = new Uint8Array(N);
    const goal = (x, y) => adj ? Math.max(Math.abs(x - tx), Math.abs(y - ty)) == 1 && !(x == tx && y == ty) : x == tx && y == ty; dist[idx(sx, sy)] = 0; let end = -1;
    for (;;) { let c = -1, b = 1e9; for (let i = 0; i < N; i++) if (!done[i] && dist[i] < b) { b = dist[i]; c = i; } if (c < 0) break; done[c] = 1; const x = c % MW, y = (c - x) / MW; if (goal(x, y)) { end = c; break; }
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]) { const nx = x + dx, ny = y + dy; if (!free(nx, ny)) continue; if (dx && dy && (!free(x + dx, y) || !free(x, y + dy))) continue;
        const nd = dist[c] + (dx && dy ? 1.414 : 1), j = idx(nx, ny); if (nd < dist[j]) { dist[j] = nd; prev[j] = c; } } }
    if (end < 0) return null; const pts = []; for (let c = end; c != idx(sx, sy); c = prev[c]) pts.unshift([c % MW, (c - c % MW) / MW]);
    const out = []; let cx = P.x, cy = P.y, i = 0; while (i < pts.length) { let j = pts.length - 1; while (j > i && !clear(cx, cy, pts[j][0], pts[j][1])) j--; out.push(pts[j]); [cx, cy] = pts[j]; i = j + 1; } return out;
  }
  function goTo(tx, ty, adj, act) { if (adj && Math.hypot(tx - P.x, ty - P.y) < 1.6) { P.way = []; P.act = null; act && act(); return; }
    const r = route(tx, ty, adj); if (!r) { toast('Non si può arrivare lì'); return; } P.way = r; P.act = act; P.mark = [tx, ty]; if (!r.length && act) { P.act = null; act(); } }
  function step(mx, my, dt) { const m = Math.hypot(mx, my); if (m < .01) { P.vx *= .7; P.vy *= .7; } else { const s = SPD * Math.min(1, m); P.vx += (mx / m * s - P.vx) * Math.min(1, dt * 14); P.vy += (my / m * s - P.vy) * Math.min(1, dt * 14); }
    const dx = P.vx * dt, dy = P.vy * dt; if (!blockedAt(P.x + dx, P.y)) P.x += dx; else P.vx = 0; if (!blockedAt(P.x, P.y + dy)) P.y += dy; else P.vy = 0;
    const sp = Math.hypot(P.vx, P.vy); if (Math.abs(P.vx) > .2) P.dir = Math.sign(P.vx); P.walk = sp > .3 ? P.walk + dt * sp * 3.4 : 0; }
  function spawn(k, z) { const Z = ZONES[z]; for (let i = 0; i < 60; i++) { const x = Z[0] + Math.floor(rnd() * (Z[2] - Z[0])), y = Z[1] + Math.floor(rnd() * (Z[3] - Z[1])); if (free(x, y) && Math.hypot(x - P.x, y - P.y) > 4) { foes.push({ t: 'foe', k, z, x, y, tx: x, ty: y, wait: rnd() * 2, ph: rnd() * 6 }); return; } } }

  /* ---------- battaglie (il server decide, qui si anima) ---------- */
  let bx = null, bcv = null;
  async function startBattle(kind, f, resume) {
    try { const r = resume || await api.rpc('adv_battle_start', { p_foe: kind }); stopInput(); P.way = []; P.vx = P.vy = 0;
      B = { id: r.id, k: r.foe, n: r.name, hp: r.foe_hp, max: r.foe_max, boss: !!r.boss, f, busy: 0, lunge: 0, elunge: 0, shake: 0, curse: 0 };
      el.bat.hidden = false; el.ben.textContent = r.name; el.blog.textContent = r.foe == 'guard' ? 'Il Custode si stacca dalle rovine!' : r.foe == 'witch' ? 'La Strega del Canneto esce dalla capanna, ridendo!' : ({ wisp: 'Uno spiritello d’ombra', slime: 'Una melma dei campi', toad: 'Un rospo di torba', will: 'Un fuoco fatuo' }[r.foe] || r.name) + ' ti sbarra la strada!'; bhud();
    } catch (e) { err(e); }
  }
  function bhud() { el.bhh.textContent = H.hp + '/' + H.max_hp; el.bhb.style.width = 100 * H.hp / H.max_hp + '%'; el.bmb.style.width = 100 * H.mp / H.max_mp + '%'; el.beh.textContent = B.hp + '/' + B.max; el.beb.style.width = 100 * B.hp / B.max + '%'; el.pc.textContent = '× ' + H.potions;
    el.bat.querySelector('[data-a=arc]').disabled = H.mp < 4; el.bat.querySelector('[data-a=pot]').disabled = !H.potions; el.bat.querySelector('[data-a=run]').disabled = B.boss; hud(); }
  function float(txt, col, right) { const r = bcv.getBoundingClientRect(), rr = root.getBoundingClientRect(), e = document.createElement('div'); e.className = 'fl'; e.textContent = txt; e.style.color = col; e.style.left = (r.left - rr.left + r.width * (right ? .72 : .26)) + 'px'; e.style.top = (r.top - rr.top + r.height * .3) + 'px'; root.appendChild(e); setTimeout(() => e.remove(), 1000); }
  const wait = ms => new Promise(r => setTimeout(r, ms));
  async function act(a) { if (!B || B.busy) return; B.busy = 1; B.curse = 0;
    let r; try { r = await api.rpc('adv_battle_act', { p_battle: B.id, p_action: a }); } catch (e) { B.busy = 0; err(e); return; }
    for (const ev of r.events) {
      if (ev.k == 'atk' || ev.k == 'arc') { B.lunge = 1; await wait(180); B.hp = Math.max(0, B.hp - ev.v); B.shake = 1; float('−' + ev.v + (ev.crit ? '!' : ''), ev.crit ? '#ffe08a' : '#fff', 1); el.blog.textContent = ev.k == 'arc' ? 'La Lama arcana squarcia l’ombra!' : ev.crit ? 'Colpo critico!' : 'Colpisci il nemico.'; H.mp = r.hero.mp; bhud(); await wait(420); }
      else if (ev.k == 'ally') { B.hp = Math.max(0, B.hp - ev.v); B.shake = 1; float('−' + ev.v, '#c4b3ff', 1); el.blog.textContent = ev.name + ' ti aiuta!'; bhud(); await wait(380); }
      else if (ev.k == 'heal') { H.hp = Math.min(H.max_hp, H.hp + ev.v); H.potions = r.hero.potions; float('+' + ev.v, '#7ef0b0', 0); el.blog.textContent = 'Bevi una pozione.'; bhud(); await wait(450); }
      else if (ev.k == 'curse') { B.curse = 1; B.cfx = 1; el.blog.textContent = 'La Strega lancia una maledizione!'; await wait(520); }
      else if (ev.k == 'run' && !ev.ok) { el.blog.textContent = 'Non riesci a fuggire!'; await wait(400); }
      else if (ev.k == 'foe') { B.elunge = 1; await wait(180); H.hp = Math.max(0, H.hp - ev.v); float('−' + ev.v, '#ff8a9a', 0); el.blog.textContent = B.curse ? 'La maledizione ti colpisce in pieno!' : B.n + ' ti colpisce.'; bhud(); await wait(450); }
    }
    B.hp = r.foe_hp; Object.assign(H, r.hero); bhud();
    if (r.result) { await wait(250); end(r); } else B.busy = 0;
  }
  async function end(r) { const f = B.f, k = B.k, reg = RG.id, gn = r.gain || {}; el.bat.hidden = true;
    if (r.result == 'won') { if (f) { foes = foes.filter(x => x !== f); setTimeout(() => alive && RG.id == reg && spawn(f.k, f.z), 20000); } gainToast(gn);
      const later = m => setTimeout(() => alive && toast(m), 2600);
      if (gn.quest == 2 && k == 'wisp') later('Il bosco è libero: ora le Rovine di Vetro'); if (k == 'guard') later('Custode sconfitto! Ora apri lo scrigno');
      if (gn.shard && !gn.quest) later(`Frammento di luce (${gn.shard}/3)`); if (gn.quest == 3) later('Tre frammenti! La capanna della Strega si apre, a nord-est');
      if (k == 'witch') later('La Strega è sconfitta: la nebbia si alza. Torna da Nonna Ilde'); }
    else if (r.result == 'lost') { [P.x, P.y] = RG.home; toast(pal() ? 'Sei svenuto: i pescatori ti hanno riportato al Borgo' : 'Sei svenuto: Orfeo ti ha riportato in piazza'); }
    else { if (f) { const a = Math.atan2(P.y - f.y, P.x - f.x); for (let i = 0; i < 10; i++) step(Math.cos(a), Math.sin(a), .03); f.cool = 2; } toast('Sei fuggito'); }
    B = null; try { await refresh(); } catch (e) { } }

  /* ---------- disegno ---------- */
  let cv, cx, VW = 0, VH = 0, DPR = 1, Z = 1, camX = 0, camY = 0, camInit = 0;
  const sh = (c, x, y, w) => { c.fillStyle = 'rgba(15,20,40,.28)'; c.beginPath(); c.ellipse(x, y, w, w * .35, 0, 0, 7); c.fill(); };
  const glow = (c, x, y, r, col, a) => { const gr = c.createRadialGradient(x, y, 0, x, y, r); gr.addColorStop(0, col.replace('A', a)); gr.addColorStop(1, col.replace('A', 0)); c.fillStyle = gr; c.beginPath(); c.arc(x, y, r, 0, 7); c.fill(); };
  function person(c, x, y, o, s = 1, t = 0) {
    const w = Math.sin(o.walk || 0) * 3 * s, b = Math.abs(Math.sin(o.walk || 0)) * 2 * s, d = o.dir || 1;
    if (o.aura) { const p = .6 + Math.sin(t * 2.5) * .25; glow(c, x, y - 18 * s, 34 * s, 'rgba(255,214,110,A)', .45 * p); c.strokeStyle = `rgba(255,224,138,${.6 * p})`; c.lineWidth = 2 * s; c.beginPath(); c.ellipse(x, y, 18 * s, 6 * s, 0, 0, 7); c.stroke(); }
    sh(c, x, y + 2 * s, 13 * s);
    c.fillStyle = '#2b2440'; c.fillRect(x - 6 * s, y - 12 * s + w * .3, 5 * s, 12 * s - w * .3); c.fillRect(x + 1 * s, y - 12 * s - w * .3, 5 * s, 12 * s + w * .3);
    if (o.sword) { c.strokeStyle = '#d7dcef'; c.lineWidth = 3 * s; c.beginPath(); c.moveTo(x - 9 * s * d, y - 12 * s - b); c.lineTo(x - 16 * s * d, y - 44 * s - b); c.stroke(); c.fillStyle = '#f5b942'; c.fillRect(x - 17 * s * d - 3 * s, y - 40 * s - b, 6 * s, 3 * s); }
    c.fillStyle = o.cape; c.beginPath(); c.moveTo(x - 12 * s, y - 8 * s - b); c.quadraticCurveTo(x, y - 40 * s - b, x + 12 * s, y - 8 * s - b); c.closePath(); c.fill();
    if (o.trim) { c.strokeStyle = o.trim; c.lineWidth = 2 * s; c.beginPath(); c.moveTo(x - 12 * s, y - 8 * s - b); c.lineTo(x + 12 * s, y - 8 * s - b); c.stroke(); }
    c.fillStyle = o.body || '#efe9ff'; c.beginPath(); c.roundRect(x - 8 * s, y - 28 * s - b, 16 * s, 17 * s, 6 * s); c.fill(); c.fillStyle = 'rgba(0,0,0,.18)'; c.fillRect(x - 8 * s, y - 18 * s - b, 16 * s, 2.5 * s);
    if (o.staff) { c.strokeStyle = '#7a5230'; c.lineWidth = 3 * s; c.beginPath(); c.moveTo(x + 13 * s * d, y); c.lineTo(x + 13 * s * d, y - 50 * s); c.stroke(); glow(c, x + 13 * s * d, y - 52 * s, 10 * s, 'rgba(180,160,255,A)', .9); c.fillStyle = '#d9ccff'; c.beginPath(); c.arc(x + 13 * s * d, y - 52 * s, 3.5 * s, 0, 7); c.fill(); }
    c.fillStyle = o.c; c.beginPath(); c.arc(x, y - 35 * s - b, 10 * s, 0, 7); c.fill();
    if (o.hood) { c.fillStyle = o.hair; c.beginPath(); c.arc(x, y - 38 * s - b, 10 * s, Math.PI, 0); c.fill(); c.fillStyle = o.cape; c.beginPath(); c.arc(x, y - 37 * s - b, 12.5 * s, Math.PI * 1.02, Math.PI * 1.98); c.lineTo(x + 12 * s, y - 31 * s - b); c.quadraticCurveTo(x, y - 44 * s - b, x - 12 * s, y - 31 * s - b); c.fill(); }
    else if (o.helm) { c.fillStyle = '#c9cfe0'; c.beginPath(); c.arc(x, y - 37 * s - b, 11 * s, Math.PI, 0); c.fill(); c.fillStyle = '#9b2f45'; c.fillRect(x - 1.5 * s, y - 52 * s - b, 3 * s, 8 * s); }
    else { c.fillStyle = o.hair; c.beginPath(); c.arc(x, y - 38 * s - b, 10 * s, Math.PI, 0); c.fill(); }
    if (o.crown) { c.fillStyle = '#f5b942'; c.beginPath(); c.moveTo(x - 8 * s, y - 47 * s - b); c.lineTo(x - 8 * s, y - 54 * s - b); c.lineTo(x - 4 * s, y - 50 * s - b); c.lineTo(x, y - 56 * s - b); c.lineTo(x + 4 * s, y - 50 * s - b); c.lineTo(x + 8 * s, y - 54 * s - b); c.lineTo(x + 8 * s, y - 47 * s - b); c.fill(); }
    c.fillStyle = '#231b33'; c.beginPath(); c.arc(x + 3 * s * d, y - 34 * s - b, 1.6 * s, 0, 7); c.fill();
  }
  function heroLook() { const L = ST && ST.look || {}, cp = CAPE[L.cape] || CAPE.viola; return { c: SKIN[L.skin || 0], hair: HAIR[L.hair || 0], body: BODY[L.body || 0], cape: cp[1], trim: cp[2] ? '#ffe08a' : '#f5b942', hood: 1, sword: 1, aura: !!L.aura, crown: !!L.crown }; }
  const hueOf = s => [...String(s)].reduce((a, c) => a + c.charCodeAt(0), 0) % 360;
  /* i compagni dello Stagno: lo sprite in pixel art di eroi-pet.js (caricato solo quando serve); senza sprite, una lucciola colorata */
  const PET = {}; let petLib = 0;
  function petImg(a) { if (!a || !a.sprite) return null;
    if (!window.PetArt) { if (!petLib) { petLib = 1; const sc = document.createElement('script'); sc.src = 'eroi-pet.js?v=2'; sc.onload = () => { if (el.bag && !el.bag.hidden && el.bagb.querySelector('[data-al],.ally-on')) bag('zaino'); }; document.head.appendChild(sc); } return null; }
    const k = a.sprite + '|' + (a.tier || 0); if (k in PET) return PET[k] && PET[k].ok ? PET[k] : null;
    const d = PetArt.uri(a.sprite, a.tier || 0); if (!d) { PET[k] = null; return null; } const im = new Image(); PET[k] = im; im.onload = () => im.ok = 1; im.src = d.url; return null; }
  function familiar(c, x, y, a, t, sz = 46, walk = 0) { const im = petImg(a), hop = Math.abs(Math.sin(walk * .9)) * 5, bo = Math.sin(t * 3) * 1.5;
    if (im) { const h = sz, w = sz * im.width / im.height; sh(c, x, y, w * .3); if ((a.tier || 0) >= 6) glow(c, x, y - h * .4, h * .7, 'rgba(255,230,140,A)', .25 + Math.sin(t * 2) * .08);
      const sm = c.imageSmoothingEnabled; c.imageSmoothingEnabled = false; c.save(); c.translate(x, 0); if (P.dir < 0 && c === cx) c.scale(-1, 1); c.drawImage(im, -w / 2, y - h - hop + bo + h * .06, w, h); c.restore(); c.imageSmoothingEnabled = sm; return; }
    const h0 = hueOf(a.id); sh(c, x, y, 8); glow(c, x, y - 10 + bo, 16, `hsla(${h0},90%,70%,A)`, .35); c.fillStyle = `hsl(${h0},60%,55%)`; c.beginPath(); c.ellipse(x, y - 9 + bo - hop, 9, 8, 0, 0, 7); c.fill();
    c.fillStyle = `hsl(${h0},70%,75%)`; c.beginPath(); c.ellipse(x - 3, y - 12 + bo - hop, 3.5, 2.5, -.5, 0, 7); c.fill(); c.fillStyle = '#1b1230'; c.beginPath(); c.arc(x - 3, y - 9 + bo - hop, 1.4, 0, 7); c.arc(x + 3, y - 9 + bo - hop, 1.4, 0, 7); c.fill(); }
  function foeDraw(c, k, x, y, t, s = 1) { const bo = Math.sin(t * 3) * 3 * s;
    if (k == 'wisp') { sh(c, x, y, 11 * s); glow(c, x, y - 20 * s + bo, 30 * s, 'rgba(170,110,255,A)', .45); const gr = c.createLinearGradient(x, y - 40 * s, x, y); gr.addColorStop(0, '#f0dcff'); gr.addColorStop(1, '#6a2fd0'); c.fillStyle = gr; c.beginPath(); c.moveTo(x, y - 42 * s + bo); c.quadraticCurveTo(x + 16 * s, y - 16 * s + bo, x + 9 * s, y - 6 * s + bo); c.quadraticCurveTo(x, y + bo, x - 9 * s, y - 6 * s + bo); c.quadraticCurveTo(x - 16 * s, y - 16 * s + bo, x, y - 42 * s + bo); c.fill(); }
    else if (k == 'slime') { sh(c, x, y + 2 * s, 14 * s); const sq = Math.sin(t * 4) * 2 * s, gr = c.createLinearGradient(x, y - 24 * s, x, y); gr.addColorStop(0, '#8ff0a8'); gr.addColorStop(1, '#2f9a5c'); c.fillStyle = gr; c.beginPath(); c.ellipse(x, y - 10 * s, 15 * s + sq, 13 * s - sq, 0, Math.PI, 0); c.lineTo(x + 15 * s + sq, y); c.lineTo(x - 15 * s - sq, y); c.fill(); c.fillStyle = 'rgba(255,255,255,.45)'; c.beginPath(); c.ellipse(x - 6 * s, y - 16 * s, 4 * s, 2.5 * s, -.4, 0, 7); c.fill(); }
    else if (k == 'toad') { sh(c, x, y + 2 * s, 17 * s); const sq = Math.abs(Math.sin(t * 2.4)) * 3 * s; c.fillStyle = '#4f6b2f'; c.beginPath(); c.ellipse(x, y - 11 * s + sq * .3, 18 * s, 12 * s - sq * .3, 0, 0, 7); c.fill();
      c.fillStyle = '#6f8f3f'; c.beginPath(); c.ellipse(x, y - 14 * s, 13 * s, 7 * s, 0, 0, 7); c.fill(); c.fillStyle = '#8a7a3a'; for (const [dx, dy] of [[-8, -10], [6, -16], [10, -8], [-3, -18]]) { c.beginPath(); c.arc(x + dx * s, y + dy * s, 2 * s, 0, 7); c.fill(); }
      c.fillStyle = '#d8c070'; c.beginPath(); c.ellipse(x, y - 4 * s, 11 * s, 4 * s, 0, 0, Math.PI); c.fill(); c.fillStyle = '#4f6b2f'; for (const e of [-7, 7]) { c.beginPath(); c.arc(x + e * s, y - 22 * s + sq * .2, 5 * s, 0, 7); c.fill(); } c.fillStyle = '#ffe08a'; for (const e of [-7, 7]) { c.beginPath(); c.arc(x + e * s, y - 22 * s + sq * .2, 3 * s, 0, 7); c.fill(); } }
    else if (k == 'will') { glow(c, x, y - 22 * s + bo, 34 * s, 'rgba(120,255,210,A)', .5); for (let i = 0; i < 3; i++) { const a = t * 3 + i * 2.1; glow(c, x + Math.cos(a) * 16 * s, y - 22 * s + Math.sin(a) * 9 * s + bo, 7 * s, 'rgba(190,255,230,A)', .6); }
      const gr = c.createRadialGradient(x, y - 22 * s + bo, 2, x, y - 22 * s + bo, 14 * s); gr.addColorStop(0, '#f2fff9'); gr.addColorStop(.5, '#7ff0c8'); gr.addColorStop(1, 'rgba(40,180,150,0)'); c.fillStyle = gr; c.beginPath(); c.moveTo(x, y - 46 * s + bo); c.quadraticCurveTo(x + 15 * s, y - 24 * s + bo, x, y - 8 * s + bo); c.quadraticCurveTo(x - 15 * s, y - 24 * s + bo, x, y - 46 * s + bo); c.fill(); }
    else if (k == 'witch') { sh(c, x, y, 22 * s); glow(c, x, y - 36 * s, 50 * s, 'rgba(130,255,160,A)', .25 + Math.sin(t * 2) * .08); c.fillStyle = '#1f2a2a'; c.beginPath(); c.moveTo(x - 20 * s, y); c.quadraticCurveTo(x - 14 * s, y - 34 * s, x, y - 40 * s + bo); c.quadraticCurveTo(x + 14 * s, y - 34 * s, x + 20 * s, y); c.fill();
      c.fillStyle = '#2f4a3a'; for (let i = 0; i < 5; i++) { c.beginPath(); c.moveTo(x - 20 * s + i * 10 * s, y); c.lineTo(x - 15 * s + i * 10 * s, y - 8 * s); c.lineTo(x - 10 * s + i * 10 * s, y); c.fill(); }
      c.fillStyle = '#9fc08a'; c.beginPath(); c.arc(x, y - 44 * s + bo, 9 * s, 0, 7); c.fill(); c.fillStyle = '#1b2222'; c.beginPath(); c.moveTo(x - 18 * s, y - 46 * s + bo); c.lineTo(x + 18 * s, y - 46 * s + bo); c.lineTo(x + 4 * s, y - 52 * s + bo); c.lineTo(x + 12 * s, y - 76 * s + bo); c.lineTo(x - 6 * s, y - 52 * s + bo); c.fill(); c.fillStyle = '#7a3fd0'; c.fillRect(x - 7 * s, y - 52 * s + bo, 12 * s, 3 * s);
      c.strokeStyle = '#6a4a2a'; c.lineWidth = 3 * s; c.beginPath(); c.moveTo(x + 22 * s, y); c.lineTo(x + 26 * s, y - 56 * s); c.stroke(); glow(c, x + 26 * s, y - 58 * s, 14 * s, 'rgba(150,255,170,A)', .9); c.fillStyle = '#d8ffd8'; c.beginPath(); c.arc(x + 26 * s, y - 58 * s, 4 * s, 0, 7); c.fill(); }
    else { sh(c, x, y, 22 * s); glow(c, x, y - 34 * s, 46 * s, 'rgba(140,220,255,A)', .35); c.fillStyle = '#6fa8dc'; c.beginPath(); c.moveTo(x, y - 62 * s + bo); c.lineTo(x + 22 * s, y - 30 * s + bo); c.lineTo(x + 14 * s, y); c.lineTo(x - 14 * s, y); c.lineTo(x - 22 * s, y - 30 * s + bo); c.closePath(); c.fill(); c.fillStyle = '#c4e6fb'; c.beginPath(); c.moveTo(x, y - 62 * s + bo); c.lineTo(x - 22 * s, y - 30 * s + bo); c.lineTo(x - 4 * s, y - 26 * s + bo); c.closePath(); c.fill();
      c.fillStyle = '#4f80b4'; c.beginPath(); c.moveTo(x - 22 * s, y - 30 * s + bo); c.lineTo(x - 34 * s, y - 14 * s); c.lineTo(x - 24 * s, y - 12 * s); c.fill(); c.beginPath(); c.moveTo(x + 22 * s, y - 30 * s + bo); c.lineTo(x + 34 * s, y - 14 * s); c.lineTo(x + 24 * s, y - 12 * s); c.fill(); }
    if (k == 'toad') { c.fillStyle = '#1b1230'; c.fillRect(x - 8 * s, y - 23 * s, 2 * s, 3 * s); c.fillRect(x + 6 * s, y - 23 * s, 2 * s, 3 * s); return; }
    const ey = k == 'guard' ? y - 40 * s + bo : k == 'slime' ? y - 11 * s : k == 'witch' ? y - 44 * s + bo : k == 'will' ? y - 24 * s + bo : y - 17 * s + bo; c.fillStyle = k == 'guard' ? '#ffe08a' : k == 'witch' ? '#c8ff6a' : k == 'will' ? '#0f4a3a' : '#1b1230'; c.beginPath(); c.arc(x - 4 * s, ey, 2.2 * s, 0, 7); c.arc(x + 4 * s, ey, 2.2 * s, 0, 7); c.fill(); }
  function obj(o, t) { const X = o.x * T, Y = o.y * T, c = cx;
    if (o.t == 'tree') { sh(c, X + 24, Y + 44, 18); c.fillStyle = '#6a4428'; c.beginPath(); c.moveTo(X + 19, Y + 44); c.quadraticCurveTo(X + 24, Y + 30, X + 20, Y + 18); c.lineTo(X + 28, Y + 18); c.quadraticCurveTo(X + 25, Y + 30, X + 29, Y + 44); c.fill();
      c.fillStyle = '#2f7a45'; c.beginPath(); c.arc(X + 24, Y + 10, 22, 0, 7); c.arc(X + 12, Y + 16, 13, 0, 7); c.arc(X + 36, Y + 16, 13, 0, 7); c.fill(); c.fillStyle = '#4a9c58'; c.beginPath(); c.arc(X + 17, Y + 4, 13, 0, 7); c.arc(X + 31, Y + 8, 9, 0, 7); c.fill();
      if (o.b) { c.fillStyle = '#ffb3d9'; for (let k = 0; k < 5; k++) { c.beginPath(); c.arc(X + 10 + ((k * 37) % 28), Y + (k * 23) % 22, 2.6, 0, 7); c.fill(); } } }
    else if (o.t == 'pine') { sh(c, X + 24, Y + 44, 16); c.fillStyle = '#5a3a22'; c.fillRect(X + 21, Y + 32, 6, 12); for (let k = 0; k < 3; k++) { c.fillStyle = k % 2 ? '#1f5a45' : '#276a50'; c.beginPath(); c.moveTo(X + 24, Y - 24 + k * 14); c.quadraticCurveTo(X + 30, Y + 4 + k * 8, X + 45 - k * 2, Y + 18 + k * 8); c.lineTo(X + 3 + k * 2, Y + 18 + k * 8); c.quadraticCurveTo(X + 18, Y + 4 + k * 8, X + 24, Y - 24 + k * 14); c.fill(); } }
    else if (o.t == 'rock') { sh(c, X + 24, Y + 40, 16); c.fillStyle = '#7f7c9c'; c.beginPath(); c.ellipse(X + 24, Y + 32, 17, 12, 0, 0, 7); c.fill(); c.fillStyle = '#aaa7c6'; c.beginPath(); c.ellipse(X + 20, Y + 28, 9, 6, 0, 0, 7); c.fill(); }
    else if (o.t == 'flower') { c.fillStyle = o.c; for (let k = 0; k < 3; k++) { c.beginPath(); c.arc(X + 12 + k * 11, Y + 20 + (k % 2) * 10, 3, 0, 7); c.fill(); } }
    else if (o.t == 'shroom') { const p = .6 + Math.sin(t * 2 + o.ph) * .4; glow(c, X + 24, Y + 30, 20, o.teal ? 'rgba(110,240,200,A)' : 'rgba(200,120,255,A)', .35 * p); for (const [dx, sz] of [[-8, 1], [6, 1.3], [14, .8]]) { c.fillStyle = '#efe6d6'; c.fillRect(X + 24 + dx - 1.5 * sz, Y + 30, 3 * sz, 8 * sz); c.fillStyle = o.teal ? '#3fc9a0' : '#b866f0'; c.beginPath(); c.ellipse(X + 24 + dx, Y + 30, 7 * sz, 5 * sz, 0, Math.PI, 0); c.fill(); } }
    else if (o.t == 'herb') { if (herbTaken(herbs.indexOf(o))) return; const p = .6 + Math.sin(t * 3) * .4; glow(c, X + 24, Y + 26, 22, 'rgba(140,220,255,A)', .5 * p); c.fillStyle = '#2f8f6a'; c.fillRect(X + 23, Y + 24, 2, 14); c.fillStyle = '#9fe8ff'; for (let k = 0; k < 3; k++) { c.beginPath(); c.ellipse(X + 24 + (k - 1) * 7, Y + 22 - (k % 2) * 5, 4, 7, (k - 1) * .5, 0, 7); c.fill(); } }
    else if (o.t == 'crystal') { sh(c, X + 24, Y + 42, 14); glow(c, X + 24, Y + 18, 34, 'rgba(120,230,255,A)', .35 + Math.sin(t * 2 + o.x) * .1); for (const [dx, h, w] of [[-8, 30, 8], [4, 44, 10], [14, 24, 7]]) { c.fillStyle = '#5fc6e8'; c.beginPath(); c.moveTo(X + 24 + dx, Y + 42 - h); c.lineTo(X + 24 + dx + w, Y + 30); c.lineTo(X + 24 + dx + w * .6, Y + 42); c.lineTo(X + 24 + dx - w * .6, Y + 42); c.lineTo(X + 24 + dx - w, Y + 30); c.closePath(); c.fill(); c.fillStyle = 'rgba(230,250,255,.7)'; c.beginPath(); c.moveTo(X + 24 + dx, Y + 42 - h); c.lineTo(X + 24 + dx - w, Y + 30); c.lineTo(X + 24 + dx, Y + 32); c.fill(); } }
    else if (o.t == 'rune') { sh(c, X + 24, Y + 42, 12); c.fillStyle = '#8f8cae'; c.beginPath(); c.moveTo(X + 14, Y + 42); c.lineTo(X + 16, Y + 8); c.quadraticCurveTo(X + 24, Y + 2, X + 32, Y + 8); c.lineTo(X + 34, Y + 42); c.fill();
      const p = .55 + Math.sin(t * 2 + o.y) * .45; glow(c, X + 24, Y + 22, 16, 'rgba(245,185,66,A)', .5 * p); c.strokeStyle = `rgba(255,224,138,${.6 + .4 * p})`; c.lineWidth = 2; c.beginPath(); c.moveTo(X + 24, Y + 12); c.lineTo(X + 24, Y + 32); c.moveTo(X + 19, Y + 18); c.lineTo(X + 29, Y + 26); c.moveTo(X + 29, Y + 18); c.lineTo(X + 19, Y + 26); c.stroke(); }
    else if (o.t == 'lamp') { c.fillStyle = '#3a2f52'; c.fillRect(X + 22, Y + 6, 4, 38); c.fillRect(X + 16, Y + 42, 16, 4); glow(c, X + 24, Y + 6, 30, 'rgba(255,210,120,A)', .45); c.fillStyle = '#ffe08a'; c.beginPath(); c.roundRect(X + 18, Y - 2, 12, 14, 3); c.fill(); c.fillStyle = '#3a2f52'; c.fillRect(X + 16, Y - 4, 16, 3); }
    else if (o.t == 'house') { const w = o.w * T, Hh = o.h * T; sh(c, X + w / 2, Y + Hh, w * .55); c.fillStyle = '#efe0c4'; c.fillRect(X + 6, Y + 16, w - 12, Hh - 16); c.fillStyle = '#5a3a22'; c.fillRect(X + 6, Y + 16, w - 12, 4); c.fillRect(X + 6, Y + 16, 4, Hh - 16); c.fillRect(X + w - 10, Y + 16, 4, Hh - 16); c.fillRect(X + w / 2 - 2, Y + 16, 4, 22);
      c.fillStyle = '#8a8aa8'; c.fillRect(X + w - 34, Y - 34, 12, 30); c.fillStyle = o.c; c.beginPath(); c.moveTo(X - 6, Y + 22); c.lineTo(X + w / 2, Y - 34); c.lineTo(X + w + 6, Y + 22); c.fill();
      c.strokeStyle = 'rgba(0,0,0,.18)'; c.lineWidth = 2; for (let k = 1; k < 4; k++) { const yy = Y + 22 - k * 14; c.beginPath(); c.moveTo(X - 6 + k * 11, yy); c.lineTo(X + w + 6 - k * 11, yy); c.stroke(); }
      c.fillStyle = 'rgba(255,255,255,.12)'; c.beginPath(); c.moveTo(X - 6, Y + 22); c.lineTo(X + w / 2, Y - 34); c.lineTo(X + w / 2, Y + 22); c.fill();
      c.fillStyle = '#4f2f16'; c.beginPath(); c.roundRect(X + w / 2 - 10, Y + Hh - 30, 20, 30, [10, 10, 0, 0]); c.fill(); c.fillStyle = '#ffd98a'; c.fillRect(X + 16, Y + 34, 14, 12); c.fillRect(X + w - 30, Y + 34, 14, 12);
      for (let k = 0; k < 3; k++) { const ph = (t * .35 + k / 3) % 1; c.fillStyle = `rgba(230,225,245,${.35 * (1 - ph)})`; c.beginPath(); c.arc(X + w - 28 + Math.sin(ph * 6 + k) * 5, Y - 38 - ph * 40, 5 + ph * 8, 0, 7); c.fill(); } }
    else if (o.t == 'well') { sh(c, X + 24, Y + 42, 18); c.fillStyle = '#8f8aae'; c.beginPath(); c.ellipse(X + 24, Y + 34, 18, 10, 0, 0, 7); c.fill(); c.fillStyle = '#2f86b8'; c.beginPath(); c.ellipse(X + 24, Y + 32, 12, 6, 0, 0, 7); c.fill(); glow(c, X + 24, Y + 32, 16, 'rgba(140,220,255,A)', .3 + Math.sin(t * 2) * .1); c.fillStyle = '#5a3a22'; c.fillRect(X + 6, Y + 2, 4, 30); c.fillRect(X + 38, Y + 2, 4, 30); c.fillStyle = '#7a2f4a'; c.beginPath(); c.moveTo(X, Y + 6); c.lineTo(X + 24, Y - 12); c.lineTo(X + 48, Y + 6); c.fill(); }
    else if (o.t == 'fence') { c.fillStyle = '#8f6236'; c.fillRect(X + 4, Y + 18, 6, 24); c.fillRect(X + 38, Y + 18, 6, 24); c.fillRect(X, Y + 22, T, 5); c.fillRect(X, Y + 32, T, 5); }
    else if (o.t == 'pillar') { sh(c, X + 24, Y + 44, 14); const h = o.broken ? 34 : 58; c.fillStyle = '#dcd7f0'; c.fillRect(X + 14, Y + 44 - h, 20, h); c.fillStyle = 'rgba(70,60,120,.22)'; c.fillRect(X + 28, Y + 44 - h, 6, h); c.fillStyle = '#f6f3ff'; c.fillRect(X + 10, Y + 40 - h, 28, 7); }
    else if (o.t == 'chest') { sh(c, X + 24, Y + 42, 16); if (!chest.open) glow(c, X + 24, Y + 28, 30, 'rgba(245,185,66,A)', .35 + Math.sin(t * 3) * .15); c.fillStyle = '#7a4a22'; c.fillRect(X + 8, Y + 22, 32, 20); c.fillStyle = '#f5b942'; c.fillRect(X + 8, Y + 28, 32, 3); c.fillRect(X + 22, Y + 26, 4, 8); c.fillStyle = chest.open ? '#3a220e' : '#9a6230'; c.beginPath(); c.roundRect(X + 8, chest.open ? Y + 8 : Y + 12, 32, 12, [8, 8, 0, 0]); c.fill(); }
    else if (o.t == 'gate') { const w = o.w * T, open = q() >= 5; c.fillStyle = '#cfc8e6'; c.fillRect(X - 10, Y - 44, 26, 92); c.fillRect(X + w - 16, Y - 44, 26, 92); c.fillStyle = '#b3abd0'; c.fillRect(X + 16, Y - 44, w - 32, 26); c.fillStyle = '#f6f3ff'; c.fillRect(X - 16, Y - 54, w + 32, 12);
      c.fillStyle = '#e9e3ff'; c.beginPath(); c.moveTo(X - 16, Y - 54); c.lineTo(X + w / 2, Y - 80); c.lineTo(X + w + 16, Y - 54); c.fill(); const p = .6 + Math.sin(t * 1.6) * .4; glow(c, X + w / 2, Y - 92, 34, 'rgba(245,185,66,A)', .5 * p);
      c.fillStyle = '#ffe08a'; c.beginPath(); c.moveTo(X + w / 2, Y - 108 + Math.sin(t * 2) * 3); c.lineTo(X + w / 2 + 8, Y - 92 + Math.sin(t * 2) * 3); c.lineTo(X + w / 2, Y - 76 + Math.sin(t * 2) * 3); c.lineTo(X + w / 2 - 8, Y - 92 + Math.sin(t * 2) * 3); c.fill();
      c.fillStyle = open ? '#120d2a' : '#4a2fb8'; c.beginPath(); c.roundRect(X + 16, Y - 18, w - 32, 66, [30, 30, 0, 0]); c.fill();
      if (open) { const gr = c.createLinearGradient(0, Y - 18, 0, Y + 48); gr.addColorStop(0, 'rgba(255,224,138,.8)'); gr.addColorStop(1, 'rgba(255,224,138,0)'); c.fillStyle = gr; c.fillRect(X + 22, Y - 10, w - 44, 58); }
      else { glow(c, X + w / 2, Y + 12, 22, 'rgba(245,185,66,A)', .45 * p); c.strokeStyle = '#ffe08a'; c.lineWidth = 2; c.beginPath(); c.arc(X + w / 2, Y + 12, 10, 0, 7); c.moveTo(X + w / 2, Y + 2); c.lineTo(X + w / 2, Y + 22); c.moveTo(X + w / 2 - 10, Y + 12); c.lineTo(X + w / 2 + 10, Y + 12); c.stroke(); } }
    else if (o.t == 'cypress') { sh(c, X + 24, Y + 44, 14); c.fillStyle = '#3a2a1a'; c.fillRect(X + 21, Y + 30, 6, 14); c.fillStyle = '#1f4034'; c.beginPath(); c.ellipse(X + 24, Y + 8, 11, 30, 0, 0, 7); c.fill(); c.fillStyle = '#2c5544'; c.beginPath(); c.ellipse(X + 20, Y + 4, 6, 22, -.1, 0, 7); c.fill();
      c.strokeStyle = 'rgba(170,190,160,.5)'; c.lineWidth = 1.5; c.beginPath(); c.moveTo(X + 14, Y + 10); c.quadraticCurveTo(X + 12, Y + 24, X + 15, Y + 32); c.moveTo(X + 32, Y + 4); c.quadraticCurveTo(X + 35, Y + 18, X + 33, Y + 26); c.stroke(); }
    else if (o.t == 'deadtree') { sh(c, X + 24, Y + 44, 12); c.strokeStyle = '#4a3a30'; c.lineCap = 'round'; c.lineWidth = 6; c.beginPath(); c.moveTo(X + 24, Y + 44); c.lineTo(X + 24, Y + 10); c.stroke(); c.lineWidth = 3; c.beginPath(); c.moveTo(X + 24, Y + 22); c.lineTo(X + 12, Y + 8); c.lineTo(X + 8, Y + 10); c.moveTo(X + 24, Y + 16); c.lineTo(X + 36, Y + 2); c.moveTo(X + 30, Y + 9); c.lineTo(X + 38, Y + 12); c.moveTo(X + 24, Y + 10); c.lineTo(X + 22, Y - 4); c.stroke(); c.lineCap = 'butt'; }
    else if (o.t == 'reed') { const sw = Math.sin(t * 1.5 + o.ph) * 2; c.strokeStyle = '#6f8f4a'; c.lineWidth = 2; for (let k = 0; k < 4; k++) { const bx0 = X + 10 + k * 9; c.beginPath(); c.moveTo(bx0, Y + 42); c.quadraticCurveTo(bx0 + sw, Y + 26, bx0 + sw * 2, Y + 14 + (k % 2) * 6); c.stroke(); }
      c.fillStyle = '#6a4a2a'; for (let k = 0; k < 4; k += 2) { c.beginPath(); c.ellipse(X + 10 + k * 9 + sw * 2, Y + 16 + (k % 2) * 6, 2.5, 6, 0, 0, 7); c.fill(); } }
    else if (o.t == 'lily') { const p = Math.sin(t + o.ph) * 1.5; c.fillStyle = '#3f7a4a'; c.beginPath(); c.arc(X + 24, Y + 26 + p, 9, .4, Math.PI * 2 - .2); c.lineTo(X + 24, Y + 26 + p); c.fill(); if (o.ph > 3) { c.fillStyle = '#f0c8e8'; c.beginPath(); c.arc(X + 27, Y + 23 + p, 3.5, 0, 7); c.fill(); } }
    else if (o.t == 'stilt') { const w = o.w * T, Hh = o.h * T; sh(c, X + w / 2, Y + Hh, w * .5); c.fillStyle = '#3a2814'; for (const px of [8, w / 2 - 3, w - 14]) c.fillRect(X + px, Y + Hh - 30, 6, 30); c.fillStyle = '#7a5a36'; c.fillRect(X + 2, Y + Hh - 34, w - 4, 6);
      c.fillStyle = '#b89a6a'; c.fillRect(X + 8, Y + 10, w - 16, Hh - 44); c.fillStyle = '#5a3f22'; c.fillRect(X + 8, Y + 10, w - 16, 3); c.fillStyle = '#ffd98a'; c.fillRect(X + 16, Y + 26, 12, 10); glow(c, X + 22, Y + 31, 16, 'rgba(255,210,120,A)', .35); c.fillStyle = '#4f2f16'; c.fillRect(X + w - 30, Y + 22, 14, Hh - 56);
      c.fillStyle = o.c; c.beginPath(); c.moveTo(X - 4, Y + 14); c.quadraticCurveTo(X + w / 2, Y - 34, X + w + 4, Y + 14); c.fill(); c.strokeStyle = 'rgba(0,0,0,.2)'; c.lineWidth = 2; for (let k = 1; k < 4; k++) { c.beginPath(); c.moveTo(X + k * 10, Y + 14 - k * 9); c.lineTo(X + w - k * 10, Y + 14 - k * 9); c.stroke(); } }
    else if (o.t == 'plamp') { const on = lit(o.i), p = .7 + Math.sin(t * 2.2 + o.i) * .3; sh(c, X + 24, Y + 44, 10); c.fillStyle = '#2f2a3a'; c.fillRect(X + 22, Y + 2, 4, 42); c.fillRect(X + 22, Y + 2, 14, 3); c.fillRect(X + 34, Y + 2, 2, 8);
      if (on) { glow(c, X + 35, Y + 16, 60, 'rgba(255,200,110,A)', .5 * p); c.fillStyle = '#ffe08a'; } else { glow(c, X + 35, Y + 16, 18, 'rgba(150,190,255,A)', .25 * p); c.fillStyle = '#3d4660'; }
      c.beginPath(); c.roundRect(X + 29, Y + 9, 12, 15, 3); c.fill(); c.strokeStyle = '#2f2a3a'; c.lineWidth = 2; c.strokeRect(X + 29, Y + 9, 12, 15);
      if (!on && pq() == 1) { const b = Math.sin(t * 4) * 3; c.fillStyle = '#f5b942'; c.beginPath(); c.moveTo(X + 35, Y - 22 + b); c.lineTo(X + 42, Y - 12 + b); c.lineTo(X + 35, Y - 2 + b); c.lineTo(X + 28, Y - 12 + b); c.fill(); } }
    else if (o.t == 'net') { if (bq() >= 2) return; const p = .6 + Math.sin(t * 3) * .4; if (bq() == 1) glow(c, X + 24, Y + 30, 22, 'rgba(245,185,66,A)', .4 * p); c.strokeStyle = '#c9b48a'; c.lineWidth = 1.5; for (let k = 0; k < 5; k++) { c.beginPath(); c.moveTo(X + 8 + k * 8, Y + 18); c.lineTo(X + 4 + k * 9, Y + 42); c.stroke(); c.beginPath(); c.moveTo(X + 6, Y + 20 + k * 5); c.lineTo(X + 42, Y + 22 + k * 5); c.stroke(); }
      c.fillStyle = '#e8d6a8'; for (let k = 0; k < 3; k++) { c.beginPath(); c.arc(X + 10 + k * 14, Y + 18, 3, 0, 7); c.fill(); } }
    else if (o.t == 'hut') { const w = o.w * T, Hh = o.h * T, done = pq() >= 4; sh(c, X + w / 2, Y + Hh, w * .55); if (!done) glow(c, X + w / 2, Y + Hh / 2, 90, 'rgba(120,255,150,A)', .18 + Math.sin(t * 1.5) * .06);
      c.fillStyle = '#3a2f2a'; c.beginPath(); c.moveTo(X + 8, Y + Hh); c.lineTo(X + 12, Y + 18); c.lineTo(X + w - 10, Y + 22); c.lineTo(X + w - 6, Y + Hh); c.fill(); c.fillStyle = '#2a221e'; for (let k = 0; k < 6; k++) c.fillRect(X + 14 + k * 20, Y + 24, 3, Hh - 26);
      c.fillStyle = '#4a5a3a'; c.beginPath(); c.moveTo(X - 6, Y + 26); c.quadraticCurveTo(X + w * .3, Y - 10, X + w * .58, Y - 40); c.quadraticCurveTo(X + w * .7, Y - 6, X + w + 8, Y + 28); c.fill(); c.fillStyle = '#5f6f44'; c.beginPath(); c.moveTo(X + w * .58, Y - 40); c.quadraticCurveTo(X + w * .7, Y - 6, X + w + 8, Y + 28); c.lineTo(X + w * .6, Y + 26); c.fill();
      c.fillStyle = done ? '#1a1414' : '#9cff9c'; c.beginPath(); c.roundRect(X + w / 2 - 12, Y + Hh - 36, 24, 36, [12, 12, 0, 0]); c.fill(); c.fillStyle = done ? '#2a2020' : '#c8ff6a'; c.beginPath(); c.arc(X + 30, Y + 44, 7, 0, 7); c.fill();
      if (!done) for (let k = 0; k < 3; k++) { const ph = (t * .3 + k / 3) % 1; c.fillStyle = `rgba(150,255,170,${.35 * (1 - ph)})`; c.beginPath(); c.arc(X + w * .6 + Math.sin(ph * 6 + k) * 6, Y - 40 - ph * 46, 5 + ph * 9, 0, 7); c.fill(); }
      if (pq() == 3) { const b = Math.sin(t * 4) * 3; c.fillStyle = '#f5b942'; c.beginPath(); c.moveTo(X + w / 2, Y - 70 + b); c.lineTo(X + w / 2 + 10, Y - 56 + b); c.lineTo(X + w / 2, Y - 42 + b); c.lineTo(X + w / 2 - 10, Y - 56 + b); c.fill(); c.fillStyle = '#2a1b02'; c.font = '800 13px Inter'; c.textAlign = 'center'; c.fillText('!', X + w / 2, Y - 51 + b); } }
    else if (o.t == 'arch') { const w = o.w * T; c.fillStyle = '#8e88b8'; c.fillRect(X - 4, Y - 70, 18, 80); c.fillRect(X + w - 14, Y - 70, 18, 80); c.fillStyle = '#b3abd0'; c.beginPath(); c.moveTo(X - 8, Y - 64); c.quadraticCurveTo(X + w / 2, Y - 116, X + w + 8, Y - 64); c.lineTo(X + w - 14, Y - 60); c.quadraticCurveTo(X + w / 2, Y - 98, X + 14, Y - 60); c.fill();
      const p = .6 + Math.sin(t * 1.6) * .4, gr = c.createLinearGradient(0, Y - 70, 0, Y + 10); gr.addColorStop(0, `rgba(255,224,138,${.55 * p})`); gr.addColorStop(1, 'rgba(255,224,138,0)'); c.fillStyle = gr; c.beginPath(); c.moveTo(X + 14, Y + 10); c.lineTo(X + 14, Y - 60); c.quadraticCurveTo(X + w / 2, Y - 96, X + w - 14, Y - 60); c.lineTo(X + w - 14, Y + 10); c.fill();
      c.fillStyle = '#ffe08a'; c.beginPath(); c.arc(X + w / 2, Y - 98, 5, 0, 7); c.fill(); }
    else if (o.t == 'npc') { person(c, X + 24, Y + 44, o, 1, t); const mk = (o === NPC.orfeo && (q() == 0 || q() == 3)) || (o === NPC.mira && (side() == 0 || side() == 2)) || (o === NPC.ilde && (pq() == 0 || pq() == 4)) || (o === NPC.bruno && (bq() == 0 || bq() == 2)); if (mk) { const b = Math.sin(t * 4) * 3; glow(c, X + 24, Y - 24 + b, 18, 'rgba(245,185,66,A)', .5); c.fillStyle = '#f5b942'; c.beginPath(); c.moveTo(X + 24, Y - 38 + b); c.lineTo(X + 34, Y - 24 + b); c.lineTo(X + 24, Y - 10 + b); c.lineTo(X + 14, Y - 24 + b); c.fill(); c.fillStyle = '#2a1b02'; c.font = '800 13px Inter'; c.textAlign = 'center'; c.fillText(o === NPC.orfeo && q() == 3 || o === NPC.mira && side() == 2 || o === NPC.ilde && pq() == 4 || o === NPC.bruno && bq() == 2 ? '?' : '!', X + 24, Y - 19 + b); } }
    else if (o.t == 'foe') foeDraw(c, o.k, o.x * T + 24, o.y * T + 42, t + o.ph); }
  const flies = Array.from({ length: 34 }, () => ({ x: Math.random() * MW * T, y: Math.random() * MH * T, ph: Math.random() * 6, sp: .4 + Math.random() * .6 }));
  const stars = Array.from({ length: 40 }, () => [Math.random(), Math.random() * .5, Math.random()]);
  function drawBattle(t) { const W = bcv.clientWidth, Hh = bcv.clientHeight; if (bcv.width != W * DPR) { bcv.width = W * DPR; bcv.height = Hh * DPR; } bx.setTransform(DPR, 0, 0, DPR, 0, 0);
    const sw = ['toad', 'will', 'witch'].includes(B.k), sky = B.k == 'witch' ? ['#08140f', '#24402e'] : sw ? ['#0c1f22', '#2f5a52'] : B.k == 'guard' ? ['#120d2e', '#3b2f7a'] : B.k == 'wisp' ? ['#0c1a2a', '#2c2a6a'] : ['#1b2d5c', '#6b5fb0'], grd = sw ? '#3d5a3a' : B.k == 'guard' ? '#8e88b8' : B.k == 'wisp' ? '#2d5a45' : '#4f8f55';
    let gr = bx.createLinearGradient(0, 0, 0, Hh * .65); gr.addColorStop(0, sky[0]); gr.addColorStop(1, sky[1]); bx.fillStyle = gr; bx.fillRect(0, 0, W, Hh);
    for (const [sx, sy, ph] of stars) { bx.fillStyle = `rgba(255,255,255,${.5 + Math.sin(t * 2 + ph * 9) * .3})`; bx.fillRect(sx * W, sy * Hh, 1.6, 1.6); }
    glow(bx, W * .84, Hh * .16, 40, 'rgba(255,240,200,A)', .35); bx.fillStyle = '#f6f0d8'; bx.beginPath(); bx.arc(W * .84, Hh * .16, 14, 0, 7); bx.fill();
    bx.fillStyle = 'rgba(10,8,30,.55)'; bx.beginPath(); bx.moveTo(0, Hh * .62); for (let i = 0; i <= 10; i++) bx.lineTo(W * i / 10, Hh * (.5 + ((i * 37) % 7) / 70)); bx.lineTo(W, Hh * .62); bx.fill();
    bx.fillStyle = grd; bx.fillRect(0, Hh * .62, W, Hh * .38);
    if (sw) { bx.fillStyle = '#1d4a45'; bx.beginPath(); bx.ellipse(W * .5, Hh * .97, W * .42, Hh * .06, 0, 0, 7); bx.fill(); bx.fillStyle = 'rgba(200,230,220,.08)'; for (let i = 0; i < 4; i++) { const yy = Hh * (.64 + i * .06), xo = ((t * 14 + i * 90) % (W + 200)) - 100; bx.beginPath(); bx.ellipse(xo, yy, 120, 10, 0, 0, 7); bx.fill(); } }
    B.lunge = Math.max(0, B.lunge - .06); B.elunge = Math.max(0, B.elunge - .06); B.shake = Math.max(0, B.shake - .08); const s = Math.min(2.4, Hh / 95);
    person(bx, W * .26 + Math.sin(B.lunge * Math.PI) * 40, Hh * .86, Object.assign({ walk: 0, dir: 1 }, heroLook()), s, t);
    if (ally) familiar(bx, W * .11, Hh * .9, ally, t, 30 * s);
    if (B.hp > 0) foeDraw(bx, B.k, W * .72 - Math.sin(B.elunge * Math.PI) * 40 + Math.sin(t * 60) * B.shake * 6, Hh * .86, t, s * (B.k == 'guard' || B.k == 'witch' ? .9 : 1));
    if (B.cfx > 0) { B.cfx = Math.max(0, B.cfx - .02); bx.fillStyle = `rgba(110,40,170,${B.cfx * .45})`; bx.fillRect(0, 0, W, Hh); bx.strokeStyle = `rgba(200,255,140,${B.cfx})`; bx.lineWidth = 3; for (let i = 0; i < 5; i++) { const a = t * 4 + i * 1.26, r = 30 + (1 - B.cfx) * 60; bx.beginPath(); bx.arc(W * .26 + Math.cos(a) * r, Hh * .6 + Math.sin(a) * r * .5, 4, 0, 7); bx.stroke(); } } }

  /* ---------- comandi ---------- */
  let ptr = null, joy = null; const keys = new Set();
  const KD = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0], w: [0, -1], s: [0, 1], a: [-1, 0], d: [1, 0], W: [0, -1], S: [0, 1], A: [-1, 0], D: [1, 0] };
  const stopInput = () => { ptr = null; joy = null; if (el.joy) el.joy.hidden = true; keys.clear(); };
  const blocked = () => !H || B || fade || !el.dlg.hidden || !el.bag.hidden || !el.map.hidden;
  const hit = (wx, wy) => { const tx = Math.floor(wx), ty = Math.floor(wy);
    for (const f of foes) if (Math.hypot(f.x + .5 - wx, f.y + .5 - wy) < .8) return () => goTo(Math.round(f.x), Math.round(f.y), 1, () => startBattle(f.k, f));
    for (const [k, n] of Object.entries(NPC)) if (n.x == tx && (n.y == ty || n.y - 1 == ty)) return () => goTo(n.x, n.y, 1, () => talk(k));
    const W0 = RG.well; if (tx == W0.x && (ty == W0.y || ty == W0.y - 1)) return () => goTo(W0.x, W0.y, 1, useWell);
    if (pal()) {
      for (const l of RG.lamps) if (l.x == tx && (l.y == ty || l.y - 1 == ty)) return () => goTo(l.x, l.y, 1, () => lightLamp(l.i));
      const n = RG.net; if (Math.abs(n.x - tx) <= 0 && Math.abs(n.y - ty) <= 1 && bq() < 2) return () => goTo(n.x, n.y, 1, takeNet);
      const hu = RG.hut; if (tx >= hu.x && tx < hu.x + hu.w && ty >= hu.y - 1 && ty < hu.y + hu.h) return () => goTo(hu.x + 1, hu.y + hu.h, 1, useHut);
      if (ty >= 32 && tx >= 19 && tx <= 24) return () => goTo(22, 32, 0, () => travel('valle'));
    } else {
      if (tx == chest.x && ty == chest.y) return () => goTo(chest.x, chest.y, 1, useChest);
      if (ty <= 2 && tx >= 13 && tx <= 16) return () => goTo(14, 2, 0, useGate);
      for (const h of herbs) if (h.x == tx && h.y == ty && !herbTaken(herbs.indexOf(h))) return () => goTo(tx, ty, 0, () => pickHerb(herbs.indexOf(h)));
    }
    return free(tx, ty) ? () => goTo(tx, ty, 0, null) : () => toast('Lì non si passa'); };
  const onDown = e => { if (blocked()) return; ptr = { id: e.pointerId, sx: e.clientX, sy: e.clientY, drag: 0 }; try { cv.setPointerCapture(e.pointerId); } catch (x) { } };
  const onMove = e => { if (!ptr || e.pointerId != ptr.id) return; const dx = e.clientX - ptr.sx, dy = e.clientY - ptr.sy, d = Math.hypot(dx, dy), rr = root.getBoundingClientRect();
    if (!ptr.drag && d > 14) { ptr.drag = 1; P.way = []; P.act = null; el.joy.style.left = (ptr.sx - rr.left) + 'px'; el.joy.style.top = (ptr.sy - rr.top) + 'px'; el.joy.hidden = false; }
    if (ptr.drag) { const m = Math.min(1, d / 50), k = d ? Math.min(d, 32) / d : 0; joy = [dx / (d || 1) * m, dy / (d || 1) * m]; el.knob.style.transform = `translate(${dx * k}px,${dy * k}px)`; } };
  const onUp = e => { if (!ptr || e.pointerId != ptr.id) return; const tap = !ptr.drag; ptr = null; joy = null; el.joy.hidden = true; el.knob.style.transform = '';
    if (tap && !blocked()) { const rr = cv.getBoundingClientRect(), f = hit(((e.clientX - rr.left) / Z + camX) / T, ((e.clientY - rr.top) / Z + camY) / T); if (f) f(); } };
  const onKey = e => { if (!KD[e.key] || !root) return; if (e.type == 'keyup') { keys.delete(e.key); return; } e.preventDefault(); if (blocked()) return; keys.add(e.key); P.way = []; P.act = null; };

  /* ---------- ciclo ---------- */
  let last = 0, saveAt = 0, savedPos = '';
  function frame(now) {
    if (!alive) return; const dt = Math.min(.05, (now - last) / 1000 || 0), t = now / 1000; last = now;
    if (!blocked()) { let mx = 0, my = 0;
      if (joy) [mx, my] = joy; else if (keys.size) { for (const k of keys) { mx += KD[k][0]; my += KD[k][1]; } const m = Math.hypot(mx, my); if (m) { mx /= m; my /= m; } }
      else if (P.way.length) { const [tx, ty] = P.way[0], dx = tx - P.x, dy = ty - P.y, d = Math.hypot(dx, dy);
        if (d < .12 || (P.way.length > 1 && d < .35)) { P.way.shift(); if (!P.way.length) { P.mark = null; if (P.act) { const a = P.act; P.act = null; a(); } } } else { const brake = P.way.length == 1 ? Math.min(1, d / .6 + .25) : 1; mx = dx / d * brake; my = dy / d * brake; } }
      step(mx, my, dt);
      for (const f of foes) { if (f.cool > 0) f.cool -= dt; f.wait -= dt; if (f.wait <= 0) { f.wait = 1.5 + rnd() * 2; const [dx, dy] = [[1, 0], [-1, 0], [0, 1], [0, -1]][Math.floor(rnd() * 4)], nx = f.tx + dx, ny = f.ty + dy, Zn = ZONES[f.z] || [0, 0, 0, 0]; if (free(nx, ny) && nx >= Zn[0] && nx <= Zn[2] && ny >= Zn[1] && ny <= Zn[3]) { f.tx = nx; f.ty = ny; } }
        const dx = f.tx - f.x, dy = f.ty - f.y, d = Math.hypot(dx, dy); if (d > .01) { const s = Math.min(d, 1.6 * dt); f.x += dx / d * s; f.y += dy / d * s; }
        if (!(f.cool > 0) && Math.hypot(f.x - P.x, f.y - P.y) < .7) { startBattle(f.k, f); break; } } }
    if (ally) { const tx = P.x - P.dir * .8, ty = P.y + .25, ox = ally.x, oy = ally.y; ally.x += (tx - ally.x) * Math.min(1, dt * 4); ally.y += (ty - ally.y) * Math.min(1, dt * 4); const mv = Math.hypot(ally.x - ox, ally.y - oy) / (dt || 1); ally.walk = mv > .4 ? (ally.walk || 0) + dt * 9 : 0; }
    if (now > saveAt && H && !B) { saveAt = now + 8000; const key = P.x.toFixed(1) + ',' + P.y.toFixed(1); if (key != savedPos) { savedPos = key; api.rpc('adv_save_pos', { p_region: RG.id, p_x: +P.x.toFixed(2), p_y: +P.y.toFixed(2) }).catch(() => { }); } }
    const vw = VW / Z, vh = VH / Z, tx = Math.max(0, Math.min(MW * T - vw, P.x * T + 24 - vw / 2)), ty = Math.max(0, Math.min(MH * T - vh, P.y * T + 24 - vh / 2));
    if (!camInit) { camX = tx; camY = ty; camInit = 1; } else { camX += (tx - camX) * Math.min(1, dt * 8); camY += (ty - camY) * Math.min(1, dt * 8); }
    cx.setTransform(DPR, 0, 0, DPR, 0, 0); cx.fillStyle = RG.bg; cx.fillRect(0, 0, VW, VH); cx.setTransform(DPR * Z, 0, 0, DPR * Z, -camX * DPR * Z, -camY * DPR * Z);
    cx.drawImage(ground, 0, 0);
    if (!pal()) { cx.strokeStyle = 'rgba(220,245,255,.4)'; cx.lineWidth = 2; } if (!pal()) for (let y = Math.max(0, Math.floor(camY / T)); y < Math.min(MH, (camY + vh) / T + 1); y++) { if (y == 17 || y == 18) continue; const r = rv(y); for (let k = 0; k < 2; k++) { const wx = (r + .3 + ((t * .4 + k * .5 + y * .13) % 1) * 2.4) * T, wy = y * T + 14 + k * 20; cx.beginPath(); cx.moveTo(wx, wy); cx.quadraticCurveTo(wx + 8, wy - 4, wx + 16, wy); cx.stroke(); } }
    if (P.mark && P.way.length) { cx.strokeStyle = 'rgba(245,185,66,.8)'; cx.lineWidth = 2; cx.beginPath(); cx.ellipse(P.mark[0] * T + 24, P.mark[1] * T + 40, 10, 4, 0, 0, 7); cx.stroke(); }
    const ob = objective(); if (ob) { const ox = (ob.x + .5) * T, oy = (ob.y + .5) * T, p = (t % 1.4) / 1.4; cx.strokeStyle = `rgba(245,185,66,${1 - p})`; cx.lineWidth = 3; cx.beginPath(); cx.ellipse(ox, oy + 14, 12 + p * 22, (12 + p * 22) * .4, 0, 0, 7); cx.stroke(); }
    const list = objs.filter(o => o.x * T > camX - 160 && o.x * T < camX + vw + 160 && o.y * T > camY - 160 && o.y * T < camY + vh + 200); list.push(...foes, { t: 'hero', x: P.x, y: P.y }); if (ally) list.push({ t: 'ally', x: ally.x, y: ally.y });
    const flat = o => o.t == 'flower' || o.t == 'herb' || o.t == 'shroom' || o.t == 'lily' || o.t == 'net' ? -1 : 0; list.sort((a, b) => flat(a) - flat(b) || (a.y + (a.h || 1)) - (b.y + (b.h || 1)));
    const look = heroLook();
    for (const o of list) { if (o.t == 'hero') person(cx, P.x * T + 24, P.y * T + 44, Object.assign({ walk: P.walk, dir: P.dir }, look), 1, t); else if (o.t == 'ally') familiar(cx, o.x * T + 24, o.y * T + 44, ally, t, 54, ally.walk); else obj(o, t); }
    for (const f of flies) { const fx = f.x + Math.sin(t * f.sp + f.ph) * 30, fy = f.y + Math.cos(t * f.sp * .8 + f.ph) * 22; if (fx < camX - 20 || fx > camX + vw + 20 || fy < camY - 20 || fy > camY + vh + 20) continue; const a = .35 + Math.sin(t * 3 + f.ph) * .35; glow(cx, fx, fy, 9, 'rgba(255,240,150,A)', a); }
    cx.setTransform(DPR, 0, 0, DPR, 0, 0); if (pal()) fog(t, dt);
    const vg = cx.createRadialGradient(VW * .5, VH * .45, Math.min(VW, VH) * .35, VW * .5, VH * .5, Math.max(VW, VH) * .75); vg.addColorStop(0, 'rgba(255,200,120,0)'); vg.addColorStop(1, pal() ? 'rgba(8,24,22,.55)' : 'rgba(30,14,70,.5)'); cx.fillStyle = vg; cx.fillRect(0, 0, VW, VH);
    if (ob) { const sx = ((ob.x + .5) * T - camX) * Z, sy = ((ob.y + .5) * T - camY) * Z; if (sx < 0 || sy < 0 || sx > VW || sy > VH) { const a = Math.atan2(sy - VH / 2, sx - VW / 2), R = Math.min(VW, VH) / 2 - 60, ax = VW / 2 + Math.cos(a) * R, ay = VH / 2 + Math.sin(a) * R; cx.translate(ax, ay); cx.rotate(a); cx.fillStyle = '#f5b942'; cx.beginPath(); cx.moveTo(16, 0); cx.lineTo(-10, -11); cx.lineTo(-5, 0); cx.lineTo(-10, 11); cx.fill(); } }
    if (B) drawBattle(t);
    raf = requestAnimationFrame(frame);
  }
  /* nebbia della Palude: copre tutto tranne il cerchio intorno all'eroe, il Borgo e le lanterne accese; si alza quando la Strega è sconfitta */
  let fogc = null, flash = null; const mist = Array.from({ length: 9 }, (_, i) => ({ x: Math.random() * MW * T, y: Math.random() * MH * T, r: 140 + Math.random() * 160, sp: 6 + Math.random() * 10 }));
  function fog(t, dt) { if (!fogc) fogc = document.createElement('canvas'); const fw = Math.ceil(VW / 2), fh = Math.ceil(VH / 2); if (fogc.width != fw || fogc.height != fh) { fogc.width = fw; fogc.height = fh; }
    const f = fogc.getContext('2d'), k = Z / 2, sx = wx => (wx - camX) * k, sy = wy => (wy - camY) * k, lifted = pq() >= 4;
    f.globalCompositeOperation = 'source-over'; f.clearRect(0, 0, fw, fh); f.fillStyle = lifted ? 'rgba(170,200,190,.12)' : 'rgba(14,30,32,.86)'; f.fillRect(0, 0, fw, fh);
    for (const m of mist) { m.x = (m.x + m.sp * dt) % (MW * T); const gr = f.createRadialGradient(sx(m.x), sy(m.y), 0, sx(m.x), sy(m.y), m.r * k); gr.addColorStop(0, lifted ? 'rgba(200,225,215,.12)' : 'rgba(120,150,150,.25)'); gr.addColorStop(1, 'rgba(120,150,150,0)'); f.fillStyle = gr; f.fillRect(0, 0, fw, fh); }
    f.globalCompositeOperation = 'destination-out';
    const hole = (wx, wy, r, a = 1) => { const x = sx(wx), y = sy(wy), R = r * T * k; if (x < -R || y < -R || x > fw + R || y > fh + R) return; const gr = f.createRadialGradient(x, y, R * .35, x, y, R); gr.addColorStop(0, `rgba(0,0,0,${a})`); gr.addColorStop(1, 'rgba(0,0,0,0)'); f.fillStyle = gr; f.beginPath(); f.arc(x, y, R, 0, 7); f.fill(); };
    hole(P.x * T + 24, P.y * T + 24, 3.6 + Math.sin(t * 1.3) * .1); hole(23 * T, 26.5 * T, 7.5, .95);
    for (const l of RG.lamps) if (lit(l.i)) hole(l.x * T + 34, l.y * T + 20, 4.6 + Math.sin(t * 2 + l.i) * .15);
    if (flash) { flash.t += dt; hole(flash.x * T + 34, flash.y * T + 20, Math.min(9, 1 + flash.t * 10), Math.max(0, 1 - flash.t / 1.4)); if (flash.t > 1.4) flash = null; }
    cx.drawImage(fogc, 0, 0, VW, VH); }
  function resize() { if (!root) return; DPR = Math.min(2, devicePixelRatio || 1); VW = root.clientWidth; VH = root.clientHeight; cv.width = VW * DPR; cv.height = VH * DPR; Z = Math.max(.75, Math.min(1.5, VW / (T * 11))); }

  /* ---------- zaino, aspetto, mappa ---------- */
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  function bag(tab) {
    stopInput(); tab = tab || 'zaino'; if (ST.allies.some(a => a.sprite)) petImg(ST.allies.find(a => a.sprite)); const s = ST, L = s.look || {}, mine = new Set(s.looks || []);
    const st = (i) => [i.atk && 'attacco +' + i.atk, i.def && 'difesa +' + i.def, i.hp && 'vita +' + i.hp, i.mp && 'energia +' + i.mp].filter(Boolean).join(' · ');
    const caps = Object.entries(CAPE).filter(([k, v]) => !v[2] || mine.has(k));
    const lockedCaps = Object.entries(CAPE).filter(([k, v]) => v[2] && !mine.has(k)).length;
    el.bagb.innerHTML = `<div class="tg">${[['zaino', 'Zaino'], ['aspetto', 'Aspetto'], ['eroe', 'Eroe']].map(([k, l]) => `<button class="b sm${tab == k ? ' v' : ''}" data-tab="${k}">${l}</button>`).join('')}</div>` + (
      tab == 'zaino' ? `<h4>Equipaggiamento</h4>${s.items.map(i => `<div class="row"><div class="g"><b>${esc(i.name)}</b><small>${SLOT[i.slot]} · ${RAR[i.rarity]} · ${st(i)}</small></div>${i.equipped ? '<span style="color:#f5b942;font-size:12px;font-weight:700">indossato</span>' : `<button class="b sm" data-eq="${esc(i.id)}">Indossa</button>`}</div>`).join('')}
        <h4>Alleati</h4>${s.allies.length ? s.allies.map(a => `<div class="row">${a.sprite && window.PetArt ? PetArt.sprite(a.sprite, { tier: a.tier || 0, size: 40, alt: '' }) : ''}<div class="g"><b>${esc(a.name)}</b><small>livello ${a.level} · +${1 + a.level} danni a ogni tuo attacco</small></div>${a.active ? '<span class="ally-on" style="color:#f5b942;font-size:12px;font-weight:700">ti segue</span>' : `<button class="b sm" data-al="${esc(a.id)}">Scegli</button>`}</div>`).join('') : '<p style="color:#beb5dd;font-size:13px;margin:0">Nessun alleato per ora.</p>'}
        <h4>Scorte</h4><div class="row"><div class="g"><b>Pozioni</b><small>curano quasi metà della vita in battaglia</small></div><b>${H.potions}</b></div>`
      : tab == 'aspetto' ? `<h4>Pelle</h4><div class="sw">${SKIN.map((c, i) => `<button style="background:${c}" aria-pressed="${(L.skin || 0) == i}" data-lk="skin" data-v="${i}" aria-label="Pelle ${i + 1}"></button>`).join('')}</div>
        <h4>Capelli</h4><div class="sw">${HAIR.map((c, i) => `<button style="background:${c}" aria-pressed="${(L.hair || 0) == i}" data-lk="hair" data-v="${i}" aria-label="Capelli ${i + 1}"></button>`).join('')}</div>
        <h4>Veste</h4><div class="sw">${BODY.map((c, i) => `<button style="background:${c}" aria-pressed="${(L.body || 0) == i}" data-lk="body" data-v="${i}" aria-label="Veste ${i + 1}"></button>`).join('')}</div>
        <h4>Mantello</h4><div class="caps">${caps.map(([k, v]) => `<button aria-pressed="${(L.cape || 'viola') == k}" data-lk="cape" data-v="${k}"><i style="background:${v[1]};${v[2] ? 'box-shadow:inset 0 -3px 0 #ffe08a' : ''}"></i>${esc(v[0])}</button>`).join('')}</div>
        ${lockedCaps ? `<p style="color:#beb5dd;font-size:12px;margin:8px 0 0">${lockedCaps} mantelli speciali si sbloccano con le imprese della Guerra degli Eroi.</p>` : ''}
        ${mine.has('aura_torre') || mine.has('corona_mitica') ? `<h4>Ornamenti</h4><div class="tg">${mine.has('aura_torre') ? `<button class="b sm${L.aura ? ' v' : ''}" data-lk="aura" data-v="${!L.aura}">Aura della Torre</button>` : ''}${mine.has('corona_mitica') ? `<button class="b sm${L.crown ? ' v' : ''}" data-lk="crown" data-v="${!L.crown}">Corona mitica</button>` : ''}</div>` : ''}`
      : `<h4>Titolo</h4>${s.titles.length ? `<select data-ti>${['', ...s.titles].map(x => `<option value="${esc(x)}"${(H.title || '') == x ? ' selected' : ''}>${x ? esc(x) : 'Nessun titolo'}</option>`).join('')}</select>` : '<p style="color:#beb5dd;font-size:13px;margin:0">I titoli si guadagnano con le imprese.</p>'}
        <h4>Statistiche</h4><div class="row"><div class="g"><b>Livello ${H.level}</b><small>${H.xp}/${H.need} XP</small></div></div><div class="row"><div class="g"><b>Vita ${H.max_hp} · Energia ${H.max_mp}</b><small>Attacco ${H.atk} · Difesa ${H.def}</small></div></div>
        <div class="row"><div class="g"><b>BC di oggi combattendo</b><small>${s.bc_today} su ${s.bc_day} · le missioni pagano a parte</small></div></div>`);
    el.bag.hidden = false;
  }
  async function bagClick(e) { const b = e.target.closest('button,select'); if (!b) return;
    try {
      if (b.dataset.tab) return bag(b.dataset.tab);
      if (b.dataset.eq) { await api.rpc('adv_equip', { p_item: b.dataset.eq }); await refresh(); return bag('zaino'); }
      if (b.dataset.al) { await api.rpc('adv_set_ally', { p_ally: b.dataset.al }); await refresh(); syncAlly(); return bag('zaino'); }
      if (b.dataset.lk) { const v = b.dataset.lk == 'cape' ? b.dataset.v : b.dataset.lk == 'aura' || b.dataset.lk == 'crown' ? b.dataset.v == 'true' : +b.dataset.v; ST.look = await api.rpc('adv_set_look', { p_look: { [b.dataset.lk]: v } }); return bag('aspetto'); }
    } catch (x) { err(x); } }
  function syncAlly() { const a = H && H.ally; ally = a ? Object.assign({ x: P.x - 1, y: P.y }, ally && ally.id == a.id ? { x: ally.x, y: ally.y } : {}, a) : null; }
  function showMap() { stopInput(); const m = el.mapc, s = 8; m.width = MW * s; m.height = MH * s; const c = m.getContext('2d'); c.drawImage(ground, 0, 0, MW * s, MH * s); el.mapT.textContent = RG.name;
    c.fillStyle = 'rgba(20,60,40,.75)'; objs.forEach(o => { if (o.t == 'tree' || o.t == 'pine' || o.t == 'cypress' || o.t == 'deadtree') c.fillRect(o.x * s, o.y * s, s, s); }); c.fillStyle = '#f6f3ff'; objs.forEach(o => { if (['house', 'gate', 'stilt', 'hut', 'arch'].includes(o.t)) c.fillRect(o.x * s, o.y * s, o.w * s, o.h * s); });
    if (pal()) { if (pq() < 4) { const f = document.createElement('canvas'); f.width = m.width; f.height = m.height; const x = f.getContext('2d'); x.fillStyle = 'rgba(14,30,32,.8)'; x.fillRect(0, 0, f.width, f.height); x.globalCompositeOperation = 'destination-out';
        const hole = (wx, wy, r) => { const gr = x.createRadialGradient(wx * s, wy * s, r * s * .4, wx * s, wy * s, r * s); gr.addColorStop(0, '#000'); gr.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = gr; x.beginPath(); x.arc(wx * s, wy * s, r * s, 0, 7); x.fill(); };
        hole(23.5, 27, 8); hole(P.x + .5, P.y + .5, 4); RG.lamps.forEach(l => lit(l.i) && hole(l.x + .7, l.y + .5, 5)); c.drawImage(f, 0, 0); }
      RG.lamps.forEach(l => { c.fillStyle = lit(l.i) ? '#ffe08a' : '#6c7aa8'; c.beginPath(); c.arc((l.x + .5) * s, (l.y + .5) * s, 4, 0, 7); c.fill(); }); }
    const ob = objective(); if (ob) { c.fillStyle = '#f5b942'; c.beginPath(); c.arc((ob.x + .5) * s, (ob.y + .5) * s, 6, 0, 7); c.fill(); }
    c.fillStyle = '#8b6bff'; c.strokeStyle = '#fff'; c.lineWidth = 2; c.beginPath(); c.arc((P.x + .5) * s, (P.y + .5) * s, 6, 0, 7); c.fill(); c.stroke();
    c.font = '700 11px Cinzel, serif'; c.fillStyle = '#fff'; c.textAlign = 'left'; RG.labels.forEach(([n, x, y]) => c.fillText(n, x * s, y * s)); el.map.hidden = false; }

  /* ---------- montaggio ---------- */
  function welcome() { const c = ST.converted; if (!c) return; const k = 'adv.conv.' + api.uid; try { if (localStorage.getItem(k)) return; localStorage.setItem(k, '1'); } catch (e) { }
    const extra = (ST.looks || []).length, lines = [`Bentornato, veterano. Dalla Guerra degli Eroi (livello ${c.old_level}) porti con te il livello ${H.level}${c.gear ? ', una spada di ferro e una cotta di maglia' : ''}.`];
    if (ST.allies.length) lines.push(`${ST.allies.length == 1 ? 'Il tuo compagno ti ha seguito' : 'I tuoi ' + ST.allies.length + ' compagni ti hanno seguito'}: ora combattono al tuo fianco.`);
    if (extra) lines.push(`Hai sbloccato ${extra} ${extra == 1 ? 'ornamento speciale' : 'ornamenti speciali'} per il tuo eroe: guardali nello Zaino › Aspetto.`);
    say({ n: 'Anziano Orfeo', lt: 'O', cape: '#5a3fb0' }, lines); }
  async function mount(r, a) {
    if (alive) return; api = a; root = r; alive = true;
    if (!document.getElementById('av-css')) { const s = document.createElement('style'); s.id = 'av-css'; s.textContent = CSS; document.head.appendChild(s); }
    root.id = 'av'; root.innerHTML = `<canvas class="m" aria-label="Mappa: tocca per andare, tieni premuto e trascina per camminare"></canvas><div class="load">Apertura della mappa…</div>`;
    let s; try { s = await api.rpc('adv_state'); } catch (e) { root.querySelector('.load').textContent = e.message; return; }
    if (!alive) return;
    root.innerHTML = `<canvas class="m" aria-label="Mappa della Valle: tocca per andare, tieni premuto e trascina per camminare"></canvas>
      <div class="p hero"><div class="pt">Lv<span data-e="lv">1</span></div><div class="g"><b><span data-e="bc"></span><span data-e="bcv"></span></b><div class="bar"><i data-e="hp" style="background:#ef5a6f"></i></div><div class="bar"><i data-e="mp" style="background:#5aa9ff"></i></div><div class="bar"><i data-e="xp" style="background:#f5b942"></i></div></div></div>
      <div class="p quest" data-e="quest"><button class="qt" data-e="qt" aria-expanded="false"><span class="ic">✦</span><span class="tx" data-e="qcur"></span><span class="ch">▾</span></button><div class="qx" data-e="qx" hidden><h2 data-e="qh"></h2><ol data-e="ql"></ol><div class="side" data-e="side"></div></div></div>
      <div class="btns"><button class="b" data-e="bMap">Mappa</button><button class="b" data-e="bBag">Zaino</button></div>
      <div class="joy" data-e="joy" hidden><i data-e="knob"></i></div>
      <div class="p dlg" data-e="dlg" hidden><div class="pt" data-e="dpt"></div><div style="flex:1;min-width:0"><h3 data-e="dnm"></h3><p data-e="dtx"></p><div data-e="dbt"></div></div></div>
      <div class="ov" data-e="bat" hidden><div class="p"><canvas class="bc" data-e="bcv2"></canvas><div class="info"><div><b><span>Eroe</span><span data-e="bhh"></span></b><div class="bar"><i data-e="bhb" style="background:#ef5a6f"></i></div><div class="bar"><i data-e="bmb" style="background:#5aa9ff"></i></div></div><div><b><span data-e="ben"></span><span data-e="beh"></span></b><div class="bar"><i data-e="beb" style="background:#c084fc"></i></div></div></div>
        <div class="log" data-e="blog"></div><div class="acts"><button class="b v" data-a="atk">Attacca<small>colpo base</small></button><button class="b" data-a="arc">Lama arcana<small>4 energia</small></button><button class="b" data-a="pot">Pozione<small data-e="pc"></small></button><button class="b" data-a="run">Fuggi<small>70%</small></button></div></div></div>
      <div class="ov" data-e="bag" hidden><div class="p pane"><h3>Il tuo eroe</h3><div data-e="bagb"></div><button class="b" data-e="bagX" style="width:100%;margin-top:14px">Chiudi</button></div></div>
      <div class="fade" data-e="fade"></div>
      <div class="ov" data-e="map" hidden><div class="p pane"><h3 data-e="mapT"></h3><canvas class="mapc" data-e="mapc"></canvas><div style="margin-top:10px;display:flex;justify-content:flex-end"><button class="b" data-e="mapX">Chiudi</button></div></div></div>`;
    el = {}; root.querySelectorAll('[data-e]').forEach(x => el[x.dataset.e] = x);
    cv = el.cvm = root.querySelector('canvas.m'); cx = cv.getContext('2d'); bcv = el.bcv2; bx = bcv.getContext('2d');
    el.qt.onclick = () => { const o = el.qx.hidden; el.qx.hidden = !o; el.qt.setAttribute('aria-expanded', o); };
    el.bMap.onclick = showMap; el.mapX.onclick = () => el.map.hidden = true; el.bBag.onclick = () => bag(); el.bagX.onclick = () => el.bag.hidden = true; el.bagb.onclick = bagClick;
    el.bagb.onchange = async e => { if (e.target.dataset.ti !== undefined) { try { await api.rpc('adv_set_title', { p_title: e.target.value || null }); await refresh(); } catch (x) { err(x); } } };
    el.bat.querySelectorAll('[data-a]').forEach(b => b.onclick = () => act(b.dataset.a));
    cv.addEventListener('pointerdown', onDown); cv.addEventListener('pointermove', onMove); cv.addEventListener('pointerup', onUp); cv.addEventListener('pointercancel', onUp);
    addEventListener('keydown', onKey); addEventListener('keyup', onKey); addEventListener('resize', resize);
    fade = 0; lastQ = ''; enterRegion(s);
    resize(); last = performance.now(); raf = requestAnimationFrame(frame);
    if (s.battle) startBattle(s.battle.foe, null, s.battle);
    else if (s.converted) welcome();
    else if (!pal() && q() == 0) setTimeout(() => alive && toast('Tocca l’Anziano Orfeo, quello con il segno dorato'), 700);
  }
  function unmount() { if (!alive) return; alive = false; cancelAnimationFrame(raf); stopInput();
    if (H && !B && !fade) api.rpc('adv_save_pos', { p_region: RG.id, p_x: +P.x.toFixed(2), p_y: +P.y.toFixed(2) }).catch(() => { });
    removeEventListener('keydown', onKey); removeEventListener('keyup', onKey); removeEventListener('resize', resize);
    if (root) { root.innerHTML = ''; root.remove(); } root = null; B = null; }
  return { mount, unmount, get mounted() { return alive; } };
})();
