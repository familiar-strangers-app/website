// The filter of a list (new-look 105, Contactsfilter): chips over the list, the ones picked under them, each with a way to
// drop it, and every choice with its count in one box: a sheet along the bottom of a phone, a panel beside the list on a
// computer. A pick works at once; Done only closes the box. table.js draws it for a table that gives it as `picker`, and
// keeps what's picked in its state: { heading: [values] }. Picks under one heading widen, headings narrow each other.
import { h, icon, land } from './lib.js?v=20270103003608';
import { t } from './i18n.js?v=20270103003608';

const SHEET = '(max-width: 899px)';

// o: { chips: [{ key, label, picks: { heading: [values] }, count: data => n }] (each one press for exactly those picks),
//   heads: [{ key, label, loose (capitals don't matter), say: value => its name when no answer has given it, choices: data => [{ value, label, count }] }],
//   total: data => everyone, whatever is picked; link: what goes under the choices }
export function pickFilter(o) {
  let table = null, data = null, turnTo = null;   // turnTo: where the focus goes once a choice has moved, { part, at }
  const kept = () => table.state.filters;
  const values = (from, hd) => [].concat(from[hd.key] ?? []);
  const plain = (hd, v) => hd.loose ? String(v).toLowerCase() : String(v);
  const has = (from, hd, v) => values(from, hd).some(x => plain(hd, x) === plain(hd, v));
  const count = from => o.heads.reduce((n, hd) => n + values(from, hd).length, 0);
  const same = (a, b) => count(a) === count(b) && o.heads.every(hd => values(a, hd).every(v => has(b, hd, v)));
  const choices = hd => data ? hd.choices(data) : [];
  // what a pick is called is kept with it: a search can leave its choice out of the list
  const names = () => table.state.names = table.state.names || {};
  const picks = () => o.heads.flatMap(hd => values(kept(), hd).map(value => {
    const now = choices(hd).find(c => plain(hd, c.value) === plain(hd, value)), id = hd.key + '|' + plain(hd, value);
    if (now) names()[id] = now.label;
    return { hd, value, label: names()[id] || (hd.say ? hd.say(value) : String(value)), count: now ? now.count : data ? 0 : null };
  }));
  const change = (hd, value, on) => {
    const next = {};
    for (const x of o.heads) {
      const list = values(kept(), x).filter(v => x !== hd || plain(x, v) !== plain(x, value));
      if (x === hd && on) list.push(value);
      if (list.length) next[x.key] = list;
    }
    table.set(next);
  };

  // ---------- the chips, and what's picked under them ----------
  const chips = o.chips.map(c => ({ c, num: h('span', { class: 'num' }) }));
  chips.forEach(x => { x.el = h('button', { type: 'button', class: 'chip dt-chip', 'data-status': x.c.key, onclick: () => { if (!same(kept(), x.c.picks)) table.set({ ...x.c.picks }); } }, x.c.label, ' ', x.num); });
  const words = h('span', {}), opener = h('button', { type: 'button', class: 'chip dt-chip dt-pickbtn', 'aria-haspopup': 'dialog', 'aria-expanded': 'false', onclick: () => box.open ? box.close() : open() }, icon('filter', 12), words);
  const left = h('span', { class: 'hint', role: 'status' });
  function drawPicked(at) {
    const list = picks(), was = [...at.querySelectorAll('.pick')].indexOf(document.activeElement);
    at.hidden = !list.length;
    at.replaceChildren(...list.map((p, i) => h('button', { type: 'button', class: 'chip dt-chip pick', 'aria-label': t('filter.drop', { name: p.label }), onclick: () => {
      change(p.hd, p.value, false);
      land([...at.querySelectorAll('.pick')][Math.min(i, list.length - 2)] || opener);
    } }, h('span', { text: p.label }), icon('x', 12))), left);
    if (was >= 0) (at.querySelectorAll('.pick')[was] || opener).focus({ preventScroll: true });   // drawn afresh as an answer comes in
    left.textContent = data && table.fresh() && list.length ? t('table.showing', { shown: data.total, total: o.total(data) }) : '';
  }

  // ---------- the box ----------
  const body = h('div', { class: 'pickbody' }), head = h('h2', { id: 'pickhead', tabindex: '-1', i18n: 'filter.open' });
  let quiet = false;   // closed by something typed in the search: the focus stays there
  const shut = () => box.close();
  const clear = h('button', { type: 'button', class: 'link', i18n: 'common.clear', onclick: () => { if (count(kept())) table.set({}); } });
  const box = h('dialog', { class: 'pickbox', 'aria-labelledby': 'pickhead' }, h('div', { class: 'pickin' },
    h('div', { class: 'picktop' }, head, h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('common.close'), onclick: shut }, icon('x', 18))),
    body, h('div', { class: 'pickend' }, clear, h('button', { type: 'button', class: 'btn', i18n: 'common.done', onclick: shut }))));
  box.addEventListener('click', e => { if (e.target === box) shut(); });   // the dark part around the sheet
  box.addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); shut(); } });
  box.addEventListener('close', () => { opener.setAttribute('aria-expanded', 'false'); table.root.classList.remove('picking'); body.replaceChildren(); if (!quiet) land(opener); quiet = false; });
  const mq = window.matchMedia(SHEET);
  function open() {
    if (!box.isConnected || box.open) return;
    opener.setAttribute('aria-expanded', 'true'); table.root.classList.add('picking');
    drawBox();
    if (mq.matches) box.showModal(); else box.show();
    body.scrollTop = 0; head.focus({ preventScroll: true });
  }
  mq.addEventListener('change', () => { if (box.isConnected && box.open) { box.addEventListener('close', open, { once: true }); shut(); } });
  // Drawn afresh after each pick, so a ticked box is never an unsaved one (app.js, typedBeneath)
  function drawBox() {
    const at = document.activeElement, was = body.contains(at) ? at.dataset.pick : null, top = body.scrollTop;
    const row = (part, i, hd, c, on) => h('label', { class: 'pickrow' }, h('input', { type: 'checkbox', checked: on, 'data-pick': (on ? 'on|' : '') + hd.key + '|' + plain(hd, c.value), 'data-part': part,
      onchange: () => { turnTo = { part, at: i }; change(hd, c.value, !on); } }), h('span', { text: c.label }), c.count == null ? null : h('span', { class: 'hint', text: String(c.count) }));
    const part = (label, rows) => rows.length ? h('div', { class: 'pickpart', role: 'group', 'aria-label': label }, h('div', { class: 'lbl', 'aria-hidden': 'true', text: label }), rows) : null;
    const on = picks();
    body.replaceChildren(part(t('filter.picked', { count: on.length }), on.map((p, i) => row('on', i, p.hd, p, true))),
      ...o.heads.map(hd => part(hd.label, choices(hd).filter(c => !has(kept(), hd, c.value)).map((c, i) => row(hd.key, i, hd, c, false)))), o.link());
    body.scrollTop = top;
    clear.hidden = !on.length;
    if (turnTo) {   // the choice pressed has gone to another part: the one now in its place, else the box's name
      const list = [...body.querySelectorAll(`[data-part="${turnTo.part}"]`)];
      (list[Math.min(turnTo.at, list.length - 1)] || head).focus();
      turnTo = null;
    } else if (was) ([...body.querySelectorAll('[data-pick]')].find(x => x.dataset.pick === was) || head).focus({ preventScroll: true });
  }

  return {
    box,
    // table: { root, state, set(filters), fresh() (the answer it has is for what's picked now) }
    start: x => { table = x; },
    row: [...chips.map(x => x.el), opener],
    aside: () => { if (box.open) { quiet = true; box.close(); } },
    draw(now, picked) {
      data = now;
      const n = count(kept()), exact = chips.find(x => same(kept(), x.c.picks));
      chips.forEach(x => {
        const c = data ? x.c.count(data) : null;
        x.num.textContent = c == null ? '' : c;
        x.el.classList.toggle('on', x === exact); x.el.setAttribute('aria-pressed', x === exact ? 'true' : 'false');
      });
      words.textContent = n ? t('filter.n', { count: n }) : t('filter.open');
      opener.classList.toggle('on', !!n && !exact);
      drawPicked(picked);
      if (box.open) drawBox();
    }
  };
}
