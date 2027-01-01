// The open card asks (new-look 120 part 2). While your own card is on screen it looks, every few seconds, for someone who
// has just scanned your code, and asks you over the card: Accept or Not now (Scanask), then who you're connected to
// (Scanyes), or that the request has gone (Scanask_phonegone). One at a time, oldest first.
// Only a scan of the code on this screen, a moment ago, comes up here: the sheet says "Just scanned your code". Every other
// request, and one closed without an answer, waits where requests wait (Contacts).
import { h, icon, fullName, land, noSuchFn, appDialog, serverTime } from './lib.js?v=20270101103146';
import { t } from './i18n.js?v=20270101103146';
import { avatar } from './media.js?v=20270101103146';
import { read, sameMember } from './db.js?v=20270101103146';
import { sayBox, badged, detail, startedBy, waitBox, unavailableBox } from './scan.js?v=20270101103146';

// How long after an answer the next check goes; after one that failed it's twice as long each time, up to `slowest`. A
// check is one try, given up after db.js's limit (8 seconds), and never sent while another is unanswered.
// just: how old a scan can be and still come up, by the database's clock (now, below).
// settle: a sheet comes up by itself, maybe under a finger, so for this long after it's drawn a press on it does nothing.
const EVERY = 4000, SLOWEST = 30000, JUST = 5 * 60e3, SETTLE = 500;

const keyOf = a => a.connection_id + ' ' + a.sent_at;   // the same person scanning again is a new ask
const closed = new Set();   // asks closed without an answer: they wait on Contacts, and don't come up again here
const callName = p => p.first_name || fullName(p) || p.handle || '';

// o: live() the card is still what's on screen; asks(signal) asks_for_me for everyone waiting; row(id, signal) the
// connection's own row; emails(signal) contact_emails; accept(ask, bad) and notNow(ask, bad), each answering null when it
// wasn't done, once it has said why with bad(words); connect(person, still) asks them instead; note(person, still) today's note box;
// changed() the page behind the card is out of date. connect's and note's `still()` is false once their sheet has gone: then
// what was pressed stands, and nothing more is said.
// Answers { stop }. It also stops by itself once live() is false or the member has gone.
export function watchAsks(o) {
  const mine = sameMember();
  let over = false, timer = null, checking = false, misses = 0;
  let round = 0;   // goes up when an answer already on its way would be out of date
  let list = [];   // everyone waiting, as last read
  let sheet = null;   // { dlg, box, kind, ask, busy, drawn, view }; view: a new one each time it's drawn
  let newest = null;   // the latest scan seen, { sent, seen }: the database's clock is at least that far on
  const on = () => !over && mine() && o.live();
  const away = () => document.visibilityState === 'hidden';

  // ---------- checking ----------
  const next = ms => { clearTimeout(timer); if (!away()) timer = setTimeout(check, ms); };
  async function check() {
    clearTimeout(timer);
    if (!on()) return stop();
    if (checking || away()) return;
    checking = true;
    const at = round, r = await read(s => o.asks(s), { tries: 1 });
    const stale = () => at !== round;
    if (on() && !stale() && r.state === 'answered' && Array.isArray(r.data)) { misses = 0; await take(r.data, stale); }
    else if (!stale()) misses++;
    checking = false;
    if (!on() || (r.state === 'refused' && noSuchFn(r.error))) return on() ? undefined : stop();
    next(stale() ? 0 : Math.min(EVERY * 2 ** misses, SLOWEST));
  }
  async function take(data, stale) {
    for (const a of data) { const sent = +new Date(a.sent_at); if (!newest || sent > newest.sent) newest = { sent, seen: Date.now() }; }
    list = data;
    const s = sheet;
    if (!s) return up();
    if (s.kind !== 'ask' || s.busy) return;
    // the one that's up: the same request, or the same person's newer one, or it isn't waiting any more
    const still = data.find(a => a.connection_id === s.ask.connection_id) || waiting().find(a => a.person.id === s.ask.person.id);
    if (still) { s.ask = still; return; }
    const r = await read(sig => o.row(s.ask.connection_id, sig));
    if (!on() || stale() || sheet !== s || s.kind !== 'ask' || s.busy || r.state !== 'answered') return;   // not known: the next check asks again
    const row = (r.data || [])[0];
    if (!row) gone(s.ask);
    else if (row.status === 'accepted') yes(s.ask, true);   // accepted on another device
    else finish();   // Not now on another device, or it can't be answered for now
  }
  // The database's clock, from its last answer. A browser that can't read that goes by this phone's, moved on when a scan
  // shows it's slow. Then a phone that's fast by more than `just` leaves its scans on Contacts, and one that's slow counts
  // an older scan as new until it has seen a later one.
  const now = () => serverTime() ?? Math.max(Date.now(), newest ? newest.sent + Date.now() - newest.seen : 0);
  const waiting = () => list.filter(a => a.in_person && now() - new Date(a.sent_at) < JUST && !closed.has(keyOf(a)));
  function up() {
    const a = on() && waiting()[0];
    if (a) ask(a);
    return !!a;
  }
  const seenAgain = () => {
    round++; clearTimeout(timer);
    if (!away()) check();
  };
  document.addEventListener('visibilitychange', seenAgain);
  function stop() {
    if (over) return;
    over = true; clearTimeout(timer); document.removeEventListener('visibilitychange', seenAgain);
    document.querySelectorAll('dialog.notelost').forEach(d => d.close());
    if (sheet) shut();
  }

  // ---------- the sheet ----------
  function open() {
    const box = h('div', {}), dlg = h('dialog', { class: 'chooser appdialog setdlg persondlg asksheet', 'aria-labelledby': 'asktitle' }, box);
    const s = sheet = { dlg, box, busy: false, drawn: 0 };
    dlg.addEventListener('click', e => { if (e.detail && performance.now() - s.drawn < SETTLE) { e.preventDefault(); e.stopPropagation(); } }, true);
    // Escape is taken here: a browser closes a dialog by itself on the second or third, whatever `cancel` says
    dlg.addEventListener('keydown', e => { if (e.key !== 'Escape') return; e.preventDefault(); if (!s.busy && !e.repeat) leave(); });
    dlg.addEventListener('cancel', e => { if (e.target !== dlg) return; e.preventDefault(); if (!s.busy) leave(); });
    dlg.addEventListener('close', () => {   // closed by something else: the browser, or the member signing out
      if (sheet !== s) return;
      if (on() && noteStarted(s)) { dlg.showModal(); s.dlg.querySelector('form .editor').focus(); leave(); return; }   // a note isn't lost to it
      if (s.kind === 'ask') closed.add(keyOf(s.ask));
      shut(); up();
    });
    document.body.append(dlg);
    dlg.showModal();
  }
  function shut() {   // the browser puts the focus back where it was; if that was nowhere, on the card's name
    const { dlg } = sheet; sheet = null;
    if (dlg.open) dlg.close();
    dlg.remove();
    const card = document.querySelector('.showname');
    if (card && document.activeElement === document.body) { card.tabIndex = -1; land(card); }
  }
  const noteStarted = s => [...s.dlg.querySelectorAll('form .editor')].some(e => e.textContent.trim());
  // Done with this one: the next, or back to the card
  function finish() { sheet.kind = null; if (!up()) shut(); }
  // The x, Escape, Close and Done. An ask closed so has no answer. A note that's been started is asked about first.
  // worked: true from Done, which plays its sound as any pop-up's does (sound.js)
  async function leave(worked) {
    const s = sheet;
    if (s.asking) return;
    if (noteStarted(s)) {
      s.asking = true;
      const yes = await appDialog({ title: t('wedit.throw_away_confirm'), ok: t('wedit.throw_away'), cancel: t('reports.keep_writing'), danger: true, cls: 'setdlg persondlg notelost',
        okLast: true, opened: ({ ok }) => ok.previousElementSibling.focus() });   // Keep writing, the safe one, has the focus
      s.asking = false;
      if (!yes || sheet !== s || !on()) return;
    }
    if (sheet.kind === 'ask') closed.add(keyOf(sheet.ask));
    if (worked === true) sheet.dlg.dispatchEvent(new Event('saved'));
    finish();
  }
  function draw(kind, a, title, ...kids) {
    if (!sheet) open();
    const eyebrow = kind !== 'yes' ? h('p', { class: 'askwhy', i18n: 'ask.just_scanned' }) : null, head = h('h2', { id: 'asktitle', tabindex: '-1', text: title });
    Object.assign(sheet, { kind, ask: a, busy: false, drawn: performance.now(), view: {} });
    o.changed();   // the page behind was drawn before this
    sheet.box.replaceChildren(...[eyebrow, kind === 'yes' ? h('div', { class: 'asktop' }, head, h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('common.close'), onclick: leave }, icon('x', 18))) : head,
      who(a.person, kind === 'yes' ? 'link' : null), ...kids].filter(Boolean));
    sheet.dlg.scrollTop = 0; head.focus({ preventScroll: true });
  }
  // What their profile shows you today: with only a name and a picture, that's all there is
  const who = (p, kind) => h('div', { class: 'cardhead' }, badged(avatar(p, 'lg'), kind), h('div', {}, h('p', { class: 'name', text: fullName(p) }),
    p.handle ? h('p', { class: 'handle', text: '@' + p.handle }) : null,
    p.roles || p.city ? h('p', { class: 'hint', text: [p.roles, p.city].filter(Boolean).join(' · ') }) : null));
  const button = (key, run, main, sax) => h('button', { type: 'button', class: 'btn' + (main ? '' : ' ghost'), onclick: run }, sax ? icon('sax', 18) : null, h('span', { i18n: key }));
  // Is what was on the sheet when this was called still there? A late answer belongs to that, never to whoever is up by then
  const onThis = () => { const s = sheet, { view } = s; return () => sheet === s && s.view === view && on(); };
  // One press at a time, and it stays down until it's answered. run(ask, bad, still) answers null when nothing came of it
  const press = (said, run, then) => async e => {
    const s = sheet, b = e.currentTarget, a = s.ask, still = onThis();
    if (s.busy) return;
    s.busy = true; b.setAttribute('aria-busy', 'true'); said.replaceChildren();
    const got = await run(a, words => { if (still()) said.replaceChildren(h('p', { class: 'askbad', role: 'alert', text: words })); }, still);
    if (!mine()) return;
    if (got) { round++; list = list.filter(x => x.connection_id !== a.connection_id); }
    if (!still()) return;
    if (got) return then(got, a);
    s.busy = false; b.removeAttribute('aria-busy');
    land(b, document.activeElement && s.dlg.contains(document.activeElement) ? null : b);
  };
  function ask(a) {
    const name = callName(a.person), said = h('div', {});
    draw('ask', a, t('ask.question', { name }), h('p', { i18n: 'ask.both_see' }),
      h('div', { class: 'askbtns' }, button('contacts.accept', press(said, o.accept, answered), true, true), button('ask.not_now', press(said, o.notNow, finish))),
      said, h('p', { class: 'hint', text: t('ask.not_told', { name }) }));
  }
  function answered(got, a) {
    if (got === 'gone') return gone(a);
    if (got === 'away') return draw('gone', a, t('ask.away_title'), closer());
    yes(a, got === 'connected');
  }
  const closer = () => h('div', { class: 'askbtns one' }, button('common.close', leave));
  // ours: it's this request that connected you, so how you met is what it says
  function yes(a, ours) {
    const name = callName(a.person); let still = null; const under = h('div', { class: 'cardunder' });
    const met = ours && startedBy({ source: a.source, you_asked: false, card: a.card, name, on: a.sent_at });
    const mail = h('div', {}), row = (...kids) => mail.replaceChildren(detail(t('signin.email'), kids)), rows = h('div', { class: 'cardrows' }, mail, met ? detail(t('scan.how_met'), met) : null);
    async function address() {
      row(h('span', { class: 'hint', i18n: 'common.loading' }));
      const r = await read(s => o.emails(s));
      if (!still()) return;
      if (r.state !== 'answered') return row(h('span', { i18n: 'ask.email_failed' }), ' ', h('button', { type: 'button', class: 'link', i18n: 'common.try_again', onclick: address }));
      const at = ((r.data || []).find(e => e.id === a.person.id) || {}).email;
      if (at) row(h('a', { href: 'mailto:' + at, text: at })); else mail.remove();
    }
    const note = async e => {
      const b = e.currentTarget;
      if (b.hasAttribute('aria-busy')) return;
      const there = under.querySelector('.convs');
      if (there) there.write();
      else {
        b.setAttribute('aria-busy', 'true');
        const box = await o.note(a.person, still); b.removeAttribute('aria-busy');
        if (!still()) return;
        under.replaceChildren(box);
      }
      const ed = under.querySelector('.editor'); if (ed) { ed.focus(); under.scrollIntoView({ block: 'nearest' }); }
    };
    draw('yes', a, t('scan.done', { name }), rows, h('div', { class: 'askbtns even' }, button('common.done', () => leave(true), true, true), button('notes.add', note)), under);
    still = onThis(); address();
  }
  // Taken back, or run out, while it was up. It doesn't say who by; asking them instead is an ordinary request
  function gone(a) {
    const name = callName(a.person), said = h('div', {});
    draw('gone', a, t('ask.gone'), h('p', { text: t('ask.gone_body', { name }) }),
      h('div', { class: 'askbtns' }, button('ask.ask', press(said, (x, bad, still) => o.connect(a.person, still), got => {
        if (got === 'connected') return yes(a, false);
        if (got === 'sent') return draw('gone', a, t('scan.sent'), h('p', { text: t('scan.sent_body', { name }) }), closer());
        draw('gone', a, t('ask.gone'), got === 'unavailable' ? unavailableBox(name) : waitBox(name, got), closer());
      }), true), button('common.close', leave)), said);
  }

  check();
  return { stop };
}
