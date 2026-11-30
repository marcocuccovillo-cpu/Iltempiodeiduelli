/* =====================================================================
   BLACK MARKET — COMPANION DI YU-GI-OH! NEURON
   Pagine #/neuron (Card Game ID, eventi OTS del Tempio, deck) e #/deck/<id> (banlist, prezzi, esportazione .ydk);
   sulla pagina di un torneo svizzero con «abbinamenti da NEURON» aggiunge il riquadro per indicare l'avversario del turno.
   NEURON non ha un'API pubblica: dall'app Konami non si legge nulla. I dati delle carte (nomi, banlist TCG, prezzi Cardmarket)
   vengono dall'API pubblica di YGOPRODeck, letti dal browser. Richiede la migrazione black-market-neuron.sql (055):
   senza, la voce non compare e il resto del Black Market funziona come prima.
   Il Tempio dei Duelli non è affiliato a Konami: «NEURON» e «Yu-Gi-Oh!» sono marchi dei rispettivi proprietari.
   ===================================================================== */
window.BM_NEURON = function (BM) {
  'use strict';
  const { R, shell, rpc, toast, esc, route } = BM;
  const $app = document.getElementById('app');
  const PKG = 'jp.konami.YugiohOcgSupports';
  const STORE_ANDROID = 'https://play.google.com/store/apps/details?id=' + PKG;
  const STORE_IOS = 'https://apps.apple.com/app/id1518141847';
  const API = 'https://db.ygoprodeck.com/api/v7/cardinfo.php';
  const IMG = id => `https://images.ygoprodeck.com/images/cards_small/${id}.jpg`;
  const LINKS = [
    ['https://www.yugioh-card.com/en/products/neuron/', 'NEURON — pagina ufficiale Konami'],
    ['https://www.yugioh-card.com/eu/it/play/official-tournament-stores/', 'Official Tournament Store in Italia'],
    ['https://www.yugioh-card.com/eu/it/events/local-events/', 'Eventi locali in Italia (Konami)'],
    ['https://www.yugioh-card.com/eu/2026-season-list-of-events/', 'Eventi della stagione (Konami EU)'],
    ['https://ygoprodeck.com/decks/transfer-tool', 'Portare un deck in NEURON (strumento YGOPRODeck)']
  ];

  /* ---------- disponibilità (senza la migrazione 055 non compare nulla) ---------- */
  BM.neuronReady = null;
  let probing = null;
  const probe = () => probing || (probing = rpc('neuron_events').then(() => { BM.neuronReady = true; }).catch(() => { BM.neuronReady = false; }));
  /* si controlla al primo disegno dopo l'accesso (prima non c'è la sessione) */
  BM.afterShell = (prev => () => { if (prev) prev(); if (BM.me) probe(); })(BM.afterShell);

  if (!document.getElementById('nr-style')) {
    const st = document.createElement('style');
    st.id = 'nr-style';
    st.textContent = `
.nr-hero{margin-top:14px;padding:16px;border-radius:16px;border:1px solid rgba(0,229,255,.35);background:linear-gradient(135deg,rgba(0,229,255,.12),rgba(212,168,67,.06))}
.nr-hero h1{margin:0;font-size:1.9rem}.nr-hero p{margin:6px 0 0;color:var(--mu)}
.nr-row{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-top:10px}.nr-row input[type=text],.nr-row input:not([type]){flex:1 1 200px;min-width:0}
.nr-id{font:700 1.5rem/1.2 ui-monospace,Menlo,Consolas,monospace;letter-spacing:.12em;color:var(--tx);overflow-wrap:anywhere}
.nr-note{font-size:.85rem;color:var(--mu);margin:8px 0 0}
.nr-chk{display:flex!important;flex-wrap:nowrap!important;align-items:flex-start;gap:10px;margin-top:12px;font-weight:400}.nr-chk input{flex:none;width:22px;height:22px;margin:2px 0 0}
.nr-ev a{color:var(--tx);font-weight:700;text-decoration:none}.nr-ev a:hover{color:var(--gold)}
.nr-ev{display:flex;gap:10px;align-items:center;padding:10px 0;border-top:1px solid var(--line)}.nr-ev:first-of-type{border-top:0}
.nr-ev .g{flex:1;min-width:0}.nr-ev small{display:block;color:var(--mu)}
.nr-dk{display:flex;gap:10px;align-items:center;padding:10px 0;border-top:1px solid var(--line);color:var(--tx);text-decoration:none}.nr-dk:first-of-type{border-top:0}
.nr-dk .g{flex:1;min-width:0}.nr-dk small{display:block;color:var(--mu)}.nr-dk em{font-style:normal;color:var(--mu)}
.nr-imp textarea{width:100%;min-height:110px;font:.85rem ui-monospace,Menlo,Consolas,monospace}
.nr-sum{display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:8px;margin-top:12px}
.nr-sum div{padding:10px;border:1px solid var(--line);border-radius:12px;background:var(--raise)}.nr-sum small{display:block;color:var(--mu);font-size:.75rem}.nr-sum b{font-size:1.15rem}
.nr-sum .bad b{color:#ff8f9d}.nr-sum .ok b{color:#7fe0a7}
.nr-cards{display:flex;flex-direction:column;gap:6px;margin-top:8px}
.nr-c{display:flex;align-items:center;gap:10px;padding:6px 8px;border-radius:10px;background:var(--raise)}
.nr-c img{width:40px;height:58px;object-fit:cover;border-radius:4px;flex:none;background:#000}
.nr-c .g{flex:1;min-width:0}.nr-c .g b{display:block;overflow-wrap:anywhere;font-size:.92rem}.nr-c .g small{color:var(--mu);font-size:.78rem}
.nr-c .q{font-weight:700;min-width:2.2em;text-align:right}.nr-c.bad{outline:1.5px solid #ff8f9d}
.nr-ban{display:inline-block;font-size:.68rem;font-weight:700;padding:1px 7px;border-radius:99px;margin-left:4px;vertical-align:middle}
.nr-ban.f{background:#c0392b;color:#fff}.nr-ban.l{background:#e67e22;color:#16120a}.nr-ban.s{background:#f1c40f;color:#16120a}
.nr-pan{margin-top:14px;padding:14px;border:2px solid rgba(0,229,255,.55);border-radius:14px;background:rgba(0,229,255,.07)}
.nr-pan h2{margin:0 0 6px;color:var(--tx)}.nr-pan select{flex:1 1 200px;min-width:0}
.nr-tag{display:inline-block;font-size:.72rem;font-weight:700;letter-spacing:.06em;text-transform:uppercase;padding:2px 9px;border-radius:99px;border:1px solid rgba(0,229,255,.7);color:#7fe9ff}
.nr-cg{display:grid;grid-template-columns:1fr auto;gap:4px 12px;font-size:.92rem}.nr-cg span:nth-child(even){font-family:ui-monospace,Menlo,Consolas,monospace}
`;
    document.head.appendChild(st);
  }

  /* ---------- aprire NEURON ---------- */
  const ua = navigator.userAgent || '';
  const isAndroid = /Android/i.test(ua), isIOS = /iPhone|iPad|iPod/i.test(ua);
  const neuronHref = () => isAndroid ? `intent://#Intent;package=${PKG};S.browser_fallback_url=${encodeURIComponent(STORE_ANDROID)};end` : isIOS ? STORE_IOS : STORE_ANDROID;
  const openBtn = (cls = 'btn gold') => `<a class="${cls}" href="${neuronHref()}" target="_blank" rel="noopener">📲 Apri NEURON</a>`;

  /* ---------- dati delle carte (YGOPRODeck), con cache di un giorno nel browser ---------- */
  const CK = 'nr.cards.v1', DAY = 864e5;
  let cache = (() => { try { const c = JSON.parse(localStorage.getItem(CK) || '{}'); return c && typeof c === 'object' ? c : {}; } catch (e) { return {}; } })();
  const saveCache = () => { try { localStorage.setItem(CK, JSON.stringify(cache)); } catch (e) { cache = {}; try { localStorage.removeItem(CK); } catch (x) { } } };
  const slim = c => ({
    n: c.name, t: c.type, f: c.frameType,
    b: c.banlist_info ? c.banlist_info.ban_tcg || null : null,
    p: c.card_prices && c.card_prices[0] ? +c.card_prices[0].cardmarket_price || 0 : 0,
    at: Date.now()
  });
  async function cards(ids) {
    const want = [...new Set(ids)].filter(id => !cache[id] || Date.now() - cache[id].at > DAY);
    for (let i = 0; i < want.length; i += 50) {
      const part = want.slice(i, i + 50);
      try {
        const r = await fetch(API + '?id=' + part.join(','));
        const j = await r.json();
        (j.data || []).forEach(c => {
          const s = slim(c);
          cache[c.id] = s;
          (c.card_images || []).forEach(im => { if (im.id !== c.id) cache[im.id] = s; });   // arte alternativa: stesso codice di carta
        });
        part.forEach(id => { if (!cache[id]) cache[id] = { n: null, at: Date.now() }; });  // carta sconosciuta: non richiederla a ogni visita
      } catch (e) { /* rete assente: si mostra quel che c'è */ }
    }
    saveCache();
    return id => cache[id] || null;
  }
  const BANMAX = { Forbidden: 0, Limited: 1, 'Semi-Limited': 2 };
  const BANLAB = { Forbidden: ['f', 'Proibita'], Limited: ['l', 'Limitata'], 'Semi-Limited': ['s', 'Semi-limitata'] };
  const eur = n => n.toLocaleString('it-IT', { style: 'currency', currency: 'EUR' });

  /* ---------- formati dei deck: .ydk e ydke:// ---------- */
  function parseYdk(txt) {
    const d = { main: [], extra: [], side: [] };
    let cur = 'main';
    String(txt).split(/\r?\n/).forEach(l => {
      l = l.trim();
      if (!l) return;
      if (/^#main/i.test(l)) cur = 'main'; else if (/^#extra/i.test(l)) cur = 'extra'; else if (/^!side/i.test(l)) cur = 'side';
      else if (/^\d+$/.test(l)) d[cur].push(+l);
    });
    return d;
  }
  function parseYdke(url) {
    const m = String(url).trim().match(/^ydke:\/\/([^!]*)!([^!]*)!([^!]*)!?$/);
    if (!m) return null;
    const dec = b => { if (!b) return []; const s = atob(b), out = []; for (let i = 0; i + 3 < s.length; i += 4) out.push((s.charCodeAt(i) | s.charCodeAt(i + 1) << 8 | s.charCodeAt(i + 2) << 16 | s.charCodeAt(i + 3) << 24) >>> 0); return out; };
    try { return { main: dec(m[1]), extra: dec(m[2]), side: dec(m[3]) }; } catch (e) { return null; }
  }
  const toYdk = d => ['#created by Il Tempio dei Duelli', '#main', ...d.main, '#extra', ...d.extra, '!side', ...d.side, ''].join('\n');
  const download = (name, text) => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([text], { type: 'text/plain' }));
    a.download = (name.replace(/[^\w\- ]+/g, '').trim() || 'deck') + '.ydk';
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 4000);
  };

  /* ---------- pagina NEURON ---------- */
  const ST = { open: 'Iscrizioni aperte', running: 'In corso' };
  const fd = d => d ? new Date(d + 'T12:00:00').toLocaleDateString('it-IT', { day: '2-digit', month: 'short' }) : '';
  R.neuron = async () => {
    await probe();
    if (!BM.neuronReady) { shell('<div class="err">Il companion NEURON non è ancora attivo: nel database va eseguita la migrazione <b>black-market-neuron.sql</b>.</div>', 'neuron'); return; }
    const [pr, evs, decks] = await Promise.all([rpc('neuron_profile_get', {}), rpc('neuron_events'), rpc('deck_list')]);
    shell(`<section class="nr-hero"><h1>📲 NEURON <em>companion</em></h1>
      <p>Iscrizioni, abbinamenti e liste ufficiali stanno su <b>Yu-Gi-Oh! NEURON</b>, l’app di Konami. Qui tieni il tuo Card Game ID, segui gli eventi OTS del Tempio (i risultati contano per Elo e taglie) e controlli i tuoi deck.</p>
      <div class="nr-row">${openBtn()}</div></section>

      <div class="box" style="margin-top:14px"><h2>Il tuo Card Game ID</h2>
        ${pr.cgid ? `<div class="nr-id">${esc(pr.cgid.replace(/(\d{4})(?=\d)/g, '$1 '))}</div>` : '<p class="mute" style="margin:0">Non l’hai ancora inserito.</p>'}
        <form id="nrf"><div class="nr-row"><input id="nrc" inputmode="numeric" autocomplete="off" maxlength="24" placeholder="Card Game ID (solo cifre)" value="${esc(pr.cgid || '')}" aria-label="Card Game ID"><button class="btn gold">Salva</button></div>
        <label class="nr-chk"><input id="nrp" type="checkbox" ${pr.cgid_public ? 'checked' : ''}> <span><b>Visibile a tutti i duellanti</b> <small class="mute" style="display:block">Gli organizzatori lo vedono sempre: serve per registrarti agli eventi.</small></span></label></form>
        <p class="nr-note">Lo trovi in NEURON, nella schermata del tuo ID (quella con il codice per il check-in). Il codice da mostrare al negozio resta in NEURON.</p></div>

      <div class="box" style="margin-top:14px"><h2>Eventi OTS del Tempio</h2>
        ${evs.length ? evs.map(e => `<div class="nr-ev"><div class="g"><a href="#/e/${esc(e.id)}"><b>${esc(e.name)}</b></a><small>${fd(e.date)} · ${ST[e.status] || ''}${e.status === 'running' ? ` · turno ${e.round}${e.rounds ? ' di ' + e.rounds : ''}` : ''} · ${e.players} iscritti${e.code ? ' · NEURON: ' + esc(e.code) : ''}</small></div>${e.joined ? '<span class="tag g">iscritto</span>' : ''}</div>`).join('')
        : '<p class="mute" style="margin:0">Nessun evento OTS aperto. Gli organizzatori li creano da <a href="#/events">Eventi</a>, con l’opzione «abbinamenti da NEURON».</p>'}
        <p class="nr-note">Ti iscrivi all’evento <b>sia su NEURON</b> (iscrizione ufficiale) <b>sia qui</b>. A ogni turno, sulla pagina dell’evento indichi chi stai affrontando: il risultato, confermato dall’avversario, vale per Elo, taglie e badge.</p></div>

      <div class="box" style="margin-top:14px"><h2>I tuoi deck <span class="mute" style="font-size:.85rem">(${decks.length}/30)</span></h2>
        ${decks.length ? decks.map(d => `<a class="nr-dk" href="#/deck/${esc(d.id)}"><span aria-hidden="true">🃏</span><span class="g"><b>${esc(d.name)}</b><small>${d.main.length} main · ${d.extra.length} extra · ${d.side.length} side</small></span><em aria-hidden="true">›</em></a>`).join('') : '<p class="mute" style="margin:0">Nessun deck salvato.</p>'}
        <details class="nr-imp" style="margin-top:10px"${decks.length ? '' : ' open'}><summary><b>Importa un deck</b></summary>
          <form id="nri"><div class="nr-row"><input id="nrn" maxlength="60" placeholder="Nome del deck" required aria-label="Nome del deck"></div>
          <div class="nr-row"><input id="nrfile" type="file" accept=".ydk,text/plain" aria-label="File .ydk"></div>
          <p class="nr-note">Oppure incolla qui il contenuto del file <b>.ydk</b> o un link <b>ydke://</b> (li esportano YGOPRODeck, EDOPro e altri deck builder):</p>
          <textarea id="nrt" spellcheck="false" placeholder="#main&#10;89631139&#10;…"></textarea>
          <div class="nr-row"><button class="btn gold">Salva il deck</button></div></form></details></div>

      <div class="box" style="margin-top:14px"><h2>Link utili</h2>${LINKS.map(([u, l]) => `<div class="nr-ev"><div class="g"><a href="${u}" target="_blank" rel="noopener">${esc(l)} ↗</a></div></div>`).join('')}
        <p class="nr-note">Il Tempio dei Duelli non è affiliato a Konami. NEURON non ha un’API pubblica: dall’app non leggiamo nulla. Banlist e prezzi delle carte vengono da YGOPRODeck.</p></div>`, 'neuron');

    document.getElementById('nrf').onsubmit = async e => {
      e.preventDefault();
      try { await rpc('neuron_profile_set', { p_cgid: document.getElementById('nrc').value, p_public: document.getElementById('nrp').checked }); toast('Card Game ID salvato.'); route(); }
      catch (er) { toast(er.message, 1); }
    };
    document.getElementById('nrfile').onchange = async e => {
      const f = e.target.files[0]; if (!f) return;
      document.getElementById('nrt').value = await f.text();
      const n = document.getElementById('nrn'); if (!n.value) n.value = f.name.replace(/\.ydk$/i, '').slice(0, 60);
    };
    document.getElementById('nri').onsubmit = async e => {
      e.preventDefault();
      const txt = document.getElementById('nrt').value, d = /^\s*ydke:\/\//i.test(txt) ? parseYdke(txt) : parseYdk(txt);
      if (!d || !(d.main.length + d.extra.length + d.side.length)) { toast('Non trovo carte: incolla il contenuto di un file .ydk o un link ydke://', 1); return; }
      try {
        const id = await rpc('deck_save', { p_id: null, p_name: document.getElementById('nrn').value, p_main: d.main, p_extra: d.extra, p_side: d.side });
        toast('Deck salvato.'); location.hash = '#/deck/' + id;
      } catch (er) { toast(er.message, 1); }
    };
  };

  /* ---------- pagina di un deck: banlist TCG, copie, prezzi, esportazione ---------- */
  R.deck = async id => {
    await probe();
    const all = BM.neuronReady ? await rpc('deck_list') : [];
    const d = all.find(x => x.id === id);
    if (!d) { shell('<p><a href="#/neuron">← NEURON</a></p><div class="err">Deck non trovato.</div>', 'neuron'); return; }
    shell(`<p><a href="#/neuron">← NEURON</a></p><h1 class="t" style="font-size:2rem">${esc(d.name)}</h1><p class="sub">Caricamento delle carte…</p>`, 'neuron');
    const get = await cards([...d.main, ...d.extra, ...d.side]);
    const count = {}; [...d.main, ...d.extra, ...d.side].forEach(c => { const k = (get(c) && get(c).n) || ('#' + c); count[k] = (count[k] || 0) + 1; });
    let price = 0, unknown = 0;
    const issues = [];
    Object.entries(count).forEach(([nm, q]) => {
      const c = Object.values(cache).find(x => x.n === nm);
      const max = c && c.b ? BANMAX[c.b] : 3;
      if (q > max) issues.push(`${nm}: ${q} copie, ${c && c.b ? BANLAB[c.b][1].toLowerCase() + ' (massimo ' + max + ')' : 'massimo 3'}`);
    });
    const block = (title, list) => {
      if (!list.length) return '';
      const g = new Map(); list.forEach(c => g.set(c, (g.get(c) || 0) + 1));
      return `<h3 style="margin:14px 0 0">${title} <span class="mute">(${list.length})</span></h3><div class="nr-cards">${[...g].map(([c, q]) => {
        const x = get(c), nm = x && x.n, b = x && x.b, over = nm && q > (b ? BANMAX[b] : 3);
        if (!nm) unknown++; else price += (x.p || 0) * q;
        return `<div class="nr-c${over ? ' bad' : ''}"><img loading="lazy" src="${IMG(c)}" alt="" onerror="this.style.visibility='hidden'"><div class="g"><b>${nm ? esc(nm) : 'Carta ' + c}${b ? `<span class="nr-ban ${BANLAB[b][0]}">${BANLAB[b][1]}</span>` : ''}</b><small>${nm ? esc(x.t || '') + (x.p ? ' · ' + eur(x.p) : '') : 'codice non trovato su YGOPRODeck'}</small></div><span class="q">×${q}</span></div>`;
      }).join('')}</div>`;
    };
    const body = block('Main Deck', d.main) + block('Extra Deck', d.extra) + block('Side Deck', d.side);
    const sizeOk = d.main.length >= 40 && d.main.length <= 60 && d.extra.length <= 15 && d.side.length <= 15;
    const legal = sizeOk && !issues.length;
    shell(`<p><a href="#/neuron">← NEURON</a></p><h1 class="t" style="font-size:2rem">${esc(d.name)}</h1>
      <div class="nr-sum"><div class="${legal ? 'ok' : 'bad'}"><small>Banlist TCG</small><b>${legal ? '✓ Regolare' : '✗ Da sistemare'}</b></div>
        <div class="${d.main.length >= 40 && d.main.length <= 60 ? '' : 'bad'}"><small>Main / Extra / Side</small><b>${d.main.length} / ${d.extra.length} / ${d.side.length}</b></div>
        <div><small>Valore (Cardmarket, prezzo più basso)</small><b>${eur(price)}</b></div></div>
      ${!sizeOk ? '<p class="nr-note" style="color:#ff8f9d">Il Main Deck va da 40 a 60 carte; Extra e Side al massimo 15.</p>' : ''}
      ${issues.length ? `<div class="sw-ban bad" style="margin-top:12px"><b>Carte oltre il limite</b>${issues.map(x => `<p>${esc(x)}</p>`).join('')}</div>` : ''}
      ${unknown ? `<p class="nr-note">${unknown} ${unknown === 1 ? 'carta non riconosciuta' : 'carte non riconosciute'} (codice assente su YGOPRODeck o rete non disponibile): non entrano nei controlli.</p>` : ''}
      <div class="nr-row"><button class="btn gold" data-act="nr_ydk" data-id="${esc(d.id)}">⬇️ Scarica .ydk</button>${openBtn('btn ghost')}<button class="btn ghost" data-act="nr_ren" data-id="${esc(d.id)}">Rinomina</button><button class="btn ghost" data-act="nr_del" data-id="${esc(d.id)}">Elimina</button></div>
      <p class="nr-note">Per portarlo in NEURON usa lo <a href="https://ygoprodeck.com/decks/transfer-tool" target="_blank" rel="noopener">strumento di trasferimento di YGOPRODeck</a> (importa il .ydk e lo invia a NEURON). Banlist e prezzi: YGOPRODeck, aggiornati al massimo una volta al giorno.</p>
      <div class="box" style="margin-top:14px">${body}</div>`, 'neuron');
  };

  /* ---------- pagina di un torneo svizzero con abbinamenti da NEURON ---------- */
  let infoReq = 0;
  BM.swissAfterView = async s => {
    await probe();
    if (!BM.neuronReady) return;
    const e = s.event, tok = ++infoReq;
    let info;
    try { info = await rpc('neuron_event_info', { p_event: e.id }); } catch (er) { return; }
    if (tok !== infoReq || !info.neuron || location.hash !== '#/e/' + e.id) return;
    const badges = $app.querySelector('.sw-badges');
    if (badges && !badges.querySelector('.nr-tag')) badges.insertAdjacentHTML('beforeend', `<span class="nr-tag">📲 Abbinamenti da NEURON${info.code ? ' · ' + esc(info.code) : ''}</span>`);
    const nb = $app.querySelector('[data-act="sw_next"]');
    if (nb) nb.textContent = `Apri il turno ${Math.min(e.current_round + 1, 99)}`;
    const meId = s.me.id, r = s.rounds[0];
    const mine = r && r.round === e.current_round ? r.matches.find(m => m.status === 'pending' && (m.a === meId || m.b === meId)) : null;
    let html = '';
    if (e.status === 'running' && info.me_free) {
      html = `<div class="nr-pan"><h2>Turno ${e.current_round}: chi affronti?</h2>
        <p style="margin:0">Guarda il tuo abbinamento su NEURON e indicalo qui: poi registrerete il risultato come sempre.</p>
        ${info.candidates.length ? `<div class="nr-row"><select id="nrop" aria-label="Avversario del turno"><option value="">Scegli l’avversario…</option>${info.candidates.map(c => `<option value="${esc(c.user_id)}">${esc(c.nickname)}</option>`).join('')}</select><button class="btn gold" data-act="nr_pair" data-e="${esc(e.id)}">Conferma avversario</button></div>`
        : '<p class="nr-note">Tutti gli altri giocatori hanno già un abbinamento in questo turno. Se il tuo avversario non è iscritto qui, il match non entra nel Tempio.</p>'}
        <div class="nr-row">${openBtn('btn ghost sm')}</div></div>`;
    } else if (mine && !mine.reported_by) {
      html = `<div class="nr-act" style="margin-top:8px"><button class="btn ghost sm" data-act="nr_unpair" data-m="${esc(mine.id)}">Avversario sbagliato? Togli l’abbinamento</button></div>`;
    }
    if (info.is_organizer && info.cgids && info.cgids.length) {
      html += BM.fold ? BM.fold('nr_cgid', `Card Game ID degli iscritti (${info.cgids.length})`, `<div class="nr-cg">${info.cgids.map(c => `<span>${esc(c.nickname)}</span><span>${c.cgid ? esc(c.cgid) : '<em class="mute">non inserito</em>'}</span>`).join('')}</div><p class="nr-note">Visibili solo a te e agli amministratori: servono per controllare le iscrizioni su NEURON.</p>`, { style: 'margin-top:14px' }) : '';
    }
    if (!html) return;
    const anchor = $app.querySelector('.sw-mine') || $app.querySelector('.sw-ban') || badges;
    if (anchor) anchor.insertAdjacentHTML('afterend', `<div id="nrBox">${html}</div>`);
  };

  /* ---------- azioni ---------- */
  const ACT = {
    async nr_pair(el) {
      const o = document.getElementById('nrop');
      if (!o || !o.value) { toast('Scegli il tuo avversario.', 1); return; }
      await rpc('neuron_pair', { p_event: el.dataset.e, p_opponent: o.value });
      toast('Abbinamento registrato: a fine partita indicate il risultato.'); await route();
    },
    async nr_unpair(el) {
      if (!confirm('Togliere questo abbinamento? Potrai indicare di nuovo l’avversario giusto.')) return;
      await rpc('neuron_unpair', { p_match: el.dataset.m }); toast('Abbinamento tolto.'); await route();
    },
    async nr_ydk(el) {
      const d = (await rpc('deck_list')).find(x => x.id === el.dataset.id);
      if (d) download(d.name, toYdk(d));
    },
    async nr_ren(el) {
      const d = (await rpc('deck_list')).find(x => x.id === el.dataset.id);
      if (!d) return;
      const n = prompt('Nuovo nome del deck:', d.name);
      if (!n || !n.trim()) return;
      await rpc('deck_save', { p_id: d.id, p_name: n.trim(), p_main: d.main, p_extra: d.extra, p_side: d.side }); toast('Deck rinominato.'); await route();
    },
    async nr_del(el) {
      if (!confirm('Eliminare questo deck? Non si può annullare.')) return;
      await rpc('deck_delete', { p_id: el.dataset.id }); toast('Deck eliminato.'); location.hash = '#/neuron';
    }
  };
  const prevAct = BM.act;
  BM.act = async (a, el) => {
    if (ACT[a]) { try { await ACT[a](el); } catch (er) { toast(er.message, 1); } return true; }
    return prevAct ? prevAct(a, el) : false;
  };

  /* esposti per i test */
  BM.neuronFormats = { parseYdk, parseYdke, toYdk };
};
