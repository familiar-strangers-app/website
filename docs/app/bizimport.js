// Adding people to Business contacts (ticket 21), for a business's admins only: one person by hand, or a spreadsheet
// saved as CSV. Contract: business_contact_add, business_contacts_import and business_imports_list in the header of
// supabase/migrations/20261209153442_directory_no_spam.sql. The file is read in this browser; the database checks each row. A preview
// (a dry run) saves nobody; only Confirm does. People not on the app are a list only for now: nothing here emails or
// invites them. Addresses are never tracked, put in the URL or kept on the device.
import { sb, h, field, icon, appDialog, dropdown } from './lib.js?v=20261210030746';
import { t, locale } from './i18n.js?v=20261210030746';
import { track } from './activity.js?v=20261210030746';

export const IMPORT_MAX = 1000;

// ---- Reading a CSV file ----
// RFC 4180, as spreadsheets save it: quoted fields (with commas, line breaks and doubled quotes inside), CRLF, LF or CR
// line ends, a byte order mark at the start. The separator is whichever of comma, semicolon or tab gives the first five
// lines the same number of columns, more than one (some spreadsheets save "CSV" with semicolons where the comma is the
// decimal mark). Lines with nothing in them are left out. Each row is an array of cells, trimmed, with `line`: its line
// number in the file (1 = the first line). A file that ends inside an open quote throws { code: 'open_quote', line },
// the line where that quote opened, rather than reading the rest of the file as one cell.
export function parseCsv(text) {
  let s = String(text == null ? '' : text);
  if (s.charCodeAt(0) === 0xFEFF) s = s.slice(1);
  const sep = guessSeparator(s);
  const rows = [];
  let row = [], cell = '', quoted = false, line = 1, startLine = 1, quoteLine = 1, i = 0;
  const endCell = () => { row.push(cell.trim()); cell = ''; };
  const endRow = () => { endCell(); if (row.some(c => c !== '')) { row.line = startLine; rows.push(row); } row = []; };
  while (i < s.length) {
    const c = s[i];
    if (quoted) {
      if (c === '"') { if (s[i + 1] === '"') { cell += '"'; i += 2; continue; } quoted = false; i++; continue; }
      if (c === '\r' || c === '\n') { cell += '\n'; if (c === '\r' && s[i + 1] === '\n') i++; i++; line++; continue; }
      cell += c; i++; continue;
    }
    if (c === '"' && cell.trim() === '') { cell = ''; quoted = true; quoteLine = line; i++; continue; }
    if (c === sep) { endCell(); i++; continue; }
    if (c === '\r' || c === '\n') { if (c === '\r' && s[i + 1] === '\n') i++; i++; endRow(); line++; startLine = line; continue; }
    cell += c; i++;
  }
  if (quoted) throw Object.assign(new Error('open quote'), { code: 'open_quote', line: quoteLine });
  if (cell !== '' || row.length) endRow();
  return rows;
}
// For each of the first five lines with something in them: how many of each separator sit outside quotes. The first of
// comma, semicolon and tab that appears the same number of times (at least once) on every one of them wins; failing
// that, the one the first line has most of.
const SEPS = [',', ';', '\t'];
function guessSeparator(s) {
  const lines = []; let quoted = false, n = { ',': 0, ';': 0, '\t': 0 }, any = false;
  const end = () => { if (any) lines.push(n); n = { ',': 0, ';': 0, '\t': 0 }; any = false; };
  for (let i = 0; i < s.length && lines.length < 5; i++) {
    const c = s[i];
    if (c === '"') { quoted = !quoted; any = true; }
    else if (!quoted && (c === '\n' || c === '\r')) end();
    else { if (!quoted && c in n) n[c]++; if (c.trim()) any = true; }
  }
  if (lines.length < 5) end();
  const steady = SEPS.find(x => lines.length && lines[0][x] > 0 && lines.every(l => l[x] === lines[0][x]));
  if (steady) return steady;
  const f = lines[0] || { ',': 0, ';': 0, '\t': 0 };
  return f[';'] > f[','] && f[';'] >= f['\t'] ? ';' : f['\t'] > f[','] ? '\t' : ',';
}
const widthOf = rows => rows.reduce((m, r) => (r.length > m ? r.length : m), 0);

const EMAILISH = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const EMAIL_HEAD = /e-?mail|correo|メール/i;
const FIRST_HEAD = /^(first|given)\s*_?name$|^first$|^nombre$|^名$/i;
const LAST_HEAD = /^(last|family|sur)\s*_?name$|^surname$|^last$|^apellidos?$|^姓$/i;
const NAME_HEAD = /name|nombre|名前|氏名/i;

// Is the first row headings? Yes when it has no email in it and a later row does, or a cell reads like a heading.
export function looksLikeHeader(rows) {
  if (!rows.length) return false;
  const first = rows[0];
  if (first.some(c => EMAILISH.test(c))) return false;
  if (first.some(c => EMAIL_HEAD.test(c) || NAME_HEAD.test(c))) return true;
  return rows.slice(1, 6).some(r => r.some(c => EMAILISH.test(c)));
}

// Which column is the email and which the name, guessed from the headings, then from what's in the columns.
// name: a column index, 'a+b' (first and last name joined), or '' (no name column: the email stands in for it).
export function guessColumns(rows, header) {
  const width = widthOf(rows);
  const heads = header && rows[0] ? rows[0] : [];
  const body = header ? rows.slice(1) : rows;
  const cols = [...Array(width).keys()];
  const at = (re, not) => cols.find(i => re.test(heads[i] || '') && !(not || []).includes(i));
  let email = at(EMAIL_HEAD);
  if (email == null) {
    const score = i => body.slice(0, 50).filter(r => EMAILISH.test(r[i] || '')).length;
    email = cols.reduce((best, i) => (best == null || score(i) > score(best) ? i : best), null);
    if (email != null && !score(email)) email = cols.length ? 0 : null;
  }
  const first = at(FIRST_HEAD, [email]), last = at(LAST_HEAD, [email, first]);
  let name = first != null && last != null ? first + '+' + last : at(NAME_HEAD, [email]);
  if (name == null) name = cols.find(i => i !== email);
  return { email: email == null ? null : String(email), name: name == null ? '' : String(name) };
}

// The rows to send: { name, email } each, as the browser read them, with the file's line numbers kept beside them.
export function pickRows(rows, header, cols) {
  const body = header ? rows.slice(1) : rows;
  const nameOf = r => {
    if (cols.name === '' || cols.name == null) return '';
    if (String(cols.name).includes('+')) return String(cols.name).split('+').map(i => r[+i] || '').filter(Boolean).join(' ');
    return r[+cols.name] || '';
  };
  return body.map(r => ({ name: nameOf(r), email: cols.email == null ? '' : (r[+cols.email] || ''), line: r.line }));
}

// ---- Talking to the database ----
const when = d => { try { return new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).format(new Date(d)); } catch (e) { return ''; } };
// The daily limit (FS430): when enough frees up comes back in detail, as an ISO time
function capText(err) {
  const at = err && err.details ? when(err.details) : '';
  return at ? t('bimp.cap_until', { time: at }) : t('bimp.cap');
}
const isCap = err => !!err && (err.code === 'FS430' || /daily import limit/.test(err.message || ''));
// One retry for a dropped connection, for reads and dry runs only (`again`); never for a refusal, and never for a call
// that saves: after a dropped connection it may have gone through, so the member is told and the list reloads instead
async function call(fn, args, again = true) {
  let r = await sb.rpc(fn, args);
  if (again && r.error && !r.error.code) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc(fn, args); }
  return r;
}
const dropped = err => !!err && !err.code;
export const MAX_BYTES = 5 * 1024 * 1024;

// ---- The screens ----
// The "Add people" button for Business contacts' heading (admins only: the caller decides). opts: { flash, reload,
// returnTo }. reload() reloads the list after something was added.
export function addPeopleButton(b, opts) {
  const btn = h('button', { type: 'button', class: 'btn small withicon bimp-btn' }, icon('plus', 16), h('span', { i18n: 'bimp.add_people' }), icon('down', 14));
  const item = (key, run) => h('button', { type: 'button', role: 'menuitem', 'data-add': key, onclick: () => { wrap.close(); run(); } }, h('span', { i18n: 'bimp.menu_' + key }));
  const menu = h('div', { class: 'menu-pop bimp-menu', role: 'menu' },
    item('one', () => addOneDialog(b, opts)), item('file', () => importDialog(b, opts)), item('past', () => pastImportsDialog(b, opts)));
  const wrap = dropdown(btn, menu);
  wrap.classList.add('bimp');
  return wrap;
}

const listOnly = () => h('p', { class: 'hint bimp-listonly', i18n: 'bimp.list_only' });
const teamSees = () => h('p', { class: 'typed bimp-teamsees', i18n: 'bimp.team_sees' });

// One person: a name and an email
export async function addOneDialog(b, { flash, reload, returnTo }) {
  const name = h('input', { type: 'text', name: 'name', maxlength: 200, autocomplete: 'off' });
  const email = h('input', { type: 'email', name: 'email', autocomplete: 'off', required: true });
  const msg = h('p', { class: 'hint warn bimp-msg', role: 'alert', hidden: true });
  const say = text => { msg.textContent = text || ''; msg.hidden = !text; };
  let added = null;
  await appDialog({ title: t('bimp.one_title'), cls: 'bimpone', ok: t('bimp.one_add'), returnTo,
    body: [field('bimp.name', name, 'bimp.name_hint'), field('bimp.email', email), teamSees(), listOnly(), msg],
    submit: async () => {
      say('');
      const e = email.value.trim(), n = name.value.trim();
      if (!EMAILISH.test(e)) { email.focus(); say(t('bimp.bad_email')); return null; }
      if ([...n].length > 200) { name.focus(); say(t('bimp.bad_name')); return null; }
      const { data, error } = await call('business_contact_add', { p_business: b.id, p_name: n || null, p_email: e }, false);
      if (error) {
        console.error(error);
        if (isCap(error)) { track('import_limit_hit'); say(capText(error)); }
        else if (dropped(error)) { say(t('bimp.dropped')); reload(); }
        else say(t(error.code === '42501' ? 'bimp.not_admin' : 'bimp.save_failed'));
        return null;
      }
      const v = data && data.verdict;
      if (v === 'invalid') { say(t(data.reason === 'name' ? 'bimp.bad_name' : 'bimp.bad_email')); return null; }
      if (v === 'already') { say(t('bimp.one_already', { name: n || e })); return null; }
      if (v === 'skipped') { say(t('bimp.one_skipped', { business: b.name })); return null; }
      added = n || e;
      return true;
    } });
  if (added == null) return;
  track('contact_add_one');
  flash(t('bimp.one_added', { name: added }), 'ok');
  await reload();
}

// A spreadsheet: choose the file, say which column is which, preview (a dry run), then Confirm
export async function importDialog(b, { flash, reload, returnTo }) {
  let rows = [], header = false, cols = { name: '', email: null }, fileName = null, step = 'pick', preview = null, sent = null, ui = null;
  const file = h('input', { type: 'file', accept: '.csv,text/csv', class: 'bimp-file' });
  const msg = h('p', { class: 'hint warn bimp-msg', role: 'alert', hidden: true });
  const say = text => { msg.textContent = text || ''; msg.hidden = !text; };
  const setup = h('div', { class: 'bimp-setup' });
  const pickPart = h('div', { class: 'bimp-pick' },
    h('p', { class: 'typed bimp-max', i18n: 'bimp.max' }),
    field('bimp.file', file, 'bimp.file_hint'), setup);
  const previewPart = h('div', { class: 'bimp-preview', hidden: true, 'aria-live': 'polite' });
  const backBtn = h('button', { type: 'button', class: 'btn small ghost bimp-back', i18n: 'common.back', hidden: true, onclick: () => { if (!(ui && ui.busy())) toPick(); } });

  const colOptions = () => {
    const width = widthOf(rows);
    const label = i => (header && rows[0] && rows[0][i]) ? rows[0][i] : t('bimp.column', { n: i + 1 });
    return [...Array(width).keys()].map(i => [String(i), label(i)]);
  };
  const select = (key, withNone) => {
    const opts = colOptions();
    const both = String(cols.name).includes('+') && key === 'name' ? [[cols.name, String(cols.name).split('+').map(i => (opts[+i] || [])[1]).join(' + ')]] : [];
    const sel = h('select', { name: key, onchange: e => { cols[key] = e.target.value; drawSetup(); } },
      [...both, ...opts, ...(withNone ? [['', t('bimp.no_name')]] : [])].map(([v, l]) => h('option', { value: v, text: l, selected: String(cols[key]) === v })));
    return sel;
  };
  function drawSetup() {
    if (!rows.length) { setup.replaceChildren(); return; }
    const sample = pickRows(rows, header, cols).slice(0, 3);
    const headBox = h('input', { type: 'checkbox', checked: header, onchange: e => { header = e.target.checked; cols = guessColumns(rows, header); drawSetup(); } });
    setup.replaceChildren(
      h('p', { class: 'hint bimp-count', text: t('bimp.rows_found', { count: rows.length - (header ? 1 : 0) }) }),
      h('label', { class: 'check bimp-header' }, headBox, ' ', h('span', { i18n: 'bimp.first_row_headings' })),
      h('div', { class: 'bimp-cols' }, field('bimp.col_name', select('name', true)), field('bimp.col_email', select('email', false))),
      sample.length ? h('div', { class: 'bimp-sample' }, h('p', { class: 'hint', i18n: 'bimp.sample' }),
        h('ul', { class: 'plain' }, sample.map(r => h('li', { text: [r.name || '—', r.email || '—'].join(' · ') })))) : null);
  }
  // Any failure reading the file says so; a file too big or with too many rows stops here, before anything is drawn
  file.addEventListener('change', async () => {
    say(''); rows = []; fileName = null; setup.replaceChildren();
    const f = file.files && file.files[0];
    if (!f) return;
    try {
      if (f.size > MAX_BYTES) { say(t('bimp.too_big')); return; }
      const text = await f.text();
      // a spreadsheet's own file (.xlsx is a zip, .xls a binary) instead of CSV: say how to save it as CSV
      if (/^PK\u0003\u0004/.test(text) || /\u0000/.test(text.slice(0, 2000))) { say(t('bimp.not_csv')); return; }
      let got;
      try { got = parseCsv(text); } catch (e) { if (e && e.code === 'open_quote') { say(t('bimp.open_quote', { line: e.line })); return; } throw e; }
      if (!got.length) { say(t('bimp.empty_file')); return; }
      const hd = looksLikeHeader(got), count = got.length - (hd ? 1 : 0);
      if (count > IMPORT_MAX) { say(t('bimp.too_many', { count })); return; }
      rows = got; header = hd; fileName = f.name || null;
      cols = guessColumns(rows, header);
      drawSetup();
    } catch (e) { console.error(e); rows = []; setup.replaceChildren(); say(t('bimp.unreadable')); }
  });

  function toPick() {
    step = 'pick'; preview = null; say('');
    pickPart.hidden = false; previewPart.hidden = true; backBtn.hidden = true;
    if (ui) ui.ok.textContent = t('bimp.preview');
  }
  function drawPreview(res) {
    const c = res.counts || {};
    const invalid = (res.rows || []).filter(r => r.verdict === 'invalid');
    const line = n => h('li', { 'data-count': n.k, text: n.text });
    previewPart.replaceChildren(
      h('h3', { class: 'h3', i18n: 'bimp.preview_title' }),
      h('ul', { class: 'plain bimp-counts' }, [
        { k: 'added', text: t('bimp.will_add', { count: c.added || 0 }) },
        { k: 'already', text: t('bimp.already', { count: c.already || 0 }) },
        { k: 'skipped', text: c.skipped ? t('bimp.skipped', { count: c.skipped, business: b.name }) : t('bimp.skipped_zero') },
        { k: 'invalid', text: t('bimp.invalid', { count: c.invalid || 0 }) }].map(line)),
      invalid.length ? h('div', { class: 'bimp-invalid' }, h('p', { class: 'hint', i18n: 'bimp.invalid_rows' }),
        h('ul', { class: 'plain' }, invalid.slice(0, 100).map(r => {
          const src = sent[r.row - 1] || {};
          return h('li', { 'data-row': r.row, text: t(r.reason === 'name' ? 'bimp.row_bad_name' : 'bimp.row_bad_email', { line: src.line || r.row, email: src.email || '—' }) });
        })), invalid.length > 100 ? h('p', { class: 'hint', text: t('bimp.more_invalid', { count: invalid.length - 100 }) }) : null) : null,
      c.added ? teamSees() : h('p', { class: 'typed bimp-nonew', i18n: 'bimp.nobody_new' }),
      listOnly());
  }

  let result = null;
  await appDialog({ title: t('bimp.file_title'), cls: 'bimpfile', ok: t('bimp.preview'), returnTo, buttons: [backBtn],
    body: [pickPart, previewPart, msg],
    opened: x => { ui = x; },
    submit: async () => {
      say('');
      if (step === 'pick') {
        if (!rows.length) { file.focus(); say(t(fileName ? 'bimp.empty_file' : 'bimp.choose_file')); return null; }
        if (cols.email == null || cols.email === '') { say(t('bimp.choose_email')); return null; }
        sent = pickRows(rows, header, cols);
        if (!sent.length) { say(t('bimp.empty_file')); return null; }
        if (sent.length > IMPORT_MAX) { say(t('bimp.too_many', { count: sent.length })); return null; }
        const { data, error } = await call('business_contacts_import', { p_business: b.id, p_rows: sent.map(r => ({ name: r.name, email: r.email })), p_file_name: fileName, p_dry_run: true });
        if (error) return failed(error);
        track('contacts_import_preview');
        preview = data || {};
        drawPreview(preview);
        step = 'confirm'; pickPart.hidden = true; previewPart.hidden = false; backBtn.hidden = false;
        ui.ok.textContent = (preview.counts || {}).added ? t('bimp.confirm', { count: preview.counts.added }) : t('common.close');
        return null;
      }
      if (step === 'done' || !(preview.counts || {}).added) return true;   // done, or nobody new: nothing to save
      const { data, error } = await call('business_contacts_import', { p_business: b.id, p_rows: sent.map(r => ({ name: r.name, email: r.email })), p_file_name: fileName, p_dry_run: false }, false);
      if (error) return failed(error, true);
      result = data || {};
      // what happened stays in the dialog until it's closed; the list reloads behind it
      track('contacts_import', String((result.counts || {}).added || 0));
      const c = result.counts || {};
      previewPart.replaceChildren(h('p', { class: 'typed bimp-done', role: 'status', text: [t('bimp.done_added', { count: c.added || 0 }), c.already ? t('bimp.done_already', { count: c.already }) : '',
        c.skipped ? t('bimp.done_skipped', { count: c.skipped }) : '', c.invalid ? t('bimp.done_invalid', { count: c.invalid }) : ''].filter(Boolean).join(' ') }), listOnly());
      step = 'done'; backBtn.hidden = true; ui.ok.textContent = t('common.close');
      reload();
      return null;
    } });
  function failed(error, real) {
    console.error(error);
    if (isCap(error)) { track('import_limit_hit'); say(capText(error)); }
    else if (real && dropped(error)) { say(t('bimp.dropped')); reload(); }
    else if (error.code === '42501') say(t('bimp.not_admin'));
    else if (error.code === '22023' && /too many/.test(error.message || '')) say(t('bimp.too_many', { count: sent.length }));
    else say(t('bimp.save_failed'));
    return null;
  }
}

// Past imports: when, who, the file (or one at a time), and the counts. Never an address.
export async function pastImportsDialog(b, { returnTo }) {
  const list = h('div', { class: 'bimp-past', 'aria-live': 'polite' }, h('p', { class: 'hint', i18n: 'common.loading' }));
  async function load() {
    const { data, error } = await call('business_imports_list', { p_business: b.id });
    if (error) {
      console.error(error);
      const refused = error.code === '42501';
      list.replaceChildren(h('div', { role: 'alert' }, h('p', { class: 'typed', i18n: refused ? 'bimp.not_admin' : 'bimp.past_failed' }),
        refused ? null : h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: load })));
      return;
    }
    const items = Array.isArray(data) ? data : [];
    if (!items.length) { list.replaceChildren(h('p', { class: 'hint bimp-none', i18n: 'bimp.past_none' })); return; }
    list.replaceChildren(h('ul', { class: 'plain bimp-pastlist' }, items.map(x => {
      const c = x.counts || {};
      return h('li', { 'data-id': x.id },
        h('strong', { text: x.source === 'one' || !x.file_name ? t('bimp.past_one') : x.file_name }),
        h('div', { class: 'hint', text: [when(x.created_at), x.by_name || t('bimp.past_gone')].filter(Boolean).join(' · ') }),
        h('div', { class: 'hint small', text: [t('bimp.past_rows', { count: c.rows || 0 }), t('bimp.past_added', { count: c.added || 0 }),
          t('bimp.past_already', { count: c.already || 0 }), t('bimp.past_skipped', { count: c.skipped || 0 }), t('bimp.past_invalid', { count: c.invalid || 0 })].join(' · ') }));
    })));
  }
  await appDialog({ title: t('bimp.past_title'), cls: 'bimppast', ok: t('common.close'), cancel: false, returnTo, body: [list], opened: () => load() });
}
