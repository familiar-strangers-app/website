import { sb, h, field, CHANNELS, ABOUT, TOPICS, looksLikePhone, cleanHandle, channelLink, fullName, downloadVcard, cardUrl } from './lib.js';
import { t, setLocale, pickLocale, locale, LOCALES, formatDate } from './i18n.js';
import QRCode from 'https://esm.sh/qrcode@1.5.4';

const app = document.getElementById('app');
let session = null;
let me = null;      // my profile row
let priv = null;    // my private details
let isAdmin = false;

// Every profile column members may read (the QR token is kept secret)
const PROFILE_COLS = 'id,handle,first_name,last_name,city,roles,company,linkedin,about,locale,auto_accept,interests,host_interest,share_interest,created_at,updated_at';

const route = () => (location.hash.replace(/^#\/?/, '') || 'card').split('/');

function flash(msg, kind) {
  const el = h('p', { class: 'flash ' + (kind || ''), role: 'status', text: msg });
  document.body.append(el);
  setTimeout(() => el.remove(), 3500);
}
function fail(err) { console.error(err); flash(t('common.error'), 'bad'); }

// ---------- header ----------
function langPicker() {
  const sel = h('select', { 'aria-label': t('lang.label'), class: 'lang',
    onchange: async e => {
      await setLocale(e.target.value);
      if (me) await sb.from('profiles').update({ locale: e.target.value }).eq('id', me.id);
      if (me) me.locale = e.target.value;
      render();
    } },
    LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() },
      l.ready ? l.label : `${l.label} (${t('lang.soon')})`)));
  return sel;
}

function header() {
  const r = route()[0];
  const tab = (key, to) => h('a', { href: '#/' + to, class: 'tab' + (r === to ? ' on' : ''), i18n: key });
  return h('header', { class: 'top' },
    h('a', { href: '../', class: 'dymo' }, t('app.title')),
    me ? h('nav', { class: 'tabs', 'aria-label': 'Main' },
      tab('nav.card', 'card'), tab('nav.contacts', 'contacts'), tab('nav.events', 'events'), tab('nav.profile', 'profile'),
      isAdmin ? tab('nav.admin', 'admin') : null) : null,
    h('div', { class: 'tools' }, langPicker(),
      session ? h('button', { class: 'link', onclick: async () => { await sb.auth.signOut(); }, i18n: 'nav.signout' }) : null));
}

function page(...kids) {
  app.replaceChildren(header(), h('main', { class: 'wrap' }, ...kids));
}

// ---------- signed out ----------
function signInView(notice) {
  const email = h('input', { type: 'email', required: true, autocomplete: 'email' });
  let sentTo = null;
  const form = h('form', { class: 'card pinned' });
  const askEmail = () => {
    form.replaceChildren(...[
      h('h1', { i18n: 'signin.heading' }),
      notice ? h('p', { class: 'error', text: notice }) : null,
      h('p', { class: 'typed', i18n: 'signin.intro' }),
      field('signin.email', email),
      h('button', { class: 'btn', type: 'submit', i18n: 'signin.button' }),
      h('p', { class: 'hint' }, t('signin.notmember') + ' ', h('a', { href: '../join.html', i18n: 'signin.join' }))].filter(Boolean));
    form.onsubmit = async e => {
      e.preventDefault();
      const btn = form.querySelector('button'); btn.disabled = true;
      sentTo = email.value.trim();
      const { error } = await sb.auth.signInWithOtp({ email: sentTo,
        options: { shouldCreateUser: true, emailRedirectTo: location.origin + location.pathname } });
      btn.disabled = false;
      if (error) {
        const tooMany = error.status === 429 || /rate limit/i.test(error.message || '') || error.code === 'over_email_send_rate_limit';
        if (tooMany) { notice = t('signin.too_many'); askEmail(); return; }
        return fail(error);
      }
      askCode();
    };
  };
  const askCode = () => {
    const code = h('input', { inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 10, pattern: '[0-9]*' });
    const err = h('p', { class: 'error', role: 'alert' });
    form.replaceChildren(
      h('h1', { i18n: 'signin.heading' }),
      h('p', { class: 'typed', i18n: 'signin.sent' }),
      field('signin.code_label', code),
      err,
      h('button', { class: 'btn', type: 'submit', i18n: 'signin.code_button' }),
      h('p', { class: 'hint' }, h('button', { type: 'button', class: 'link', i18n: 'signin.other_email', onclick: askEmail })));
    form.onsubmit = async e => {
      e.preventDefault(); err.textContent = '';
      const token = code.value.replace(/\s/g, '');
      if (!token) return;
      const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
      const { error } = await sb.auth.verifyOtp({ email: sentTo, token, type: 'email' });
      btn.disabled = false;
      if (error) err.textContent = t('signin.code_bad');
    };
    code.focus();
  };
  askEmail();
  page(form);
}

function waitingView() {
  page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'waiting.heading' }), h('p', { class: 'typed', i18n: 'waiting.body' })));
}

// ---------- profile, read only until you press Edit ----------
function profileReadView() {
  const p = me, pv = priv || {};
  const line = (labelKey, value) => value ? h('div', { class: 'kv' }, h('span', { class: 'hint', i18n: labelKey }), h('span', { text: value })) : null;
  const chans = Object.entries(pv.channels || {}).filter(([, v]) => v).map(([k, v]) => `${t('channel.' + k)}: ${v}`).join(' · ');
  const shows = pv.card_shows || {};
  const onCard = [shows.email ? t('profile.card_email') : null, shows.work_email ? t('profile.card_work_email') : null,
    shows.channels !== false ? t('profile.card_channels') : null].filter(Boolean);
  const answers = ABOUT.filter(k => (p.about || {})[k]).map(k =>
    h('div', { class: 'qa' }, h('p', { class: 'hint', i18n: 'about.' + k }), h('p', { class: 'pre', text: p.about[k] })));
  page(h('section', { class: 'card pinned' },
    h('div', { class: 'headrow' }, h('h1', { i18n: 'profile.heading' }),
      h('a', { class: 'btn small', href: '#/profile/edit', i18n: 'profile.edit' })),
    h('p', { class: 'name', text: fullName(p) }),
    h('p', { class: 'handle', text: '@' + p.handle }),
    line('profile.roles', p.roles), line('profile.company', p.company), line('profile.city', p.city),
    line('profile.work_email', pv.work_email), line('profile.linkedin', p.linkedin), line('profile.reach', chans),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.card_shows' }),
    h('p', {}, onCard.length ? onCard.join(' · ') : t('profile.card_minimal')),
    h('h2', { i18n: 'profile.connections' }),
    h('p', { i18n: p.auto_accept ? 'profile.auto_on' : 'profile.auto_off' }),
    (p.interests || []).length || p.host_interest || p.share_interest ? [h('hr', { class: 'rule' }), h('h2', { i18n: 'profile.into' }),
      line('profile.host_q', p.host_interest && t('admin.host_' + p.host_interest)),
      line('profile.share_q', p.share_interest && t('profile.share_' + p.share_interest)),
      (p.interests || []).length ? h('p', {}, (p.interests || []).map(k => h('span', { class: 'chip', i18n: 'topic.' + k }))) : null] : null,
    answers.length ? h('hr', { class: 'rule' }) : null,
    answers.length ? h('h2', { i18n: 'profile.background' }) : null,
    answers));
}

// ---------- profile form (also used for first-time setup) ----------
function profileView(first) {
  // Remember when the card form first opened, so we can see how long setup takes
  if (first) { try { if (!localStorage.getItem('fs_onboard_started')) localStorage.setItem('fs_onboard_started', new Date().toISOString()); } catch (e) {} }
  const p = me || {};
  const pv = priv || { channels: {}, card_shows: { email: false, work_email: false, channels: true } };
  const inp = (name, val, attrs) => h('input', Object.assign({ name, value: val || '' }, attrs || {}));
  const f = {
    first_name: inp('first_name', p.first_name, { required: true, maxlength: 80, autocomplete: 'given-name' }),
    last_name: inp('last_name', p.last_name, { maxlength: 80, autocomplete: 'family-name' }),
    handle: inp('handle', p.handle, { required: true, maxlength: 31, pattern: '@?[A-Za-z0-9_]{2,30}' }),
    city: inp('city', p.city, { maxlength: 120 }),
    roles: h('textarea', { name: 'roles', rows: 2, maxlength: 500, value: p.roles || '' }),
    company: inp('company', p.company, { maxlength: 200 }),
    linkedin: inp('linkedin', p.linkedin, { type: 'url', placeholder: 'https://', maxlength: 300 }),
    work_email: inp('work_email', pv.work_email, { type: 'email', maxlength: 200 })
  };
  const about = Object.fromEntries(ABOUT.map(k => [k, h('textarea', { rows: 3, maxlength: 1000, value: (p.about || {})[k] || '' })]));
  const chan = Object.fromEntries(CHANNELS.map(k => [k, inp('ch_' + k, (pv.channels || {})[k], { maxlength: 60, autocomplete: 'off' })]));
  const shows = {
    email: h('input', { type: 'checkbox', checked: pv.card_shows?.email }),
    work_email: h('input', { type: 'checkbox', checked: pv.card_shows?.work_email }),
    channels: h('input', { type: 'checkbox', checked: pv.card_shows?.channels !== false })
  };
  const auto = h('input', { type: 'checkbox', checked: p.auto_accept });
  const topicBoxes = Object.fromEntries(TOPICS.flatMap(g => g.keys).map(k => [k, h('input', { type: 'checkbox', checked: (p.interests || []).includes(k) })]));
  const radio = (name, value, current) => h('input', { type: 'radio', name, value, checked: current === value });
  const hostR = ['yes', 'no'].map(v => radio('host_interest', v, p.host_interest));
  const shareR = ['yes', 'paid', 'busy'].map(v => radio('share_interest', v, p.share_interest));
  const picked = list => (list.find(r => r.checked) || {}).value || null;
  // First time: fill in what they already told us on the join form
  const needsInterests = !first && !(p.interests || []).length && !p.host_interest && !p.share_interest;
  if (first || needsInterests) sb.rpc('my_signup').then(({ data: su }) => {
    if (!su) return;
    (su.interests || []).forEach(k => { if (topicBoxes[k]) topicBoxes[k].checked = true; });
    if (su.host_interest) hostR.forEach(r => { r.checked = r.value === su.host_interest; });
    if (su.share_interest) shareR.forEach(r => { r.checked = r.value === su.share_interest; });
    if (!first) return;
    const fill = (el, v) => { if (v && !el.value) { el.value = String(v).slice(0, Number(el.getAttribute('maxlength')) || 1000); el.dispatchEvent(new Event('input')); } };
    fill(f.first_name, su.first_name); fill(f.last_name, su.last_name); fill(f.city, su.city);
    fill(f.roles, su.roles); fill(f.company, su.company); fill(f.linkedin, su.linkedin); fill(f.work_email, su.work_email);
    const suggestion = ((su.first_name || '') + (su.last_name || '')).toLowerCase().normalize('NFKD').replace(/[^a-z0-9_]/g, '').slice(0, 30);
    if (suggestion.length >= 2) fill(f.handle, suggestion);
    if (prefillNote) prefillNote.hidden = false;
  });
  const prefillNote = first ? h('p', { class: 'hint', i18n: 'onboard.prefilled', hidden: true }) : null;
  const err = h('p', { class: 'error', role: 'alert' });
  const check = (labelKey, box) => h('label', { class: 'ch' }, box, h('span', { i18n: labelKey }));

  const form = h('form', { class: 'card pinned', onsubmit: async e => {
    e.preventDefault(); err.textContent = '';
    const handle = cleanHandle(f.handle.value);
    if (!/^[A-Za-z0-9_]{2,30}$/.test(handle)) { err.textContent = t('profile.handle_invalid'); return; }
    const channels = {};
    for (const k of CHANNELS) {
      const v = cleanHandle(chan[k].value);
      if (!v) continue;
      if (looksLikePhone(v)) { err.textContent = `${t('channel.' + k)}: ${t('profile.phone_rejected')}`; chan[k].focus(); return; }
      channels[k] = v;
    }
    const row = {
      id: session.user.id, handle,
      first_name: f.first_name.value.trim(), last_name: f.last_name.value.trim(),
      city: f.city.value.trim() || null, roles: f.roles.value.trim() || null,
      company: f.company.value.trim() || null, linkedin: f.linkedin.value.trim() || null,
      about: Object.fromEntries(ABOUT.map(k => [k, about[k].value.trim()]).filter(([, v]) => v)),
      auto_accept: auto.checked, locale: locale(),
      interests: Object.entries(topicBoxes).filter(([, b]) => b.checked).map(([k]) => k),
      host_interest: picked(hostR), share_interest: picked(shareR)
    };
    const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
    if (!me) { try { row.onboard_started_at = localStorage.getItem('fs_onboard_started') || null; } catch (e) {} }
    const q = me ? sb.from('profiles').update(row).eq('id', me.id) : sb.from('profiles').insert(row);
    const { error } = await q;
    if (error) {
      btn.disabled = false;
      if (error.code === '23505') { err.textContent = t('profile.handle_taken'); return; }
      return fail(error);
    }
    const { error: e2 } = await sb.from('profile_private').upsert({ id: session.user.id,
      work_email: f.work_email.value.trim() || null, channels,
      card_shows: { email: shows.email.checked, work_email: shows.work_email.checked, channels: shows.channels.checked } });
    btn.disabled = false;
    if (e2) return fail(e2);
    await loadMe();
    if (first) { try { localStorage.removeItem('fs_onboard_started'); } catch (e) {} return doneView(); }
    flash(t('common.saved'));
    location.hash = '#/profile';
  } },
    h('h1', { i18n: first ? 'onboard.heading' : 'profile.heading' }),
    first ? h('p', { class: 'typed', i18n: 'onboard.intro' }) : null,
    prefillNote,
    h('div', { class: 'row' }, field('profile.first_name', f.first_name), field('profile.last_name', f.last_name)),
    field('profile.handle', h('span', { class: 'at' }, '@', f.handle), 'profile.handle_hint'),
    h('div', { class: 'row' }, field('profile.city', f.city), field('profile.company', f.company)),
    field('profile.roles', f.roles, 'profile.roles_hint'),
    h('div', { class: 'row' }, field('profile.work_email', f.work_email), field('profile.linkedin', f.linkedin)),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.reach' }), h('p', { class: 'hint', i18n: 'profile.reach_hint' }),
    h('div', { class: 'row' }, CHANNELS.map(k => field('channel.' + k, chan[k]))),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.card_shows' }),
    check('profile.card_email', shows.email), check('profile.card_work_email', shows.work_email), check('profile.card_channels', shows.channels),
    h('h2', { i18n: 'profile.connections' }),
    check('profile.auto_accept', auto),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.into' }),
    h('p', { class: 'f' }, h('span', { i18n: 'profile.host_q' })),
    hostR.map(r => h('label', { class: 'ch' }, r, h('span', { i18n: 'admin.host_' + r.value }))),
    h('p', { class: 'f', style: 'margin-top:16px' }, h('span', { i18n: 'profile.share_q' })),
    shareR.map(r => h('label', { class: 'ch' }, r, h('span', { i18n: 'profile.share_' + r.value }))),
    h('p', { class: 'f', style: 'margin-top:16px' }, h('span', { i18n: 'profile.interests_q' })),
    TOPICS.map(g => h('div', {}, h('p', { class: 'grp', i18n: 'topicgroup.' + g.group }),
      h('div', { class: 'topics' }, g.keys.map(k => check('topic.' + k, topicBoxes[k]))))),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.background' }), h('p', { class: 'hint', i18n: 'profile.background_hint' }),
    ABOUT.map(k => field('about.' + k, about[k])),
    err,
    h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'submit', i18n: 'common.save' }),
      first ? null : h('a', { class: 'btn ghost', href: '#/profile', i18n: 'common.cancel' })));
  page(form);
}

function doneView() {
  page(h('section', { class: 'card pinned center' },
    h('h1', { i18n: 'onboard.done_heading' }),
    h('p', { class: 'typed', i18n: 'onboard.done_body' }),
    h('div', { class: 'btns center' },
      h('a', { class: 'btn', href: '#/card', i18n: 'onboard.done_button', onclick: e => { e.preventDefault(); location.hash = '#/card'; cardView(); } }))));
}

// ---------- my card ----------
async function cardView() {
  const { data: token, error } = await sb.rpc('my_card_token');
  if (error) return fail(error);
  const url = cardUrl(me.handle, token);
  const canvas = h('canvas', { class: 'qr', 'aria-label': 'QR' });
  QRCode.toCanvas(canvas, url, { width: 260, margin: 1, color: { dark: '#111111', light: '#ffffff' } });
  page(h('section', { class: 'card pinned center' },
    h('p', { class: 'tag', i18n: 'card.heading' }),
    h('h1', { class: 'name', text: fullName(me) }),
    h('p', { class: 'handle', text: '@' + me.handle }),
    me.roles ? h('p', { class: 'typed', text: me.roles }) : null,
    h('p', { class: 'hint', text: [me.company, me.city].filter(Boolean).join(' · ') }),
    canvas,
    h('p', { class: 'typed small', i18n: 'card.scan' }),
    h('div', { class: 'btns' },
      h('button', { class: 'btn ghost', i18n: 'card.copy_link', onclick: async e => {
        try { await navigator.clipboard.writeText(url); e.target.textContent = t('card.copied'); } catch (x) { prompt('', url); } } }),
      h('button', { class: 'btn ghost', i18n: 'card.new_code', onclick: async () => {
        const { error } = await sb.rpc('new_card_token'); if (error) return fail(error);
        flash(t('card.new_code_done')); cardView(); } }))));
}

// ---------- contacts ----------
async function contactsView() {
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const uid = me.id;
  const [{ data: conns, error }, { data: emails }, { data: notes }] = await Promise.all([
    sb.from('connections').select('*'), sb.rpc('contact_emails'), sb.from('contact_notes').select('*')]);
  if (error) return fail(error);
  const otherIds = conns.map(c => c.requester === uid ? c.addressee : c.requester);
  const { data: people } = otherIds.length
    ? await sb.from('profiles').select('id,handle,first_name,last_name,city,roles,company,linkedin').in('id', otherIds)
    : { data: [] };
  const byId = Object.fromEntries((people || []).map(p => [p.id, p]));
  const mail = Object.fromEntries((emails || []).map(e => [e.id, e]));
  const noteOf = Object.fromEntries((notes || []).map(n => [n.contact, n]));

  const incoming = conns.filter(c => c.status === 'pending' && c.addressee === uid);
  const accepted = conns.filter(c => c.status === 'accepted')
    .map(c => byId[c.requester === uid ? c.addressee : c.requester]).filter(Boolean)
    .sort((a, b) => fullName(a).localeCompare(fullName(b), locale()));

  const reqList = incoming.map(c => {
    const p = byId[c.requester]; if (!p) return null;
    return h('li', { class: 'person' }, h('strong', { text: fullName(p) }), ' ', h('span', { class: 'hint', text: '@' + p.handle }),
      h('button', { class: 'btn small', i18n: 'contacts.accept', onclick: async () => {
        const { error } = await sb.from('connections').update({ status: 'accepted', accepted_at: new Date().toISOString() }).eq('id', c.id);
        if (error) return fail(error); contactsView(); } }));
  });

  const contactCard = p => {
    const m = mail[p.id] || {};
    const n = noteOf[p.id] || {};
    const howMet = h('input', { value: n.how_met || '', maxlength: 300 });
    const note = h('textarea', { rows: 2, maxlength: 4000, value: n.note || '' });
    const chans = Object.entries(m.channels || {}).map(([k, v]) => {
      const link = channelLink(k, v);
      return h('span', { class: 'chip' }, t('channel.' + k) + ': ', link ? h('a', { href: link, target: '_blank', rel: 'noopener', text: v }) : v);
    });
    return h('details', { class: 'contact' },
      h('summary', {}, h('strong', { text: fullName(p) }), ' ', h('span', { class: 'hint', text: [p.roles, p.city].filter(Boolean).join(' · ') })),
      h('p', {}, h('span', { class: 'hint', text: '@' + p.handle }), p.company ? ' · ' + p.company : ''),
      m.email ? h('p', {}, h('a', { href: 'mailto:' + m.email, text: m.email })) : null,
      m.work_email ? h('p', {}, h('a', { href: 'mailto:' + m.work_email, text: m.work_email })) : null,
      chans.length ? h('p', {}, chans) : null,
      field('contacts.how_met', howMet), field('contacts.note', note),
      h('div', { class: 'btns' },
        h('button', { class: 'btn small', i18n: 'common.save', onclick: async () => {
          const { error } = await sb.from('contact_notes').upsert({ owner: uid, contact: p.id, how_met: howMet.value.trim() || null, note: note.value.trim() || null });
          if (error) return fail(error); flash(t('common.saved')); } }),
        h('button', { class: 'btn small ghost', i18n: 'contacts.save_phone', onclick: () =>
          downloadVcard(Object.assign({}, p, { email: m.email, work_email: m.work_email, channels: m.channels })) }),
        h('button', { class: 'link', i18n: 'contacts.remove', onclick: async () => {
          const c = conns.find(c => [c.requester, c.addressee].includes(p.id));
          const { error } = await sb.from('connections').delete().eq('id', c.id);
          if (error) return fail(error); contactsView(); } })));
  };

  const search = h('input', { placeholder: '@handle', maxlength: 31 });
  const found = h('div');
  const searchForm = h('form', { class: 'search', onsubmit: async e => {
    e.preventDefault(); found.replaceChildren();
    const handle = cleanHandle(search.value); if (!handle) return;
    const { data } = await sb.from('profiles').select('id,handle,first_name,last_name,roles,city').ilike('handle', handle).limit(1);
    const p = data && data[0];
    if (!p || p.id === uid) { found.append(h('p', { class: 'hint', i18n: 'contacts.no_match' })); return; }
    const already = conns.some(c => [c.requester, c.addressee].includes(p.id));
    found.append(h('p', { class: 'person' }, h('strong', { text: fullName(p) }), ' ',
      h('span', { class: 'hint', text: [p.roles, p.city].filter(Boolean).join(' · ') }), ' ',
      already ? h('span', { class: 'hint', i18n: 'contacts.requested' }) :
        h('button', { class: 'btn small', i18n: 'contacts.connect', onclick: async ev => {
          const { error } = await sb.from('connections').insert({ requester: uid, addressee: p.id, source: 'app' });
          if (error) return fail(error); ev.target.replaceWith(h('span', { class: 'hint', i18n: 'contacts.requested' })); } })));
  } }, field('contacts.search', search), h('button', { class: 'btn small', i18n: 'contacts.search_button' }));

  page(h('section', { class: 'card pinned' },
    h('h1', { i18n: 'contacts.heading' }),
    h('p', { class: 'hint', text: t('contacts.count', { count: accepted.length }) }),
    incoming.length ? h('div', {}, h('h2', { i18n: 'contacts.incoming' }), h('ul', { class: 'plain' }, reqList)) : null,
    accepted.length ? accepted.map(contactCard) : h('p', { class: 'typed', i18n: 'contacts.empty' }),
    h('hr', { class: 'rule' }), searchForm, found));
}

// ---------- events ----------
function toLocalInput(d) { const z = new Date(d.getTime() - d.getTimezoneOffset() * 60000); return z.toISOString().slice(0, 16); }

async function eventsView() {
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const since = new Date(Date.now() - 12 * 3600e3).toISOString();
  const { data: events, error } = await sb.from('events').select('*').gte('starts_at', since).order('starts_at');
  if (error) return fail(error);
  const ids = events.map(e => e.id);
  const { data: going } = ids.length ? await sb.from('rsvps').select('event_id,status').in('event_id', ids).eq('status', 'going') : { data: [] };
  const count = id => (going || []).filter(r => r.event_id === id).length;

  const list = events.map(ev => h('a', { class: 'event', href: '#/event/' + ev.id },
    h('span', { class: 'when', text: formatDate(ev.starts_at, ev.timezone) }),
    h('strong', { text: titleOf(ev) }),
    h('span', { class: 'hint', text: [ev.venue, ev.city].filter(Boolean).join(' · ') }),
    h('span', { class: 'hint', text: t('events.going_count', { count: count(ev.id) }) })));

  const start = new Date(Date.now() + 7 * 864e5); start.setHours(19, 0, 0, 0);
  const f = {
    title: h('input', { required: true, maxlength: 200 }),
    description: h('textarea', { rows: 3, maxlength: 5000 }),
    starts: h('input', { type: 'datetime-local', required: true, value: toLocalInput(start) }),
    city: h('input', { maxlength: 120, value: me.city || '' }),
    venue: h('input', { maxlength: 300 }),
    capacity: h('input', { type: 'number', min: 1 }),
    visibility: h('select', {}, h('option', { value: 'members', i18n: 'events.visibility_members' }), h('option', { value: 'public', i18n: 'events.visibility_public' }))
  };
  const newForm = h('details', { class: 'newevent' }, h('summary', { class: 'btn ghost', i18n: 'events.new' }),
    h('form', { onsubmit: async e => {
      e.preventDefault();
      const { data, error } = await sb.from('events').insert({
        host_id: me.id, title: f.title.value.trim(), description: f.description.value.trim() || null,
        starts_at: new Date(f.starts.value).toISOString(),
        timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
        city: f.city.value.trim() || null, venue: f.venue.value.trim() || null,
        capacity: f.capacity.value ? Number(f.capacity.value) : null, visibility: f.visibility.value
      }).select('id').single();
      if (error) return fail(error);
      location.hash = '#/event/' + data.id;
    } },
      field('events.title', f.title), field('events.description', f.description),
      h('div', { class: 'row' }, field('events.starts', f.starts), field('events.capacity', f.capacity)),
      h('div', { class: 'row' }, field('events.city', f.city), field('events.venue', f.venue)),
      field('events.visibility', f.visibility),
      h('button', { class: 'btn', i18n: 'events.create' })));

  page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'events.heading' }),
    list.length ? h('div', { class: 'events' }, list) : h('p', { class: 'typed', i18n: 'events.empty' }),
    h('hr', { class: 'rule' }), newForm));
}

// A host can add translations later: translations = { ja: { title, description }, ... }
function titleOf(ev) { return (ev.translations?.[locale()]?.title) || ev.title; }
function descOf(ev) { return (ev.translations?.[locale()]?.description) || ev.description; }

async function eventView(id) {
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: ev, error } = await sb.from('events').select('*').eq('id', id).single();
  if (error) return fail(error);
  const [{ data: rsvps }, { data: host }] = await Promise.all([
    sb.from('rsvps').select('*').eq('event_id', id),
    sb.from('profiles').select('first_name,last_name,handle').eq('id', ev.host_id).single()]);
  const mine = (rsvps || []).find(r => r.profile_id === me.id);
  const isHost = ev.host_id === me.id;
  const pids = [...new Set((rsvps || []).map(r => r.profile_id))];
  const { data: people } = pids.length ? await sb.from('profiles').select('id,first_name,last_name,handle').in('id', pids) : { data: [] };
  const name = pid => { const p = (people || []).find(x => x.id === pid); return p ? fullName(p) : '—'; };
  const goingPublic = (rsvps || []).filter(r => r.status === 'going' && r.visibility === 'public');
  const goingAll = (rsvps || []).filter(r => r.status === 'going');

  const showMe = h('input', { type: 'checkbox', checked: !mine || mine.visibility === 'public' });
  const setRsvp = async status => {
    const row = { event_id: id, profile_id: me.id, status, visibility: showMe.checked ? 'public' : 'anonymous' };
    const q = mine ? sb.from('rsvps').update({ status: row.status, visibility: row.visibility }).eq('event_id', id).eq('profile_id', me.id)
                   : sb.from('rsvps').insert(row);
    const { error } = await q; if (error) return fail(error); eventView(id);
  };
  showMe.addEventListener('change', () => { if (mine) setRsvp(mine.status); });
  const rsvpBtn = s => h('button', { class: 'btn small' + (mine?.status === s ? '' : ' ghost'), i18n: 'rsvp.' + s, onclick: () => setRsvp(s) });

  const others = goingAll.length - goingPublic.length;
  page(h('section', { class: 'card pinned' },
    h('p', { class: 'when', text: formatDate(ev.starts_at, ev.timezone) }),
    h('h1', { text: titleOf(ev) }),
    h('p', { class: 'hint', text: [ev.venue, ev.city].filter(Boolean).join(' · ') }),
    host ? h('p', { class: 'hint', text: t('events.hosted_by', { name: fullName(host) }) }) : null,
    descOf(ev) ? h('p', { class: 'typed pre', text: descOf(ev) }) : null,
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'rsvp.heading' }),
    h('div', { class: 'btns' }, rsvpBtn('going'), rsvpBtn('maybe'), rsvpBtn('not_going')),
    h('label', { class: 'ch' }, showMe, h('span', { i18n: 'rsvp.show_me' })),
    !showMe.checked ? h('p', { class: 'hint', i18n: 'rsvp.anonymous_note' }) : null,
    mine?.status === 'going' ? h('p', { class: 'typed' }, t('rsvp.door_pass') + ' ', h('a', { href: '#/card', i18n: 'nav.card' })) : null,
    h('h2', { i18n: 'rsvp.whos_going' }),
    h('p', {}, goingPublic.map(r => name(r.profile_id)).join(', ') || '—',
      others > 0 && !isHost ? ' ' + t('rsvp.and_others', { count: others }) : ''),
    isHost ? h('div', { class: 'door' }, h('h2', { i18n: 'host.door_list' }),
      h('ul', { class: 'plain' }, goingAll.map(r => h('li', { class: 'person' }, h('span', { text: name(r.profile_id) }),
        r.checked_in_at ? h('span', { class: 'chip', i18n: 'host.checked_in' }) :
          h('button', { class: 'btn small', i18n: 'host.check_in', onclick: async () => {
            const { error } = await sb.rpc('check_in', { p_event: id, p_profile: r.profile_id });
            if (error) return fail(error); eventView(id); } }))))) : null,
    h('p', {}, h('a', { href: '#/events', i18n: 'common.back' }))));
}

// ---------- admin: the join list ----------
async function adminView(filter) {
  if (!isAdmin) { location.hash = '#/card'; return; }
  filter = filter || 'waiting';
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data, error } = await sb.rpc('admin_signups');
  if (error) return fail(error);
  const rows = data.filter(r => filter === 'all' || (filter === 'waiting' ? !r.approved : r.approved));
  const counts = { waiting: data.filter(r => !r.approved).length, approved: data.filter(r => r.approved).length, all: data.length };
  const tabs = h('div', { class: 'btns' }, ['waiting', 'approved', 'all'].map(f =>
    h('a', { class: 'btn small' + (f === filter ? '' : ' ghost'), href: '#/admin/' + f }, `${t('admin.' + f)} (${counts[f]})`)));
  const item = r => {
    const kv = (k, v) => v ? h('div', { class: 'kv' }, h('span', { class: 'hint', i18n: k }), h('span', { text: Array.isArray(v) ? v.join(', ') : v })) : null;
    const status = r.has_card ? t('admin.has_card', { handle: r.handle }) : (r.approved ? t('admin.approved_no_card') : t('admin.waiting_one'));
    return h('details', { class: 'contact' },
      h('summary', {}, h('strong', { text: `${r.first_name} ${r.last_name}` }), ' ',
        h('span', { class: 'hint', text: [r.city, formatDate(r.created_at)].filter(Boolean).join(' · ') }), ' ',
        h('span', { class: 'chip', text: status })),
      kv('admin.email', r.email), kv('profile.work_email', r.work_email), kv('profile.company', r.company),
      kv('profile.roles', r.roles), kv('profile.linkedin', r.linkedin), kv('admin.heard', r.heard_about),
      kv('admin.host', r.host_interest && t('admin.host_' + r.host_interest)), kv('admin.share', r.share_interest && t('admin.share_' + r.share_interest)), kv('admin.topics', r.topics),
      r.approved ? h('p', { class: 'hint', text: r.welcome_sent_at ? t('admin.welcome_sent', { date: formatDate(r.welcome_sent_at) }) : t('admin.welcome_not_sent') }) : null,
      h('div', { class: 'btns' }, r.approved
        ? [h('button', { class: 'btn small ghost', i18n: 'admin.unapprove', onclick: () => setApproved(r.id, false) }),
           r.has_card ? null : h('button', { class: 'btn small ghost', i18n: 'admin.resend', onclick: async e => {
             e.target.disabled = true;
             flash(t(await sendWelcome(r.id) ? 'admin.resent' : 'admin.approved_not_sent'));
             adminView(filter); } })]
        : h('button', { class: 'btn small', i18n: 'admin.approve', onclick: () => setApproved(r.id, true) })));
  };
  async function sendWelcome(id) {
    const { data, error } = await sb.functions.invoke('welcome', { body: { signup_id: id } });
    return !error && data && data.ok;
  }
  async function setApproved(id, val) {
    const { error } = await sb.rpc('admin_set_approved', { p_signup: id, p_approved: val });
    if (error) return fail(error);
    if (val) flash(t(await sendWelcome(id) ? 'admin.approved_sent' : 'admin.approved_not_sent'), 'ok');
    else flash(t('admin.unapproved_flash'));
    adminView(filter);
  }
  page(h('section', { class: 'card pinned' },
    h('h1', { i18n: 'admin.heading' }), h('p', { class: 'hint', i18n: 'admin.intro' }), tabs,
    rows.length ? rows.map(item) : h('p', { class: 'typed', i18n: 'admin.empty' })));
}

// ---------- boot ----------
async function loadMe() {
  const uid = session.user.id;
  const [r1, r2] = await Promise.all([
    sb.from('profiles').select(PROFILE_COLS).eq('id', uid).maybeSingle(),
    sb.from('profile_private').select('*').eq('id', uid).maybeSingle()]);
  if (r1.error) throw r1.error;
  me = r1.data; priv = r2.data;
  if (me) { const { data: adm } = await sb.rpc('am_i_admin'); isAdmin = !!adm; }
}

async function finishPendingScan() {
  let pending = null;
  try { pending = JSON.parse(localStorage.getItem('fs_pending_card') || 'null'); } catch (e) {}
  if (!pending || !me) return;
  localStorage.removeItem('fs_pending_card');
  const { error } = await sb.rpc('connect_by_card', { p_handle: pending.h, p_token: pending.k });
  if (!error) { flash(t('public.added')); location.hash = '#/contacts'; }
}

async function render() {
  if (!session) { const n = window.__fsNotice; window.__fsNotice = null; return signInView(n); }
  if (!me) {
    const { data: ok } = await sb.rpc('am_i_approved');
    return ok ? profileView(true) : waitingView();
  }
  const [r, arg] = route();
  if (r === 'contacts') return contactsView();
  if (r === 'events') return eventsView();
  if (r === 'event' && arg) return eventView(arg);
  if (r === 'profile') return arg === 'edit' ? profileView(false) : profileReadView();
  if (r === 'admin') return adminView(arg);
  return cardView();
}

(async function boot() {
  await setLocale(pickLocale());
  let linkProblem = null;
  const urlInfo = new URLSearchParams(location.hash.replace(/^#/, '') || location.search.slice(1));
  if (urlInfo.get('error_description') || urlInfo.get('error')) {
    linkProblem = t('signin.link_expired');
    history.replaceState(null, '', location.pathname);
  }
  const { data } = await sb.auth.getSession();
  session = data.session;
  if (session) {
    await loadMe();
    if (me && me.locale && me.locale !== locale()) await setLocale(pickLocale(me.locale));
    await finishPendingScan();
  }
  sb.auth.onAuthStateChange(async (event, s) => {
    if (event === 'TOKEN_REFRESHED') { session = s; return; }
    const was = !!session; session = s;
    if (s && !was) { await loadMe(); await finishPendingScan(); render(); }
    if (!s && was) { me = priv = null; render(); }
  });
  window.addEventListener('hashchange', () => { if (session && me) render(); });
  window.__fsNotice = linkProblem;
  render();
})().catch(fail);
