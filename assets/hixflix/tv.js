// HixFlix TV. GPL-3.0, like the rest of this repository.
// Runs inside the HixFlix web app on a TV, before the page's own code. It moves a highlight around the page with the
// remote, sizes the page for the TV, and hands Watch, live channels, trailers and typing to the TV app.
// The TV app calls HX.key(name), HX.back(), HX.typed(text, done) and HX.resume(); this calls back through tell().
(() => {
  'use strict';
  if (window.HX) return;
  // The LG app shows this page in a frame, and puts its own way of calling back in HXHOST (its lg.js runs first).
  const host = window.HXHOST;
  const D = document, tell = (m) => {
    if (host) return host.tell(m);
    const app = window.flutter_inappwebview;
    if (app && app.callHandler) app.callHandler('hixflix', m); else addEventListener('flutterInAppWebViewPlatformReady', () => window.flutter_inappwebview.callHandler('hixflix', m), { once: true });
  };
  const $ = (s, el = D) => el.querySelector(s), $$ = (s, el = D) => [...el.querySelectorAll(s)];

  // ---------- what the page asks the server for ----------
  const reply = (status, data) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json' } });
  const realFetch = window.fetch.bind(window);
  const jfId = (href) => { const m = /#\/details\?(?:.*&)?id=([\w-]+)/.exec(href || ''); return m && m[1]; };
  window.fetch = async (input, init) => {
    const url = new URL(typeof input === 'string' ? input : input.url, location.href), p = url.pathname;
    if (url.origin === location.origin) {
      // Choosing a TV to play on is for phones.
      if (p === '/api/sport/tvs') return reply(200, { tvs: [] });
      // A live channel: the TV's own player shows it, and the page's player closes again.
      if (p === '/api/sport/play') {
        tell({ do: 'channel', id: url.searchParams.get('id') });
        setTimeout(() => { const x = $('.lv-stage:not([hidden]) .lv-now > button'); if (x) x.click(); }, 0);
        return reply(503, { error: 'Playing on the TV.' });
      }
      // Play on TV means this TV. With its list of TVs open, that list closes again.
      const list = $$('body > .tv-bg').pop();
      if (p === '/api/tvs' && url.searchParams.get('item') && list && !$('.tv-sheet input', list)) {
        play(url.searchParams.get('item'));
        setTimeout(() => list.click(), 0);
        return new Promise(() => {});
      }
      if (p === '/api/tvs/play') {
        try { play(JSON.parse(init.body).item); } catch { /* the page says it failed */ }
        return reply(400, { error: 'Starting…' });
      }
    }
    const r = await realFetch(input, init);
    if (url.origin === location.origin && p === '/api/logout') tell({ do: 'signOut' });
    else if (url.origin === location.origin && p === '/api/me') {
      if (r.status === 401) tell({ do: 'signIn' });
      else if (r.ok) r.clone().json().then((d) => tell({ do: 'me', name: d.name })).catch(() => {});
    } else if (url.origin === location.origin && p.startsWith('/api/') && r.status === 401) {
      // Only one part may have turned this sign-in away, so ask whether it still stands.
      realFetch('/api/me').then((m) => { if (m.status === 401) tell({ do: 'signIn' }); }).catch(() => {});
    }
    return r;
  };
  let played = false;
  function play(id) { if (/^[\w-]{1,64}$/.test(id || '')) { played = true; tell({ do: 'play', id }); } }

  // ---------- links ----------
  function link(a) {
    const href = a.href || '', id = jfId(href);
    if (id) return play(id);
    let u; try { u = new URL(href); } catch { return; }
    if (/(^|\.)(youtube\.com|youtu\.be|youtube-nocookie\.com)$/.test(u.hostname)) return tell({ do: 'trailer', url: href });
    if (/open jellyfin|player and tv settings/i.test(a.textContent)) return tell({ do: 'classic' });
    tell({ do: 'link', url: href });
  }
  addEventListener('click', (e) => {
    const a = e.target.closest && e.target.closest('a[href]');
    if (!a) return;
    const u = new URL(a.href, location.href);
    if (u.origin === location.origin && a.target !== '_blank') return;
    e.preventDefault(); link(a);
  }, true);
  window.open = (url) => { if (url) { const a = D.createElement('a'); a.href = url; link(a); } return null; };

  // ---------- looks ----------
  const CSS = `
    html{scrollbar-width:none}::-webkit-scrollbar{display:none}
    *{-webkit-tap-highlight-color:transparent;backdrop-filter:none!important;-webkit-backdrop-filter:none!important;cursor:none!important}
    :focus,:focus-visible{outline:none!important}
    .hx-f{outline:3px solid #FFB020!important;outline-offset:3px!important;box-shadow:0 0 0 6px rgba(11,14,20,.9),0 8px 30px rgba(255,176,32,.28)!important;z-index:3}
    .poster.hx-f,.side .hx-f{outline-offset:-1px!important}
    .poster.hx-f{outline:none!important;box-shadow:none!important;transform:scale(1.05);transition:transform .12s}
    .poster.hx-f>*:first-child{outline:3px solid #FFB020;outline-offset:2px;box-shadow:0 10px 30px rgba(0,0,0,.6)}
    input.hx-f{outline:none!important;box-shadow:none!important}input:not([type=checkbox]).hx-f{outline:3px solid #FFB020!important;outline-offset:3px;border-radius:14px}
    @supports selector(:has(a)){label>input:not([type=checkbox]).hx-f,.find-bar>input:not([type=checkbox]).hx-f{outline:none!important}label:has(>input.hx-f),.find-bar:has(>input.hx-f){outline:3px solid #FFB020!important;outline-offset:3px;border-radius:14px}}
    .sv-wide.hx-f{outline-offset:-3px!important;border-radius:14px}
    .scroller{padding-top:10px!important;margin-top:-10px!important;padding-bottom:12px!important}
    .item.hx-f,.im-root .hx-f{outline-offset:-2px!important}
    .side{overflow-y:auto;padding:16px 14px!important;gap:3px!important}.side button{min-height:38px!important;flex:none}
    .side .brand{padding-bottom:10px!important}.side kbd,.get-app,.tv-btn,.tv-card,.tvbar,.row-arrow,.home-top .brand,.top-right .find-btn,.top-right .avatar{display:none!important}
    .home-top{min-height:0!important}
    .hx-hide{display:none!important}
    .hero .slide.on .bg{animation:none!important}
    .hx-pick{position:fixed;inset:0;z-index:9999;background:rgba(5,7,11,.8);display:flex;align-items:center;justify-content:center}
    .hx-pick>div{max-height:84vh;overflow:auto;min-width:320px;max-width:70vw;background:#161B24;border:1px solid #2A3344;border-radius:18px;padding:16px;display:flex;flex-direction:column;gap:8px}
    .hx-pick button{min-height:44px;padding:8px 16px;border:0;border-radius:10px;background:#1F2633;color:#fff;font:600 15px Inter,sans-serif;text-align:left;flex:none}
    .hx-pick button[aria-pressed=true]{color:#FFB020}`;
  function dress() {
    if (!D.head || !D.body) return;
    if (!$('#hx-css')) { const s = D.createElement('style'); s.id = 'hx-css'; s.textContent = CSS; D.head.append(s); }
    // The shop's hints talk about a keyboard and mouse.
    if (D.body.classList.contains('in-shop')) for (const e of $$('em,b')) {
      if (/^Press E to/.test(e.textContent)) e.textContent = e.textContent.replace('Press E', 'Press OK');
      else if (/^(Click the floor|Drag)$/.test(e.textContent)) { const t = D.createElement('b'); t.textContent = 'Arrows'; e.parentElement.replaceChildren(t, ' walk. OK picks up a tape. Back goes to the menu.'); }
    }
    // Switching user is in the TV's own settings, along with who's watching.
    for (const b of $$('button')) if (b.textContent.trim() === 'Log out') b.classList.add('hx-hide');
    for (const b of $$('button.pill-btn,button.sv-big,a[target=_blank]')) {
      if (b.dataset.hx) continue;
      b.dataset.hx = 1;
      const words = b.textContent.trim(), t = [...b.childNodes].filter((n) => n.nodeType === 3).pop();
      if (words === 'Play on TV' && t) t.data = 'Play';
      if (/^(Watch on phone)?Watch here$/.test(words)) {
        // Play does the same job, so one of them is enough.
        const twin = b.parentElement && $$('button', b.parentElement).some((x) => /^Play( on TV)?$/.test(x.textContent.trim()) && x !== b);
        if (twin) b.classList.add('hx-hide'); else if (t) t.data = 'Watch';
      }
      if (/^Open Jellyfin/.test(words)) {
        const w = D.createTreeWalker(b, NodeFilter.SHOW_TEXT); let n;
        while ((n = w.nextNode())) { if (/^Open Jellyfin$/.test(n.data.trim())) n.data = 'Player and TV settings'; else if (/^Where all the watching/.test(n.data.trim())) n.data = 'Picture, sound, subtitles, and switching user'; }
      }
    }
  }

  // ---------- where the highlight can go ----------
  const CAN = 'a[href],button,input:not([type=hidden]),select,textarea,[role=button],[tabindex]:not([tabindex="-1"]),.item.tap';
  const sheet = () => $('.hx-pick') || $$('body > .sheet-bg').pop() || null;
  const inShop = () => D.body.classList.contains('in-shop') && !sheet();
  const box = (el) => el.getBoundingClientRect();
  function usable(el) {
    if (el.disabled || el.closest('[hidden],[aria-hidden=true],[inert]')) return false;
    const r = box(el);
    if (r.width < 4 || r.height < 4) return false;
    const up = el.parentElement && el.parentElement.closest('.poster');
    if (up) return false;
    return el.checkVisibility ? el.checkVisibility({ visibilityProperty: true }) : el.offsetParent !== null;
  }
  // A sheet on top keeps the highlight inside it.
  const spots = () => { const s = sheet(); return $$(CAN, s || D.body).filter((el) => (s || !el.closest('.sheet-bg')) && usable(el)); };
  const rail = (el) => el && el.closest('.side');
  const textBox = (el) => el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && !/^(checkbox|radio|range|button|submit|color|file)$/.test(el.type));

  let at = null, last = null, lastMain = null, lastKey = 0;
  // Until the remote is used on a page or sheet, the highlight keeps to its first thing while the rest is still loading.
  let fresh = true, where = '';
  const place = () => { const s = sheet(); return s ? `sheet ${$$('body > .sheet-bg').length} ${s.className}` : ($('.side [aria-current=page]') || D.body).textContent.slice(0, 40) + (history.state && history.state.hx || ''); };
  function mark(el, quick) {
    if (at && at !== el) at.classList.remove('hx-f');
    at = el; if (!el) return;
    el.classList.add('hx-f');
    // An LG TV opens its keyboard for any text box that has the focus.
    if (host && textBox(el)) { if (D.activeElement) D.activeElement.blur(); } else try { el.focus({ preventScroll: true }); } catch { /* not focusable, the highlight is enough */ }
    reveal(el, quick);
    last = { r: box(el), key: keyOf(el), sheet: !!sheet(), rail: !!rail(el) };
    if (!rail(el) && !sheet()) lastMain = el;
  }
  // Finds the same thing again after the page has redrawn itself.
  const keyOf = (el) => [el.tagName, el.dataset.key || el.dataset.id || '', el.getAttribute('aria-label') || el.textContent.trim().slice(0, 60)].join('|');
  function reveal(el, quick) {
    const how = quick ? 'auto' : 'smooth';
    for (let p = el.parentElement; p && p !== D.body; p = p.parentElement) {
      const c = getComputedStyle(p), r = box(el), q = box(p);
      if (/(auto|scroll)/.test(c.overflowX) && p.scrollWidth > p.clientWidth + 2) {
        const pad = Math.min(80, q.width / 5);
        if (r.left < q.left + pad) p.scrollBy({ left: r.left - q.left - pad, behavior: how });
        else if (r.right > q.right - pad) p.scrollBy({ left: r.right - q.right + pad, behavior: how });
      }
      if (/(auto|scroll)/.test(c.overflowY) && p.scrollHeight > p.clientHeight + 2) {
        const pad = Math.min(70, q.height / 5);
        if (r.top < q.top + pad) p.scrollBy({ top: r.top - q.top - pad, behavior: how });
        else if (r.bottom > q.bottom - pad) p.scrollBy({ top: r.bottom - q.bottom + pad, behavior: how });
      }
      if (c.position === 'fixed' || c.position === 'sticky') return;
    }
    const r = box(el), h = innerHeight;
    // The very first things on a page bring its top back into view.
    if (r.top + scrollY < h * 0.45) return scrollTo({ top: 0, behavior: how });
    if (r.top < h * 0.16 || r.bottom > h * 0.84) scrollBy({ top: r.height > h * 0.6 ? r.top - h * 0.16 : r.top + r.height / 2 - h / 2, behavior: how });
  }

  function nearest(list, r) {
    let best = null, d = Infinity;
    for (const el of list) { const q = box(el), x = Math.abs(q.left + q.width / 2 - r.left - r.width / 2), y = Math.abs(q.top + q.height / 2 - r.top - r.height / 2); if (x + y * 2 < d) { d = x + y * 2; best = el; } }
    return best;
  }
  function first(list) {
    const s = sheet();
    if (s) return list.find((el) => el.matches('[aria-pressed=true]') && s.matches('.hx-pick')) || list.find((el) => /^(Play|Watch)/.test(el.textContent.trim())) || list.find((el) => !/^(close|×|✕)?$/i.test((el.getAttribute('aria-label') || el.textContent).trim())) || list[0];
    const main = list.filter((el) => !rail(el) && !el.closest('.top-right') && !/^‹/.test(el.textContent.trim()));
    return main.find((el) => el.closest('.hero') && /^(Play|Watch)/.test(el.textContent.trim())) || main.find((el) => box(el).top >= 0) || main[0] || $('.side [aria-current=page]') || list[0];
  }
  // Puts the highlight back when its place has gone: the same thing again, or whatever is nearest.
  function settle() {
    if (!D.body) return null;
    if (at && at.isConnected && usable(at) && (!sheet() || sheet().contains(at))) { if (!at.classList.contains('hx-f')) at.classList.add('hx-f'); return at; }
    const list = spots(); if (!list.length) { at = null; return null; }
    let el = null;
    if (last && last.sheet === !!sheet()) {
      el = list.find((x) => keyOf(x) === last.key);
      if (!el) { const same = list.filter((x) => !!rail(x) === last.rail); el = same.length ? nearest(same, last.r) : null; }
    } else if (last && !sheet() && lastMain) el = lastMain.isConnected && usable(lastMain) ? lastMain : list.find((x) => keyOf(x) === keyOf(lastMain));
    mark(el || first(list), true);
    return at;
  }

  function step(dir) {
    const now = settle(); if (!now) return false;
    const r = box(now), quick = Date.now() - lastKey < 220; lastKey = Date.now();
    const list = spots().filter((el) => el !== now && !el.contains(now)), side = rail(now);
    const go = (el) => { if (el) mark(el, quick); return !!el; };
    const sideOn = () => $('.side [aria-current=page]') || $('.side button');
    if (dir === 'left' || dir === 'right') {
      const sign = dir === 'right' ? 1 : -1;
      if (side) {
        if (dir === 'left') return false;
        const main = list.filter((el) => !rail(el));
        return go(lastMain && lastMain.isConnected && usable(lastMain) ? lastMain : first(main));
      }
      let best = null, d = Infinity;
      for (const el of list) {
        if (rail(el)) continue;
        const q = box(el), gap = sign > 0 ? q.left - r.right : r.left - q.right, share = Math.min(r.bottom, q.bottom) - Math.max(r.top, q.top);
        if (gap < -Math.min(r.width, q.width) * 0.3 || share < Math.min(r.height, q.height) * 0.3) continue;
        const cost = gap + Math.abs(q.top + q.height / 2 - r.top - r.height / 2);
        if (cost < d) { d = cost; best = el; }
      }
      if (best) return go(best);
      return dir === 'left' && !sheet() ? go(sideOn()) : false;
    }
    const sign = dir === 'down' ? 1 : -1, rows = [];
    for (const el of list) {
      if (!!rail(el) !== !!side) continue;
      const q = box(el), gap = sign > 0 ? q.top - r.bottom : r.top - q.bottom;
      if (gap < -Math.min(r.height, q.height) * 0.45) continue;
      if (q.right < 0 || q.left > innerWidth) continue; // further along a row that's only partly showing
      rows.push([gap, el, q]);
    }
    if (!rows.length) { if (!side) scrollBy({ top: sign * innerHeight * 0.5, behavior: 'smooth' }); return false; }
    const near = Math.min(...rows.map((x) => x[0]));
    const cx = r.left + r.width / 2; let best = null, d = Infinity;
    for (const [gap, el, q] of rows) {
      if (gap > near + 28) continue;
      const over = cx >= q.left && cx <= q.right, cost = (over ? 0 : Math.min(Math.abs(q.left - r.left), Math.abs(q.left + q.width / 2 - cx))) + Math.max(0, gap - near);
      if (cost < d) { d = cost; best = el; }
    }
    return go(best);
  }

  // ---------- choosing and typing ----------
  let typing = null;
  const setValue = (el, v) => { const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement : HTMLInputElement; Object.getOwnPropertyDescriptor(proto.prototype, 'value').set.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); };
  function typed(text, done) {
    const el = typing; if (!el || !el.isConnected) return;
    if (text !== null) setValue(el, text);
    if (!done) return;
    typing = null;
    el.dispatchEvent(new Event('change', { bubbles: true }));
    if (text !== null && el.tagName !== 'TEXTAREA') { el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); if (el.form && el.form.requestSubmit) el.form.requestSubmit(); }
  }
  const words = (el) => el.getAttribute('aria-label') || el.placeholder || (el.closest('label') ? el.closest('label').textContent.trim() : '') || 'Type here';
  function choose(sel) {
    const bg = D.createElement('div'), inner = D.createElement('div'); bg.className = 'hx-pick'; bg.append(inner);
    [...sel.options].forEach((o, i) => {
      if (o.disabled) return;
      const b = D.createElement('button'); b.type = 'button'; b.textContent = o.textContent; b.setAttribute('aria-pressed', String(i === sel.selectedIndex));
      b.onclick = () => { bg.remove(); last = null; sel.selectedIndex = i; if (sel.isConnected) mark(sel, true); sel.dispatchEvent(new Event('input', { bubbles: true })); sel.dispatchEvent(new Event('change', { bubbles: true })); };
      inner.append(b);
    });
    bg.back = () => { bg.remove(); if (sel.isConnected) mark(sel, true); };
    D.body.append(bg); at = null; settle();
  }
  function press() {
    const el = settle(); if (!el) return false;
    if (el.tagName === 'SELECT') { choose(el); return true; }
    if (textBox(el)) {
      typing = el;
      tell({ do: 'type', label: words(el), value: el.value, kind: el.tagName === 'TEXTAREA' ? 'long' : el.type === 'number' || el.inputMode === 'numeric' ? 'number' : el.type === 'password' ? 'password' : 'text' });
      return true;
    }
    el.click();
    return true;
  }

  // The 3D shop is walked around with the arrows, and OK picks up the tape in front of you.
  const ARROW = { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight' }, lift = {};
  let shopMenu = false;
  function shopKey(name) {
    const key = ARROW[name] || (name === 'ok' ? 'e' : null); if (!key) return;
    D.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
    clearTimeout(lift[key]); lift[key] = setTimeout(() => D.dispatchEvent(new KeyboardEvent('keyup', { key, bubbles: true })), 260);
  }

  function key(name) {
    if (!D.body) return false;
    if (inShop() && !shopMenu) { if (at) { at.classList.remove('hx-f'); at.blur(); at = null; } shopKey(name); return true; }
    if (inShop() && name === 'right') { shopMenu = false; return true; }
    fresh = false;
    if (name === 'ok') return press();
    const el = settle();
    if (el && el.type === 'range' && (name === 'left' || name === 'right')) {
      const s = Number(el.step) || Math.max(1, (Number(el.max || 100) - Number(el.min || 0)) / 50);
      setValue(el, String(Math.min(Number(el.max || 100), Math.max(Number(el.min || 0), Number(el.value) + (name === 'right' ? s : -s))))); el.dispatchEvent(new Event('change', { bubbles: true }));
      return true;
    }
    return step(name);
  }

  // Back: closes what's open, then goes to the menu, then Home. False once there's nothing left to go back to.
  function back() {
    const pick = $('.hx-pick'); if (pick) { pick.back(); return true; }
    if (sheet() || (history.state && history.state.hx)) { history.back(); return true; }
    const x = $('.lv-stage:not([hidden]) .lv-now > button'); if (x) { x.click(); return true; }
    const on = $('.side [aria-current=page]');
    if (inShop() && !shopMenu) { shopMenu = true; if (on) mark(on, true); return true; }
    if (on && !rail(at)) { mark(on, true); return true; }
    const home = $('.side nav button, .side button:not(.find-bar)');
    if (home && on !== home) { shopMenu = false; last = null; home.click(); settle(); const h = $('.side [aria-current=page]'); if (h) mark(h, true); return true; }
    return false;
  }
  // Back from the player. Home shows where you got up to, so it's drawn again.
  function resume() {
    const on = $('.side [aria-current=page]');
    if (played && on && !sheet() && /^Home/.test(on.textContent.trim())) on.click();
    played = false; const el = settle(); if (el) reveal(el, true);
  }

  // Keys that reach the page itself, rather than through the TV app, do the same.
  const NAMES = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right', Enter: 'ok', ' ': 'ok' };
  addEventListener('keydown', (e) => { const n = e.isTrusted && NAMES[e.key]; if (n) { e.preventDefault(); e.stopImmediatePropagation(); key(n); } }, true);

  let due = 0;
  const changed = () => {
    if (due) return;
    due = setTimeout(() => {
      due = 0; dress();
      if (!D.body.classList.contains('in-shop')) shopMenu = false;
      if (inShop() && !shopMenu) return;
      const now = place();
      if (now !== where) { const closed = /^sheet/.test(where) && !/^sheet/.test(now); where = now; fresh = !closed && (/^sheet/.test(now) || !rail(at)); }
      if (fresh) { const el = first(spots()); if (el && el !== at) { if (!sheet()) scrollTo(0, 0); mark(el, true); if (el.matches('.find-bg input')) press(); } return; }
      if (!at || !at.isConnected || (sheet() && !sheet().contains(at)) || !usable(at)) settle();
      else if (!at.classList.contains('hx-f')) at.classList.add('hx-f'); // the page set its class again
    }, 50);
  };
  // The page is laid out for a screen 960 wide, whatever the TV calls its size.
  function size() { if (host) return; const w = window.outerWidth || innerWidth; if (w && Math.abs(w - 960) > 20 && D.documentElement) D.documentElement.style.zoom = String(w / 960); }
  const start = () => { size(); dress(); new MutationObserver(changed).observe(D.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['hidden', 'disabled'] }); changed(); };
  if (D.body) start(); else addEventListener('DOMContentLoaded', start);
  window.HX = { key, back, typed, resume, press: (el) => { mark(el, true); press(); } };
})();
