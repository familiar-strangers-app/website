// Boards (roadmap step 4) and member roles (step 3): the boards list, a board, a thread, a new post,
// the moderator's page, in-app notes and the admin roles page.
// Boards are private to their members. Everything goes through the board_* functions; the database checks who
// may do what, so these screens only hide buttons that would be refused anyway.
import { sb, h, field, hintFor, fullName, isFormer, goneHandle, icon, backLink, moreMenu, searchField, appDialog, noSuchFn } from './lib.js?v=20261231191820';
import { t, formatDate } from './i18n.js?v=20261231191820';
import { avatar } from './media.js?v=20261231191820';
import { renderNote, plainNote, noteEditor } from './notes.js?v=20261231191820';
import { track } from './activity.js?v=20261231191820';
import { roleOf } from './roles.js?v=20261231191820';
import { dataTable, statusPill, kv as tkv } from './table.js?v=20261231191820';
import { inviteToBoard, inviteSaid, skipAheadLines } from './skipped.js?v=20261231191820';

let ctx = null;   // { here, fail, flash, me, isAdmin } from app.js. Each screen takes its navigation with ctx.here() and draws
                  // with its page, so a screen that loads after the member has moved on draws nothing (review-fixes 39)
export function initBoards(c) { ctx = c; }

const KINDS = ['rights', 'brief', 'job', 'discussion'];
// Rights posts keep song, artist and recording only (Tim, 5 Dec); the rest goes in the text.
const FIELDS = { rights: ['song', 'artist', 'recording'], brief: ['deadline', 'budget'] };
export const ROLES = ['moderator', 'staff', 'collective_member', 'super_connector', 'trusted_source', 'taste_maker'];
const loading = page => page(h('p', { class: 'hint', i18n: 'common.loading' }));
const back = (href, key, text) => backLink(href, text || t(key || 'common.back'));

// Loads retry once, so a blip doesn't look like an empty or missing board
export async function rpc(fn, args) {
  let r = await sb.rpc(fn, args);
  if (r.error && !noSuchFn(r.error) && !/not allowed|not a member|hidden|admins only/.test(r.error.message || '')) { await new Promise(x => setTimeout(x, 1200)); r = await sb.rpc(fn, args); }
  return r;
}
// a post or reply whose author deleted their account: "a former member" (an emptied author, or none at all from before)
const nameOf = p => !p || isFormer(p) ? t('net.former_member') : (p.name || fullName(p)) || t('boards.someone');
const byline = (p, at) => h('div', { class: 'byline' }, avatar(p),
  h('span', {}, p && (p.handle || p.id) && !isFormer(p) ? h('a', { href: '#/m/' + encodeURIComponent(p.handle || p.id), text: nameOf(p) }) : h('span', { text: nameOf(p) }),
    p && (p.roles || p.company) ? h('span', { class: 'hint', text: ' · ' + [roleOf(p), p.company].filter(Boolean).join(', ') }) : null,
    at ? h('span', { class: 'hint', text: ' · ' + formatDate(at) }) : null));
const kindChip = k => h('span', { class: 'pill', i18n: 'boards.kind_' + k });
const fieldsBlock = (kind, f) => {
  const keys = (FIELDS[kind] || []).filter(k => f && f[k]);
  return keys.length ? h('div', { class: 'postfields' }, keys.map(k => h('div', { class: 'kv' }, h('span', { class: 'hint', i18n: 'boards.f_' + k }), h('span', { text: f[k] })))) : null;
};
const rightsNote = () => h('p', { class: 'hint rightsnote' }, icon('info', 16), h('span', { i18n: 'boards.rights_note_short' }));
const tagChips = tags => (tags || []).length ? h('span', { class: 'ltags' }, tags.map(x => h('span', { class: 'ltag', text: x.name }))) : null;
// One line of details: SUBJECT · Private · 12 members · You moderate
const detailLine = (b, membersHref) => h('div', { class: 'details' }, tagChips(b.tags),
  ...[b.business ? h('a', { href: '#/b/' + b.business.handle, text: b.business.name }) : null,
      b.visibility === 'private' ? t('boards.private_chip') : null,
      membersHref ? h('a', { href: membersHref, text: t('boards.n_members', { count: b.members }) }) : t('boards.n_members', { count: b.members }),
      b.role === 'moderator' || b.moderator ? t('boards.you_moderate') : null]
    .filter(Boolean).flatMap((x, i) => [i || (b.tags || []).length ? h('span', { class: 'dot', text: ' · ' }) : null, typeof x === 'string' ? h('span', { text: x }) : x]));

// The post's bell: a line icon with words and three settings. Save uses a bookmark.
function postBell(scope, save) {
  const sel = h('select', { class: 'bellpick', 'aria-label': t('boards.bell_label') },
    [['', 'boards.bell_none'], ['top', 'boards.bell_top'], ['all', 'boards.bell_all']].map(([v, k]) => h('option', { value: v, selected: (scope || '') === v, i18n: k })));
  const wrap = h('label', { class: 'bellwrap' + (scope ? ' on' : ''), title: t('boards.bell_label') }, icon(scope ? 'bell' : 'belloff', 16), sel);
  sel.onchange = async () => { sel.disabled = true; const ok = await save(sel.value || null); sel.disabled = false;
    if (!ok) sel.value = scope || ''; else { scope = sel.value; wrap.classList.toggle('on', !!scope); wrap.querySelector('svg').replaceWith(icon(scope ? 'bell' : 'belloff', 16)); } };
  return wrap;
}
function replyBell(on, save) {
  const b = h('button', { type: 'button', class: 'btn small ghost withicon', 'aria-pressed': String(!!on) });
  const draw = () => b.replaceChildren(icon(on ? 'bell' : 'belloff', 16), h('span', { i18n: on ? 'boards.bell_is_on' : 'boards.bell_is_off' }));
  b.onclick = async () => { b.disabled = true; const ok = await save(!on); b.disabled = false; if (ok) { on = !on; b.setAttribute('aria-pressed', String(on)); draw(); } };
  draw();
  return b;
}
function saveBtn(on, save) {
  const b = h('button', { type: 'button', class: 'btn small ghost withicon', 'aria-pressed': String(!!on) });
  const draw = () => b.replaceChildren(icon('save', 16), h('span', { i18n: on ? 'boards.saved' : 'boards.save' }));
  b.onclick = async () => { b.disabled = true; const ok = await save(!on); b.disabled = false; if (ok) { on = !on; b.setAttribute('aria-pressed', String(on)); draw(); } };
  draw();
  return b;
}
const call = async (fn, args) => { const { error } = await sb.rpc(fn, args); if (error) { ctx.fail(error); return false; } return true; };

// ---------- the boards list ----------
export async function boardsView() {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const { data, error } = await rpc('my_boards');
  if (error) return ctx.fail(error);
  const d = data || { mine: [], others: [], invites: [] };

  const invites = d.invites.length ? h('section', { class: 'card' }, h('h2', { i18n: 'boards.invites' }),
    h('ul', { class: 'plain' }, d.invites.map(i => h('li', { class: 'contact' },
      h('p', {}, h('strong', { text: i.board }), h('br'), h('span', { class: 'hint', text: t(i.as_moderator ? 'boards.invited_mod_by' : 'boards.invited_by', { name: i.from || t('boards.someone') }) })),
      h('div', { class: 'btns' },
        h('button', { class: 'btn small', i18n: 'boards.accept', onclick: async e => {
          e.target.disabled = true;
          const { data: bid, error } = await sb.rpc('board_invite_answer', { p_invite: i.id, p_accept: true });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          track('board_join', 'invite'); location.hash = '#/boards/' + (bid || i.board_id); } }),
        h('button', { class: 'btn small ghost', i18n: 'boards.decline', onclick: async e => {
          e.target.disabled = true;
          const { error } = await sb.rpc('board_invite_answer', { p_invite: i.id, p_accept: false });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          nav.run(boardsView, 'again'); } })))))) : null;

  const mine = h('section', { class: 'card' }, h('h2', { class: 'first', i18n: 'boards.yours' }),
    d.mine.length ? h('ul', { class: 'plain boardlist' }, d.mine.map(b => h('li', { class: 'contact' },
      h('div', { class: 'headrow' }, h('a', { href: '#/boards/' + b.id }, h('strong', { text: b.name })),
        b.new ? h('span', { class: 'count', text: t('boards.n_new', { count: b.new }) }) : null),
      detailLine(b),
      b.latest ? h('div', { class: 'hint', text: t('boards.latest', { title: b.latest.title }) + (b.latest.answered ? ' · ' + t('boards.answered') : '') }) : null)))
    : h('p', { class: 'typed', i18n: 'boards.none_yet' }));

  // Public boards you're not on: search and filter by subject
  const allTags = [...new Set(d.others.flatMap(b => (b.tags || []).map(x => x.name)))].sort((x, y) => x.localeCompare(y));
  const picked = new Set();
  const find = searchField(t('boards.find_ph'), () => filterOthers());
  const tagRow = h('div', { class: 'chiprow' });
  const otherList = h('ul', { class: 'plain boardlist' });
  const filterOthers = () => {
    const q = find.input.value.trim().toLowerCase();
    otherList.querySelectorAll('li[data-tags]').forEach(li => {
      const tags = JSON.parse(li.dataset.tags);
      li.hidden = !([...picked].every(x => tags.includes(x)) && (!q || li.textContent.toLowerCase().includes(q)));
    });
    tagRow.querySelectorAll('button').forEach(b => { const on = picked.has(b.dataset.tag); b.classList.toggle('on', on); b.setAttribute('aria-pressed', String(on)); });
  };
  tagRow.append(...allTags.map(x => h('button', { type: 'button', class: 'fchip', 'data-tag': x, 'aria-pressed': 'false', text: x,
    onclick: () => { picked.has(x) ? picked.delete(x) : picked.add(x); filterOthers(); } })));
  const others = d.others.length ? h('section', { class: 'card' }, h('h2', { class: 'first', i18n: 'boards.others' }),
    h('p', { class: 'hint', i18n: 'boards.others_hint' }), find, allTags.length ? tagRow : null,
    otherList) : null;
  otherList.append(...d.others.map(b => {
      const slot = h('div');
      const askBtn = h('button', { class: 'btn small ghost', i18n: 'boards.ask', onclick: () => {
        const note = h('input', { type: 'text', maxlength: 500, placeholder: t('boards.ask_note_ph'), 'aria-label': t('boards.ask_note') });
        askBtn.hidden = true;
        slot.replaceChildren(h('div', { class: 'askrow' }, note, h('button', { class: 'btn small', i18n: 'boards.ask_send', onclick: async e => {
          e.target.disabled = true;
          const { error } = await sb.rpc('board_request_join', { p_board: b.id, p_note: note.value.trim() || null });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          track('board_ask'); ctx.flash(t('boards.asked_flash'), 'ok'); nav.run(boardsView, 'again'); } })));
        note.focus(); } });
      return h('li', { class: 'contact', 'data-tags': JSON.stringify((b.tags || []).map(x => x.name)) }, h('strong', { text: b.name }),
        detailLine(b),
        b.description ? h('div', { class: 'hint', text: b.description }) : null,
        b.requested ? h('p', { class: 'pill' }, h('span', { i18n: 'boards.asked' })) : h('div', {}, askBtn, slot));
  }));

  const digest = h('input', { type: 'checkbox', checked: d.digest !== false, onchange: async e => {
    const { error } = await sb.from('profile_private').update({ board_digest: e.target.checked }).eq('id', ctx.me().id);
    if (error) { e.target.checked = !e.target.checked; return ctx.fail(error); }
    ctx.flash(t('common.saved'), 'ok'); } });
  const settings = h('section', { class: 'card' },
    h('label', { class: 'ch' }, digest, h('span', { i18n: 'boards.digest' })), h('p', { class: 'hint', i18n: 'boards.digest_hint' }));

  page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'boards.heading' }), h('p', { class: 'hint', i18n: 'boards.intro' }),
      h('div', { class: 'btns' }, d.can_create ? h('a', { class: 'btn small withicon', href: '#/boards/new' }, icon('plus', 16), h('span', { i18n: 'boards.create' })) : null,
        h('a', { class: 'btn small ghost withicon', href: '#/boards/library' }, icon('save', 16), h('span', { i18n: 'library.heading' })))),
    invites, mine, others, settings);
}

// ---------- create or edit a board ----------
export async function boardFormView(boardId) {
  const nav = ctx.here(), { page } = nav;
  let b = null;
  if (boardId) {
    loading(page);
    const { data, error } = await rpc('board_view', { p_board: boardId });
    if (error) return ctx.fail(error);
    if (!data || !data.moderator) { nav.go('#/boards/' + boardId); return; }
    b = data;
  }
  const name = h('input', { type: 'text', required: true, maxlength: 80, value: b ? b.name : '' });
  const desc = h('textarea', { maxlength: 500, rows: 3 }); desc.value = b && b.description || '';
  const rights = h('input', { type: 'checkbox', checked: b ? !!b.rights_note : true });
  const vis = h('div', { class: 'seg', role: 'radiogroup', 'aria-label': t('boards.who_sees') });
  let visibility = b ? b.visibility || 'public' : 'public';
  const drawVis = () => vis.replaceChildren(...['public', 'private'].map(v => h('button', { type: 'button', role: 'radio', 'aria-checked': String(v === visibility),
    class: 'segbtn' + (v === visibility ? ' on' : ''), i18n: 'boards.vis_' + v, onclick: () => { visibility = v; drawVis(); visHint.textContent = t('boards.vis_' + v + '_hint'); vis.dispatchEvent(new Event('change', { bubbles: true })); } })));
  const visHint = h('span', { class: 'hint', text: t('boards.vis_' + visibility + '_hint') });
  drawVis();
  const tags = tagPicker(b ? (b.tags || []).map(x => x.name) : []);
  // Belongs to a business: only businesses you're an admin of (Tim, 6 Dec)
  const { data: mine } = await sb.rpc('my_admin_businesses');
  const curBiz = b && b.business ? b.business : null;
  const bizOpts = (mine || []).slice();
  if (curBiz && !bizOpts.some(x => x.id === curBiz.id)) bizOpts.unshift(curBiz);
  const owner = bizOpts.length ? h('select', { name: 'business' }, h('option', { value: '', text: t('boards.belongs_none') }),
    bizOpts.map(x => h('option', { value: x.id, selected: curBiz && curBiz.id === x.id, text: x.name }))) : null;
  // someone else's business stays put: only its admins can change it
  if (owner && curBiz && !curBiz.admin && !(mine || []).some(x => x.id === curBiz.id)) owner.disabled = true;
  const setOwner = async id => {
    const want = owner && !owner.disabled ? owner.value || null : undefined;
    if (want === undefined || want === ((curBiz && curBiz.id) || null)) return true;
    const { error } = await sb.rpc('board_set_business', { p_board: id, p_business: want });
    if (error) { ctx.fail(error); return false; }
    return true;
  };
  const form = h('form', { class: 'card pinned', 'data-guard': boardId ? '#/boards/' + boardId + '/mod' : '#/boards' },
    h('h1', { i18n: boardId ? 'boards.edit' : 'boards.create' }),
    boardId ? null : h('p', { class: 'hint', i18n: 'boards.create_hint' }),
    field('boards.name', name), field('boards.description', desc),
    h('div', { class: 'f' }, h('span', { i18n: 'boards.who_sees' }), vis, visHint),
    h('div', { class: 'f' }, h('span', { i18n: 'boards.tags' }), tags, hintFor(tags.querySelector('input'), 'boards.tags_hint')),
    owner ? (l => h('label', { class: 'f' }, l, owner, hintFor(owner, 'boards.belongs_hint', l)))(h('span', { i18n: 'boards.belongs_to' })) : null,
    h('label', { class: 'ch' }, rights, h('span', { i18n: 'boards.rights_note_switch' })),
    h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'submit', i18n: boardId ? 'common.save' : 'boards.create' })));
  form.onsubmit = async e => {
    e.preventDefault();
    const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
    if (boardId) {
      const { error } = await sb.rpc('board_update', { p_board: boardId, p_name: name.value.trim(), p_description: desc.value.trim(), p_rights_note: rights.checked,
        p_visibility: visibility, p_tags: tags.value() });
      btn.disabled = false; if (error) return ctx.fail(error);
      if (!await setOwner(boardId)) return;
      ctx.flash(t('common.saved'), 'ok'); location.hash = '#/boards/' + boardId + '/mod';
    } else {
      const { data, error } = await sb.rpc('board_create', { p_name: name.value.trim(), p_description: desc.value.trim() || null, p_rights_note: rights.checked,
        p_visibility: visibility, p_tags: tags.value() });
      btn.disabled = false; if (error) return ctx.fail(error);
      await setOwner(data);
      track('board_create'); form.dispatchEvent(new Event('saved')); location.hash = '#/boards/' + data + '/mod';
    }
  };
  page(back(boardId ? '#/boards/' + boardId + '/mod' : '#/boards'), form);
}

// Subject tags: type one and similar tags that already exist are offered first, so duplicates get reused
function tagPicker(initial) {
  const chosen = [...initial];
  const chips = h('div', { class: 'chips' });
  const input = h('input', { type: 'text', maxlength: 40, placeholder: t('boards.tag_ph'), 'aria-label': t('boards.tags') });
  const pop = h('div', { class: 'tagsuggest', hidden: true });
  const draw = () => chips.replaceChildren(...chosen.map(x => h('span', { class: 'chip tag' }, x,
    h('button', { type: 'button', class: 'x', 'aria-label': t('boards.tag_remove', { name: x }), text: '×', onclick: () => { chosen.splice(chosen.indexOf(x), 1); draw(); chips.dispatchEvent(new Event('change', { bubbles: true })); } }))));
  const add = x => {
    x = x.replace(/\s+/g, ' ').trim();
    if (x.length < 2 || chosen.length >= 5 || chosen.some(y => y.toLowerCase() === x.toLowerCase())) return;
    chosen.push(x); input.value = ''; pop.hidden = true; draw(); chips.dispatchEvent(new Event('change', { bubbles: true }));
  };
  let timer = null, seq = 0;
  input.addEventListener('input', () => { clearTimeout(timer); const q = input.value.trim(); if (!q) { pop.hidden = true; return; }
    timer = setTimeout(async () => {
      const my = ++seq; const { data } = await sb.rpc('board_tag_suggest', { q }); if (my !== seq) return;
      const list = (data || []).filter(x => !chosen.some(y => y.toLowerCase() === x.name.toLowerCase()));
      const same = list.some(x => x.same);
      pop.replaceChildren(
        list.length ? h('p', { class: 'hint', i18n: 'boards.tag_existing' }) : null,
        ...list.map(x => h('button', { type: 'button', class: 'chip', text: x.name + (x.uses ? ' (' + x.uses + ')' : ''), onclick: () => add(x.name) })),
        same ? null : h('button', { type: 'button', class: 'chip add', text: t('boards.tag_new', { name: q }), onclick: () => add(q) }));
      pop.hidden = false;
    }, 250); });
  input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); const first = pop.hidden ? null : pop.querySelector('button'); first ? first.click() : add(input.value); } });
  draw();
  const wrap = h('div', { class: 'tagpicker' }, chips, input, pop);
  wrap.value = () => chosen.slice();
  return wrap;
}

// ---------- one board ----------
export async function boardView(boardId, kind) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const { data: b, error } = await rpc('board_view', { p_board: boardId });
  if (error) return ctx.fail(error);
  if (!b) return page(back('#/boards'), h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'boards.not_found' })));
  if (!b.member) {
    const note = h('input', { type: 'text', maxlength: 500, placeholder: t('boards.ask_note_ph'), 'aria-label': t('boards.ask_note') });
    return page(back('#/boards'), h('section', { class: 'card pinned' }, h('h1', { text: b.name }),
      b.description ? h('p', { text: b.description }) : null,
      h('p', { class: 'hint', i18n: 'boards.private' }),
      b.requested ? h('p', { class: 'chip', i18n: 'boards.asked' }) : h('div', { class: 'askrow' }, note, h('button', { class: 'btn small', i18n: 'boards.ask', onclick: async e => {
        e.target.disabled = true;
        const { error } = await sb.rpc('board_request_join', { p_board: boardId, p_note: note.value.trim() || null });
        if (error) { e.target.disabled = false; return ctx.fail(error); }
        track('board_ask'); ctx.flash(t('boards.asked_flash'), 'ok'); nav.run(() => boardView(boardId), 'again'); } }))));
  }
  kind = KINDS.includes(kind) ? kind : null;
  const tabs = h('div', { class: 'chiprow', role: 'tablist' }, [null, ...KINDS].map(k => h('a', { href: '#/boards/' + boardId + (k ? '/' + k : ''), class: 'fchip' + (kind === k ? ' on' : ''), 'aria-current': kind === k ? 'page' : null, i18n: k ? 'boards.kinds_' + k : 'boards.all' })));
  const list = h('ul', { class: 'plain postlist' });
  let cursor = null;
  const more = h('button', { type: 'button', class: 'btn small ghost more', i18n: 'common.show_more', hidden: true, onclick: () => load() });
  const row = p => h('li', { class: 'contact post' + (p.hidden ? ' hiddenpost' : '') + (p.pinned ? ' pinned' : '') },
    h('div', { class: 'pills' }, p.pinned ? h('span', { class: 'pill black', i18n: 'boards.pinned' }) : null, kindChip(p.kind),
      p.answered ? h('span', { class: 'pill on', i18n: 'boards.answered' }) : null, p.hidden ? h('span', { class: 'pill', i18n: 'boards.hidden' }) : null),
    h('a', { class: 'posttitle', href: '#/post/' + p.id }, h('strong', { text: p.title })),
    p.kind === 'rights' && p.fields && p.fields.song ? h('div', { class: 'hint', text: [p.fields.song, p.fields.artist].filter(Boolean).join(' · ') }) : null,
    h('div', { class: 'byline small' }, avatar(p.author || {}, 'sm'), h('span', { class: 'hint', text: [nameOf(p.author), formatDate(p.created_at).split(',').slice(0, 2).join(','), t('boards.n_replies', { count: p.replies })].join(' · ') })));
  const load = async () => {
    more.disabled = true;
    const { data, error } = await rpc('board_posts_page', { p_board: boardId, p_kind: kind, after_at: cursor && cursor.at, after_id: cursor && cursor.id, lim: 30 });
    more.disabled = false;
    if (error) return ctx.fail(error);
    if (!cursor) list.append(...(data.pinned || []).map(row));
    if (!cursor && !data.items.length && !(data.pinned || []).length) list.append(h('li', { class: 'typed', i18n: kind ? 'boards.no_posts_kind' : 'boards.no_posts' }));
    list.append(...data.items.map(row));
    const last = data.items[data.items.length - 1];
    cursor = last ? { at: last.created_at, id: last.id } : cursor;
    more.hidden = !data.more;
  };
  const modCount = (b.requests || 0) + (b.reports || 0);
  const leave = async () => {
    if (!confirm(t('boards.leave_confirm', { name: b.name }))) return;
    const { error } = await sb.rpc('board_leave', { p_board: boardId });
    if (error) return ctx.fail(error);
    track('board_leave'); location.hash = '#/boards'; };
  page(back('#/boards', 'boards.heading'),
    h('section', { class: 'card pinned' }, h('h1', { text: b.name }),
      detailLine(b, '#/boards/' + boardId + '/members'),
      b.description ? h('p', { text: b.description }) : null,
      b.rights_note ? rightsNote() : null,
      h('div', { class: 'btns actions' }, h('a', { class: 'btn small withicon', href: '#/boards/' + boardId + '/new' }, icon('plus', 16), h('span', { i18n: 'boards.new_post' })),
        // A button only when something is waiting, saying what; the tools themselves live in the ⋯ menu
        b.moderator && modCount ? h('a', { class: 'btn small ghost withicon', href: '#/boards/' + boardId + '/mod' }, icon('admin', 16),
          h('span', { text: t('boards.n_to_review', { count: modCount }) })) : null,
        moreMenu([{ label: t('boards.members_and_mods'), icon: 'contacts', href: '#/boards/' + boardId + '/members' },
          { label: t('library.heading'), icon: 'save', href: '#/boards/library' },
          b.moderator ? { label: t('boards.mod_tools'), icon: 'admin', href: '#/boards/' + boardId + '/mod' } : null,
          b.moderator ? { label: t('boards.edit'), icon: 'pen', href: '#/boards/' + boardId + '/edit' } : null,
          { label: t('boards.leave'), danger: true, onclick: leave }]))),
    h('section', { class: 'card' }, tabs, list, more));
  load();
}

// ---------- members of a board ----------
export async function boardMembersView(boardId) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const [{ data: b }, { data: people, error }] = await Promise.all([rpc('board_view', { p_board: boardId }), rpc('board_members_list', { p_board: boardId })]);
  if (error) return ctx.fail(error);
  if (!b || !b.member) { nav.go('#/boards/' + boardId); return; }
  const meId = ctx.me().id;
  const leave = h('button', { class: 'btn small ghost', i18n: 'boards.leave', onclick: async () => {
    if (!confirm(t('boards.leave_confirm', { name: b.name }))) return;
    const { error } = await sb.rpc('board_leave', { p_board: boardId });
    if (error) return ctx.fail(error);
    track('board_leave'); location.hash = '#/boards'; } });
  page(back('#/boards/' + boardId, null, b.name),
    h('section', { class: 'card pinned' }, h('h1', { text: t('boards.members_of', { name: b.name }) }),
      h('ul', { class: 'plain' }, (people || []).map(p => h('li', { class: 'contact withpic grow' }, avatar(p),
        h('div', {}, h('a', { href: '#/m/' + encodeURIComponent(p.handle || p.profile_id) }, h('strong', { text: p.name })),
          p.moderator ? h('span', { class: 'chip', i18n: 'boards.moderator' }) : null,
          h('div', { class: 'hint', text: [roleOf(p), p.company].filter(Boolean).join(' · ') })),
        b.moderator && p.profile_id !== meId ? h('button', { class: 'btn small ghost', i18n: p.moderator ? 'boards.unmake_mod' : 'boards.make_mod', onclick: async e => {
          e.target.disabled = true;
          const { error } = await sb.rpc('board_set_moderator', { p_board: boardId, p_profile: p.profile_id, p_on: !p.moderator });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          track('board_mod', p.moderator ? 'off' : 'on'); nav.run(() => boardMembersView(boardId), 'again'); } }) : null))),
      h('div', { class: 'btns' }, leave)));
}

// ---------- the moderator's page ----------
export async function boardModView(boardId) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const { data: b, error } = await rpc('board_view', { p_board: boardId });
  if (error) return ctx.fail(error);
  if (!b || !b.moderator) { nav.go('#/boards/' + boardId); return; }
  const [{ data: reports }, { data: lists }] = await Promise.all([
    rpc('board_reports_list', { p_board: boardId }), rpc('my_lists', { p_business: null })]);

  // Asking to join, as a table (7c PR 4): waiting first; approved and turned-down rows stay with who decided and
  // when. Letting people in runs in bulk; turning down can't be undone, so it's one at a time with a red outline.
  const shortDay = d => new Intl.DateTimeFormat(document.documentElement.lang || undefined, { day: 'numeric', month: 'short' }).format(new Date(d));
  const decided = r => r.decided_at ? h('div', { class: 'hint small', text: [r.decided_by && r.decided_by.name ? t('table.by', { name: r.decided_by.name }) : null, shortDay(r.decided_at)].filter(Boolean).join(' · ') }) : null;
  const pill = r => statusPill(r.status, t('boards.req_st_' + r.status), r.status === 'waiting');
  const decide = async (rs, ok) => {
    for (const r of rs) { const { error } = await sb.rpc('board_decide', { p_request: r.id, p_approve: ok }); if (error) { ctx.fail(error); return false; } }
    track('board_decide', ok ? (rs.length === 1 ? 'yes' : String(rs.length)) : 'no');
    if (ok && rs.length > 1) ctx.flash(t('boards.let_in_n', { count: rs.length }), 'ok');
    return true;
  };
  const act = (r, c) => r.status !== 'waiting' ? null : [
    h('button', { type: 'button', class: 'btn small', i18n: 'boards.approve', onclick: async e => { e.stopPropagation(); e.target.disabled = true; if (await decide([r], true)) c.reload(); else e.target.disabled = false; } }),
    h('button', { type: 'button', class: 'btn small danger', i18n: 'boards.decline', onclick: async e => {
      e.stopPropagation(); if (!confirm(t('boards.decline_confirm', { name: r.name }))) return;
      e.target.disabled = true; if (await decide([r], false)) c.reload(); else e.target.disabled = false; } })];
  const meId = ctx.me && ctx.me() && ctx.me().id;
  const requests = h('section', { class: 'card wide boardreqs' }, h('h2', { i18n: 'boards.requests' }), dataTable({
    id: 'board_requests:' + boardId, user: meId,
    statuses: ['waiting', 'approved', 'turned_down', 'all'].map(k => ({ key: k, label: t(k === 'all' ? 'admin.all' : 'boards.req_st_' + k) })),
    searchLabel: t('boards.req_search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'name', label: t('ct.col_name'), sort: 'name', always: true, cell: r => h('span', { class: 'withpic' }, avatar(r), h('strong', { text: r.name })) },
      { key: 'role', label: t('ct.col_role'), cell: r => r.roles || '—' },
      { key: 'business', label: t('ct.col_business'), cell: r => r.company || '—' },
      { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' },
      { key: 'note', label: t('boards.req_col_note'), cell: r => r.note ? h('span', { class: 'clip', text: r.note }) : '—' },
      { key: 'asked', label: t('boards.req_col_asked'), sort: 'created_at', dir: 'desc', cell: r => shortDay(r.created_at) },
      { key: 'status', label: t('table.status'), sort: 'status', cell: r => h('div', {}, pill(r), decided(r)) }],
    fetch: async q => {
      const { data, error } = await rpc('board_requests_page', { p_board: boardId, p_status: q.status, p_q: q.q || null, p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return data; },
    rowName: r => r.name,
    bulk: [{ key: 'approve', primary: true, label: n => t('boards.approve_n', { count: n }), applies: r => r.status === 'waiting', run: rs => decide(rs, true) }],
    actions: act,
    phone: r => h('div', {}, h('div', { class: 'hint', text: [r.roles, r.company, r.city].filter(Boolean).join(' · ') }),
      r.note ? h('p', { class: 'typed', text: '“' + r.note + '”' }) : null,
      r.status !== 'waiting' ? h('div', {}, pill(r), decided(r)) : null),
    panel: (r, c) => h('div', {}, pill(r),
      h('h2', { class: 'h2' }, r.handle || r.profile_id ? h('a', { href: '#/m/' + encodeURIComponent(r.handle || r.profile_id), text: r.name }) : r.name),
      h('div', { class: 'hint', text: [r.roles, r.company, r.city].filter(Boolean).join(' · ') }),
      r.note ? h('p', { class: 'typed', text: '“' + r.note + '”' }) : null,
      tkv(t('boards.req_col_asked'), formatDate(r.created_at)),
      r.decided_at ? tkv(t('boards.req_decided'), [r.decided_by && r.decided_by.name, formatDate(r.decided_at)].filter(Boolean).join(' · ')) : null,
      r.status === 'waiting' ? h('div', { class: 'btns' }, act(r, c)) : null,
      r.status === 'waiting' ? h('p', { class: 'hint', i18n: 'boards.decide_hint' }) : null),
    empty: q => t(q.q ? 'table.none_match' : q.status === 'waiting' ? 'boards.no_requests' : 'table.empty') }));

  const reportList = h('section', { class: 'card' }, h('h2', { i18n: 'boards.reports' }),
    (reports || []).length ? h('ul', { class: 'plain' }, reports.map(r => h('li', { class: 'contact' },
      h('a', { href: '#/post/' + r.post_id }, h('strong', { text: r.title })),
      h('p', { class: 'typed', text: plainNote(r.text || '') }),
      h('div', { class: 'hint', text: t('boards.reported_by', { name: r.reporter || t('boards.someone') }) + (r.reason ? ': ' + r.reason : '') }),
      h('div', { class: 'btns' },
        h('button', { class: 'btn small', i18n: 'boards.hide', onclick: async e => {
          e.target.disabled = true;
          const { error } = await sb.rpc('board_hide', { p_post: r.post_id, p_reply: r.reply_id, p_hide: true, p_reason: r.reason });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          track('board_hide'); nav.run(() => boardModView(boardId), 'again'); } }),
        h('button', { class: 'btn small ghost', i18n: 'boards.keep', onclick: async e => {
          e.target.disabled = true;
          const { error } = await sb.rpc('board_hide', { p_post: r.post_id, p_reply: r.reply_id, p_hide: false });
          if (error) { e.target.disabled = false; return ctx.fail(error); }
          nav.run(() => boardModView(boardId), 'again'); } })))))
    : h('p', { class: 'hint', i18n: 'boards.no_reports' }));

  const pick = h('select', { 'aria-label': t('boards.invite_list') }, (lists || []).map(g => h('option', { value: g.id, text: t('boards.list_option', { name: g.name, count: g.count }) })));
  const asMod = h('input', { type: 'checkbox' });
  const invite = h('section', { class: 'card' }, h('h2', { i18n: 'boards.invite_heading' }),
    h('p', { class: 'hint', i18n: 'boards.invite_hint' }),
    (lists || []).length ? h('div', {}, field('boards.invite_list', pick),
      h('label', { class: 'ch' }, asMod, h('span', { i18n: 'boards.invite_as_mod' })),
      h('div', { class: 'btns' }, h('button', { class: 'btn small pink', i18n: 'boards.invite_send', onclick: async e => {
        e.target.disabled = true;
        const { data: res, error } = await inviteToBoard({ p_board: boardId, p_ids: null, p_list: pick.value, p_as_moderator: asMod.checked });
        e.target.disabled = false;
        if (error) return ctx.fail(error);
        track('board_invite', 'list'); ctx.flash(inviteSaid(res, { kind: 'board', business: boardBusiness(b) }), 'ok'); } })))
      : h('p', { class: 'hint', i18n: 'boards.invite_no_lists' }),
    h('p', { class: 'hint' }, h('a', { href: '#/contacts/lists', i18n: 'boards.invite_people_link' })));

  page(back('#/boards/' + boardId, null, b.name),
    h('section', { class: 'card pinned' }, h('h1', { text: t('boards.moderating', { name: b.name }) }),
      h('div', { class: 'btns' }, h('a', { class: 'btn small ghost', href: '#/boards/' + boardId + '/edit', i18n: 'boards.edit' }),
        h('a', { class: 'btn small ghost', href: '#/boards/' + boardId + '/members', i18n: 'boards.members_and_mods' }))),
    requests, reportList, invite);
}

// ---------- new post ----------
export async function boardNewPostView(boardId) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const { data: b, error } = await rpc('board_view', { p_board: boardId });
  if (error) return ctx.fail(error);
  if (!b || !b.member) { nav.go('#/boards/' + boardId); return; }
  let kind = 'rights';
  const kinds = h('div', { class: 'seg', role: 'radiogroup', 'aria-label': t('boards.kind') });
  const boxes = {};
  for (const k of ['song', 'artist', 'recording', 'deadline', 'budget']) boxes[k] = h('input', { type: 'text', maxlength: 200, name: k });
  boxes.recording.placeholder = t('boards.f_recording_ph');
  const fieldsWrap = h('div', { class: 'postfields-edit' });
  const title = h('input', { type: 'text', required: true, maxlength: 200 });
  const body = noteEditor('', { triggers: '@', lookup: boardLookup(boardId), placeholder: t('boards.body_ph'), hint: 'boards.editor_help' });
  const drawKind = () => {
    kinds.replaceChildren(...KINDS.map(k => h('button', { type: 'button', role: 'radio', 'aria-checked': String(k === kind), class: 'segbtn' + (k === kind ? ' on' : ''), i18n: k === 'rights' ? 'boards.kind_pick_rights' : 'boards.kind_' + k,
      onclick: () => { kind = k; drawKind(); } })));
    fieldsWrap.replaceChildren(...(FIELDS[kind] || []).map(k => field('boards.f_' + k, boxes[k])));
    title.placeholder = t('boards.title_ph_' + kind);
  };
  drawKind();
  const form = h('form', { class: 'card pinned', 'data-guard': '#/boards/' + boardId },
    h('h1', { i18n: 'boards.new_post' }), h('p', { class: 'hint', text: b.name }),
    field('boards.kind', kinds), field('boards.title', title), fieldsWrap,
    h('div', { class: 'f' }, h('span', { i18n: 'boards.body' }), body, hintFor(body.querySelector('[contenteditable]'), 'boards.mention_hint')),
    b.rights_note ? rightsNote() : null,
    h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'submit', i18n: 'boards.post' })));
  form.onsubmit = async e => {
    e.preventDefault();
    const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
    if (await mentionWarned(form, boardId, body.value())) { btn.disabled = false; return; }
    const fields = {}; (FIELDS[kind] || []).forEach(k => { if (boxes[k].value.trim()) fields[k] = boxes[k].value.trim(); });
    const { data, error } = await sb.rpc('board_post_create', { p_board: boardId, p_kind: kind, p_title: title.value.trim(), p_body: body.value(), p_fields: fields });
    btn.disabled = false;
    if (error) return ctx.fail(error);
    track('board_post', kind); form.dispatchEvent(new Event('saved')); location.hash = '#/post/' + data;
  };
  page(back('#/boards/' + boardId, null, b.name), form);
}

// Before posting: a business you @mention with none of its admins on this board gets a warning once
// (Tim, 6 Dec). The first press shows it above the button; pressing again posts.
async function mentionWarned(form, boardId, text) {
  const ids = [...new Set([...String(text || '').matchAll(/@\[[^\]\n]{1,120}\]\(b:([0-9a-f-]{36})\)/g)].map(m => m[1]))];
  const key = ids.sort().join(',');
  if (!ids.length || form.dataset.warned === key) return false;
  const { data } = await sb.rpc('board_mention_check', { p_board: boardId, p_businesses: ids });
  const missing = data || [];
  if (!missing.length) return false;
  form.dataset.warned = key;
  let note = form.querySelector('.mentionwarn');
  if (!note) { note = h('p', { class: 'mentionwarn', role: 'alert' }); [...form.querySelectorAll('.btns')].filter(b => !b.closest('.savebar')).pop().before(note); }
  note.replaceChildren(icon('info', 16), h('span', { text: t(missing.length === 1 ? 'boards.mention_not_here_one' : 'boards.mention_not_here', { names: missing.map(x => x.name).join(', ') }) }));
  form.querySelector('button[type=submit]').textContent = t('boards.post_anyway');
  return true;
}

// The @ picker on a board: its own members, and any business (Tim, 5 Dec)
function boardLookup(boardId) {
  return async (trigger, q) => {
    const { data } = await sb.rpc('board_mention_search', { p_board: boardId, q });
    const d = data || {};
    return [...(d.people || []).map(p => ({ code: 'm', id: p.id, name: p.name, sub: p.sub || '' })),
            ...(d.businesses || []).map(x => ({ code: 'b', id: x.id, name: x.name, sub: t('notes.business') }))];
  };
}

// ---------- a thread ----------
// Replies go two levels deep: a reply, and replies to it. The answer comes first.
// A small action (useful, a bell, a favourite, the answer, pin, hide) changes only what it touches, in place, from what
// the database confirmed: every reply box keeps its text, caret and focus, and the window stays put (review-fixes 23).
// Sending a reply reads the thread again and fits it into what's on screen the same way: the box sent from empties,
// every other box keeps its text.
export async function boardPostView(postId, focusReply) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const { data: p, error } = await rpc('board_post', { p_post: postId });
  if (error) return ctx.fail(error);
  if (!p) return page(back('#/boards', 'boards.heading'), h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'boards.post_not_found' })));
  if (p.hidden && !p.id) return page(back('#/boards', 'boards.heading'), h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'boards.post_hidden' })));
  const meId = ctx.me().id;
  const canAnswer = p.mine || p.moderator;
  let belledPeople = new Set(p.bell_people || []);
  // the server's order: the answer first, then oldest first (board_post); ties keep the order they came in
  const seq = new Map(p.replies.map((r, i) => [r.id, i]));
  const ordered = () => p.replies.slice().sort((a, b) => (b.id === p.answer_reply) - (a.id === p.answer_reply)
    || String(a.created_at).localeCompare(String(b.created_at)) || (seq.get(a.id) ?? 1e9) - (seq.get(b.id) ?? 1e9));
  const isTop = r => !r.parent_id || !p.replies.some(x => x.id === r.parent_id);
  const report = (replyId) => async e => {
    const why = prompt(t('boards.report_why'));
    if (why === null) return;
    e.target.disabled = true;
    const { error } = await sb.rpc('board_report', { p_post: p.id, p_reply: replyId, p_reason: why.trim() || null });
    if (error) { e.target.disabled = false; return ctx.fail(error); }
    track('board_report'); ctx.flash(t('boards.reported'), 'ok');
  };
  const hide = (r, on) => async e => {
    const why = on ? prompt(t('boards.hide_why')) : '';
    if (why === null) return;
    e.target.disabled = true;
    const { error } = await sb.rpc('board_hide', { p_post: p.id, p_reply: r ? r.id : null, p_hide: on, p_reason: why || null });
    if (error) { e.target.disabled = false; return ctx.fail(error); }
    track('board_hide', on ? 'on' : 'off');
    if (r) { r.hidden = on; fillReply(r); drawCount(); }
    else { p.hidden = on; drawHead(); fillAll(); mainBox.hidden = !!p.hidden; }
  };
  // A bell on a person: hear only when they write in this thread (in the "…" menu)
  const personItem = a => !a || !a.id || a.id === meId || isFormer(a) ? null : { icon: 'contacts',
    label: t(belledPeople.has(a.id) ? 'boards.person_bell_off' : 'boards.person_bell_on', { name: (a.name || '').split(' ')[0] || t('boards.someone') }),
    onclick: async () => { const on = !belledPeople.has(a.id);
      if (await call('board_bell_person', { p_post: p.id, p_person: a.id, p_on: on })) { track('board_bell', 'person'); on ? belledPeople.add(a.id) : belledPeople.delete(a.id); drawHead(); fillAll(); } } };
  const replyBox = (parent, onDone) => {
    const box = noteEditor('', { triggers: '@', lookup: boardLookup(p.board_id), placeholder: t(parent ? 'boards.reply_to_reply_ph' : 'boards.reply_ph'), hint: 'boards.editor_help' });
    const form = h('form', { class: parent ? 'subreply' : 'card replyform' }, parent ? null : h('h2', { i18n: 'boards.your_reply' }), box,
      h('div', { class: 'btns' }, h('button', { class: 'btn' + (parent ? ' small' : ''), type: 'submit', i18n: 'boards.send_reply' }),
        parent ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.cancel', onclick: onDone }) : null));
    form.onsubmit = async e => {
      e.preventDefault();
      const text = box.value(); if (!text.trim()) return box.focus();
      const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
      if (await mentionWarned(form, p.board_id, text)) { btn.disabled = false; return; }
      const { error } = await sb.rpc('board_reply_create', { p_post: p.id, p_body: text, p_parent: parent || null });
      btn.disabled = false;
      if (error) return ctx.fail(error);
      track('board_reply', parent ? 'nested' : 'top');
      // the box sent from empties (a reply to a reply closes, as Cancel does); every other box is left as it is
      if (parent) onDone(); else { const fresh = replyBox(null); fresh.hidden = form.hidden; form.replaceWith(fresh); mainBox = fresh; }
      const { data: q, error: e2 } = await rpc('board_post', { p_post: postId });
      if (e2) return ctx.fail(e2);
      if (q && q.id && nav.live()) sync(q);
    };
    return form;
  };

  // Each reply's row: what sits above its reply box (the answer mark, byline, text, tools) is drawn again when it
  // changes; the box (slot) and the replies under it stay where they are.
  const rows = new Map();   // id -> { r, li, slot, kids }
  const replyParts = (r, nested) => {
    const isAnswer = r.id === p.answer_reply;
    const useful = !r.mine && !r.hidden ? h('button', { type: 'button', class: 'btn small ghost withicon', 'data-tool': 'useful', 'aria-pressed': String(!!r.i_found_useful), onclick: async e => {
        const b = e.currentTarget, on = !r.i_found_useful; b.disabled = true;
        if (await call('board_mark_useful', { p_reply: r.id, p_on: on })) {
          track('board_useful'); r.i_found_useful = on; r.useful = Math.max(0, (r.useful || 0) + (on ? 1 : -1)); fillReply(r);
        } else b.disabled = false; } },
        r.i_found_useful ? icon('check', 16) : null, h('span', { text: t('boards.useful_n', { count: r.useful || 0 }) }))
      : r.useful ? h('span', { class: 'hint', text: t('boards.n_useful', { count: r.useful }) }) : null;
    const slot = rows.get(r.id).slot;
    const replyBtn = !nested && !r.hidden && !p.hidden ? h('button', { type: 'button', class: 'btn small ghost withicon', 'data-tool': 'reply', onclick: () => {
      if (!slot.firstChild) slot.replaceChildren(replyBox(r.id, () => slot.replaceChildren()));
      const ed = slot.querySelector('.editor'); if (ed) ed.focus(); } }, icon('reply', 16), h('span', { i18n: 'boards.reply_to_this' })) : null;
    const menu = moreMenu([
      r.hidden ? null : { icon: 'save', label: t(r.fav ? 'boards.fav_off' : 'boards.fav_on'), onclick: async () => {
        if (await call('board_fav', { p_post: p.id, p_reply: r.id, p_on: !r.fav })) { track('board_fav'); r.fav = !r.fav; fillReply(r); } } },
      r.hidden ? null : { icon: r.bell ? 'belloff' : 'bell', label: t(r.bell ? 'boards.bell_off' : 'boards.bell_reply'), onclick: async () => {
        if (await call('board_bell', { p_post: p.id, p_reply: r.id, p_scope: r.bell ? null : 'all' })) { track('board_bell', 'reply'); r.bell = !r.bell; fillReply(r); } } },
      personItem(r.author),
      canAnswer && !r.hidden ? { icon: 'check', label: t(isAnswer ? 'boards.unmark_answer' : 'boards.mark_answer'), onclick: async () => {
        if (await call('board_mark_answer', { p_post: p.id, p_reply: isAnswer ? null : r.id })) { track('board_answer'); p.answer_reply = isAnswer ? null : r.id; drawHead(); fillAll(); order(); } } } : null,
      !r.mine && !p.moderator ? { icon: 'info', label: t('boards.report'), onclick: report(r.id) } : null,
      p.moderator ? { label: t(r.hidden ? 'boards.unhide' : 'boards.hide'), danger: !r.hidden, onclick: hide(r, !r.hidden) } : null]);
    return { cls: 'reply' + (isAnswer ? ' answer' : '') + (r.hidden ? ' hiddenpost' : '') + (nested ? ' nested' : ''), parts: [
      isAnswer ? h('p', { class: 'answerlabel' }, icon('check', 14), h('span', { i18n: 'boards.the_answer' })) : null,
      byline(r.author, r.created_at),
      r.body != null ? h('div', { class: 'note' }, renderNote(r.body)) : h('p', { class: 'hint', i18n: 'boards.reply_hidden' }),
      r.hidden && r.body != null ? h('p', { class: 'hint', i18n: 'boards.hidden_mod_sees' }) : null,
      h('div', { class: 'btns replytools' }, useful, replyBtn, h('span', { class: 'grow' }), menu)].filter(Boolean) };
  };
  const fillReply = r => {
    const row = rows.get(r.id); if (!row) return;
    row.r = r;
    const { cls, parts } = replyParts(r, row.nested);
    // focus on a control that is drawn again goes to the same control in the new tools (or the "…" button)
    const was = document.activeElement && row.li.contains(document.activeElement) && !row.slot.contains(document.activeElement) && !(row.kids && row.kids.contains(document.activeElement))
      ? (document.activeElement.closest('[data-tool]') || {}).dataset || {} : null;
    row.li.className = cls;
    while (row.li.firstChild && row.li.firstChild !== row.slot) row.li.firstChild.remove();
    row.li.prepend(...parts);
    if (was) { const to = row.li.querySelector(':scope > .replytools [data-tool="' + was.tool + '"]') || row.li.querySelector(':scope > .replytools .moremenu > summary'); if (to) to.focus({ preventScroll: true }); }
  };
  const fillAll = () => rows.forEach(row => fillReply(row.r));
  const makeReply = (r, nested) => {
    const row = { r, nested, slot: h('div'), kids: nested ? null : h('ul', { class: 'plain replies sub', hidden: true }) };
    row.li = h('li', { id: 'r-' + r.id }, row.slot, row.kids);
    rows.set(r.id, row);
    fillReply(r);
    return row;
  };
  const list = h('ul', { class: 'plain replies' });
  const none = h('p', { class: 'hint', i18n: 'boards.no_replies' });
  const countH = h('h2', { class: 'first replycount' });
  const drawCount = () => { countH.textContent = t('boards.n_replies', { count: p.replies.filter(r => !r.hidden).length }); };
  // Puts each reply where the server's order says, moving only the ones out of place, and keeps the caret where it was
  const order = () => {
    const a = document.activeElement, sel = getSelection(), range = sel && sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null;
    const place = (ul, want) => want.forEach((row, i) => { if (ul.children[i] !== row.li) ul.insertBefore(row.li, ul.children[i] || null); });
    const all = ordered();
    place(list, all.filter(isTop).map(r => rows.get(r.id)));
    rows.forEach(row => { if (row.kids) { place(row.kids, all.filter(x => !isTop(x) && x.parent_id === row.r.id).map(x => rows.get(x.id))); row.kids.hidden = !row.kids.children.length; } });
    list.hidden = !list.children.length; none.hidden = !list.hidden;
    if (a && a.isConnected && document.activeElement !== a) { a.focus({ preventScroll: true }); if (range) { sel.removeAllRanges(); sel.addRange(range); } }
  };
  // A thread read again (after sending a reply): rows already shown are filled from it, new ones added, gone ones taken out
  const sync = q => {
    Object.assign(p, q); belledPeople = new Set(p.bell_people || []);
    const ids = new Set(p.replies.map(r => r.id));
    rows.forEach((row, id) => { if (!ids.has(id)) { row.li.remove(); rows.delete(id); } });
    p.replies.forEach((r, i) => { if (!seq.has(r.id)) seq.set(r.id, seq.size + i); });
    for (const r of p.replies) { const top = isTop(r), row = rows.get(r.id);
      if (row && row.nested === !top) fillReply(r);
      else { if (row) { row.li.remove(); rows.delete(r.id); } makeReply(r, !top); } }
    order(); drawHead(); drawCount();
  };
  const article = h('article', {});
  const drawHead = () => {
    article.className = 'card pinned thread' + (p.hidden ? ' hiddenpost' : '');
    article.replaceChildren(
      h('p', { class: 'hint' }, h('a', { href: '#/boards/' + p.board_id, text: p.board })),
      h('div', { class: 'pills' }, p.pinned ? h('span', { class: 'pill black', i18n: 'boards.pinned' }) : null, kindChip(p.kind), p.answer_reply ? h('span', { class: 'pill on', i18n: 'boards.answered' }) : null),
      h('h1', { text: p.title }),
      byline(p.author, p.created_at),
      fieldsBlock(p.kind, p.fields),
      p.body ? h('div', { class: 'note' }, renderNote(p.body)) : null,
      p.hidden ? h('p', { class: 'hint', i18n: 'boards.post_hidden_note' }) : null,
      p.rights_note ? rightsNote() : null,
      h('div', { class: 'btns posttools' },
        postBell(p.bell, scope => call('board_bell', { p_post: p.id, p_reply: null, p_scope: scope }).then(ok => { if (ok) { track('board_bell', scope || 'off'); p.bell = scope; } return ok; })),
        saveBtn(p.fav, on => call('board_fav', { p_post: p.id, p_reply: null, p_on: on }).then(ok => { if (ok) { track('board_fav'); p.fav = on; } return ok; })),
        h('span', { class: 'grow' }),
        moreMenu([personItem(p.author),
          p.moderator ? { icon: 'pin', label: t(p.pinned ? 'boards.unpin' : 'boards.pin'), onclick: async () => {
            if (await call('board_pin', { p_post: p.id, p_on: !p.pinned })) { track('board_pin', p.pinned ? 'off' : 'on'); p.pinned = !p.pinned; drawHead(); } } } : null,
          !p.mine && !p.moderator ? { icon: 'info', label: t('boards.report'), onclick: report(null) } : null,
          p.moderator ? { label: t(p.hidden ? 'boards.unhide' : 'boards.hide'), danger: !p.hidden, onclick: hide(null, !p.hidden) } : null])));
  };
  for (const r of p.replies) makeReply(r, !isTop(r));
  order(); drawHead(); drawCount();
  let mainBox = replyBox(null);
  mainBox.hidden = !!p.hidden;
  const drawn = page(back('#/boards/' + p.board_id, null, p.board), article, h('section', { class: 'card' }, countH, list, none), mainBox);
  if (drawn && focusReply) { const el = document.getElementById('r-' + focusReply); if (el) { el.classList.add('focus'); el.scrollIntoView({ block: 'center' }); } }
}

// ---------- your board library: everything you've belled or favourited ----------
export async function boardLibraryView() {
  const nav = ctx.here(), { page } = nav;
  const qf = searchField(t('library.search_ph'), () => load(true)); const q = qf.input;
  const boardSel = h('select', { 'aria-label': t('library.board') }, h('option', { value: '', i18n: 'library.all_boards' }));
  const what = h('div', { class: 'seg', role: 'radiogroup', 'aria-label': t('library.show') });
  let whatVal = null, off = 0, seq = 0;
  const drawWhat = () => what.replaceChildren(...[[null, 'library.both'], ['bell', 'library.bells'], ['fav', 'library.favs']].map(([v, k]) =>
    h('button', { type: 'button', role: 'radio', 'aria-checked': String(v === whatVal), class: 'segbtn' + (v === whatVal ? ' on' : ''), i18n: k, onclick: () => { whatVal = v; drawWhat(); load(true); } })));
  drawWhat();
  const list = h('ul', { class: 'plain library' });
  const count = h('p', { class: 'hint' });
  const more = h('button', { type: 'button', class: 'btn small ghost more', i18n: 'common.show_more', hidden: true, onclick: () => load(false) });
  let boardsFilled = false;
  const row = x => {
    const href = '#/post/' + x.post_id + (x.reply_id ? '/' + x.reply_id : '');
    return h('li', { class: 'contact libitem' },
      h('div', { class: 'pills' }, kindChip(x.kind), h('span', { class: 'pill', i18n: x.reply_id ? 'library.a_reply' : 'library.a_post' }), x.is_answer ? h('span', { class: 'pill on', i18n: 'boards.the_answer' }) : null),
      h('a', { class: 'posttitle', href }, h('strong', { text: x.title })),
      h('div', { class: 'hint', text: [x.board, x.author, formatDate(x.written_at)].filter(Boolean).join(' · ') }),
      x.text ? h('p', { class: 'typed clip', text: plainNote(x.text) }) : null,
      h('div', { class: 'btns' },
        x.reply_id ? replyBell(x.bell, on => call('board_bell', { p_post: x.post_id, p_reply: x.reply_id, p_scope: on ? 'all' : null }))
                   : postBell(x.bell ? x.scope || 'all' : null, scope => call('board_bell', { p_post: x.post_id, p_reply: null, p_scope: scope })),
        saveBtn(x.fav, on => call('board_fav', { p_post: x.post_id, p_reply: x.reply_id, p_on: on }))));
  };
  const load = async reset => {
    const my = ++seq; if (reset) off = 0;
    const { data, error } = await rpc('board_library', { q: q.value.trim() || null, p_board: boardSel.value || null, p_what: whatVal, off, lim: 50 });
    if (my !== seq) return;
    if (error) return ctx.fail(error);
    if (!boardsFilled) { boardSel.append(...(data.boards || []).sort((a, b) => a.name.localeCompare(b.name)).map(b => h('option', { value: b.id, text: b.name }))); boardsFilled = true; }
    if (reset) list.replaceChildren();
    list.append(...data.items.map(row));
    off += data.items.length;
    count.textContent = t('library.count', { count: data.total });
    if (reset && !data.items.length) list.append(h('li', { class: 'typed', i18n: q.value.trim() || boardSel.value || whatVal ? 'library.none_match' : 'library.empty' }));
    more.hidden = off >= data.total;
  };
  let timer = null;
  boardSel.addEventListener('change', () => load(true));
  page(back('#/boards', 'boards.heading'), h('section', { class: 'card pinned' }, h('h1', { i18n: 'library.heading' }),
    h('p', { class: 'hint', i18n: 'library.intro' }),
    h('div', { class: 'libfilters' }, qf, boardSel), what, count, list, more));
  load(true);
}

// ---------- in-app notes ----------
export async function notesView() {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  // p_all: 'holiday_over' notes too (batch 3). A database from before them doesn't know p_all: ask as before.
  let { data, error } = await rpc('my_notifications', { lim: 60, p_all: true });
  const all = !noSuchFn(error);
  if (!all) ({ data, error } = await rpc('my_notifications', { lim: 60 }));
  if (error) return ctx.fail(error);
  const items = data || [];
  // Ticket 12: invites to a business's team still waiting are listed at the top, from my_team_invites, so one is
  // reachable even when its note is older than the 60 notes above. Accept or Decline there; the notes are only text.
  // A failed read says so with Try again, never an empty list.
  const invites = h('div', { class: 'teaminvites' });
  const answer = inv => {
    const box = h('div', { class: 'row teamanswer' });
    const go = accept => async () => {
      box.querySelectorAll('button').forEach(b => { b.disabled = true; });
      const { data: d, error: e } = await sb.rpc('team_invite_answer', { p_invite: inv.id, p_accept: accept });
      if (e) { box.querySelectorAll('button').forEach(b => { b.disabled = false; }); return ctx.fail(e); }
      const st = (d || {}).status;
      box.replaceChildren(h('span', { class: 'hint', text: st === 'accepted' ? t('team.accepted', { business: inv.business })
        : st === 'declined' ? t('team.declined') : t('team.gone') }));
      if (st === 'accepted') track('team_invite_accepted'); else if (st === 'declined') track('team_invite_declined');
    };
    box.append(h('button', { type: 'button', class: 'btn small teamaccept', i18n: 'team.accept', onclick: go(true) }),
      h('button', { type: 'button', class: 'btn small ghost teamdecline', i18n: 'team.decline', onclick: go(false) }));
    return box;
  };
  const loadInvites = async () => {
    const r = await rpc('my_team_invites');   // tried twice
    if (r.error && noSuchFn(r.error)) return invites.replaceChildren();   // a database from before team invites
    if (r.error) {
      console.error(r.error);
      return invites.replaceChildren(h('div', { class: 'listsfailed teaminvitesfailed', role: 'alert' }, h('p', { class: 'typed', i18n: 'team.invites_failed' }),
        h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { invites.replaceChildren(); loadInvites(); } })));
    }
    const list = r.data || [];
    invites.replaceChildren(...(list.length ? [h('h2', { i18n: 'team.invites_heading' }), h('ul', { class: 'plain notelist teaminvitelist' }, list.map(inv => {
      const role = (inv.title || '').trim();
      return h('li', { class: 'contact', 'data-invite': inv.id },
        h('a', { href: inv.business_handle ? '#/b/' + inv.business_handle : '#/notes',
          text: role ? t('notes_page.team_invite_as', { business: inv.business, role }) : t('notes_page.team_invite', { business: inv.business }) }),
        h('div', { class: 'hint', text: formatDate(inv.created_at) }), answer(inv));
    }))] : []));
  };
  const link = n => n.kind === 'team_invite' ? (n.business_handle ? '#/b/' + n.business_handle : '#/notes') : n.kind === 'holiday_over' ? (n.business_handle ? '#/b/' + n.business_handle : '#/settings')
    : n.kind === 'wire_cover_due' ? '#/admin/wire/cover' : (n.kind === 'business_mention' || n.kind === 'business_claim') && n.business_handle ? '#/b/' + n.business_handle + '/inbox' : n.post_id ? '#/post/' + n.post_id + (n.reply_id ? '/' + n.reply_id : '') : n.kind === 'board_request' ? '#/boards/' + n.board_id + '/mod' : n.kind === 'board_invite' ? '#/boards' : '#/boards/' + n.board_id;
  const line = n => {
    const v = { name: goneHandle(n.actor_handle) ? t('net.former_member') : n.actor || t('boards.someone'), board: n.board || '', post: n.post || '', count: n.count || 1, others: n.others || 0, business: n.business || '' };
    if (n.kind === 'holiday_over') {   // what you missed: say only the kinds that happened
      const d = n.detail || {}, parts = [];
      if (d.events > 0) parts.push(t('bizlinks.n_events', { count: d.events }));
      if (d.promos > 0) parts.push(t('bizlinks.n_promos', { count: d.promos }));
      return parts.length === 2 ? t('bizlinks.missed_two', { business: v.business, a: parts[0], b: parts[1] })
        : parts.length ? t('bizlinks.missed_one', { business: v.business, a: parts[0] }) : t('bizlinks.missed_none', { business: v.business });
    }
    if (n.kind === 'team_invite') { const role = ((n.detail || {}).title || '').trim();
      return role ? t('notes_page.team_invite_as', { business: v.business, role }) : t('notes_page.team_invite', v); }
    if (n.kind === 'board_reply' && n.others) return t(v.others === 1 ? 'notes_page.board_reply_other' : 'notes_page.board_reply_others', v);   // picked by others, never by count (t() swaps _one on count)
    if (n.kind === 'board_reply' && n.count > 1) return t('notes_page.board_reply_many', v);
    return t('notes_page.' + n.kind, v);
  };
  page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'notes_page.heading' }), invites,
    items.length ? h('ul', { class: 'plain notelist' }, items.map(n => h('li', { class: 'contact' + (n.seen ? '' : ' unseen') },
      h('a', { href: link(n), text: line(n) }), h('div', { class: 'hint', text: formatDate(n.created_at) }))))
      : h('p', { class: 'typed', i18n: 'notes_page.none' })));
  await loadInvites();
  if (items.some(n => !n.seen)) { await sb.rpc('notifications_seen', all ? { p_all: true } : undefined); ctx.noteCount(0); }
}

// ---------- inviting people to a board you moderate (a list's page, and People) ----------
// Boards you moderate, A to Z. Tried twice; null means it couldn't be checked, which is never the same as "none".
// Whose board it is, for the line about people who stopped a business's emails: my_boards and board_view give
// "business" ({ name }) or "business_id" (20261209153442_directory_no_spam.sql); null for a personal board.
const boardBusiness = b => !b ? null : (b.business && b.business.name) || (b.business_id ? t('skip.this_business') : null);
export async function boardsIModerate() {
  let r = await sb.rpc('my_boards');
  if (r.error) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('my_boards'); }
  if (r.error || !r.data) { console.error(r.error); return null; }
  return (r.data.mine || []).filter(b => b.role === 'moderator').sort((a, b) => (a.name || '').localeCompare(b.name || ''));
}
// Boards of one business that you moderate (its Business contacts list): those of yours that business_boards() lists
// for it. null when either couldn't be checked, never "none". (business_boards lists its public boards only, so a
// private board of the business isn't offered here.)
export async function businessBoardsIModerate(bizId) {
  const ask = () => sb.rpc('business_boards', { p_business: bizId }).then(r => r, error => ({ error }));
  const [mod, biz] = await Promise.all([boardsIModerate(), ask().then(r => r.error ? new Promise(ok => setTimeout(ok, 1200)).then(ask) : r)]);
  if (biz.error || !Array.isArray(biz.data)) { console.error(biz.error); return null; }
  if (!mod) return null;
  const ids = new Set(biz.data.map(x => x.id));
  return mod.filter(x => ids.has(x.id));
}
// The one Invite to a board dialog (a list's page and People's bulk bar): pick a board you moderate, send. Each person
// gets an invite and joins only if they accept (board_invite records who invited them). Give `listId` when the
// whole list is invited, so the invite records which list it came through; otherwise `ids`, members only (people not
// on the app can't join a board). `boards` can be passed if already loaded; if they couldn't be checked, the dialog
// says so and OK checks again. Resolves with how many were invited, or 'cancel' when nothing was sent (a bulk bar
// then keeps the selection).
// `known` and `business` (Business contacts): people picked who the list already knows won't be invited, as
// { stopped, unavailable } counts, said before sending and added to the database's own counts after; never named.
// `load` (Business contacts): how to look the boards up again, when only some boards are offered.
export async function inviteToBoardDialog({ ids, listId, listName, boards, returnTo, known, business, load = boardsIModerate }) {
  let list = boards || await load(), radios = [];
  const box = h('fieldset', { class: 'pk-list' });
  const fill = () => {
    radios = (list || []).map((b, i) => h('input', { type: 'radio', name: 'pk-board', value: b.id, checked: i === 0 }));
    box.replaceChildren(h('legend', { class: 'sr', i18n: 'lists.to_board_which' }),
      ...(list || []).map((b, i) => h('label', { class: 'owneropt' }, radios[i], h('span', {}, h('strong', { text: b.name })))));
  };
  const hint = h('p', { class: 'hint', i18n: 'lists.to_board_hint' });
  const sayNone = h('p', { class: 'hint' });
  const show = () => { const some = !!(list && list.length); box.hidden = hint.hidden = !some; sayNone.hidden = some; sayNone.textContent = t(list ? 'boards.no_mod_boards' : 'boards.mod_load_failed'); };
  fill(); show();
  const before = known ? skipAheadLines(known, business) : [];
  let n = null;
  const ok = await appDialog({
    title: listId && listName ? t('lists.to_board_list', { name: listName }) : t('lists.to_board_selected'),
    body: [before.length ? h('p', { class: 'hint skipahead', text: before.join(' ') }) : null, box, hint, sayNone].filter(Boolean),
    ok: t('boards.invite_send'), cls: 'pickone pickboard', returnTo,
    submit: async () => {
      if (!list) { list = await load(); fill(); show(); const r = radios[0]; if (r) r.focus(); return null; }
      const r = radios.find(x => x.checked);
      if (!r) return 'boards.no_mod_boards';
      const { data, error } = await inviteToBoard(listId ? { p_board: r.value, p_ids: null, p_list: listId, p_as_moderator: false }
                                                         : { p_board: r.value, p_ids: ids || [], p_list: null, p_as_moderator: false });
      if (error) { console.error(error); return 'common.error'; }
      n = data.invited;
      track('board_invite', listId ? 'list' : 'people');
      ctx.flash(inviteSaid(data, { kind: 'board', business: business || boardBusiness((list || []).find(x => x.id === r.value)), extra: known }), 'ok');
      return true;
    } });
  return ok ? n : 'cancel';
}
