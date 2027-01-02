const S = window.__MOCK || { session: null, tables: {}, rpc: {} };
// what the database's request gate answers a sign-in left from a deleted account (ticket 27)
const GONE = { code: '42501', message: 'this account was deleted' };
// S.closed: with S.gone or __goneFor, the app owner closed it (20261230233501_account_closing.sql)
Object.defineProperty(GONE, 'details', { enumerable: true, get: () => S.closed ? 'closed' : undefined });
// window.__goneFor(fn) is true for the calls a dead sign-in is refused on (the token died after the app opened): the
// gate's answer for those only, so the screen's own 42501 handling would see it if nothing caught it first
const goneFor = name => S.session && (S.gone || (window.__goneFor && window.__goneFor(name)));
// New-look 58 part 4, as 20261230225317_account_holds.sql answers.
//  S.onHold = { deleting_at } (null when no date): the signed-in member's account is on hold. The gate refuses every table and
//    function with FS001 but those below; a test can set it on window.__MOCK while the app is open, and take it away.
//    S.onHold.rsvp is what they'd answered the event a test gives as S.rpc.public_event; S.onHold.email_failed, that the email why didn't go.
//  S.cardHeld = true: the card a link opens is somebody's on hold. S.heldMembers = [ids]: people on hold, for everyone else.
//  S.holds = { member id: { started_at, message, report, email } }: the holds the Reports page put on (email: what became of it). S.noHolds: a database without any of it.
//    S.deadEmail = true: the next hold's email is known not to be going. A report's `reporters` and `only_admin` are the test's own.
//  Holds kept after the account is deleted, as 20261231002643_kept_holds.sql answers; none of it set is that switched off.
//  S.onHold.until and .kept_months: my_hold's. S.keptMonths: how long one would be kept. S.holds[id].until: a hold with an end.
//  S.kept = [{ kind: 'kept' or 'joined', id, email, about, about_first, about_id, sent_at, hold_since, hold_until, deleted_at, why, reports, opened, done }]
//  A kept one's `joined`: the names of accounts on hold through it.
const HOLD = { code: 'FS001', message: 'account on hold' };
const HOLD_CALLS = new Set(['my_hold', 'set_account_deleting', 'my_delete_check', 'am_i_approved',   // and whatever a signed-out visitor may run:
  'email_confirm', 'email_choices', 'email_choice_set', 'email_stop', 'invite_clicked', 'guest_invite_view', 'guest_rsvp', 'help_anon_read', 'help_missed',
  'open_card', 'public_card', 'public_business', 'public_event', 'signup_repeat_doors', 'wire_claim_confirm', 'wire_claim_not_us', 'wire_claim_preview']);
const holdRefuses = name => !!S.session && !!S.onHold && !S.noHolds && !HOLD_CALLS.has(name);
const HOLD_FNS = ['my_hold', 'admin_hold_put', 'admin_hold_end', 'admin_account_close', 'admin_kept_hold_end', 'member_unavailable', 'member_away'];
const isHeldMember = id => !S.noHolds && (S.heldMembers || []).includes(id);
// Like supabase-js, every query and rpc answers through one builder prototype that owns then(), so onGoneRefusal()
// (lib.js) finds it and hooks every answer, as it does in the app
// .abortSignal(signal), as supabase-js has it: once the signal aborts, the call answers at once the way the real client
// does (an AbortError with status 0), whether or not its own answer ever comes. window.__aborts counts them.
const ABORTED = () => ({ data: null, error: { message: 'AbortError: signal is aborted without reason', details: '', hint: '', code: '20' }, count: null, status: 0, statusText: '' });
// window.__hold = { name: true } (or a number: the next n calls) holds the answers of that function or table back until
// window.__release(name) lets them go, like a slow connection the test controls (ticket 39). window.__heldSeen counts
// the calls held, by name.
const held = {};
window.__release = name => { const l = held[name] || []; delete held[name]; if (window.__hold) delete window.__hold[name]; l.forEach(go => go()); return l.length; };
const Builder = {
  then(res, rej) {
    const sig = this._signal, key = this._hold;
    let go = this._go();
    if (key && hangs(window.__hold, key)) { const g = go; window.__heldSeen = Object.assign(window.__heldSeen || {}, { [key]: ((window.__heldSeen || {})[key] || 0) + 1 });
      go = new Promise(r => (held[key] = held[key] || []).push(r)).then(() => g); }
    if (!sig) return go.then(res, rej);
    const stop = new Promise(r => { const f = () => { window.__aborts = (window.__aborts || 0) + 1; r(ABORTED()); };
      if (sig.aborted) f(); else sig.addEventListener('abort', f, { once: true }); });
    return Promise.race([go, stop]).then(res, rej);
  },
  abortSignal(sig) { this._signal = sig; return this; }
};
// window.__rpcHang = { fn: true } (or a number: the next n calls) and window.__tableHang = { table: … } never answer
// that call, like a stalled connection; only an abort ends it
const hangs = (o, k) => { const v = (o || {})[k]; if (!v) return false; if (typeof v === 'number') o[k] = v - 1; return true; };
const never = () => new Promise(() => {});
const answer = (pr, hold) => Object.assign(Object.create(Builder), { _go: () => pr, _hold: hold });
// profiles.handle is unique whatever its capitals: a save with another member's handle is refused (own = the row being changed)
const HANDLE_TAKEN = { code: '23505', message: 'duplicate key value violates unique constraint' };
const handleTaken = (r, own) => !!(r && r.handle) && (S.tables.profiles || []).some(x => x !== own && String(x.handle || '').toLowerCase() === String(r.handle).toLowerCase());
// profile_story (new-look 82): one row per member, read and saved by that member only (the table's own rule). The database
// trims an answer, keeps an empty one as null, refuses more than 300 characters, and sets a tick's time itself. A test
// makes its read fail with __readFail, holds it with __hold, makes the save fail with window.__upsertFail = { profile_story:
// true } (or a number), and holds the save with __hold = { 'save profile_story': true }.
function storySave(r) {
  (window.__writes = window.__writes || []).push({ table: 'profile_story', op: 'upsert', r });
  if (hangs(window.__upsertFail, 'profile_story')) return { message: 'network' };
  if (!S.session || r.id !== S.session.user.id) return { code: '42501', message: 'new row violates row-level security policy for table "profile_story"' };
  const row = { ...r };
  for (const k of ['good_at', 'how_got_good']) if (k in r) { row[k] = (row[k] || '').trim() || null; if (row[k] && [...row[k]].length > 300) return { code: '23514', message: 'new row violates check constraint' }; }
  const T = (S.tables.profile_story = S.tables.profile_story || []), old = T.find(x => x.id === r.id);
  if (old) Object.assign(old, row); else T.push({ good_at: null, how_got_good: null, good_at_show: false, how_got_good_show: false, ...row });   // a column not sent stays, or starts as the table has it
  return null;
}
// remove() answers as Storage does: the files it took, and an empty list with no error when it took none (not allowed,
// or not there). A member takes from their own folder, an admin any. window.__storageGone lists what was taken.
// window.__removeFail = true (or a number: the next n calls) answers with an error, window.__removeNone the same way with an
// empty list and the file still there, window.__removeLost takes the file and loses the answer; __hold = { 'storage remove': 1 }
// is a slow one.
function storageRemove(paths) {
  (window.__writes = window.__writes || []).push({ table: 'storage', op: 'remove', r: paths.slice() });
  const no = () => Promise.resolve({ data: null, error: { name: 'StorageUnknownError', message: 'Failed to fetch' } });
  if (hangs(window, '__removeFail')) return no();
  if (hangs(window, '__removeNone')) return Promise.resolve({ data: [], error: null });
  const gone = (window.__storageGone = window.__storageGone || []), uid = S.session && S.session.user.id;
  const took = paths.filter(p => !gone.includes(p) && (p.startsWith('u/' + uid + '/') || S.rpc.am_i_admin));
  gone.push(...took);
  return hangs(window, '__removeLost') ? no() : Promise.resolve({ data: took.map(name => ({ name })), error: null });
}
// list() gives a folder's files as Storage does: the last part of the name, an id, its times; an empty list for a folder
// the caller may not see. S.files holds them, by whole path; window.__listFail = true (or a number) answers with an error.
function storageList(folder, o) {
  (window.__lists = window.__lists || []).push(folder);
  if (hangs(window, '__listFail')) return Promise.resolve({ data: null, error: { name: 'StorageUnknownError', message: 'Failed to fetch' } });
  const uid = S.session && S.session.user.id, may = folder === 'u/' + uid || (S.rpc.am_i_admin && folder.startsWith('u/'));
  const rows = !may ? [] : (S.files || []).filter(f => f.path.startsWith(folder + '/') && !(window.__storageGone || []).includes(f.path));
  rows.sort((a, b) => String(a.created_at).localeCompare(String(b.created_at)));
  return Promise.resolve({ data: rows.slice(0, (o && o.limit) || 100).map(f => ({ id: 'f' + f.path, updated_at: f.created_at, ...f, path: undefined, name: f.path.split('/').pop() })), error: null });
}
// New-look 65c: public.cities, some of the main ones and one that isn't, unless a test gives its own (an empty list: none).
// Members read five of its columns (20261231103158_cities_read_columns.sql).
const CITY_READS = ['id', 'name', 'region', 'country_code', 'main'];
if (S.tables && !S.tables.cities) S.tables.cities = [['Adelaide', 'AU'], ['Auckland', 'NZ'], ['Bogotá', 'CO'], ['Buenos Aires', 'AR'], ['Hong Kong', 'HK'], ['Lima', 'PE'], ['London', 'GB'],
  ['Los Angeles', 'US'], ['Melbourne', 'AU'], ['Mexico City', 'MX'], ['New York City', 'US'], ['Osaka', 'JP'], ['São Paulo', 'BR'], ['Seoul', 'KR'], ['Singapore', 'SG'], ['Tokyo', 'JP'],
  ['Washington DC', 'US'], ['Wellington', 'NZ'], ['Zztown', 'NZ', null]].map(([name, country_code, main = true]) => ({ id: 'city-' + name, name, region: null, country_code, main, osm_type: 'R', osm_id: null }));
// private.city_link on profiles (20261226191221_cities_main.sql): what a save of `set` makes of a row's city, link and country
function cityLink(old, set) {
  if (!['city', 'city_id'].some(k => k in set)) return null;
  const list = S.tables.cities || [], now = { city: null, city_id: null, ...old, ...set }, had = old.city_id ?? null;
  const given = now.city_id != null && now.city_id !== had && list.find(c => c.id === now.city_id);
  if (given) return { city: given.name, city_id: given.id, country_code: given.country_code };
  if (now.city_id != null && now.city === (old.city ?? null)) return null;
  const hits = list.filter(c => c.main && c.name.toLowerCase() === String(now.city ?? '').trim().toLowerCase()), c = hits.length === 1 ? hits[0] : null;
  return { city_id: c && c.id, country_code: c && c.country_code };
}
((S.tables || {}).profiles || []).forEach(p => { if (!('city_id' in p)) Object.assign(p, cityLink({}, { city: p.city ?? null })); });   // the rows from before were matched the same way
function q(table) {
  // window.__fromCalls lists every table request by name, as window.__rpcs lists the functions (review-fixes 23 counts
  // the requests one action makes)
  (window.__fromCalls = window.__fromCalls || []).push(table);
  let rows = (S.tables[table] || (table === 'industry_roles' ? ROLE_LIST : [])).slice(); if (table === 'profiles' && S.heldMembers) rows = rows.filter(r => !S.heldMembers.includes(r.id));   // a name to everyone else
  let pending = null, err = null, del = null, head = false;
  // hidden events 06: a hidden event the caller can't read, and its RSVPs, organizers and invites, aren't there
  if (table === 'events') rows = rows.filter(r => readsEvent(r));
  else if (table === 'event_series') rows = rows.filter(r => readsSeries(r));   // hidden events 05
  else if (table === 'profile_story') rows = rows.filter(r => S.session && r.id === S.session.user.id);
  else if (EVENT_ROWS.includes(table)) rows = rows.filter(r => !hiddenFrom(r.event_id));
  // window.__tableFail = { table: true } makes calls on that table fail (a number: the next n calls only)
  if (hangs(window.__tableFail, table)) err = { message: 'network' };
  if (holdRefuses(table)) err = HOLD;
  if (goneFor(table)) err = GONE;   // S.gone: the signed-in account was deleted, so the database's gate refuses every call
  const hung = hangs(window.__tableHang, table);
  const PK = { rsvps: ['event_id', 'profile_id'] };
  const api = Object.assign(Object.create(Builder), { _hold: table,
    // select(cols, { count: 'exact', head: true }) answers with a count and no rows; window.__countFail makes it fail
    // window.__readFail = { table: true } makes only reads (select) of that table fail; a write still goes through, an update that asks for its row back too
    select(c, o) { if (!pending && hangs(window.__readFail, table)) err = err || { message: 'network' };
      if (table === 'cities' && !String(c || '*').split(',').every(k => CITY_READS.includes(k.trim()))) err = err || { code: '42501', message: 'permission denied for table cities' }; if (o && o.head) { head = true; if (window.__countFail) err = { message: 'network' }; } return api; }, eq(k, v) { if (del) del.where[k] = v; rows = rows.filter(r => r[k] === v); return api; },
    in(k, vs) { rows = rows.filter(r => vs.includes(r[k])); return api; }, is(k, v) { rows = rows.filter(r => (r[k] ?? null) === v); return api; }, gte() { return api; },
    order() { return api; }, lt() { return api; }, // as the database reads it: % (or *) is any letters, _ is any one, and a backslash makes the next one itself
    ilike(k, v) { const like = new RegExp('^' + v.replace(/\*/g, '%').replace(/\\[^]|[^]/g, c => c === '%' ? '[^]*' : c === '_' ? '[^]' : c.slice(-1).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')) + '$', 'i'); rows = rows.filter(r => like.test(String(r[k]))); return api; },
    limit() { return api; }, range(a, b) { rows = rows.slice(a, b + 1); return api; },
    maybeSingle() { if (hung) return answer(never()); if (err) return answer(Promise.resolve({ data: null, error: err }), table); return answer(Promise.resolve({ data: rows[0] ? JSON.parse(JSON.stringify(rows[0])) : null, error: null }), table); },   // a copy, as the real client gives
    // window.__slow = { table: ms } holds that table's single() reply back, like a slow connection
    single() { const res = err && err.code ? { data: null, error: err } : { data: rows[0] || null, error: null }, ms = (window.__slow || {})[table]; return answer(ms ? new Promise(r => setTimeout(() => r(res), ms)) : Promise.resolve(res), table); },
    insert(r) { (window.__writes = window.__writes || []).push({ table, op: 'insert', r });
      // window.__refuse = { table: true } refuses an insert or an update there, nothing stored
      if (hangs(window.__refuse, table)) { err = { code: '08006', message: 'network' }; return api; }
      if (window.__failNext > 0) { window.__failNext--; err = { message: 'network' }; return api; }
      // the daily request limit's trigger (tickets 15 and 16): a request inserted straight into connections counts too
      // "rsvp yourself" (20261221045728_hidden_events_follow.sql): never on a hidden event the caller can't read
      if (table === 'rsvps' && r && hiddenFrom(r.event_id)) { err = { code: '42501', message: 'new row violates row-level security policy for table "rsvps"' }; return api; }
      if (table === 'events' && (err = eventRefused(r, r, true))) return api;
      if (table === 'event_series' && (err = seriesRefused(r))) return api;
      // "become a regular": only of a series the caller can read (hidden events 05)
      if (table === 'series_regulars' && r && !readsSeries((S.tables.event_series || []).find(s => s.id === r.series_id))) { err = { code: '42501', message: 'new row violates row-level security policy for table "series_regulars"' }; return api; }
      if (table === 'connections' && S.requests) { if (S.requests.used >= 20) { err = { code: 'FS429', message: 'daily request limit', details: S.requests.resets_at || null }; return api; } S.requests.used++; }
      if (PK[table] && (S.tables[table] || []).some(x => PK[table].every(k => x[k] === r[k]))) { err = { code: '23505', message: 'duplicate key' }; return api; }
      if (table === 'profiles' && handleTaken(r)) { err = HANDLE_TAKEN; return api; }
      (S.tables[table] = S.tables[table] || []).push(Object.assign({ id: table === 'offline_contacts' ? crypto.randomUUID() : 'new-' + Math.random() }, r, table === 'profiles' ? cityLink({}, r) : null)); rows = [S.tables[table].at(-1)];
      // window.__lost = { table: true } (or a number): it's stored, and no answer comes back
      if (hangs(window.__lost, table)) err = { message: 'network' };
      // like the database's trigger: whoever makes a business is its admin
      if (table === 'businesses' && r.created_by) (S.tables.business_members = S.tables.business_members || []).push({ business_id: rows[0].id, profile_id: r.created_by, role: 'admin' });
      return api; },
    update(r) { r = r && Object.fromEntries(Object.entries(r).filter(([, v]) => v !== undefined));   // as JSON sends it: an undefined value isn't sent
      (window.__writes = window.__writes || []).push({ table, op: 'update', r }); if (hangs(window.__refuse, table)) { err = { code: '08006', message: 'network' }; return api; } pending = r; if (r && Object.prototype.hasOwnProperty.call(r, 'id')) { window.__badUpdate = table; console.error('update sends id on ' + table); } return api; }, upsert(r) {
      if (table === 'profile_story') return answer(Promise.resolve({ error: storySave(r) }), 'save profile_story');
      // window.__upsertFail = { table: true } (or a number: the next n) refuses the save: it was sent, and nothing is stored
      if (hangs(window.__upsertFail, table)) { (window.__writes = window.__writes || []).push({ table, op: 'upsert', r }); return answer(Promise.resolve({ error: { message: 'network' } })); }
      let a = Array.isArray(r) ? r : [r]; const T = (S.tables[table] = S.tables[table] || []);
      // contact_notes has one row for each owner and contact
      if (table === 'conversation_links') { a.filter(x => !T.some(y => ['conversation_id', 'kind', 'target'].every(k => x[k] === y[k]))).forEach(x => T.push(x)); a = []; }   // one row for each, and one that's there stays as it is
      a.forEach(x => { const old = table === 'contact_notes' ? T.find(y => y.contact === x.contact && (y.owner ?? x.owner) === x.owner) : x && x.id != null && T.find(y => y.id === x.id); if (old) Object.assign(old, x, table === 'profile_private' && old.birth_year ? { birth_day: old.birth_day, birth_month: old.birth_month, birth_year: old.birth_year } : null); else T.push(x); });   // by id, as the database does; a date of birth with its year stays (birth_date_lock)
      (window.__writes = window.__writes || []).push({ table, op: 'upsert', r }); return answer(Promise.resolve({ error: null }), 'save ' + table); }, delete() { del = { table, op: 'delete', where: {} }; del.r = del.where; (window.__writes = window.__writes || []).push(del);
      if (window.__failNextDelete) { window.__failNextDelete = false; err = { message: 'network' }; }   // the next delete fails, once
      return api; },
    _go() { if (hung) return never();
      if (pending && !err && VERSIONED.includes(table) && rows.some(x => staleSave(x, pending))) err = { code: 'FS409', message: 'changed since it was opened' };
      if (pending && !err && table === 'profiles' && rows.some(x => handleTaken(pending, x))) err = HANDLE_TAKEN;
      if (pending && !err && table === 'events') err = rows.map(x => eventRefused(Object.assign({}, x, pending), pending, false, x)).find(Boolean) || null;
      if (pending && !err && table === 'event_series') {
        err = rows.map(x => seriesRefused(Object.assign({}, x, pending))).find(Boolean) || null;
        // a save that moves or clears the end date brings an ended series back (trigger series_end_undone)
        if (!err) rows.forEach(x => { if (x.ended_at && 'ends_on' in pending && (pending.ends_on ?? null) !== (x.ends_on ?? null)) x.ended_at = null; });
      }
      const before = pending && table === 'work_emails' ? rows.map(x => ({ ...x })) : null;
      if (pending && !err) rows.forEach(x => Object.assign(x, pending, table === 'profiles' ? cityLink(x, pending) : null, VERSIONED.includes(table) ? { rev: nextRev(x, pending) } : null));
      if (pending && !err && before) rows.forEach((x, i) => workRoleKept(x, before[i]));
      if (pending && !err && table === 'profiles') rows.forEach(x => pickKept(x, 'roles'));
      // 20261220213032_guest_list_event_owned.sql: deleting a contact who is a guest of an event works; the guest stays on
      // the event's list (S.tables.guest_invites) with the contact forgotten (ON DELETE SET NULL)
      if (del && !err && table === 'offline_contacts')
        (S.tables.guest_invites || []).forEach(g => { if (rows.some(r => r.id === g.offline_id)) g.offline_id = null; });
      if (del && !err && table === 'work_emails') S.tables.work_emails = S.tables.work_emails.filter(x => !rows.includes(x));   // gone, as in the database
      if (del && !err && ['conversations', 'conversation_links'].includes(table)) S.tables[table] = (S.tables[table] || []).filter(x => !rows.includes(x));
      if (head) return Promise.resolve({ data: null, count: err ? null : rows.length, error: err });
      return Promise.resolve({ data: err ? null : rows, error: err }); }
  });
  return api;
}
// One page of a list, the way the *_page admin functions return it: { counts, total, rows }.
function pageOf(all, a, statusOf, statuses, def, text, sorts, filter, extra, defSort) {
  let x = all.slice();
  const q = (a.p_q || '').toLowerCase().trim();
  if (q) x = x.filter(r => text(r).toLowerCase().includes(q));
  if (filter) x = filter(x);
  const counts = { all: x.length }; statuses.forEach(k => { counts[k] = x.filter(r => statusOf(r) === k).length; });
  const st = a.p_status || a.p_tab || def;
  const list = st === 'all' || !statuses.length ? x : x.filter(r => statusOf(r) === st);
  const key = sorts[a.p_sort] || sorts[defSort || 'created_at'] || (() => ''), dir = (a.p_dir || 'desc') === 'asc' ? 1 : -1;
  list.sort((p, r) => String(key(p) ?? '').localeCompare(String(key(r) ?? '')) * dir);
  const off = a.p_offset || 0, lim = a.p_limit || 50;
  return Object.assign({ counts, total: list.length, rows: list.slice(off, off + lim) }, extra || {});
}
// Business contacts and notes: your role on a business's team, a row on its list (by id, or the id it had before its
// first note), its notes, and a note in the shape business_notes_list() returns
const bizRole = (biz, uid = S.session && S.session.user.id) => ((S.tables.business_members || []).find(m => m.business_id === biz && m.profile_id === uid) || {}).role || null;
// Hidden events 11: private.address_member, whose address this is: the signed-in member's sign-in address
// (S.session.user.email; the stub holds no one else's), then a confirmed work email (work_emails), else null.
function addressMember(email) {
  const low = s => (s || '').trim().toLowerCase(), e = low(email), u = S.session && S.session.user;
  if (!e) return null;
  return u && low(u.email) === e ? u.id : ((S.tables.work_emails || []).find(w => low(w.email) === e) || {}).profile_id || null;
}
// ...and found by email, as private.found_by_email answers (20261231030746_find_three_choices.sql): the switch is on, and the
// choice isn't "Nobody"
function foundByEmail(email) {
  const id = addressMember(email), p = id && (S.tables.profiles || []).find(x => x.id === id);
  return p && p.find_level !== 'nobody' && p.find_by_email === true ? id : null;
}
// ---- Hidden events 06: who reads a hidden event, as private.can_see_event answers (20261222031033_hidden_event_settings.sql) ----
// An event in S.tables.events with visibility 'hidden' is read only by a signed-in member who is invited to it
// (event_invites), going or maybe (rsvps), one of its organizers (event_organizers; the stub doesn't model an organizer
// who left the team losing their place), an admin or team member of its own business (business_members), or, on a night
// of a series that is itself hidden (event_series.visibility), a regular (series_regulars) or someone invited to any
// night of it; a hidden night of any other series has only its own readers. Signed out: no hidden event. Every
// other event reads as before. Table reads of events drop the rest, and reads of rsvps, event_organizers and
// event_invites drop their rows; an rsvp inserted on one is refused with 42501, as "rsvp yourself" refuses it (an update
// finds no row, as the database's does). public_event and public_business, when a test doesn't give them, answer from
// the tables the same way. Not modelled: the email guest who joined through their own invite link, outside a hidden series
// (two cases are open with Tim), and app admins (they get nothing extra, so there's nothing to model). S.reader and a test's own
// S.rpc.public_event (hidden events 03, hiddenEvent() below) work as before and ask none of this.
const EVENT_ROWS = ['rsvps', 'event_organizers', 'event_invites'];
function readsEvent(e, uid = S.session && S.session.user && S.session.user.id) {
  if (!e || e.visibility !== 'hidden') return true;
  if (!uid) return false;
  const T = S.tables, mine = r => r.profile_id === uid;
  if ((T.event_invites || []).some(i => i.event_id === e.id && mine(i))) return true;
  if ((T.rsvps || []).some(r => r.event_id === e.id && mine(r) && ['going', 'maybe'].includes(r.status))) return true;
  if ((T.event_organizers || []).some(o => o.event_id === e.id && mine(o))) return true;
  if (e.business_id && ['admin', 'team'].includes(bizRole(e.business_id, uid))) return true;
  return hiddenSeries(e.series_id) && ofSeries(e.series_id, uid);
}
// A series' own people: its regulars, and anyone invited to any night of it, in the app (event_invites) or as an email
// guest who joined through their invite (guest_invites, by the sign-up or door that recorded it: signups with the
// profile's joined_signup, signup_doors)
function ofSeries(id, uid) {
  const T = S.tables, mine = r => r.profile_id === uid;
  return (T.series_regulars || []).some(r => r.series_id === id && mine(r)) || invitedToSeries(id, uid);
}
function invitedToSeries(id, uid) {
  const T = S.tables, mine = r => r.profile_id === uid;
  const nights = new Set((T.events || []).filter(n => n.series_id === id).map(n => n.id));
  if ((T.event_invites || []).some(i => nights.has(i.event_id) && mine(i))) return true;
  const signup = ((T.profiles || []).find(p => p.id === uid) || {}).joined_signup;
  const joined = [...(T.signups || []).filter(s => signup && s.id === signup), ...(T.signup_doors || []).filter(d => d.member_id === uid)].map(x => x.guest_invite_id).filter(Boolean);
  return (T.guest_invites || []).some(g => nights.has(g.event_id) && joined.includes(g.id));
}
// Hidden events 05: who reads a series' row, as private.can_see_series answers. One that isn't hidden: every member. A
// hidden one: its business's admins and team, and its own people (above). Decided from the series' own visibility, never
// from its nights: going to, or organizing, one night gives that night only. A series not in the tables is never hidden
// here (as with events).
function readsSeries(s, uid = S.session && S.session.user && S.session.user.id) {
  if (!s || s.visibility !== 'hidden') return true;
  if (!uid) return false;
  return ['admin', 'team'].includes(bizRole(s.business_id, uid)) || ofSeries(s.id, uid);
}
// Hidden events 09: leaving a team, or being removed, takes that member's "regular" ticks off the business's series that are
// hidden now, except one they hold an invite to
function clearTicks(biz, uid) {
  const T = S.tables, gone = (T.event_series || []).filter(s => s.business_id === biz && s.visibility === 'hidden' && !invitedToSeries(s.id, uid)).map(s => s.id);
  if (gone.length) T.series_regulars = (T.series_regulars || []).filter(r => !(r.profile_id === uid && gone.includes(r.series_id)));
}
// Hidden events 10: `rev` on events and event_series counts a row's changes, kept by the database (null until the first).
// A save that names a rev the row doesn't have is refused; one that doesn't send rev never is. A save that changes nothing,
// or only the host, doesn't count. To change a row as someone else while a form is open, a test updates it through a
// client of its own, with no rev.
const VERSIONED = ['events', 'event_series'];
const staleSave = (x, set) => 'rev' in set && (set.rev ?? null) !== (x.rev ?? null);
// a value as the database would hold it: the same moment, time of day or json written another way is no change
const stored = (k, v) => v == null ? null : /_at$/.test(k) ? +new Date(v) : /_time$/.test(k) ? String(v).slice(0, 5)
  : typeof v === 'object' ? JSON.stringify(v, (_, o) => o && typeof o === 'object' && !Array.isArray(o) ? Object.fromEntries(Object.entries(o).sort()) : o) : v;
const nextRev = (x, set) => Object.keys(set).some(k => !['rev', 'host_id', 'search_text'].includes(k) && stored(k, set[k]) !== stored(k, x[k])) ? (x.rev ?? 0) + 1 : x.rev ?? null;
const hiddenSeries = id => !!id && (S.tables.event_series || []).some(s => s.id === id && s.visibility === 'hidden');
// What the database refuses when an event is saved as hidden (20261222031033_hidden_event_settings.sql and
// 20261221044334_hidden_events_helper.sql), or null. `row`: the row as it would be; `set`: the columns sent. A night of a
// series that isn't hidden must be detached (trigger events_hidden_night_detached); a hidden event has a business (check
// events_hidden_has_business); a new one is made by an admin of it (the insert rule; the stub asks it of hidden ones only).
// Hidden events 09: who sees an event that is hidden before or after an update (`old`: the row as it was) is changed only by
// an admin of its business (trigger events_who_sees_admin_only). A null email_guests means true; an unchanged value passes.
function eventRefused(row, set, isNew, old) {
  const hidden = !!row && row.visibility === 'hidden', uid = S.session && S.session.user && S.session.user.id;
  if (hidden && row.series_id && !row.detached && !hiddenSeries(row.series_id) && (isNew || ['visibility', 'detached', 'series_id'].some(k => k in set)))
    return { code: 'P0001', message: 'a hidden night of a series that is not hidden must be detached' };
  if (old && uid && (hidden || old.visibility === 'hidden') && bizRole(old.business_id) !== 'admin'
    && (row.visibility !== old.visibility || (row.email_guests === false) !== (old.email_guests === false)))
    return { code: '42501', message: 'only an admin changes who sees a hidden event' };
  if (!hidden) return null;
  if (isNew && row.business_id && bizRole(row.business_id) !== 'admin') return { code: '42501', message: 'new row violates row-level security policy for table "events"' };
  if (!row.business_id) return { code: '23514', message: 'new row for relation "events" violates check constraint "events_hidden_has_business"' };
  return null;
}
// Review-fixes 65: no series ends before its first night (check event_series_check)
const seriesRefused = row => row && row.ends_on && row.starts_on && row.ends_on < row.starts_on
  ? { code: '23514', message: 'new row for relation "event_series" violates check constraint "event_series_check"' } : null;
// private.can_manage_event: S.rpc.can_i_manage_event when a test gives it, else an admin of the event's business or its organizer
function managesEvent(id) {
  const uid = S.session && S.session.user && S.session.user.id, e = (S.tables.events || []).find(x => x.id === id);
  if (!uid || !id) return false;
  if ('can_i_manage_event' in S.rpc) return !!S.rpc.can_i_manage_event;
  return !!e && ((e.business_id ? bizRole(e.business_id) === 'admin' : e.host_id === uid) || (S.tables.event_organizers || []).some(o => o.event_id === id && o.profile_id === uid));
}
// an event held in the tables that the caller can't read (an id not in the tables is never hidden here)
const hiddenFrom = id => { const e = id && (S.tables.events || []).find(x => x.id === id); return !!e && !readsEvent(e); };
const bizRow = (biz, id) => ((S.bizContacts || {})[biz] || []).find(r => r.id === id || r._was === id) || null;
// today on this device, as YYYY-MM-DD (the database's current_date, near enough for the tests)
const localDay = () => { const x = new Date(); return new Date(x.getTime() - x.getTimezoneOffset() * 60000).toISOString().slice(0, 10); };
const bizNotes = biz => { S.bizNotes = S.bizNotes || {}; return (S.bizNotes[biz] = S.bizNotes[biz] || []); };
function noteJson(biz, n) {
  const uid = S.session && S.session.user.id, p = (S.tables.profiles || []).find(x => x.id === n.author_id);
  return { id: n.id, noted_on: n.noted_on, body: n.body, author_id: p ? n.author_id : null, author_name: p ? [p.first_name, p.last_name].filter(Boolean).join(' ') : null,
    created_at: n.created_at, can_delete: n.author_id === uid || bizRole(biz) === 'admin' };
}
// list_add on a business list records who went on its list (T.business_contacts), as private.business_contacts_record
// does: a member, or one of your own contacts not on the app with a copy of the name and email, nothing else. A live
// 'guest' row for the same contact (made for a note) becomes the 'list' row; a contact whose email is already on the
// list (or already there) is skipped; one with neither name nor email is never recorded.
function bizRecord(g, member, oc) {
  const T = S.tables, uid = S.session && S.session.user.id, list = T.business_contacts = T.business_contacts || [];
  const live = c => c.business_id === g.business_id && !c.removed_at, at = new Date().toISOString();
  if (member && !list.some(c => live(c) && c.member_id === member)) {
    const c = { id: 'bc-' + Math.random().toString(36).slice(2), business_id: g.business_id, member_id: member, how: 'list', added_by: uid, added_at: at, via_list: g.id, removed_at: null };
    list.push(c); bizListed(g, c);
  }
  if (!oc || oc.owner !== uid) return;
  const name = (oc.name || '').trim(), email = (oc.email || '').trim() || null;
  const emailTaken = c => !!email && !c.member_id && !!c.email && c.email.toLowerCase() === email.toLowerCase();
  const guest = list.find(c => live(c) && c.offline_id === oc.id && c.how === 'guest');
  if (guest) { if (!list.some(c => live(c) && c !== guest && emailTaken(c))) { Object.assign(guest, { how: 'list', email, added_by: uid, added_at: at, via_list: g.id }); bizListed(g, guest); } return; }
  if ((name || email) && !list.some(c => live(c) && !c.member_id && (c.offline_id === oc.id || emailTaken(c)))) {
    const c = { id: 'bc-' + Math.random().toString(36).slice(2), business_id: g.business_id, offline_id: oc.id, name: oc.name || oc.email, email: oc.email || null, how: 'list', added_by: uid, added_at: at, via_list: g.id, removed_at: null };
    list.push(c); bizListed(g, c);
  }
}
// A stored row shows on the business's list the way business_contacts_table() reads it (S.bizContacts[businessId], the
// store the stub's list reads): an "added" link with who and when, on their existing row or a new one.
function bizListed(g, c) {
  const T = S.tables, all = S.bizContacts = S.bizContacts || {}, list = all[g.business_id] = all[g.business_id] || [];
  const nm = p => p ? [p.first_name, p.last_name].filter(Boolean).join(' ') : null;
  const by = (T.profiles || []).find(p => p.id === c.added_by);
  const added = { type: 'added', by_id: by ? c.added_by : null, by_name: nm(by), at: c.added_at, how: 'list', via_list: { id: g.id, name: g.name }, import: null };
  let r = list.find(x => c.member_id ? x.id === c.member_id : (x.id === c.id || x._offline_id === c.offline_id));
  if (!r) {
    const p = c.member_id && (T.profiles || []).find(x => x.id === c.member_id) || {};
    r = c.member_id
      ? { id: c.member_id, kind: 'member', handle: p.handle || null, first_name: p.first_name || null, last_name: p.last_name || null, name: nm(p) || '', aka: null, roles: p.roles || null,
          city: p.city || null, avatar_path: null, business: null, business_handle: null, email: null, email_hidden: true, since: c.added_at, links: [], notes: 0, left: false, can_add: true, stopped: false, invitable: true }
      : { id: c.id, kind: 'not_on_app', handle: null, first_name: null, last_name: null, name: c.name, aka: null, roles: null, city: null, avatar_path: null, business: null,
          business_handle: null, email: c.email, email_hidden: !c.email, since: c.added_at, links: [{ type: 'not_on_app' }], notes: 0, left: false, can_add: false, stopped: false, invitable: false, _offline_id: c.offline_id };
    list.push(r);
  }
  // already shown as added (a stored row the test gave directly): the database would have kept that row as it was
  if ((r.links || []).some(l => l.type === 'added')) return;
  if (!c.member_id) r.email = c.email;
  const links = (r.links || []).filter(l => l.type !== 'added'), i = links.findIndex(l => l.type === 'not_on_app');
  links.splice(i < 0 ? links.length : i, 0, added);
  r.links = links;
}
// Plans (new-look 81): the keys in order, a person's newest row, and a new row carrying over what it doesn't say
const PLANS = ['free', 'tier1', 'tier2', 'tier3', 'team'];
const newestPlan = id => (S.memberPlans || []).filter(m => m.profile_id === id).pop() || null;
function addPlan(id, set) {
  const row = Object.assign({ profile_id: id, plan: null, how: null, from: new Date().toISOString(), until: null, extra_businesses: 0, extra_team_places: 0 },
    newestPlan(id), set, { set_by: null, set_at: new Date().toISOString() });
  (S.memberPlans = S.memberPlans || []).push(row);
  return row;
}
// PostgREST's answer when a function (or that set of arguments) doesn't exist
const noFn = fn => ({ __error: { code: 'PGRST202', message: `Could not find the function public.${fn} in the schema cache` } });
// Ticket 07 (review fixes): the fake knows a function only if the test answers it (S.rpc), `derived` below works it
// out, or it is on this list: real public functions (each made in supabase/migrations/ and not dropped since) that
// answer nothing unless a test gives an answer. Any other name gets PGRST202, as the real database answers, so a
// misspelled or missing function fails a screen test. Add a name here only once its migration exists.
const KNOWN = new Set([
  'admin_email_block_clear', 'admin_feedback_set', 'admin_feedback_tag', 'admin_feedback_tag_edit', 'admin_member_roles',
  'admin_set_role', 'admin_stats', 'admin_stats_file', 'admin_taste_makers', 'admin_wire_business_suggest', 'admin_wire_claim_decide', 'admin_wire_counts',
  'admin_wire_cover', 'admin_wire_cover_set', 'admin_wire_covers_past', 'admin_wire_decide', 'admin_wire_item', 'admin_wire_publish',
  'admin_wire_set_auto_publish', 'admin_wire_set_weekly', 'admin_wire_take_down', 'am_i_approved', 'board_bell', 'board_bell_person', 'board_create',
  'board_decide', 'board_fav', 'board_hide', 'board_invite', 'board_invite_answer', 'board_leave', 'board_library', 'board_mark_answer',
  'board_mark_useful', 'board_members_list', 'board_mention_check', 'board_mention_search', 'board_pin', 'board_post', 'board_post_create',
  'board_posts_page', 'board_reply_create', 'board_report', 'board_reports_list', 'board_request_join', 'board_requests_page', 'board_set_business',
  'board_set_moderator', 'board_tag_suggest', 'board_update', 'board_view', 'business_audience_address_new', 'business_audience_address_new_code',
  'business_audience_address_off', 'business_audience_address_set', 'business_boards', 'business_follower_cities', 'business_follower_count',
  'business_inbox_handle', 'business_inbox_note', 'business_inbox_page', 'business_network', 'business_types_set', 'business_wire_set_downloads',
  'business_wire_set_look', 'business_wire_settings', 'business_wire_summary', 'businesses_listing_me', 'can_i_manage_event', 'check_in',
  'common_connections', 'connect_by_card', 'contact_emails', 'contact_tag_set', 'email_choice_set', 'email_choices', 'email_confirm', 'email_stop',
  'event_insights', 'event_invite_people', 'event_invite_stats', 'events_together', 'feedback_notices', 'feedback_notices_seen', 'former_members',
  'guest_invite_view', 'guest_rsvp', 'help_anon_read', 'help_missed', 'introduce', 'invite_clicked', 'invite_opened_in_app', 'invite_to_event', 'log_activity',
  'boards_together', 'member_work', 'my_admin_businesses', 'my_boards', 'my_contact_dates', 'my_email_prefs', 'my_feedback', 'my_invites', 'my_network', 'my_signup',
  'my_wire_following', 'other_roles_of', 'pass_on_card', 'public_business', 'public_event', 'search_all', 'search_v2', 'send_feedback', 'series_regular_count',
  'set_email_kind', 'set_email_snooze', 'set_my_timezone', 'wire_audience_count', 'wire_business_promos', 'wire_claim_answer', 'wire_claim_confirm',
  'wire_claim_not_us', 'wire_claim_page', 'wire_claim_preview', 'wire_claim_start', 'wire_claim_withdraw', 'wire_cover_now', 'wire_disco_answer',
  'wire_event', 'wire_feed', 'wire_follow_set', 'wire_issue', 'wire_my_promos', 'wire_prefs_get', 'wire_prefs_set', 'wire_promo', 'wire_promo_edit',
  'wire_promo_new', 'wire_promo_people', 'wire_promo_publish', 'wire_promo_save', 'wire_promo_sender', 'wire_promo_stats', 'wire_promo_unavailable',
  'wire_promo_withdraw', 'wire_react', 'wire_say_more', 'wire_sender_stats', 'wire_share', 'wire_stats_export'
]);
const knows = name => Object.prototype.hasOwnProperty.call(S.rpc, name) || Object.prototype.hasOwnProperty.call(derived, name) || KNOWN.has(name);
const readsReports = () => { const s = derived.admin_status(); return s.unlocked && s.kind === 'super'; };
const raised = (message, code) => ({ __error: { code: code || 'P0001', message } });
const keptRow = x => ({ kind: x.kind, id: x.id, about: x.about || x.email, reason: null, from: '', sent_at: x.sent_at, status: x.kind === 'kept' ? null : x.done ? 'done' : 'open', new: x.kind === 'joined' && !x.opened && !x.done, on_hold: true, hold_message: null });
const joinedNow = id => (S.kept || []).find(x => x.kind === 'joined' && x.about_id === id);
const reportRow = x => ({ ...(S.noHolds ? {} : { kind: 'report' }), id: x.id, about: x.about, reason: x.reason, from: x.from, sent_at: x.sent_at, status: x.done ? 'done' : 'open', new: !x.opened && !x.done, ...(S.noHolds ? {} : { on_hold: !!holdOn(x.about_id), hold_message: (holdOn(x.about_id) || {}).message || null }) });
const holdOn = id => (S.holds || {})[id] || null;
// The roles store (20261231064424_roles_store.sql): the list, for a test with no S.tables.industry_roles of its own; the
// member's other roles are S.otherRoles = [{ id, role_id, words }]; and what the database keeps in step on a save.
const ROLE_LIST = [
  ['A&R', 'A&R', 'A&R'], ['Artist manager', 'アーティストマネージャー', 'Management de artistas'], ['Booking agent', 'ブッキングエージェント', 'Agente de booking'],
  ['Developer', 'デベロッパー', 'Desarrollo de software'], ['DSP pitcher', 'DSPピッチング担当', 'Pitching a DSP'], ['Film / TV composer', '映画・テレビ作曲家', 'Composición para cine y TV'],
  ['Graphic designer', 'グラフィックデザイナー', 'Diseño gráfico'], ['Label A&R', 'レーベルA&R', 'A&R de sello'], ['Label project manager', 'レーベルプロジェクトマネージャー', 'Gestión de proyectos de sello'],
  ['Mix engineer', 'ミキシングエンジニア', 'Ingeniería de mezcla'], ['Music artist', 'アーティスト', 'Artista musical'], ['Music producer', '音楽プロデューサー', 'Producción musical'],
  ['Music supervisor', 'ミュージックスーパーバイザー', 'Supervisión musical'], ['Photographer', 'フォトグラファー', 'Fotografía'], ['Playlister', 'プレイリスター', 'Curaduría de playlists'],
  ['Publicist', 'パブリシスト', 'Prensa y relaciones públicas'], ['Publishing A&R', 'パブリッシングA&R', 'A&R editorial'], ['Publishing administrator', 'パブリッシング管理担当', 'Administración editorial'],
  ['Radio DJ', 'ラジオDJ', 'DJ de radio'], ['Radio programmer', 'ラジオ編成担当', 'Programación de radio'], ['Radio promoter', 'ラジオプロモーター', 'Promoción en radio'],
  ['Session musician', 'セッションミュージシャン', 'Música de sesión'], ['Songwriter', 'ソングライター', 'Composición de canciones'], ['Sync agent / creative', 'シンクエージェント／クリエイティブ', 'Agente o creative de sync'],
  ['Talent agent', 'タレントエージェント', 'Agente de talento'], ['Topliner', 'トップライナー', 'Topliner'], ['Venue promoter', '会場プロモーター', 'Promoción de venue'],
  ['Video director', '映像ディレクター', 'Dirección de video'], ['Video editor', '映像編集者', 'Edición de video'], ['Video producer', '映像プロデューサー', 'Producción de video'],
  ['Web designer', 'ウェブデザイナー', 'Diseño web']
].map(([name_en, name_ja, name_es], i) => ({ id: 'ir' + (i + 1), name_en, name_ja, name_es }));
const roleRows = () => S.tables.industry_roles || ROLE_LIST;
const roleKey = v => String(v || '').normalize('NFKC').toLowerCase().trim().replace(/\s+/g, ' ');
const roleJson = (id, words) => { const i = id && roleRows().find(x => x.id === id);
  return String(words || '').trim() ? { role: i ? i.id : null, name: words, names: i ? { en: i.name_en, ja: i.name_ja, 'es-419': i.name_es } : null } : null; };
const rowsAt = (table, uid, biz) => (S.tables[table] || []).filter(x => x.profile_id === uid && x.business_id === biz);
// private.role_at: a work email there first, by position, then the team's. own: the member set it (a missing title_own is false, as the column's default)
const roleAt = (uid, biz, but) => {
  const mail = rowsAt('work_emails', uid, biz).filter(w => w !== but).sort((a, b) => (a.position || 0) - (b.position || 0)).map(w => ({ title: w.title, role_id: w.role_id || null, own: true }));
  return [...mail, ...rowsAt('business_members', uid, biz).map(m => ({ title: m.title, role_id: m.role_id || null, own: m.title_own === true }))].find(x => String(x.title || '').trim()) || null;
};
const pickKept = (x, words) => { if (x.role_id && !roleRows().some(i => i.id === x.role_id && i.name_en === x[words])) x.role_id = null; };
// A work email saved (was: the row before, null for a new one), as the database's two triggers do it.
// work_email_role: arriving at a business it takes a role the member set there, unless other words came in the same save.
// work_email_role_spread: then its words go to the rest of that business, a title from an invite included.
function workRoleKept(w, was) {
  const some = v => !!String(v || '').trim(), same = !was || (w.title ?? null) === (was.title ?? null), arrives = !!w.business_id && (!was || w.business_id !== was.business_id);
  let r = arrives ? roleAt(w.profile_id, w.business_id, w) : null;
  if (r && r.own && (same || !some(w.title))) Object.assign(w, { title: r.title, role_id: r.role_id });
  pickKept(w, 'title');
  if (!w.business_id) return;
  if (arrives) { if (!some(w.title) || (r && r.own && r.title === w.title)) return; }
  else if (same && (w.role_id || null) === (was.role_id || null)) return;
  rowsAt('work_emails', w.profile_id, w.business_id).forEach(x => { if (x !== w) Object.assign(x, { title: w.title, role_id: w.role_id || null }); });
  rowsAt('business_members', w.profile_id, w.business_id).forEach(x => Object.assign(x, { title: w.title, role_id: w.role_id || null, title_own: true }));
}
function roleGiven(a) {
  const words = String(a.p_words || '').trim() || null;
  if (!a.p_role === !words) return raised('a role from the list, or words', '22023');
  if (words && words.length > 120) return raised('role too long', '22001');
  const i = a.p_role && roleRows().find(x => x.id === a.p_role);
  return a.p_role && !i ? raised('no such role', '22023') : { role_id: i ? i.id : null, words: i ? i.name_en : words };
}
const otherWords = o => o.words || (roleRows().find(i => i.id === o.role_id) || {}).name_en;
const myRow = () => S.tables.profiles.find(x => x.id === S.session.user.id);
const mainRole = g => { Object.assign(myRow(), { roles: g.words, role_id: g.role_id }); S.otherRoles = (S.otherRoles || []).filter(o => roleKey(otherWords(o)) !== roleKey(g.words)); };
// Other cities (new-look 104 part 4), as 20261231093459_other_cities.sql answers. S.otherCities = { member id: [city ids] };
// S.cityAdds = { member id: how many of theirs were new to the shared list today }, ten at most.
const otherIds = () => { const u = S.session && S.session.user.id; return u && (S.otherCities = S.otherCities || {})[u] || (u ? S.otherCities[u] = [] : null); };
const otherAnswer = state => ({ state, cities: otherIds().map(id => S.tables.cities.find(c => c.id === id)).map(c => ({ id: c.id, name: c.name, region: c.region, country_code: c.country_code, main: c.main === true })) });
const otherShut = () => { const p = S.session && (S.tables.profiles || []).find(x => x.id === S.session.user.id); return !p || !!p.deleting_at; };
function otherLink(id) {
  const ids = otherIds();
  if (!ids.includes(id)) { if (ids.length >= 200) return otherAnswer('full'); ids.push(id); }
  return otherAnswer('ok');
}
// Paged functions, worked out from the fake tables when a test doesn't give them directly.
const derived = {
  my_other_cities() { return S.session ? otherAnswer('ok') : raised('not allowed', '42501'); },
  other_city_add(a) {
    if (otherShut()) return raised('not allowed', '42501');
    return S.tables.cities.some(c => c.id === a.p_city) ? otherLink(a.p_city) : raised('no such city', '22023');
  },
  other_city_add_searched(a) {
    if (otherShut()) return raised('not allowed', '42501');
    if (!['city', 'town'].includes(a.p_kind)) return raised('not a city or town', '22023');
    if (!String(a.p_name || '').trim()) return raised('a city name', '22023');
    if (!/^[A-Z]{2}$/.test(a.p_country || '')) return raised('a country code', '22023');
    if (!/^[NWR]$/.test(a.p_osm_type || '') || !(a.p_osm_id > 0)) return raised('a map id', '22023');
    const low = s => String(s || '').toLowerCase(), T = S.tables.cities, uid = S.session.user.id, adds = S.cityAdds = S.cityAdds || {};
    let c = T.find(x => x.osm_type === a.p_osm_type && x.osm_id === a.p_osm_id) || T.find(x => low(x.name) === low(a.p_name) && low(x.region) === low(a.p_region) && x.country_code === a.p_country);
    if (!c) {
      if (otherIds().length >= 200) return otherAnswer('full');
      if ((adds[uid] || 0) >= 10) return otherAnswer('limit');
      T.push(c = { id: 'city-' + a.p_osm_type + a.p_osm_id, name: a.p_name, region: a.p_region, country_code: a.p_country, main: null, osm_type: a.p_osm_type, osm_id: a.p_osm_id });
      adds[uid] = (adds[uid] || 0) + 1;
    }
    return otherLink(c.id);
  },
  other_city_remove(a) {
    if (otherShut()) return raised('not allowed', '42501');
    const ids = otherIds(), at = ids.indexOf(a.p_city); if (at >= 0) ids.splice(at, 1);
    return otherAnswer('ok');
  },
  my_roles() {
    const T = S.tables, uid = S.session.user.id, p = myRow(), ids = [...new Set([...(T.business_members || []), ...(T.work_emails || [])].filter(x => x.profile_id === uid && x.business_id).map(x => x.business_id))];
    return { main: roleJson(p.role_id, p.roles), others: (S.otherRoles || []).map(o => ({ id: o.id, ...roleJson(o.role_id, otherWords(o)) })), offer: null,
      businesses: ids.map(id => (T.businesses || []).find(b => b.id === id)).filter(Boolean).sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase())).map(b => {
        const r = roleAt(uid, b.id), up = (T.businesses || []).find(x => x.id === b.parent_id);
        return { id: b.id, name: b.name, handle: b.handle, logo_path: b.logo_path || (up && up.logo_path) || null, on_team: rowsAt('business_members', uid, b.id).length > 0, at: r ? roleJson(r.role_id, r.title) : null }; }) };
  },
  role_main_set(a) { const g = roleGiven(a); if (g.__error) return g; mainRole(g); return derived.my_roles(); },
  role_other_add(a) {
    const g = roleGiven(a), list = S.otherRoles = S.otherRoles || []; if (g.__error) return g;
    if (roleKey(myRow().roles) !== roleKey(g.words) && !list.some(o => roleKey(otherWords(o)) === roleKey(g.words))) list.push({ id: 'or' + Math.random(), role_id: g.role_id, words: g.role_id ? null : g.words });
    return derived.my_roles();
  },
  role_other_remove(a) { S.otherRoles = (S.otherRoles || []).filter(o => o.id !== a.p_id); return derived.my_roles(); },
  role_other_to_main(a) {
    const o = (S.otherRoles || []).find(x => x.id === a.p_id), was = Object.assign({}, myRow()); if (!o) return derived.my_roles();
    S.otherRoles = S.otherRoles.filter(x => x !== o); mainRole({ role_id: o.role_id || null, words: otherWords(o) });
    if (was.roles && roleKey(was.roles) !== roleKey(otherWords(o))) S.otherRoles.unshift({ id: 'or' + Math.random(), role_id: was.role_id || null, words: was.role_id ? null : was.roles });
    return derived.my_roles();
  },
  role_business_set(a) {
    const uid = S.session.user.id, at = [...rowsAt('work_emails', uid, a.p_business), ...rowsAt('business_members', uid, a.p_business)]; if (!at.length) return raised('not at that business', '42501');
    const g = roleGiven(a); if (g.__error) return g;
    at.forEach(x => Object.assign(x, { title: g.words, role_id: g.role_id })); rowsAt('business_members', uid, a.p_business).forEach(x => { x.title_own = true; });
    return derived.my_roles();
  },
  // Ticket 32: people whose profile row a member can't read (S.names: [{ id, first_name, last_name, avatar_path }]) by
  // name and picture; and the exact @handle, from the fake profiles (a test that gives S.rpc.find_member wins).
  // An exact email: only someone seen in full (on 'anyone', or connected), with "Find me by email" on (foundByEmail)
  member_names(a) { return (S.names || []).filter(p => (a.p_ids || []).includes(p.id)).map(p => isHeldMember(p.id) ? Object.assign({}, p, { avatar_path: null }) : p); },
  find_member(a) {
    const uid = S.session && S.session.user.id, typed = String(a.q || '').trim().toLowerCase(), s = typed.replace(/^@/, '');
    if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(typed)) {
      const id = foundByEmail(typed), p = id && id !== uid && !(S.heldMembers || []).includes(id) && S.tables.profiles.find(x => x.id === id);
      const seen = p && (p.find_level === 'anyone' || (S.tables.connections || []).some(c => c.status === 'accepted' && [c.requester, c.addressee].includes(uid) && [c.requester, c.addressee].includes(id)));
      return seen ? [Object.assign({}, p, { matched: 'email' })] : [];
    }
    return (S.tables.profiles || []).filter(p => p.id !== uid && !(S.heldMembers || []).includes(p.id) && (p.handle || '').toLowerCase() === s).map(p => Object.assign({}, p, { matched: 'handle' }));
  },
  // New-look 111 part 1c: a whole email address. Each new one is written down first ('again'), then answered: S.byEmail[address],
  // else someone whose "Find me by email" is on
  member_by_email(a) {
    const s = String(a.p_email || '').trim().toLowerCase(), uid = S.session && S.session.user.id, tries = S.emailTries = S.emailTries || [];
    if (!tries.includes(s)) { tries.push(s); return { state: 'again' }; }
    if (S.byEmail && S.byEmail[s]) return S.byEmail[s];
    const id = foundByEmail(s), p = id && id !== uid && !(S.heldMembers || []).includes(id) && S.tables.profiles.find(x => x.id === id);
    return p ? { state: 'found', person: { id: p.id, handle: p.handle, name: [p.first_name, p.last_name].filter(Boolean).join(' '), avatar_path: p.avatar_path || null } } : { state: 'nobody' };
  },
  // Ticket 51: a work email waits in work_email_requests until its link is opened. S.workLimit makes the next
  // add or send answer 'limit'; work_email_confirm answers S.workConfirm (default: confirmed, the first waiting one).
  work_email_add(a) {
    const T = S.tables, uid = S.session.user.id, list = T.work_email_requests = T.work_email_requests || [];
    if ((T.work_emails || []).some(w => w.profile_id === uid && w.email.toLowerCase() === String(a.p_email).toLowerCase())) return { status: 'confirmed' };
    let r = list.find(x => x.profile_id === uid && x.email === String(a.p_email).toLowerCase() && !x.confirmed_at && !x.withdrawn_at);
    if (!r) list.push(r = { id: 'req-' + list.length, profile_id: uid, email: String(a.p_email).toLowerCase(), business_id: a.p_business, title: a.p_title,
      position: a.p_position, replaces: a.p_replaces || null, business_typed: null, confirmed_at: null, withdrawn_at: null });
    else Object.assign(r, { business_id: a.p_business, title: a.p_title, position: a.p_position, replaces: a.p_replaces || r.replaces });
    return { id: r.id, status: S.workLimit ? 'limit' : 'sent' };
  },
  // the business's name as typed, on a waiting address (new-look 93); confirming a new address carries it over
  work_email_name_set(a) {
    const r = (S.tables.work_email_requests || []).find(x => x.id === a.p_request);
    if (!r || r.profile_id !== (S.session && S.session.user.id)) return { __error: { code: '42501', message: 'not allowed' } };
    if (r.confirmed_at || r.withdrawn_at) return { status: 'gone' };
    r.business_typed = String(a.p_name || '').trim() || null;
    return { status: 'saved' };
  },
  work_email_send() { return { status: S.workLimit ? 'limit' : 'sent' }; },
  work_email_withdraw(a) { const r = (S.tables.work_email_requests || []).find(x => x.id === a.p_request); if (r) r.withdrawn_at = new Date().toISOString(); return null; },
  work_email_confirm() {
    if (S.workConfirm) return S.workConfirm;
    const r = (S.tables.work_email_requests || []).find(x => !x.confirmed_at && !x.withdrawn_at);
    if (!r) return { status: 'dead' };
    r.confirmed_at = new Date().toISOString();
    const old = r.replaces && (S.tables.work_emails || []).find(w => w.id === r.replaces);   // a changed address: the row, and so its card, stays
    if (old) { old.email = r.email; return { status: 'confirmed', email: r.email, id: old.id }; }
    (S.tables.work_emails = S.tables.work_emails || []).push({ id: 'w-' + r.id, profile_id: r.profile_id, email: r.email, title: r.title, business_id: r.business_id, business_typed: r.business_typed || null, position: r.position });
    workRoleKept(S.tables.work_emails.at(-1), null);
    return { status: 'confirmed', email: r.email, id: 'w-' + r.id };
  },
  my_contacts_page(a) {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const ev = Object.fromEntries((T.events || []).map(e => [e.id, e])), lg = Object.fromEntries((T.my_log_events || []).map(l => [l.id, l]));
    const met = id => (T.met_at || []).filter(m => m.member_id === id || m.offline_id === id).map(m => m.event_id
      ? ev[m.event_id] && Object.assign({ kind: 'event', id: m.event_id }, readsEvent(ev[m.event_id]) ? { title: ev[m.event_id].title, translations: ev[m.event_id].translations } : { title: null, translations: null })   // hidden events 08: kept without its name
      : lg[m.log_event_id] && { kind: 'log', id: m.log_event_id, title: lg[m.log_event_id].name }).filter(Boolean);
    let items = (T.connections || []).filter(c => c.status === 'accepted' && (c.requester === uid || c.addressee === uid))
      .map(c => prof[c.requester === uid ? c.addressee : c.requester]).filter(Boolean)
      .map(p => Object.assign({ kind: 'member', name: [p.first_name, p.last_name].filter(Boolean).join(' ') }, p, { met: met(p.id) }))
      .concat((T.offline_contacts || []).map(o => ({ kind: 'offline', id: o.id, name: o.name, roles: o.roles, company: o.company, met: met(o.id) })));
    const q = (a.q || '').toLowerCase();
    if (q) items = items.filter(x => q.split(/\s+/).every(w => JSON.stringify(x).toLowerCase().includes(w)));
    items.sort((x, y) => x.name.localeCompare(y.name));
    const start = a.after_id ? items.findIndex(x => x.id === a.after_id) + 1 : 0, lim = a.lim || 50, page = items.slice(start, start + lim), last = page[page.length - 1];
    return { items: page, more: start + lim < items.length, next_name: last && last.name, next_id: last && last.id, total: a.after_id ? null : items.length };
  },
  // Contacts as a table (7c PR 2): the same kinds, email rules, filters, sort and paging as my_contacts_table().
  my_contacts_table(a) {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const ev = Object.fromEntries((T.events || []).map(e => [e.id, e])), lg = Object.fromEntries((T.my_log_events || []).map(l => [l.id, l]));
    const priv = Object.fromEntries((T.profile_private || []).map(p => [p.id, p]));
    // your own lists, and (ticket 09 review) the lists of businesses you're on the team of
    const team = new Set((T.business_members || []).filter(x => x.profile_id === uid).map(x => x.business_id));
    const grp = Object.fromEntries((T.lists || []).filter(g => g.business_id ? team.has(g.business_id) : g.owner === uid).map(g => [g.id, g]));
    const listsOf = id => (T.list_members || []).filter(m => (m.profile_id === id || m.offline_id === id) && grp[m.list_id]).map(m => ({ id: m.list_id, name: grp[m.list_id].name, business_id: grp[m.list_id].business_id || null }));
    const met = id => (T.met_at || []).filter(m => m.member_id === id || m.offline_id === id).map(m => m.event_id
      ? ev[m.event_id] && Object.assign({ kind: 'event', id: m.event_id }, readsEvent(ev[m.event_id])
        ? { title: ev[m.event_id].title, translations: ev[m.event_id].translations || null, on: (ev[m.event_id].starts_at || '').slice(0, 10) }
        : { title: null, translations: null, on: null })   // hidden events 08: an event you can no longer see keeps its entry, without its name or date
      : lg[m.log_event_id] && { kind: 'log', id: m.log_event_id, title: lg[m.log_event_id].name, on: lg[m.log_event_id].happened_on }).filter(Boolean);
    // roles: the profile's, each business link's (work_emails.title) and your own contacts'; "A&R, Sync" is two
    const roleTerms = (...xs) => [...new Set(xs.filter(Boolean).flatMap(x => String(x).split(/[,;|·]/)).map(x => x.trim()).filter(Boolean))];
    // events attended, as far as you can see: started, they went, and you went and theirs is public, or you host it; or your own met_at
    const now = new Date().toISOString(), wentTo = (pid, eid) => (T.rsvps || []).some(r => r.event_id === eid && r.profile_id === pid && (r.status === 'going' || r.checked_in_at));
    const went = id => [...new Set((T.rsvps || []).filter(r => r.profile_id === id && (r.status === 'going' || r.checked_in_at) && ev[r.event_id] && (ev[r.event_id].starts_at || '') <= now
        && ((r.visibility === 'public' && wentTo(uid, r.event_id)) || ev[r.event_id].host_id === uid)).map(r => r.event_id)
      .concat((T.met_at || []).filter(m => m.owner === uid && (m.member_id === id || m.offline_id === id) && m.event_id).map(m => m.event_id)))].filter(id => !ev[id] || readsEvent(ev[id]));   // and only events you can see (hidden events 08)
    const m = {};
    for (const c of T.connections || []) {
      if ((c.requester !== uid && c.addressee !== uid) || putOff(c, uid) || (c.status === 'pending' && c.addressee === uid && isHeldMember(c.requester))) continue;
      const pid = c.requester === uid ? c.addressee : c.requester, x = m[pid] = m[pid] || { pid, connected: false, pending: false, sent: false, since: c.accepted_at || c.created_at };
      if (c.status === 'accepted') x.connected = true; else { x.pending = true; x.sent = c.requester === uid; }
    }
    for (const s of T.saved_contacts || []) if (s.owner === uid && !s.removed_at) m[s.member] = m[s.member] || { pid: s.member, connected: false, pending: false, sent: false, since: s.created_at };
    for (const b of S.blocks || []) delete m[b.member];   // whom you block is in your list of blocks only
    let rows = Object.values(m).filter(x => prof[x.pid] && !prof[x.pid].deleting_at).map(x => {
      const p = prof[x.pid], pv = priv[p.id] || {}, shows = !!(pv.card_shows || {}).email, note = (T.contact_notes || []).find(n => n.owner === uid && n.contact === p.id);
      return { kind: x.connected ? 'connected' : 'on_app', id: p.id, handle: p.handle, first_name: p.first_name, last_name: p.last_name, name: [p.first_name, p.last_name].filter(Boolean).join(' '),
        aka: p.aka || null, roles: p.roles || null, city: p.city || null, avatar_path: p.avatar_path || null, business: p.business || p.company || null, business_handle: p.business_handle || null,
        email: x.connected || shows ? (p.email || null) : null, email_hidden: !x.connected && !shows,
        phone: x.connected ? ((pv.channels || {}).whatsapp || (pv.channels || {}).signal || null) : null, how_met: x.connected && note ? note.how_met : null,
        added: x.since || null, request: x.connected ? null : x.pending ? (x.sent ? 'sent' : 'received') : null, lists: listsOf(p.id), met: met(p.id),
        _roles: roleTerms(p.roles, ...(T.work_emails || []).filter(w => w.profile_id === p.id).map(w => w.title)), _went: went(p.id) };
    }).map(r => {
      // ticket 53: someone you aren't connected to who isn't on "Anyone on the app" (find_level set to exact or nobody
      // here) comes back with their name and picture only
      const p = r.kind === 'on_app' && prof[r.id];
      return p && (p.find_level === 'exact' || p.find_level === 'nobody') ? Object.assign(r, { handle: null, aka: null, roles: null, city: null,
        business: null, business_handle: null, email: null, email_hidden: true, _roles: [] }) : r;
    }).concat((T.offline_contacts || []).filter(o => !o.owner || o.owner === uid).map(o => ({ kind: 'not_on_app', id: o.id, name: o.name, roles: o.roles || null, city: null,
      business: o.company || null, email: o.email || null, email_hidden: false, phone: null, how_met: null, added: o.created_at || null, request: null, lists: listsOf(o.id), met: met(o.id),
      _roles: roleTerms(o.roles), _went: went(o.id) }))).concat(
      // a contact who deleted their account (ticket 29): unreadable in profiles, listed by former_members (S.rpc), shown by
      // the name kept in former_contacts, with only what you wrote
      Object.values(m).filter(x => !prof[x.pid] && (Array.isArray(S.rpc.former_members) ? S.rpc.former_members : []).includes(x.pid)).map(x => {
        const fc = (T.former_contacts || []).find(k => k.owner === uid && k.member === x.pid), note = (T.contact_notes || []).find(n => n.owner === uid && n.contact === x.pid);
        return { kind: 'not_on_app', no_longer_on_app: true, id: x.pid, name: fc ? fc.name : '', roles: null, city: null, business: null, email: null, email_hidden: false, phone: null,
          how_met: note ? note.how_met : null, added: x.since || null, request: null, lists: listsOf(x.pid), met: met(x.pid), _roles: [], _went: [] };
      }));
    const f = a.p_filters || {};
    const cities = [...new Set(rows.map(r => r.city).filter(Boolean))].sort((x, y) => x.toLowerCase().localeCompare(y.toLowerCase()));
    const q = (a.p_q || '').toLowerCase().trim();
    // anything on their card, or written about them (own_contacts_search): the first word that isn't in the name says which field, and found_text its words
    const fold = x => String(x || '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase(), words = fold(q).split(/\s+/).filter(Boolean);
    // a birthday you can see (my_contact_dates), as the page writes it in your language
    const born = r => { const d = (Array.isArray(S.rpc.my_contact_dates) ? S.rpc.my_contact_dates : []).find(k => k.id === r.id && k.birth_day), at = (prof[uid] || {}).locale || 'en';
      return r.kind === 'connected' && d ? new Intl.DateTimeFormat(at === 'en' ? 'en-GB' : at, { day: 'numeric', month: 'long' }).format(new Date(2024, d.birth_month - 1, d.birth_day)) : null; };
    const fieldsOf = r => { const pv = (r.kind === 'connected' && priv[r.id]) || {}, ch = pv.channels || {}, n = (T.contact_notes || []).find(k => k.owner === uid && k.contact === r.id) || {}, o = (T.offline_contacts || []).find(k => k.id === r.id) || {};
      const user = /[\p{L}@_]/u.test(ch.whatsapp || '') ? ch.whatsapp : null;   // WhatsApp holds a number or a username, which comes as a link
      return [['handle', r.handle && '@' + r.handle], ['aka', r.aka], ['email', r.email], ['phone', user && r.phone === user ? null : r.phone], ['link', user], ['instagram', ch.instagram], ['telegram', ch.telegram], ['role', r.roles], ['business', r.business], ['city', r.city], ['birthday', born(r)],
        ...(o.links || []).flatMap(l => [['link', l.label], ['link', l.url]]),
        ['ext_id', n.ext_id || o.ext_id], ...r.lists.map(g => ['list', g.name]), ['met', n.how_met], ['note', n.note || o.notes]].filter(x => x[1]); };
    if (words.length) rows = rows.filter(r => words.every(w => fold(r.name).includes(w) || fieldsOf(r).some(x => fold(x[1]).includes(w)))).map(r => {
      const w = words.find(x => !fold(r.name).includes(x)), hit = w && fieldsOf(r).find(x => fold(x[1]).includes(w));
      return Object.assign(r, { found_by: hit ? hit[0] : null }, S.noFoundText ? {} : { found_text: hit ? hit[1] : null });
    });
    // facets from everyone the search found, before the filters (as the database does)
    const roleMap = {}; rows.forEach(r => r._roles.forEach(t => { roleMap[t.toLowerCase()] = roleMap[t.toLowerCase()] || t; }));
    const roles = Object.keys(roleMap).sort().map(k => roleMap[k]);
    const attended = [...new Set(rows.flatMap(r => r._went))].map(id => ev[id]).filter(Boolean).sort((x, y) => (y.starts_at || '').localeCompare(x.starts_at || ''))
      .map(e => ({ id: e.id, title: e.title, translations: e.translations || null, starts_at: e.starts_at, timezone: e.timezone || null }));
    // new-look 105: one value under a heading, or an array of them. Picks under a heading widen, headings narrow each other
    const found = rows, low = x => String(x || '').toLowerCase(), kindOf = a.p_kind && a.p_kind !== 'all' ? r => r.kind === a.p_kind : () => true;
    const has = { kind: (r, v) => r.kind === v, city: (r, v) => !!r.city && low(r.city) === low(v), role: (r, v) => r._roles.some(t => low(t) === low(v)),
      list: (r, v) => r.lists.some(g => g.id === v), attended: (r, v) => r._went.includes(v) };
    const picks = k => [].concat(f[k] == null ? [] : f[k]).filter(v => String(v).trim());
    const fits = (r, k) => (!picks(k).length || picks(k).some(v => has[k](r, v))) && (k !== 'kind' || kindOf(r));
    const met_ = r => !f.event || r.met.some(x => x.id === f.event), others = (r, k) => met_(r) && Object.keys(has).every(o => o === k || fits(r, o));
    rows = found.filter(r => others(r, 'kind'));
    const counts = { all: rows.length }; ['connected', 'on_app', 'not_on_app'].forEach(k => { counts[k] = rows.filter(r => r.kind === k).length; });
    const list = rows.filter(r => fits(r, 'kind'));
    const choice = (k, v, more) => Object.assign({ value: v }, more, { count: found.filter(r => has[k](r, v) && others(r, k)).length, whole: found.filter(r => has[k](r, v)).length });
    const cityMap = {}; found.forEach(r => { if (r.city) cityMap[low(r.city)] = cityMap[low(r.city)] || r.city; });
    const choices = f.choices !== true ? {} : { choices: { all: found.length, kind: ['connected', 'on_app', 'not_on_app'].map(v => choice('kind', v)),
      city: Object.keys(cityMap).sort((x, y) => x.localeCompare(y)).map(k => choice('city', cityMap[k])), role: roles.map(v => choice('role', v)),
      list: Object.values(grp).sort((x, y) => x.name.localeCompare(y.name)).map(g => choice('list', g.id, { name: g.name, business_id: g.business_id || null })),
      attended: attended.map(e => choice('attended', e.id, { title: e.title, translations: e.translations, starts_at: e.starts_at, timezone: e.timezone })) } };
    const order = { connected: '1', on_app: '2', not_on_app: '3' }, key = { kind: r => order[r.kind], role: r => (r.roles || '').toLowerCase(), business: r => (r.business || '').toLowerCase(),
      city: r => (r.city || '').toLowerCase(), added: r => r.added || '', name: r => r.name.toLowerCase() }[a.p_sort] || (r => r.name.toLowerCase());
    const dir = (a.p_dir || 'asc') === 'desc' ? -1 : 1;
    list.sort((x, y) => { const kx = key(x), ky = key(y); if (!kx && ky) return 1; if (kx && !ky) return -1; return (kx.localeCompare(ky) * dir) || x.name.localeCompare(y.name); });
    const off = a.p_offset || 0, lim = a.p_limit || 50;
    return { counts, total: list.length, rows: list.slice(off, off + lim).map(r => { const x = Object.assign({}, r); delete x._roles; delete x._went; return x; }),
      facets: { cities, lists: Object.values(grp).map(g => ({ id: g.id, name: g.name, business_id: g.business_id || null })), roles, attended }, ...choices };
  },
  // Lists from the fake lists table when a test doesn't give my_lists / list_save directly
  my_lists(a) { const uid = S.session && S.session.user.id, T = S.tables;
    return (T.lists || []).filter(g => a.p_business ? g.business_id === a.p_business : (g.owner === uid && !g.business_id))
      .map(g => ({ id: g.id, name: g.name, business_id: g.business_id || null, count: g.count != null ? g.count : (T.list_members || []).filter(m => m.list_id === g.id).length,
        last_invited: g.last_invited || null }))
      .sort((x, y) => x.name.toLowerCase().localeCompare(y.name.toLowerCase())); },
  list_save(a) { const uid = S.session.user.id, T = S.tables; T.lists = T.lists || [];
    if (a.p_id) { const g = T.lists.find(x => x.id === a.p_id); if (g) g.name = a.p_name; return a.p_id; }
    const id = '00000000-0000-4000-8000-' + String(Date.now()).slice(-12).padStart(12, '0');
    T.lists.push({ id, name: a.p_name, owner: a.p_business ? null : uid, business_id: a.p_business || null, created_by: uid }); return id; },
  // A list's page (ticket 07): take people out, delete the list
  admin_clear_photo(a) { const p = (S.tables.profiles || []).find(x => x.id === a.p_profile); if (p) p.avatar_path = null; return null; },
  list_remove(a) { const T = S.tables, before = (T.list_members || []).length;
    T.list_members = (T.list_members || []).filter(m => !(m.list_id === a.p_list && ((a.p_ids || []).includes(m.profile_id) || (a.p_ids || []).includes(m.offline_id))));
    return before - T.list_members.length; },
  list_drop(a) { const T = S.tables; T.lists = (T.lists || []).filter(g => g.id !== a.p_id); T.list_members = (T.list_members || []).filter(m => m.list_id !== a.p_id); return null; },
  // Adds members (and, to a personal list, your own contacts not on the app); answers how many went in
  list_add(a) { const T = S.tables, gm = T.list_members = T.list_members || [], g = (T.lists || []).find(x => x.id === a.p_list) || {}; let n = 0;
    for (const id of a.p_ids || []) {
      const off = (T.offline_contacts || []).some(o => o.id === id);
      // a business list (20261209021134_business_contacts_notes.sql): your own contacts not on the app become business contacts
      // (a copy of name and email only) but don't go in the list and aren't counted
      if (off && g.business_id) { bizRecord(g, null, (T.offline_contacts || []).find(o => o.id === id)); continue; }
      // a business list with a Business contacts list in the test (S.bizContacts) takes only who the real
      // private.list_pool would: one of your contacts, or a member who follows, was a guest or is a stored contact of
      // the business; never someone who took themselves out, and only with their switch on unless they follow (a row's
      // `_switch_off`)
      const pool = g.business_id && (S.bizContacts || {})[g.business_id];
      if (pool) {
        const uid = S.session && S.session.user.id, r = pool.find(x => x.id === id), has = k => !!r && (r.links || []).some(l => l.type === k);
        const mine = (T.connections || []).some(c => c.status === 'accepted' && ((c.requester === uid && c.addressee === id) || (c.addressee === uid && c.requester === id)));
        if (r ? r.kind !== 'member' || r.left || !(mine || has('follower') || has('guest') || has('added')) || (r._switch_off && !has('follower')) : !mine) continue;
      }
      if (gm.some(m => m.list_id === a.p_list && (m.profile_id === id || m.offline_id === id))) continue;
      gm.push(off ? { list_id: a.p_list, offline_id: id } : { list_id: a.p_list, profile_id: id }); n++;
      if (g.business_id) bizRecord(g, id, null);
    }
    return n; },
  // Take someone off a business's list (admins only): a row a teammate added loses its "added" link (and goes, if
  // nothing else links them); a member comes out of the business's lists. Followers and guests stay.
  business_contact_remove(a) {
    const T = S.tables, uid = S.session && S.session.user.id;
    if (bizRole(a.p_business, uid) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    // someone not on the app is found by their row's id or by the adder's contact id (`_offline_id` in a test row)
    const list = (S.bizContacts || {})[a.p_business] || [], r = list.find(x => x.id === a.p_person || (x.kind === 'not_on_app' && x._offline_id === a.p_person));
    let removed = false;
    if (r && (r.links || []).some(l => l.type === 'added')) {
      removed = true; r.links = r.links.filter(l => l.type !== 'added');
      if (!r.links.some(l => l.type !== 'not_on_app')) list.splice(list.indexOf(r), 1);
    }
    (T.business_contacts || []).forEach(c => { if (c.business_id === a.p_business && !c.removed_at && c.how !== 'guest' && (c.member_id === a.p_person || (!c.member_id && (c.id === a.p_person || c.offline_id === a.p_person)))) { c.removed_at = new Date().toISOString(); c.removed_by = uid; } });
    const mine = new Set((T.lists || []).filter(g => g.business_id === a.p_business).map(g => g.id)), before = (T.list_members || []).length;
    T.list_members = (T.list_members || []).filter(m => !(mine.has(m.list_id) && m.profile_id === a.p_person));
    return { removed, lists: before - T.list_members.length };
  },
  // Business notes (ticket 14), kept in S.bizNotes[businessId] as { id, person, noted_on, body, author_id, created_at }.
  // A row with `_guest_id` is a guest known only through an invite: its first note gives it that id (as the real
  // function stores them first), and the old id still finds them.
  // Nobody reads, writes or deletes notes about themselves (42501), even on the team.
  business_notes_list(a) {
    if (!bizRole(a.p_business) || a.p_person === (S.session && S.session.user.id)) return { __error: { code: '42501', message: 'not allowed' } };
    const r = bizRow(a.p_business, a.p_person), ids = [a.p_person, r && r.id];
    return bizNotes(a.p_business).filter(n => ids.includes(n.person)).sort((x, y) => (y.noted_on + y.created_at).localeCompare(x.noted_on + x.created_at)).map(n => noteJson(a.p_business, n));
  },
  business_note_add(a) {
    const uid = S.session && S.session.user.id, b = String(a.p_body || '').trim();
    if (!bizRole(a.p_business) || a.p_person === uid) return { __error: { code: '42501', message: 'not allowed' } };
    if ([...b].length < 1 || [...b].length > 2000) return { __error: { code: '22023', message: 'note length' } };
    if (a.p_noted_on && a.p_noted_on > localDay()) return { __error: { code: '22023', message: 'note date' } };
    const r = bizRow(a.p_business, a.p_person);
    // a guest known only through an invite is on the list only for whoever can manage that event (here: admins)
    if (!r || (r._guest_id && bizRole(a.p_business) !== 'admin')) return { __error: { code: 'P0002', message: 'not a business contact' } };
    if (r.kind === 'member' && r.left) return { __error: { code: 'P0001', message: 'left the business' } };
    if (r._guest_id) { r._was = r.id; r.id = r._guest_id; delete r._guest_id; }
    const n = { id: 'note-' + Math.random().toString(36).slice(2), person: r.id, noted_on: a.p_noted_on || localDay(), body: b, author_id: uid, created_at: new Date().toISOString() };
    bizNotes(a.p_business).push(n);
    return noteJson(a.p_business, n);
  },
  business_note_delete(a) {
    const uid = S.session && S.session.user.id, all = S.bizNotes || {};
    const biz = Object.keys(all).find(k => all[k].some(n => n.id === a.p_note)), n = biz && all[biz].find(x => x.id === a.p_note);
    if (!n || !bizRole(biz) || n.person === uid || (n.author_id !== uid && bizRole(biz) !== 'admin')) return { __error: { code: '42501', message: 'not allowed' } };
    all[biz].splice(all[biz].indexOf(n), 1);
    return true;
  },
  // Business contacts (ticket 12), in the shape of business_contacts_table() (contract: the header of
  // supabase/migrations/20261209021134_business_contacts_notes.sql). A test gives each business's people as S.bizContacts[businessId]:
  // rows in the contract's shape without `lists`, which come from the fake list tables (this business's lists only).
  // Anyone not on the business's team, or any call while window.__bizcRefuse is set, is refused with 42501. The caller's
  // own row never comes back, and an invite-only guest (`_guest_id`) only for an admin (who can manage its events).
  // Someone on the team who isn't an admin (20261229080642_team_reads.sql): no row says who stopped or left, every member
  // can be added and invited, counts.stopped is the members who stopped less anyone only they added, the filter for stopped people finds nobody, and the
  // email of someone not on the app is only on a row they added (an `added` link with their by_id), in the search too.
  business_contacts_table(a) {
    const uid = S.session && S.session.user.id, T = S.tables;
    if (window.__bizcRefuse || !(T.business_members || []).some(m => m.business_id === a.p_business && m.profile_id === uid)) return { __error: { code: '42501', message: 'not allowed' } };
    const grp = Object.fromEntries((T.lists || []).filter(g => g.business_id === a.p_business).map(g => [g.id, g]));
    const listsOf = id => { const x = (T.list_members || []).filter(m => m.profile_id === id && grp[m.list_id]).map(m => ({ id: m.list_id, name: grp[m.list_id].name })); return x.length ? x : null; };
    const has = (r, k) => (r.links || []).some(l => l.type === k);
    const roleTerms = r => String(r.roles || '').split(/[,;|·]/).map(x => x.trim()).filter(Boolean);
    // test-only fields start with _ and never go out
    const counted = !!(S.bizNotes || {})[a.p_business];   // notes counted from S.bizNotes when a test keeps notes there
    const admin = bizRole(a.p_business) === 'admin';
    let rows = ((S.bizContacts || {})[a.p_business] || []).filter(r => r.id !== uid && (admin || !r._guest_id)).map(r => Object.assign(Object.fromEntries(Object.entries(r).filter(([k]) => k[0] !== '_')), { lists: r.kind === 'member' ? listsOf(r.id) : null }, isHeldMember(r.id) ? { avatar_path: null } : {},
      counted ? { notes: bizNotes(a.p_business).filter(n => n.person === r.id).length } : {}));
    const stoppedAll = rows.filter(r => r.stopped && r.kind === 'member' && (r.links || []).some(l => !(l.type === 'added' && l.by_id === uid))).length;
    if (!admin) rows = rows.map(r => {
      const off = r.kind === 'not_on_app', mine = off && r.email && (r.links || []).some(l => l.type === 'added' && l.by_id === uid);
      return Object.assign(r, { left: null, stopped: null, can_add: !off, invitable: off ? !!r.invitable : true },
        off && !mine ? { email: null, email_hidden: true, name: r.email && r.name === r.email ? null : r.name } : {});
    });
    const f = a.p_filters || {}, q = (a.p_q || '').toLowerCase().trim();
    if (q) rows = rows.filter(r => q.split(/\s+/).every(w => [r.name, r.handle, r.business, r.roles, r.city, r.kind === 'not_on_app' ? r.email : ''].join(' ').toLowerCase().includes(w)));
    // facets from everyone the search found, before the filters (as the function's `searched` set); the role split
    // only approximates private.role_terms (which also reads work_emails titles)
    const lowSort = xs => xs.sort((x, y) => x.toLowerCase().localeCompare(y.toLowerCase()));
    const roleMap = {}; rows.flatMap(roleTerms).forEach(t => { roleMap[t.toLowerCase()] = roleMap[t.toLowerCase()] || t; });
    const facets = { cities: lowSort([...new Set(rows.map(r => r.city).filter(Boolean))]), roles: lowSort(Object.values(roleMap)),
      lists: Object.values(grp).map(g => ({ id: g.id, name: g.name })).sort((x, y) => x.name.localeCompare(y.name)) };
    if (f.city) rows = rows.filter(r => (r.city || '').toLowerCase() === String(f.city).toLowerCase());
    if (f.role) rows = rows.filter(r => roleTerms(r).some(x => x.toLowerCase() === String(f.role).toLowerCase()));
    if (f.list) rows = rows.filter(r => (r.lists || []).some(g => g.id === f.list));
    const counts = { all: rows.length }; ['follower', 'guest', 'added', 'not_on_app'].forEach(k => { counts[k] = rows.filter(r => has(r, k)).length; });
    counts.stopped = admin ? rows.filter(r => r.stopped).length : stoppedAll;   // 20261209153442_directory_no_spam.sql: "Stopped emails", and its filter
    let list = f.link ? rows.filter(r => has(r, f.link)) : rows;
    if (typeof f.stopped === 'boolean') list = list.filter(r => admin ? !!r.stopped === f.stopped : !f.stopped);
    const key = { city: r => (r.city || '').toLowerCase(), role: r => (r.roles || '').toLowerCase(), since: r => r.since || '', notes: r => String(r.notes || 0).padStart(6, '0') }[a.p_sort] || (r => (r.name || '').toLowerCase());
    const dir = (a.p_dir || 'asc') === 'desc' ? -1 : 1;
    list.sort((x, y) => { const kx = key(x), ky = key(y); if (!kx && ky) return 1; if (kx && !ky) return -1; return (kx.localeCompare(ky) * dir) || (x.name || '').localeCompare(y.name || ''); });   // blanks last
    const off = a.p_offset || 0, lim = Math.min(a.p_limit || 50, 500);
    return { counts, total: list.length, rows: list.slice(off, off + lim), facets };
  },
  // ---- Batch 3, tickets 20 and 21 (contract: the header of supabase/migrations/20261209153442_directory_no_spam.sql) ----
  // Admin → Directory requests: only an admin with the code entered (am_i_admin, and S.adm not locked); the answer is
  // S.requestFlags, or nobody flagged.
  admin_request_flags() {
    if (!S.rpc.am_i_admin || (S.adm && (S.adm.unlocked === false || S.adm.listed === false))) return { __error: { code: '42501', message: 'not allowed' } };
    return S.requestFlags || { rules: { daily_limit: 20, limit_days: 2, window_days: 7, last: 20, min: 6, ignored_after_days: 7 }, members: [] };
  },
  // Admin → Jobs and emails (tickets 16 and 17; contract: Part 3 of the tickets' design, admin_jobs()): gated as
  // admin_request_flags is. The answer is S.adminJobs, or a few rows of each kind; a test gives S.adminJobs with empty
  // lists for the empty states, and S.rpc.admin_jobs = { __error } for a refusal or a missing function.
  admin_jobs() {
    if (!S.rpc.am_i_admin || (S.adm && (S.adm.unlocked === false || S.adm.listed === false))) return { __error: { code: '42501', message: 'not allowed' } };
    return S.adminJobs || {
      jobs: [
        { job: 'emails', called_at: '2026-12-14T09:01:00Z', answered_at: '2026-12-14T09:01:02Z', ok: true, problem: null },
        { job: 'reminders', called_at: '2026-12-14T09:00:00Z', answered_at: '2026-12-14T09:00:03Z', ok: true, problem: null },
        { job: 'account-delete', called_at: '2026-12-14T03:00:00Z', answered_at: '2026-12-14T03:00:20Z', ok: false, problem: 'failed: 1' },
        { job: 'wire-process', called_at: '2026-12-14T09:00:00Z', answered_at: '2026-12-14T09:00:01Z', ok: false, problem: 'wire: WIRE_FROM not set' }],
      problems: [
        { job: 'wire-process', problem: 'wire: WIRE_FROM not set', first_at: '2026-12-10T08:00:00Z', last_at: '2026-12-14T09:00:01Z', times: 5761 },
        { job: 'account-delete', problem: 'failed: 1', first_at: '2026-12-14T03:00:20Z', last_at: '2026-12-14T03:00:20Z', times: 1 },
        { job: 'emails', problem: 'timed out', first_at: '2026-12-12T14:05:00Z', last_at: '2026-12-12T14:06:00Z', times: 2 }],
      stuck: [
        { kind: 'invite', tries: 5, last_try_at: '2026-12-13T22:10:00Z', reason: '500 internal server error' },
        { kind: 'wire_claim', tries: 3, last_try_at: '2026-12-13T08:00:00Z', reason: '429 rate limited' }],
      deletions: [{ step: 'pictures', failed_at: '2026-12-14T03:00:19Z', error: 'storage: timed out' }] };
  },
  // Adding people to Business contacts: admins of the business only. Emails in S.importSkip are "skipped" (blocked,
  // stopped, or a member the rules refuse); window.__importCap = an ISO time refuses every call with FS430. A real run
  // keeps its record in S.bizImports and puts the people added on S.bizContacts[business] as imported, not on the app.
  business_contacts_import(a) {
    const T = S.tables, uid = S.session && S.session.user.id, biz = a.p_business;
    if (bizRole(biz, uid) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    if (!Array.isArray(a.p_rows)) return { __error: { code: '22023', message: 'rows' } };
    if (a.p_rows.length > 1000) return { __error: { code: '22023', message: 'too many rows' } };
    if (window.__importCap) return { __error: { code: 'FS430', message: 'daily import limit', details: window.__importCap } };
    const list = (S.bizContacts = S.bizContacts || {})[biz] = S.bizContacts[biz] || [];
    const onList = new Set(list.filter(r => r.email).map(r => r.email.toLowerCase())), skip = new Set((S.importSkip || []).map(x => x.toLowerCase())), seen = new Set();
    const counts = { rows: a.p_rows.length, added: 0, already: 0, skipped: 0, invalid: 0 }, rows = [], adds = [];
    a.p_rows.forEach((r, i) => {
      const e = String((r && r.email) || '').trim(), le = e.toLowerCase(), n = String((r && r.name) || '').trim();
      let v, reason = null;
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) { v = 'invalid'; reason = 'email'; } else if ([...n].length > 200) { v = 'invalid'; reason = 'name'; }
      else if (seen.has(le) || onList.has(le)) v = 'already'; else if (skip.has(le)) v = 'skipped'; else { v = 'added'; adds.push({ name: n || e, email: e }); }
      if (v !== 'invalid') seen.add(le);
      counts[v]++; rows.push(Object.assign({ row: i + 1, verdict: v }, reason ? { reason } : {}));
    });
    if (a.p_dry_run !== false) return { import_id: null, dry_run: true, counts, rows };
    const p = (T.profiles || []).find(x => x.id === uid), byName = p ? [p.first_name, p.last_name].filter(Boolean).join(' ') : null, at = new Date().toISOString();
    const id = 'imp-' + Math.random().toString(36).slice(2), fileName = a.p_file_name == null ? null : a.p_file_name;
    (S.bizImports = S.bizImports || []).push({ id, business_id: biz, created_at: at, by_id: uid, by_name: byName, source: fileName == null ? 'one' : 'file', file_name: fileName, counts });
    adds.forEach(x => list.push({ id: 'bc-' + Math.random().toString(36).slice(2), kind: 'not_on_app', handle: null, first_name: null, last_name: null, name: x.name, aka: null, roles: null, city: null,
      avatar_path: null, business: null, business_handle: null, email: x.email, email_hidden: false, since: at, notes: 0, left: false, can_add: false, stopped: false, invitable: false,
      links: [{ type: 'added', by_id: uid, by_name: byName, at, via_list: null, how: 'import', import: { id, file_name: fileName } }, { type: 'not_on_app' }] }));
    return { import_id: id, dry_run: false, counts, rows };
  },
  business_contact_add(a) {
    const r = derived.business_contacts_import({ p_business: a.p_business, p_rows: [{ name: a.p_name, email: a.p_email }], p_file_name: null, p_dry_run: false });
    if (r.__error) return r;
    return Object.assign({ import_id: r.import_id }, r.rows[0]);
  },
  business_imports_list(a) {
    if (bizRole(a.p_business) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    return (S.bizImports || []).filter(x => x.business_id === a.p_business).slice().reverse().slice(0, 100).map(x => { const y = Object.assign({}, x); delete y.business_id; return y; });
  },
  contact_save(a) { if (shutOut(a.p_member) || isHeldMember(a.p_member)) return false; const uid = S.session.user.id, T = S.tables; const s = (T.saved_contacts = T.saved_contacts || []).find(x => x.owner === uid && x.member === a.p_member);
    if (s) s.removed_at = null; else T.saved_contacts.push({ owner: uid, member: a.p_member, source: a.p_source, created_at: new Date().toISOString(), removed_at: null }); return true; },
  contact_unsave(a) { const uid = S.session.user.id, s = (S.tables.saved_contacts || []).find(x => x.owner === uid && x.member === a.p_member && !x.removed_at); if (s) s.removed_at = new Date().toISOString(); return !!s; },
  // Invites that say who was skipped (tickets 17 and 19; contract: the header of 20261209153442_directory_no_spam.sql). A test gives
  // the answer as S.rpc.invite_people_to_event / board_invite_people; otherwise the old functions' number (S.rpc.
  // invite_to_event / board_invite) comes back in the new shape, with nobody skipped. window.__oldInvites makes the new
  // functions missing (PGRST202), as S.oldDb does, as in the moment between deploys. On a hidden event in the app only,
  // your own contacts with an email, not on its guest list yet, are counted in skipped.app_only and named in left_out.
  // Hidden events 11: on any event in the tables, a contact whose address is a member's who can be found by email is
  // invited as that member (an event_invites row with the contact's id), so never left out; one already invited or
  // who has answered counts as already. Not modelled: the daily limit and the send check's verdicts for them.
  invite_people_to_event(a) {
    const n = S.rpc.invite_to_event ?? 0, T = S.tables, e = (T.events || []).find(x => x.id === a.p_event), low = s => (s || '').trim().toLowerCase();
    const ids = a.p_list ? (T.list_members || []).filter(m => m.list_id === a.p_list).map(m => m.offline_id) : a.p_ids || [];
    const fresh = !e ? [] : (T.offline_contacts || []).filter(o => o.owner === S.session.user.id && low(o.email) && ids.includes(o.id)
      && !(T.guest_invites || []).some(g => g.event_id === e.id && (g.offline_id === o.id || low(g.guest_email) === low(o.email))));
    let m = 0, already = 0;
    fresh.forEach(o => { const id = foundByEmail(o.email); if (!id) return;
      if ([...(T.event_invites || []), ...(T.rsvps || [])].some(r => r.event_id === e.id && r.profile_id === id)) { already++; return; }
      (T.event_invites = T.event_invites || []).push({ event_id: e.id, profile_id: id, invited_by: S.session.user.id, business_id: e.business_id, offline_id: o.id }); m++; });
    const out = e && e.visibility === 'hidden' && e.email_guests === false ? fresh.filter(o => !foundByEmail(o.email)) : [];
    return { invited: n + m, guests: 0, total: n + m, already, skipped: { not_linked: 0, stopped: 0, unavailable: 0, daily_limit: 0, app_only: out.length },
      left_out: out.map(o => (o.name || '').trim() || low(o.email)).sort((x, y) => x.toLowerCase().localeCompare(y.toLowerCase())).slice(0, 50) };
  },
  // Hidden events 04: how many people a change of setting touches, from the tables. Refused for anyone who can't run it.
  event_visibility_counts(a) {
    if (!managesEvent(a.p_event)) return { __error: { code: '42501', message: 'not allowed' } };
    const T = S.tables, on = r => r.event_id === a.p_event, coming = s => ['going', 'maybe'].includes(s);
    const guests = (T.guest_invites || []).filter(on);
    return { going_maybe: (T.rsvps || []).filter(r => on(r) && coming(r.status)).length + guests.filter(g => coming(g.rsvp)).length, email_guests: guests.length };
  },
  board_invite_people(a) {
    return { invited: S.rpc.board_invite ?? 0, already: 0, skipped: { not_linked: 0, stopped: 0, unavailable: 0 } };
  },
  // Who a promo to a list would reach: S.reach[listId] when a test gives it, else everyone in the list. An admin of the
  // business is told who stopped apart; anyone else on its team gets them in `unavailable` (20261229080642_team_reads.sql)
  business_list_reach(a) {
    const r = (S.reach || {})[a.p_list], l = (S.tables.lists || []).find(x => x.id === a.p_list);
    if (r) return l && bizRole(l.business_id) === 'team' ? Object.assign({}, r, { skipped: { stopped: 0, unavailable: r.skipped.stopped + r.skipped.unavailable } }) : r;
    const n = (S.tables.list_members || []).filter(m => m.list_id === a.p_list).length;
    return { members: n, reachable: n, skipped: { stopped: 0, unavailable: 0 } };
  },
  my_table_prefs(a) { return ((S.prefs || {})[a.p_table]) || {}; },
  set_table_prefs(a) { S.prefs = S.prefs || {}; S.prefs[a.p_table] = a.p_prefs; return true; },
  // the member's sounds (new-look 104 part 3, 20261231040257_sounds.sql), kept by member: S.sounds = { member id: { on, kind } }
  my_sounds() { return { on: false, kind: 'jazzy', ...(S.sounds || {})[S.session && S.session.user.id] }; },
  my_sounds_save(a) {
    if (!S.session) return raised('members only', '42501');
    const id = S.session.user.id, l = (S.sounds = S.sounds || {}), now = l[id] = { on: false, kind: 'jazzy', ...l[id] };
    if (a.p_on != null) now.on = a.p_on;
    if (a.p_kind != null) now.kind = a.p_kind;
    return { ...now };
  },
  my_following_page(a) {
    const f = S.rpc.my_following || {}, all = (a.section === 'people' ? f.people : f.businesses) || [], off = a.off || 0, lim = a.lim || 50;
    return { items: all.slice(off, off + lim), more: all.length > off + lim, total: all.length };
  },
  intros_for_me() {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const linked = new Set((T.connections || []).filter(c => !putOff(c, uid)).flatMap(c => c.requester === uid ? [c.addressee] : c.addressee === uid ? [c.requester] : []));
    return (T.introductions || []).filter(i => [i.person_a, i.person_b].includes(uid)).map(i => ({ i, other: i.person_a === uid ? i.person_b : i.person_a }))
      .filter(x => !linked.has(x.other) && prof[x.other] && !isHeldMember(x.other)).map(({ i, other }) => ({ id: i.id, note: i.note, by: prof[i.introducer] || {}, other: prof[other] }));
  },
  find_events() { return []; },
  // Hidden events 06: the public event page's answer for an event held in the tables (a test's own S.rpc.public_event,
  // even null, wins): the short private answer for a hidden event the caller can't read, else the event as
  // private.event_page_json gives it (20261221074256_hidden_private_page.sql)
  public_event(a) {
    if (Object.prototype.hasOwnProperty.call(S.rpc, 'public_event')) return S.rpc.public_event;
    const T = S.tables, uid = S.session && S.session.user && S.session.user.id, e = (T.events || []).find(x => x.id === a.p_id);
    if (!e) return null;
    const biz = id => (T.businesses || []).find(x => x.id === id), b = e.business_id && biz(e.business_id), pb = b && b.parent_id && biz(b.parent_id);
    const p = !b && (T.profiles || []).find(x => x.id === e.host_id);
    const host = b ? { name: b.name, handle: b.handle, logo_path: b.logo_path || (pb && pb.logo_path) || null, business: true }
      : { name: p ? [p.first_name, p.last_name].filter(Boolean).join(' ') || p.handle : null, handle: p ? p.handle : null, logo_path: null, business: false };
    if (!readsEvent(e)) return { private: true, host, signed_in: !!uid };
    const mine = uid && (T.rsvps || []).find(r => r.event_id === e.id && r.profile_id === uid), st = mine ? mine.status : null;
    const manages = !!uid && (bizRole(e.business_id, uid) === 'admin' || (T.event_organizers || []).some(o => o.event_id === e.id && o.profile_id === uid));
    const end = e.ends_at ? new Date(e.ends_at) : new Date(new Date(e.starts_at).getTime() + 3 * 3600e3);
    const words = e.visibility === 'public' || uid ? e.translations || {}   // the translated descriptions go where the description does (20261231023500_event_translations_with_description.sql)
      : Object.fromEntries(Object.entries(e.translations || {}).map(([k, { description, ...rest }]) => [k, rest]));
    return { id: e.id, title: e.title, translations: words, starts_at: e.starts_at, ends_at: e.ends_at || null, timezone: e.timezone || null,
      venue: e.venue || null, city: e.city || null, address: st === 'going' || st === 'maybe' || manages ? e.address || null : null,
      description: e.visibility === 'public' || uid ? e.description || null : null, members_only: e.visibility !== 'public',
      cancelled: !!e.cancelled, rsvp_open: e.rsvp_open !== false, over: end < new Date(), poster_path: e.poster_path || null, cover_path: e.cover_path || null,
      look: e.look || {}, poster_line: e.poster_line || null, host, house: !!(b && b.is_house), signed_in: !!uid, member: !!uid, my_rsvp: st };
  },
  // The public business page's answer for a business held in the tables (a test's own S.rpc.public_business, even null,
  // wins). Its next event is the next public one only, as in 20261213033327_business_handles_kept.sql: never a hidden one.
  public_business(a) {
    if (Object.prototype.hasOwnProperty.call(S.rpc, 'public_business')) return S.rpc.public_business;
    const T = S.tables, hd = String(a.p_handle || '').replace(/^@/, '').toLowerCase(), b = (T.businesses || []).find(x => (x.handle || '').toLowerCase() === hd);
    if (!b) return null;
    const pb = b.parent_id && (T.businesses || []).find(x => x.id === b.parent_id), now = new Date();
    const next = (T.events || []).filter(e => e.business_id === b.id && e.visibility === 'public' && !e.cancelled
      && (e.ends_at ? new Date(e.ends_at) : new Date(new Date(e.starts_at).getTime() + 3 * 3600e3)) > now).sort((x, y) => x.starts_at.localeCompare(y.starts_at))[0];
    return { id: b.id, name: b.name, handle: b.handle, city: b.city || null, logo_path: b.logo_path || (pb && pb.logo_path) || null, description: b.description || null,
      links: b.links || [], parent: pb ? { name: pb.name, handle: pb.handle } : null, followers: (T.business_follows || []).filter(f => f.business_id === b.id).length,
      next_event: next ? { id: next.id, title: next.title, translations: next.translations || {}, starts_at: next.starts_at, timezone: next.timezone || null, venue: next.venue || null, city: next.city || null } : null };
  },
  // Admin lists as tables (7b PR 2): worked out from the older list a test gives (admin_signups and so on), with
  // status, search, sort and paging done here the way the database does them.
  admin_signups_page(a) {
    const all = (S.rpc.admin_signups || []).map(r => Object.assign({ came_via: 'website', status: r.approved ? 'approved' : r.declined_at ? 'declined' : 'waiting' }, r));
    return pageOf(all, a, r => r.status, ['waiting', 'approved', 'declined'], 'waiting', r => [r.first_name, r.last_name, r.email, r.company, r.city, r.roles].join(' '),
      { created_at: r => r.created_at, name: r => `${r.first_name} ${r.last_name}`.toLowerCase(), email: r => r.email, city: r => r.city || '', came_via: r => r.came_via, status: r => r.status },
      x => { if (a.p_via) x = x.filter(r => r.came_via === a.p_via); if (a.p_city) x = x.filter(r => r.city === a.p_city); return x; },
      { vias: [...new Set(all.map(r => r.came_via))], cities: [...new Set(all.map(r => r.city).filter(Boolean))].sort() });
  },
  admin_email_blocks_page(a) {
    const all = (S.rpc.admin_email_blocks || []).map(b => Object.assign({ status: b.cleared_at ? 'cleared' : 'blocked' }, b));
    return pageOf(all, a, b => b.status, ['blocked', 'cleared'], 'blocked', b => b.email, { created_at: b => b.created_at, reason: b => b.reason, cleared_at: b => b.cleared_at || '' });
  },
  admin_wire_pen_page(a) {
    const all = S.rpc.admin_wire_pen || [];
    const r = pageOf(all, Object.assign({}, a, { p_status: 'all' }), () => 'all', [], 'all', w => [w.subject, w.title, w.from_address, w.sender_name].join(' '),
      { received_at: w => w.received_at, subject: w => (w.title || w.subject || '').toLowerCase(), sender: w => (w.sender_name || w.from_name || '').toLowerCase() }, null, null, 'received_at');
    delete r.counts; return r;
  },
  admin_wire_claims_page(a) {
    const c = S.rpc.admin_wire_claims || {}, all = c.items || [];
    return pageOf(all, a, x => x.status, ['needs_admin', 'waiting', 'approved', 'turned_down', 'withdrawn'], 'needs_admin', x => [(x.business || {}).name, (x.sender || {}).address].join(' '),
      { created_at: x => x.created_at, business: x => ((x.business || {}).name || '').toLowerCase(), status: x => x.status });
  },
  admin_feedback_page(a) {
    const f = S.rpc.admin_feedback || {}, all = f.items || [];
    const r = pageOf(all, a, m => m.status, ['open', 'planned', 'done'], 'open', m => [m.body, m.page, m.email].join(' '),
      { created_at: m => m.created_at, from: m => m.email || '', status: m => m.status, read: m => m.read_at ? '1' : '0' },
      x => { if (a.p_source) x = x.filter(m => m.source === a.p_source); if (a.p_tag) x = x.filter(m => (m.tags || []).some(tg => tg.id === a.p_tag)); return x; });
    return Object.assign(r, { tags: f.tags || [], unread: f.unread ?? all.filter(m => !m.read_at).length });
  },
  admin_signup_decide(a) { return a.p_ids || []; },
  // Admin (7b): tests that set am_i_admin get an admin who has entered the code; S.adm overrides it.
  admin_status() { const a = !!S.rpc.am_i_admin; return Object.assign({ listed: a, unlocked: a, staff: a, backoffice: false }, S.adm || {}); },
  // Plans (new-look 81). S.memberPlans is the append-only table: rows of { profile_id, plan, how, from, until, extra_businesses,
  // extra_team_places, set_by, set_at }, a person's last one being how things stand. my_plan is the signed-in member's own.
  my_plan() {
    const m = newestPlan(S.session && S.session.user.id);
    return m && m.plan && (!m.until || new Date(m.until) > new Date()) ? { plan: m.plan, how: m.how, from: m.from, until: m.until } : null;
  },
  may_start(a) {
    return ['business', 'office', 'event', 'series', 'board', 'group', 'team_invite', 'event_invite', 'list', 'contact', 'wire', 'organizer'].includes(a.p_what)
      ? { ok: true } : { __error: { code: '22023', message: 'may_start: unknown thing to start: ' + a.p_what } };
  },
  // the three admin ones: any admin with the code entered (admin_status(), so S.adm)
  admin_plans(a) {
    if (!derived.admin_status().unlocked) return { __error: { code: 'P0001', message: 'admins only' } };
    const ids = [...new Set(a.p_profiles || [])];
    return { plans: PLANS, people: ids.map(newestPlan).filter(Boolean),
      none: (S.tables.profiles || []).filter(p => ids.includes(p.id) && (p.deleted_at || p.backoffice)).map(p => p.id) };
  },
  admin_plan_set(a) {
    if (!derived.admin_status().unlocked) return { __error: { code: 'P0001', message: 'admins only' } };
    if (a.p_plan && !PLANS.includes(a.p_plan)) return { __error: { code: '22023', message: 'unknown plan' } };
    if (!a.p_plan && a.p_until) return { __error: { code: '22023', message: 'an end date needs a plan' } };
    if (a.p_until && new Date(a.p_until) <= new Date()) return { __error: { code: '22023', message: 'the end date is in the past' } };
    return addPlan(a.p_profile, { plan: a.p_plan || null, how: a.p_plan ? 'comp' : null, from: new Date().toISOString(), until: a.p_until || null });
  },
  admin_plan_extra_set(a) {
    if (!derived.admin_status().unlocked) return { __error: { code: 'P0001', message: 'admins only' } };
    if (![a.p_businesses, a.p_team_places].every(n => Number.isInteger(n) && n >= 0 && n <= 100)) return { __error: { code: '22023', message: 'extras are from 0 to 100' } };
    return addPlan(a.p_profile, { extra_businesses: a.p_businesses, extra_team_places: a.p_team_places });
  },
  // Hidden events 12: Admin → Private events, the office account's only, with the code entered (admin_status(), so S.adm).
  // The refusal is a plain `raise exception`, so its code is P0001. Both answer from the tables, past who can read the
  // event. The list has no title. Each `ok` open adds a row to window.__adminAudit, as the database writes private.admin_audit.
  admin_hidden_events() {
    const s = derived.admin_status(), T = S.tables; if (!s.unlocked || !s.backoffice) return { __error: { code: 'P0001', message: 'not allowed' } };
    return (T.events || []).filter(e => e.visibility === 'hidden').sort((x, y) => new Date(y.starts_at) - new Date(x.starts_at)).slice(0, 200)
      .map(e => ({ id: e.id, starts_at: e.starts_at, timezone: e.timezone, cancelled: !!e.cancelled, business: ((T.businesses || []).find(b => b.id === e.business_id) || {}).name || null }));
  },
  admin_event_open(a) {
    const s = derived.admin_status(), T = S.tables; if (!s.unlocked || !s.backoffice) return { __error: { code: 'P0001', message: 'not allowed' } };
    const e = (T.events || []).find(x => x.id === a.p_event); if (!e) return { status: 'not_found' };
    if (e.visibility !== 'hidden') return { status: 'not_hidden' };
    const on = r => r.event_id === e.id, who = id => { const p = (T.profiles || []).find(x => x.id === id) || {}; return { first_name: p.first_name ?? null, last_name: p.last_name ?? null }; };
    const said = (T.rsvps || []).filter(on), ids = [...new Set([...(T.event_invites || []).filter(on), ...said].map(r => r.profile_id))], biz = (T.businesses || []).find(b => b.id === e.business_id);
    const at = new Date().toISOString(); (window.__adminAudit = window.__adminAudit || []).push({ actor: S.session.user.id, action: 'event_open', args: { event: e.id }, at });
    const event = {}; ['id', 'title', 'description', 'starts_at', 'ends_at', 'timezone', 'city', 'venue', 'address', 'visibility', 'email_guests', 'series_id'].forEach(k => { event[k] = e[k] ?? null; });
    return { status: 'ok', opened_at: at, event: Object.assign(event, { cancelled: !!e.cancelled, business: biz ? { id: biz.id, name: biz.name } : null }),
      organizers: [...new Set([e.host_id, ...(T.event_organizers || []).filter(on).map(o => o.profile_id)].filter(Boolean))].map(who),
      people: ids.map(id => { const r = said.find(x => x.profile_id === id), status = r ? r.status : 'invited';
        return r && r.visibility === 'anonymous' ? { first_name: null, last_name: null, anonymous: true, status } : Object.assign(who(id), { status }); }).sort((x, y) => (x.anonymous ? 1 : 0) - (y.anonymous ? 1 : 0)),   // anonymous ones last
      guests: (T.guest_invites || []).filter(on).map(g => ({ name: (g.guest_name && !/[^@\s]+@[^@\s]+\.[^@\s]+/.test(g.guest_name)) ? g.guest_name : null, status: g.rsvp || 'invited' })) };
  },
  // Reports about people (new-look 58 part 3), as 20261230112759_person_reports.sql answers. S.reports is the table: rows of
  // { id, about, about_first, about_id, about_line, avatar_path, from, from_first, reason, note, sent_at, opened, done, reported,
  // blocked_by, can_reply, replies }, reported and blocked_by as the database would count them. A former member's names are ''. Asked by any admin whose kind
  // is super, with the code entered; the menu's number is null for anyone else.
  admin_reports_page(a) {
    const st = a.p_status ?? 'open', sort = a.p_sort ?? 'sent_at', down = a.p_dir !== 'asc', all = [...(S.reports || []).map(reportRow), ...(S.kept || []).map(keptRow)];
    if (!readsReports()) return raised('admins only');
    if (!['open', 'done', 'all', ...(S.noHolds ? [] : ['hold'])].includes(st)) return raised('bad status');
    const key = { about: x => x.about.toLowerCase(), from: x => x.from.toLowerCase(), reason: x => String(['unwanted', 'unsafe', 'pretending', 'other'].indexOf(x.reason)),
      status: x => x.new ? '2' : x.status === 'open' ? '1' : '0', sent_at: x => new Date(x.sent_at).toISOString() }[sort];
    if (!key) return raised('bad sort');
    const by = (x, y) => x < y ? -1 : x > y ? 1 : 0, n = k => all.filter(x => x.status === k).length;
    const list = all.filter(x => st === 'all' || (st === 'hold' ? x.on_hold : x.status === st)).sort((x, y) => by(key(x), key(y)) * (down ? -1 : 1) || new Date(y.sent_at) - new Date(x.sent_at) || by(x.id, y.id));
    const from = Math.max(a.p_offset ?? 0, 0), lim = Math.min(Math.max(a.p_limit ?? 50, 1), 200);
    return { rows: list.slice(from, from + lim), total: list.length, counts: { open: n('open'), done: n('done'), all: all.length, ...(S.noHolds ? {} : { hold: all.filter(x => x.on_hold).length }) } };
  },
  admin_report_open(a) {
    if (!readsReports()) return raised('admins only');
    const k = (S.kept || []).find(r => r.id === a.p_id);
    if (k) { k.opened = true; return { ...keptRow(k), email: k.email, about_first: k.about_first || null, about_id: k.about_id || null, avatar_path: null, hold_since: k.hold_since, hold_until: k.hold_until, kept_months: null,
      deleting_at: k.deleting_at || null, deleted_at: k.deleted_at, why: k.why || null, reports: k.reports || [], ...(k.kind === 'kept' ? { joined: k.joined || [] } : {}) }; }
    const x = (S.reports || []).find(r => r.id === a.p_id); if (!x) return raised('no such report', 'P0002');
    x.opened = true;
    return Object.assign(reportRow(x), { note: x.note || null, about_id: x.about_id, about_line: x.about_line || '', avatar_path: x.avatar_path || null,
      from_first: x.from_first ?? '', about_first: x.about_first ?? '', reported: x.reported, blocked_by: x.blocked_by },
      S.noHolds ? {} : { hold_since: (holdOn(x.about_id) || {}).started_at || null, deleting_at: holdOn(x.about_id) ? x.deleting_at || null : null, hold_email: (holdOn(x.about_id) || {}).email || null, hold_until: (holdOn(x.about_id) || {}).until || null,
        kept_months: holdOn(x.about_id) && x.deleting_at && !holdOn(x.about_id).until && S.keptMonths || null },   // deleting_at: only while on hold
      'reporters' in x ? { reporters: x.reporters } : {}, 'only_admin' in x ? { only_admin: x.only_admin } : {},
      'can_reply' in x ? { can_reply: x.can_reply, replies: x.replies || [] } : {});   // neither: a database from before replies
  },
  // As 20261230213716_hold_emails.sql answers
  admin_report_reply(a) {
    if (!readsReports()) return raised('admins only');
    const words = String(a.p_message || '').trim(), x = (S.reports || []).find(r => r.id === a.p_report);
    if (!words) return raised('no message', '22023');
    if (words.length > 2000) return raised('message too long', '22023');
    if (!x) return raised('no such report', 'P0002');
    const was = (x.replies = x.replies || []).find(r => r.id === a.p_id);
    if (was) return was.message === words ? { state: 'sent' } : raised('already used', '22023');
    if (!x.can_reply) return raised('no address', '22023');
    x.replies.push({ id: a.p_id, message: words, sent_at: new Date().toISOString(), email: 'waiting' });
    return { state: 'sent' };
  },
  admin_report_done(a) {
    if (!readsReports()) return raised('admins only');
    const x = [...(S.reports || []), ...(S.kept || []).filter(r => r.kind === 'joined')].find(r => r.id === a.p_id); if (!x) return raised('no such report', 'P0002');
    x.done = true;
    return { state: 'done' };
  },
  // S.neverHeld = [ids]: an app owner's account, or the office's. Twice changes nothing: the first hold stays, its message too
  admin_hold_put(a) {
    if (!readsReports()) return raised('admins only');
    const x = (S.reports || []).find(r => r.about_id === a.p_member); if (!x) return raised('no such member', 'P0002');
    if ((S.neverHeld || []).includes(a.p_member)) return raised('not this account', '22023');
    if (a.p_message && [...a.p_message].length > 2000) return raised('message too long', '22023');
    if (a.p_report && !(S.reports || []).some(r => r.id === a.p_report && r.about_id === a.p_member)) return raised('no such report', 'P0002');
    S.holds = S.holds || {};
    const was = S.holds[a.p_member];   // as 20261230225324_hold_tells.sql answers: other words on someone on hold are left out
    if (!was) S.holds[a.p_member] = { started_at: new Date().toISOString(), message: a.p_message || null, report: a.p_report || null, email: !a.p_message ? null : S.deadEmail ? 'not_sent' : 'waiting' };
    if (!was && S.deadEmail && a.p_message) return { state: 'on_hold', email: 'not_sent' };
    return was && a.p_message && was.message !== a.p_message ? { state: 'on_hold', already: true } : { state: 'on_hold' };
  },
  admin_hold_end(a) {
    if (!readsReports()) return raised('admins only');
    if (!(S.reports || []).some(r => r.about_id === a.p_member) && !joinedNow(a.p_member)) return raised('no such member', 'P0002');
    if (S.kept) S.kept = S.kept.filter(x => x !== joinedNow(a.p_member));
    if (S.holds) delete S.holds[a.p_member];
    return { state: 'off_hold' };
  },
  admin_kept_hold_end(a) {
    if (!readsReports()) return raised('admins only');
    if (S.kept) S.kept = S.kept.filter(x => x.id !== a.p_kept);
    return { state: 'off_hold' };
  },
  // As 20261230233501_account_closing.sql and 20261231023504_hold_last_answers.sql answer. The reports about them go with the account. S.accountsClosed:
  // the ids. S.deadEmail = true: their address is known not to work
  admin_account_close(a) {
    if (!readsReports()) return raised('admins only');
    if ((S.accountsClosed = S.accountsClosed || []).includes(a.p_member)) return { state: 'closed', already: true };
    const again = joinedNow(a.p_member), x = again || (S.reports || []).find(r => r.about_id === a.p_member); if (!x) return raised('no such member', 'P0002');
    if (!again && !holdOn(a.p_member)) return raised('not on hold', '22023');
    if ((x.only_admin || []).length) return { state: 'only_admin', count: x.only_admin.length, businesses: x.only_admin };
    const plain = s => String(s || '').replace(/[’‘]/g, "'").replace(/\s+/g, ' ').trim().normalize('NFC').toLowerCase();
    if (plain(a.p_name) !== plain(x.about)) return raised('wrong name', '22023');
    S.accountsClosed.push(a.p_member); if (S.holds) delete S.holds[a.p_member];
    if (again) Object.assign(again, { kind: 'kept', id: 'kept-' + again.id, about: null, about_first: null, about_id: null, sent_at: again.deleted_at });   // the kept row is back
    S.reports = S.reports.filter(r => r.about_id !== a.p_member);
    return S.deadEmail ? { state: 'closed', email: 'not_sent' } : { state: 'closed' };
  },
  my_hold() { if (S.onHold && S.onHold.email_failed) return { on_hold: true, email_failed: true, deleting_at: S.onHold.deleting_at || null, until: null, kept_months: S.onHold.kept_months || null }; const p = (S.tables.profiles || []).find(x => S.session && x.id === S.session.user.id); return { on_hold: !!S.onHold, deleting_at: (S.onHold ? S.onHold.deleting_at : p && p.deleting_at) || null, until: (S.onHold || {}).until || null, kept_months: (S.onHold || {}).kept_months || null }; },
  // true only for someone on hold you have nothing to do with; by handle, only where the handle would find them
  member_unavailable(a) {
    const uid = S.session && S.session.user.id, T = S.tables;
    const p = (T.profiles || []).find(x => a.p_member ? x.id === a.p_member : (x.handle || '').toLowerCase() === String(a.p_handle || '').toLowerCase() && x.find_level !== 'nobody');
    if (!p || !(S.heldMembers || []).includes(p.id) || blockOf(p.id) || shutOut(p.id)) return false;
    return !(T.connections || []).some(c => [c.requester, c.addressee].includes(uid) && [c.requester, c.addressee].includes(p.id))
      && !(T.saved_contacts || []).some(s => s.owner === uid && s.member === p.id && !s.removed_at);
  },
  // As 20261230225344_hold_answers.sql answers: null for anyone not on hold, and with a block either way
  member_away(a) {
    const uid = S.session && S.session.user.id, T = S.tables, two = x => [x.requester, x.addressee];
    const p = (T.profiles || []).concat(S.names || []).find(x => a.p_member ? x.id === a.p_member : (x.handle || '').toLowerCase() === String(a.p_handle || '').toLowerCase() && x.find_level !== 'nobody');
    if (!p || !isHeldMember(p.id) || blockOf(p.id) || shutOut(p.id)) return null;
    const c = (T.connections || []).find(x => two(x).includes(uid) && two(x).includes(p.id)), live = c && c.status === 'pending' && askLive(c) && !(S.notNows || []).includes(c.id);
    const state = (c && c.status === 'accepted') || (T.saved_contacts || []).some(s => s.owner === uid && s.member === p.id && !s.removed_at) ? 'details'
      : live ? c.requester === uid ? 'asked' : 'request' : 'card';
    return state === 'card' ? { state } : { state, id: p.id, first_name: p.first_name, last_name: p.last_name };
  },
  admin_reports_open_count() { return readsReports() ? [...(S.reports || []), ...(S.kept || []).filter(r => r.kind === 'joined')].filter(r => !r.done).length : null; },
  // Cards: personal plus one per work email, each with its own code
  my_cards() {
    if (!S.cards) {
      const uid = S.session && S.session.user.id, base = S.rpc.my_card_token || '00000000-0000-4000-8000-00000000000f';
      S.cards = [{ id: 'card-p', kind: 'personal', code: base, work_email_id: null, code_changed_at: null }]
        .concat((S.tables.work_emails || []).filter(w => w.profile_id === uid).map((w, i) => {
          const b = (S.tables.businesses || []).find(x => x.id === w.business_id);
          return { id: 'card-w' + i, kind: 'work', code: '00000000-0000-4000-8000-0000000001' + String(i).padStart(2, '0'), work_email_id: w.id, title: w.title, business: b && b.name, code_changed_at: null };
        }));
    }
    // whose cards these are, so record_share refuses them to another member signed in later in the same tab
    S.cards.forEach(c => { if (!c.owner) Object.defineProperty(c, 'owner', { value: S.session && S.session.user.id, enumerable: false }); });
    return S.cards;
  },
  new_card_codes(a) {
    derived.my_cards();
    S.cards.forEach(c => { if ((a.p_cards || []).includes(c.id)) { c.code = '00000000-0000-4000-8000-' + String(Math.floor(Math.random() * 1e12)).padStart(12, '0'); c.code_changed_at = new Date().toISOString(); } });
    return S.cards;
  },
  open_card() { return S.cardHeld && !S.noHolds ? raised('card not available', 'FS002') : S.rpc.public_card ?? null; },
  my_delete_check() { return { only_admin: [], events_lost: 0 }; },
  set_account_deleting(a) { if (!S.onHold) return a.p_on ? new Date().toISOString() : null;
    return S.onHold.deleting_at = a.p_on ? S.onHold.deleting_at || new Date().toISOString() : null; },   // on hold, the first date stays
  // Shares keep their rows in S.tables.card_shares, as record_share() does (20261204010653_card_codes_and_shares.sql):
  // not signed in, a card that isn't yours (a pass-on is let through: the fake keeps no pass-on rules), then the
  // unique tag, refused with 23505 as the database's insert is
  record_share(a) {
    const uid = S.session && S.session.user.id, T = S.tables.card_shares = S.tables.card_shares || [];
    if (!uid) return { __error: { code: 'P0001', message: 'not signed in' } };
    if (!/^pass_/.test(a.p_method || '') && !derived.my_cards().some(c => c.id === a.p_card && (c.owner || uid) === uid)) return { __error: { code: 'P0001', message: 'not your card' } };
    if (T.some(x => x.tag === a.p_tag)) return { __error: { code: '23505', message: 'duplicate key value violates unique constraint "card_shares_tag_key"' } };
    T.push({ id: 'share-' + T.length, tag: a.p_tag, card_id: a.p_card, sharer_id: uid, method: a.p_method, created_at: new Date().toISOString() });
    return null;
  },
  // Pinning a note unpins the one pinned before for the same person, business or event
  note_pin(a) {
    const L = S.tables.conversation_links || [];
    L.filter(l => l.kind === a.p_kind && l.target === a.p_target && l.pinned_at && (a.p_on || l.conversation_id === a.p_conversation)).forEach(l => { l.pinned_at = null; });
    if (a.p_on) L.filter(l => l.conversation_id === a.p_conversation && l.kind === a.p_kind && l.target === a.p_target).forEach(l => { l.pinned_at = new Date().toISOString(); });
    return null;
  },
  // ---- The directory and requests (tickets 15 and 16; contract: the header of 20261209153442_directory_no_spam.sql) ----
  // A test may set S.requests = { used: n, resets_at: iso } for the daily limit (20 in any 24 hours); the same count
  // refuses a direct insert into connections (see insert above), as the database's trigger does.
  directory_table(a) {
    const uid = S.session && S.session.user.id, T = S.tables;
    const team = new Set((T.business_members || []).filter(x => x.profile_id === uid).map(x => x.business_id));
    const grp = Object.fromEntries((T.lists || []).filter(g => g.business_id ? team.has(g.business_id) : g.owner === uid).map(g => [g.id, g]));
    const listsOf = id => { const x = (T.list_members || []).filter(m => m.profile_id === id && grp[m.list_id]).map(m => ({ id: m.list_id, name: grp[m.list_id].name, business_id: grp[m.list_id].business_id || null })); return x.length ? x : null; };
    const roleTerms = p => [...new Set(String(p.roles || '').split(/[,;|·]/).map(x => x.trim()).filter(Boolean))];
    // as the SQL: each link checked on its own, and the state ranks connected, then a request they sent you, then one
    // you sent them, then saved (both requests waiting shows as received); "request" prefers sent, "saved" is the save
    const relOf = p => {
      const cs = T.connections || [], pend = (a, b) => cs.some(x => x.status === 'pending' && x.requester === a && x.addressee === b);
      const rel = { connected: cs.some(x => x.status === 'accepted' && ((x.requester === uid && x.addressee === p.id) || (x.addressee === uid && x.requester === p.id))),
        sent: pend(uid, p.id), received: cs.some(x => x.status === 'pending' && x.requester === p.id && x.addressee === uid && !putOff(x, uid)), saved: !blockOf(p.id) && (T.saved_contacts || []).some(s => s.owner === uid && s.member === p.id && !s.removed_at) };
      rel.state = rel.connected ? 'connected' : rel.received ? 'request_received' : rel.sent ? 'request_sent' : rel.saved ? 'saved' : 'none';
      return rel;
    };
    // findable only: never the caller, anyone with the switch off, or an account being deleted
    let rows = (T.profiles || []).filter(p => p.searchable === true && p.id !== uid && !p.deleting_at).map(p => {
      const rel = relOf(p), st = rel.state;
      return { kind: 'member', id: p.id, handle: p.handle, first_name: p.first_name || null, last_name: p.last_name || null, name: [p.first_name, p.last_name].filter(Boolean).join(' '),
        aka: p.aka || null, roles: p.roles || null, city: p.city || null, avatar_path: p.card_photo ? (p.avatar_path || null) : null,
        business: p.business || p.company || null, business_handle: p.business_handle || null,
        email: null, email_hidden: true, phone: null, how_met: null, added: null, met: null,
        state: st, request: rel.connected ? null : rel.sent ? 'sent' : rel.received ? 'received' : null, saved: rel.saved, blocked: !!blockOf(p.id), lists: listsOf(p.id), _roles: roleTerms(p) };
    });
    const q = (a.p_q || '').toLowerCase().trim();
    // whom you block is left out, unless every word typed is in what they're called
    rows = rows.filter(r => !r.blocked || (q && q.split(/\s+/).every(w => [r.first_name, r.last_name, r.aka, r.handle].join(' ').toLowerCase().includes(w))));
    if (q) rows = rows.filter(r => q.split(/\s+/).every(w => [r.name, r.handle, r.aka, r.business, r.roles, r.city].join(' ').toLowerCase().includes(w)));
    const lowSort = xs => xs.sort((x, y) => x.toLowerCase().localeCompare(y.toLowerCase()));
    const roleMap = {}; rows.forEach(r => r._roles.forEach(t => { roleMap[t.toLowerCase()] = roleMap[t.toLowerCase()] || t; }));
    const facets = { cities: lowSort([...new Set(rows.map(r => r.city).filter(Boolean))]), roles: lowSort(Object.values(roleMap)) };
    const f = a.p_filters || {};
    if (f.city) rows = rows.filter(r => (r.city || '').toLowerCase() === String(f.city).toLowerCase());
    if (f.role) rows = rows.filter(r => r._roles.some(t => t.toLowerCase() === String(f.role).toLowerCase()));
    const counts = { all: rows.length }; ['none', 'saved', 'request_sent', 'request_received', 'connected'].forEach(k => { counts[k] = rows.filter(r => r.state === k).length; });
    const list = f.state ? rows.filter(r => r.state === f.state) : rows;
    const key = { city: r => (r.city || '').toLowerCase(), role: r => (r.roles || '').toLowerCase(), business: r => (r.business || '').toLowerCase() }[a.p_sort] || (r => r.name.toLowerCase());
    const dir = (a.p_dir || 'asc') === 'desc' ? -1 : 1;
    list.sort((x, y) => { const kx = key(x), ky = key(y); if (!kx && ky) return 1; if (kx && !ky) return -1; return (kx.localeCompare(ky) * dir) || x.name.localeCompare(y.name); });
    const off = a.p_offset || 0, lim = Math.min(a.p_limit || 50, 500);
    return { counts, total: list.length, rows: list.slice(off, off + lim).map(r => { const x = Object.assign({}, r); delete x._roles; return x; }), facets, requests: requestsNow() };
  },
  connect_request(a) {
    const uid = S.session && S.session.user.id, T = S.tables, cs = T.connections = T.connections || [];
    const p = (T.profiles || []).find(x => x.id === a.p_member);
    if (!p || p.id === uid || p.deleting_at) return { __error: { code: 'P0002', message: 'no such member' } };
    const msg = String(a.p_message || '').trim() || null;
    if (msg && [...msg].length > 200) return { __error: { code: '22023', message: 'message length' } };
    if (blockOf(p.id)) return { state: 'blocked' };
    let c = cs.find(x => (x.requester === uid && x.addressee === p.id) || (x.addressee === uid && x.requester === p.id));
    if (c && c.status === 'pending' && !askLive(c)) { cs.splice(cs.indexOf(c), 1); c = null; }   // run out: it holds nobody
    if (shutOut(p.id) && !(c && c.status === 'pending' && c.requester === uid)) return { state: 'unavailable' };
    if (isHeldMember(p.id) && (!c || (c.status === 'pending' && c.requester !== uid))) return { state: 'unavailable' };
    if (c && c.status !== 'accepted' && c.requester === p.id) { c.status = 'accepted'; c.accepted_at = new Date().toISOString(); return { state: 'connected', connection_id: c.id, new: false, requests: requestsNow() }; }
    if (c) return { state: c.status === 'accepted' ? 'connected' : 'request_sent', connection_id: c.id, new: false, requests: requestsNow() };
    if (waitFor(p.id)) return { state: 'wait', connection_id: null, new: false, until: waitFor(p.id), requests: requestsNow(), ...waitWhy(p.id) };
    const r = S.requests = S.requests || { used: 0, resets_at: null };
    if (r.used >= 20) return { __error: { code: 'FS429', message: 'daily request limit', details: r.resets_at || new Date(Date.now() + 3600e3).toISOString() } };
    r.used++;
    const row = { id: 'conn-' + Math.random().toString(36).slice(2), requester: uid, addressee: p.id, status: p.auto_accept ? 'accepted' : 'pending',
      source: a.p_source === 'event_invite' || (a.p_source === 'directory' && p.searchable) ? a.p_source : 'app', message: msg, created_at: new Date().toISOString() };
    cs.push(row);
    return { state: p.auto_accept ? 'connected' : 'request_sent', connection_id: row.id, new: true, requests: requestsNow() };
  },
  // Ticket 43 (20261213110425_first_link_kept.sql): accept, decline and remove go through functions, on the database's clock
  connection_accept(a) {
    const uid = S.session && S.session.user.id, c = (S.tables.connections || []).find(x => x.id === a.p_connection && (x.requester === uid || x.addressee === uid));
    if (c && c.status === 'pending' && c.addressee === uid && askLive(c) && isHeldMember(c.requester) && !blockOf(c.requester) && !shutOut(c.requester)) return { __error: { code: 'P0002', message: 'not available', details: 'away' } };
    if (!c || (c.status === 'pending' && (c.addressee !== uid || !askLive(c) || blockOf(c.requester) || shutOut(c.requester)))) return { __error: { code: 'P0002', message: 'no such request', details: 'gone' } };
    if (c.status === 'pending') { c.status = 'accepted'; c.accepted_at = new Date().toISOString(); }
    return { state: 'connected', connection_id: c.id };
  },
  connection_decline(a) {
    const uid = S.session && S.session.user.id, c = (S.tables.connections || []).find(x => x.id === a.p_connection && x.addressee === uid && x.status === 'pending' && askLive(x));
    if (!c) return { state: 'none', gone: true };
    (S.notNows = S.notNows || []).push(c.id);
    return { state: 'declined' };
  },
  // new-look 58: ending a connection puts each in the other's saved contacts
  connection_remove(a) {
    const uid = S.session && S.session.user.id, T = S.tables, c = (T.connections || []).find(x => x.id === a.p_connection && (x.requester === uid || x.addressee === uid));
    if (!c) return { state: 'none' };
    if (c.status === 'pending' && c.addressee === uid) return { state: askLive(c) ? (derived.connection_decline(a), 'removed') : 'none' };   // a Not now
    T.connections = T.connections.filter(x => x !== c);
    if (c.status === 'pending') (S.waits = S.waits || {})[c.addressee] = againFrom(c);
    if (c.status === 'accepted') for (const [owner, member] of [[c.requester, c.addressee], [c.addressee, c.requester]]) {
      const s = (T.saved_contacts = T.saved_contacts || []).find(x => x.owner === owner && x.member === member);
      if (s) s.removed_at = null; else T.saved_contacts.push({ owner, member, source: 'disconnected', created_at: new Date().toISOString(), removed_at: null });
    }
    return { state: 'removed' };
  },
  // new-look 120 (scan_asks): a scan asks. A test puts it in a state with
  //   S.tables.connections   a pending row (source 'scan') is an ask; accepted, a connection
  //   S.tables.card_shares   a row { tag, sharer_id: the card's owner, method: 'show' } makes ?t=<tag> a scan in person;
  //                          with card_id and created_at, only for that card and since its last new code, read from
  //   S.tables.cards         { id, profile_id, kind, work_email_id, code_changed_at }
  //   S.asks[connection id]  { in_person, message, event: { id, title }, card } of a waiting ask, as asks_for_me gives them
  //   S.notNows              ids of the asks the signed-in member pressed Not now on
  //   S.waits[member id]     until when the signed-in member can't ask that member again (they took an ask back)
  //   S.requests             { used: 20, resets_at } for the day's limit; S.noCard = true for a link to no card
  // The card's owner is the member in S.tables.profiles with the link's handle
  ask_by_card(a) {
    const uid = S.session && S.session.user.id, T = S.tables, cs = T.connections = T.connections || [], o = cardOwner(a);
    if (!uid) return { __error: { code: '42501', message: 'not allowed' } };
    if (!o) return { state: 'no_card' };
    if (o.id === uid) return { state: 'own_card' };
    const here = onScreen(a, o), now = new Date().toISOString(), extra = { in_person: here, card: { kind: 'personal' } };
    if (blockOf(o.id)) return { state: 'blocked' };
    const c = cs.find(x => (x.requester === uid && x.addressee === o.id) || (x.addressee === uid && x.requester === o.id));
    if (shutOut(o.id) && !(c && c.status === 'pending' && c.requester === uid)) return { state: 'unavailable' };
    if (c && c.status !== 'pending') return { state: 'already_connected', connection_id: c.id };
    if (c && !askLive(c)) cs.splice(cs.indexOf(c), 1);
    else if (c && c.requester === o.id) { c.status = 'accepted'; c.accepted_at = now; return { state: 'connected_now', connection_id: c.id }; }
    else if (c) {
      if (here) { c.created_at = now; c.source = 'scan'; (S.asks = S.asks || {})[c.id] = Object.assign({}, S.asks[c.id], extra); S.notNows = (S.notNows || []).filter(x => x !== c.id); }
      return { state: 'sent', connection_id: c.id, sent_at: c.created_at };
    }
    if (!here && waitFor(o.id)) return { state: 'wait', until: waitFor(o.id), ...waitWhy(o.id) };
    if (!here) {
      const r = S.requests = S.requests || { used: 0, resets_at: null };
      if (r.used >= 20) return { state: 'limit', resets_at: r.resets_at || new Date(Date.now() + 3600e3).toISOString(), requests: requestsNow() };
      r.used++;
    }
    const row = { id: 'conn-' + Math.random().toString(36).slice(2), requester: uid, addressee: o.id, status: 'pending', source: 'scan', created_at: now, accepted_at: null };
    cs.push(row); (S.asks = S.asks || {})[row.id] = extra;
    return { state: 'sent', connection_id: row.id, sent_at: now };
  },
  card_state(a) {
    const uid = S.session && S.session.user.id, T = S.tables, o = cardOwner(a);
    if (!uid || !(T.profiles || []).some(p => p.id === uid)) return null;
    if (!o) return { state: 'no_card' };
    if (o.id === uid) return { state: 'own_card' };
    if (blockOf(o.id)) return { state: 'blocked', in_person: onScreen(a, o), member: o.id };
    const here = onScreen(a, o), c = (T.connections || []).find(x => (x.requester === uid && x.addressee === o.id) || (x.addressee === uid && x.requester === o.id));
    const ask = c && (S.asks || {})[c.id] || {};
    if (c && c.status === 'accepted') return { state: 'connected', in_person: here, connection_id: c.id, since: c.accepted_at || c.created_at || null, asked_at: c.created_at || null,
      source: c.source || 'app', you_asked: c.requester === uid, card: c.source === 'scan' ? ask.card || { kind: 'personal' } : null, event: ask.event || null,
      person: { id: o.id, handle: o.handle, first_name: o.first_name || null, last_name: o.last_name || null, aka: o.aka || null, email: o.email || null }, work_email: ask.work_email || null };
    if (c && askLive(c) && c.requester === uid) return { state: 'asked', in_person: here, connection_id: c.id, sent_at: c.created_at || null, ask_again_from: againFrom(c) };
    if (c && askLive(c)) return { state: 'none', in_person: here, asked_you: !(S.notNows || []).includes(c.id) };
    if (!here && waitFor(o.id)) return { state: 'wait', in_person: false, until: waitFor(o.id), ...waitWhy(o.id) };
    return { state: 'none', in_person: here, asked_you: false };
  },
  // new-look 58 part 2 (person_blocks). A test puts it in a state with
  //   S.blocks     [{ member, blocked_at }], whom the signed-in member has blocked
  //   S.blockedBy  ids of the members who have blocked the signed-in member
  //   S.waitsByBlock  ids of the members in S.waits whose wait comes from your own block
  //   S.shared     what block_question and member_block answer as `shared`: [{ kind: 'board' | 'team', name }]
  // businesses: where they work (work_emails), then the teams they're on (business_members), each once
  block_question(a) {
    const T = S.tables, ids = [...(T.work_emails || []), ...(T.business_members || [])].filter(x => x.profile_id === a.p_member && x.business_id).map(x => x.business_id);
    return { shared: S.shared || [], businesses: [...new Set(ids)].map(id => (T.businesses || []).find(b => b.id === id)).filter(Boolean).map(b => ({ id: b.id, name: b.name, handle: b.handle || null })) };
  },
  member_block(a) {
    const uid = S.session && S.session.user.id, T = S.tables, id = a.p_member;
    if (!id || id === uid || !(T.profiles || []).concat(S.names || []).some(p => p.id === id)) return { __error: { code: 'P0002', message: 'no such member' } };
    if (!blockOf(id)) {
      const c = (T.connections || []).find(x => [x.requester, x.addressee].includes(uid) && [x.requester, x.addressee].includes(id));
      (S.blocks = S.blocks || []).unshift({ member: id, blocked_at: new Date().toISOString() });
      if (c && c.status === 'accepted') derived.connection_remove({ p_connection: c.id });
      else if (c && c.requester === uid) { derived.connection_take_back({ p_connection: c.id }); S.waitsByBlock = [...(S.waitsByBlock || []), id]; }
      else if (c) (S.notNows = S.notNows || []).push(c.id);
    }
    return { state: 'blocked', shared: S.shared || [] };
  },
  member_unblock(a) { S.blocks = (S.blocks || []).filter(b => b.member !== a.p_member); return { state: 'unblocked' }; },
  // new-look 58 part 3 (person_reports). What came in is S.reports; the same id again is the same report, as it was first sent.
  member_report(a) {
    const uid = S.session && S.session.user.id, no = (code, message) => ({ __error: { code, message } }), note = (a.p_note || '').trim();
    if (!a.p_member || a.p_member === uid || !(S.tables.profiles || []).concat(S.names || []).some(p => p.id === a.p_member)) return no('P0002', 'no such member');
    if (!a.p_id) return no('22023', 'no id');
    if (!['unwanted', 'unsafe', 'pretending', 'other'].includes(a.p_reason)) return no('22023', 'bad reason');
    if ([...note].length > 2000) return no('22023', 'note too long');
    S.reports = S.reports || [];
    if (!S.reports.some(r => r.id === a.p_id)) S.reports.push({ id: a.p_id, about: a.p_member, reason: a.p_reason, note: note || null });
    return { state: 'sent' };
  },
  my_blocks() {
    return (S.blocks || []).map(b => { const p = (S.tables.profiles || []).concat(S.names || []).find(x => x.id === b.member);
      return p && { id: p.id, first_name: p.first_name || null, last_name: p.last_name || null, name: [p.first_name, p.last_name].filter(Boolean).join(' '), avatar_path: p.avatar_path || null, blocked_at: b.blocked_at };
    }).filter(Boolean).sort((x, y) => y.blocked_at.localeCompare(x.blocked_at));
  },
  asks_for_me(a) {
    const uid = S.session && S.session.user.id, T = S.tables;
    if (!uid) return null;
    return (T.connections || []).filter(c => c.status === 'pending' && c.addressee === uid && askLive(c) && !(S.notNows || []).includes(c.id) && (!a.p_connection || c.id === a.p_connection))
      .sort((x, y) => String(x.created_at || '').localeCompare(String(y.created_at || ''))).map(c => {
        const p = (T.profiles || []).find(x => x.id === c.requester && !x.deleting_at && !isHeldMember(x.id)), k = (S.asks || {})[c.id] || {}, full = p && p.find_level !== 'exact' && p.find_level !== 'nobody';
        return p && { connection_id: c.id, person: { id: p.id, handle: full ? p.handle : null, first_name: p.first_name || null, last_name: p.last_name || null,
          aka: full && p.aka || null, roles: full && p.roles || null, city: full && p.city || null, avatar_path: p.avatar_path || null },
          source: c.source || 'app', in_person: !!k.in_person, card: c.source === 'scan' ? k.card || { kind: 'personal' } : null, event: k.event || null,
          message: k.message || c.message || null, sent_at: c.created_at || null };
      }).filter(Boolean);
  },
  connection_take_back(a) {
    const uid = S.session && S.session.user.id, T = S.tables, c = (T.connections || []).find(x => x.id === a.p_connection && x.requester === uid);
    if (!c) return { state: 'gone' };
    if (c.status === 'accepted') return { state: 'they_said_yes', connection_id: c.id };
    T.connections = T.connections.filter(x => x !== c);
    if (!askLive(c)) return { state: 'taken_back', until: null };
    (S.waits = S.waits || {})[c.addressee] = againFrom(c); S.waitsByBlock = (S.waitsByBlock || []).filter(x => x !== c.addressee);
    return { state: 'taken_back', until: againFrom(c) };
  },
  my_requests() {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const shape = (c, pid) => { const p = prof[pid]; return p && !p.deleting_at ? { connection_id: c.id, id: p.id, handle: p.handle, first_name: p.first_name || null, last_name: p.last_name || null,
      name: [p.first_name, p.last_name].filter(Boolean).join(' '), aka: p.aka || null, roles: p.roles || null, city: p.city || null, avatar_path: !isHeldMember(p.id) && p.avatar_path || null,
      business: null, business_handle: null, message: c.message || null, source: c.source || 'app', sent_at: c.created_at || null,
      // ticket 53: name and picture only from someone not on "Anyone on the app" (find_level set to exact or nobody here)
      ...(p.find_level === 'exact' || p.find_level === 'nobody' ? { handle: null, aka: null, roles: null, city: null } : {}) } : null; };
    const pend = (T.connections || []).filter(c => c.status === 'pending' && askLive(c) && !(c.addressee === uid && (S.notNows || []).includes(c.id))).sort((x, y) => String(y.created_at || '').localeCompare(String(x.created_at || '')));
    return { received: pend.filter(c => c.addressee === uid && !isHeldMember(c.requester)).map(c => shape(c, c.requester)).filter(Boolean),
      sent: pend.filter(c => c.requester === uid).map(c => { const x = shape(c, c.addressee); return x && Object.assign(x, { ask_again_from: againFrom(c) }); }).filter(Boolean), requests: requestsNow() };
  },
  // Batch 3, tickets 18 and 19 (Settings: businesses that have you; holiday and stop; what you missed). S.bizLinks is
  // what my_business_links() returns; the calls Settings makes change it the way the database would. S.notes is the
  // notes list: 'holiday_over' ones only with p_all, as my_notifications, my_notification_count and notifications_seen.
  // S.oldDb: the database before the batch 3 migration, which has no my_business_links and no p_all (PGRST202)
  my_business_links() { return S.oldDb ? noFn('my_business_links') : S.bizLinks || []; },
  leave_business_lists(a) { const l = (S.bizLinks || []).find(x => x.business_id === a.p_business);
    if (l) Object.assign(l, { left: true, can_remove: false, links: (l.links || []).filter(k => k.type !== 'added') }); return null; },
  allow_business_lists(a) { const l = (S.bizLinks || []).find(x => x.business_id === a.p_business); if (l) l.left = false; return null; },
  // Settings' switch (20261218055719_lists_names_added.sql): your own profile_private row; on unless it says false.
  business_lists_setting() { const uid = S.session && S.session.user.id, r = (S.tables.profile_private || []).find(x => x.id === uid);
    return !r || r.business_lists !== false; },
  business_lists_set(a) { const uid = S.session && S.session.user.id, T = S.tables, all = T.profile_private = T.profile_private || [];
    if (typeof a.p_on !== 'boolean') return { __error: { code: '22004', message: 'p_on is null' } };
    let r = all.find(x => x.id === uid); if (!r) all.push(r = { id: uid });
    r.business_lists = a.p_on; return null; },
  // The date of birth, saved once (20261229181725_birth_year.sql): your own profile_private row; it answers its state only.
  birthday_save(a) { const uid = S.session && S.session.user.id, T = S.tables, me = (T.profiles || []).find(x => x.id === uid), all = T.profile_private = T.profile_private || [];
    if (!me || me.deleted_at) return { state: 'not_member' };
    if (me.backoffice) return { state: 'office' };
    if (me.deleting_at) return { state: 'leaving' };
    let r = all.find(x => x.id === uid); if (r && r.birth_year) return { state: 'locked' };
    const d = a.p_day, m = a.p_month, y = a.p_year, now = new Date();
    if (d == null || m == null || y == null) return { state: 'missing' };
    if (y < 1900 || y > now.getUTCFullYear()) return { state: 'out_of_range' };
    const on = new Date(Date.UTC(y, m - 1, d));
    if (on.getUTCMonth() !== m - 1 || on.getUTCDate() !== d) return { state: 'not_a_date' };
    if (on > now) return { state: 'out_of_range' };
    if (!r) all.push(r = { id: uid });
    Object.assign(r, { birth_day: d, birth_month: m, birth_year: y }); return { state: 'saved' }; },
  set_hear_from(a) { const l = a.p_sender_kind === 'business' && (S.bizLinks || []).find(x => x.business_id === a.p_sender_id);
    if (l && ['all', 'invites'].includes(a.p_kind)) l.holiday_until = a.p_state === 'snoozed' ? a.p_until : null; return null; },
  set_sender_email(a) { const l = a.p_sender_kind === 'business' && a.p_kind === 'invites' && (S.bizLinks || []).find(x => x.business_id === a.p_sender_id);
    if (l) { l.stopped = !a.p_on; if (a.p_on) l.holiday_until = null; } return null; },   // back on also clears snoozes (email_turn_on)
  // Ticket 12: joining a team needs a yes. S.teamInvites holds the invites ({ id, business_id, profile_id, title, answer });
  // accepting puts the member on T.business_members, as team_invite_answer does. S.teamRefuse: profile ids that can't be
  // invited (took themselves out, stopped the business). S.teamDailyLimit: every new invite answers 'daily_limit'.
  team_invite(a) { const uid = S.session && S.session.user.id, T = S.tables, inv = (S.teamInvites = S.teamInvites || []);
    if (bizRole(a.p_business) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    if (a.p_profile === uid || (S.teamRefuse || []).includes(a.p_profile)) return { status: 'unavailable' };
    if ((T.business_members || []).some(m => m.business_id === a.p_business && m.profile_id === a.p_profile)) return { status: 'on_team' };
    const w = inv.find(i => i.business_id === a.p_business && i.profile_id === a.p_profile && !i.answer); if (w) return { status: 'waiting', id: w.id };
    if (S.teamDailyLimit) return { status: 'daily_limit' };
    const row = { id: 'ti-' + Math.random().toString(36).slice(2), business_id: a.p_business, profile_id: a.p_profile, title: a.p_title || null, answer: null, created_at: new Date().toISOString() };
    inv.push(row); return { status: 'invited', id: row.id }; },
  team_invites_waiting(a) { if (bizRole(a.p_business) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    const prof = Object.fromEntries((S.tables.profiles || []).map(p => [p.id, p]));
    return (S.teamInvites || []).filter(i => i.business_id === a.p_business && !i.answer && prof[i.profile_id]).map(i => { const p = prof[i.profile_id];
      return { id: i.id, profile_id: p.id, handle: p.handle, first_name: p.first_name, last_name: p.last_name, avatar_path: p.avatar_path || null, title: i.title, created_at: i.created_at }; }); },
  team_invite_withdraw(a) { const i = (S.teamInvites || []).find(x => x.id === a.p_invite);
    if (!i || bizRole(i.business_id) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    if (i.answer) return { status: i.answer }; i.answer = 'withdrawn'; return { status: 'withdrawn' }; },
  my_team_invites() { const uid = S.session && S.session.user.id, biz = Object.fromEntries((S.tables.businesses || []).map(b => [b.id, b]));
    return (S.teamInvites || []).filter(i => i.profile_id === uid && !i.answer && biz[i.business_id]).map(i => ({ id: i.id, business_id: i.business_id,
      business: biz[i.business_id].name, business_handle: biz[i.business_id].handle, title: i.title, created_at: i.created_at })); },
  team_invite_answer(a) { const uid = S.session && S.session.user.id, i = (S.teamInvites || []).find(x => x.id === a.p_invite && x.profile_id === uid);
    if (!i) return { __error: { code: 'P0002', message: 'not found' } };
    if (i.answer) return { status: i.answer };
    i.answer = a.p_accept ? 'accepted' : 'declined';
    inbox().forEach(m => { if (m.points && m.points.id === i.id) m.done = true; });   // message_settled
    if (a.p_accept) (S.tables.business_members = S.tables.business_members || []).push({ business_id: i.business_id, profile_id: uid, role: 'team', title: i.title });
    return { status: i.answer }; },
  team_remove(a) { if (bizRole(a.p_business) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    const T = S.tables, n = (T.business_members || []).length;
    T.business_members = (T.business_members || []).filter(m => !(m.business_id === a.p_business && m.profile_id === a.p_profile));
    if (T.business_members.length === n) return { status: 'not_on_team' };
    clearTicks(a.p_business, a.p_profile); return { status: 'removed' }; },
  // Tickets 14 and 15: a business admin hands an event to another admin of the business (event_hand_on)
  event_hand_on(a) { const T = S.tables, ev = (T.events || []).find(e => e.id === a.p_event);
    if (!ev || !ev.business_id || bizRole(ev.business_id) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    if (bizRole(ev.business_id, a.p_to) !== 'admin') return { status: 'not_admin' };
    if (ev.host_id === a.p_to) return { status: 'unchanged' };
    ev.host_id = a.p_to; return { status: 'handed' }; },
  // Review-fixes 65: a business admin ends a series, started or not (series_end). The series' row, and on one
  // already over the nights brought back since, cancelled again; the nights a first end removes or cancels aren't modelled
  series_end(a) { const s = (S.tables.event_series || []).find(x => x.id === a.p);
    if (!s || bizRole(s.business_id) !== 'admin') return { __error: { code: '42501', message: 'not allowed' } };
    const today = new Intl.DateTimeFormat('en-CA', { timeZone: s.timezone || 'UTC', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
    if (!s.ended_at && (!s.ends_on || s.ends_on >= today)) {
      const set = { ended_at: new Date().toISOString(), ends_on: s.starts_on > today ? s.starts_on : today };
      Object.assign(s, set, { rev: nextRev(s, set) });
    } else {
      const day = at => new Intl.DateTimeFormat('en-CA', { timeZone: s.timezone || 'UTC', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(at)), last = s.ended_at ? day(s.ended_at) : s.ends_on;
      (S.tables.events || []).filter(e => e.series_id === s.id && !e.cancelled && new Date(e.starts_at) > new Date() && (e.occurs_on || day(e.starts_at)) > last)
        .forEach(e => Object.assign(e, { cancelled: true, rev: nextRev(e, { cancelled: true }) }));
    }
    return { status: 'ended' }; },
  team_leave(a) { const uid = S.session && S.session.user.id, T = S.tables, ms = T.business_members || [];
    const mine = ms.find(m => m.business_id === a.p_business && m.profile_id === uid); if (!mine) return { status: 'not_on_team' };
    if (mine.role === 'admin' && !ms.some(m => m.business_id === a.p_business && m.role === 'admin' && m.profile_id !== uid)) return { status: 'last_admin' };
    T.business_members = ms.filter(m => m !== mine); clearTicks(a.p_business, uid); return { status: 'left' }; },
  // The inbox (20261231211721_inbox_store.sql). S.inbox: the member's messages as inbox_page gives them, newest first, plus
  // done_at's place in `done`. A test that has S.notes (or my_notifications) in the old shape gets them turned into messages.
  inbox_page(a) { const tab = a.p_tab || 'priority', picked = (a.p_types || []).length ? a.p_types : INBOX_TYPES, before = m => !a.p_before || m.created_at < a.p_before || (m.created_at === a.p_before && m.id < a.p_before_id);
    if (!['priority', 'everything', 'done'].includes(tab)) return { __error: { code: '22023', message: 'no such tab' } };
    if (!picked.every(x => INBOX_TYPES.includes(x))) return { __error: { code: '22023', message: 'no such type' } };
    if ((a.p_before == null) !== (a.p_before_id == null)) return { __error: { code: '22023', message: 'half a place to start from' } };
    const all = inbox().filter(m => tab === 'done' ? m.done : !m.done && (tab === 'everything' || m.place === 'priority')).sort((x, y) => x.created_at < y.created_at ? 1 : x.created_at > y.created_at ? -1 : y.id - x.id);
    const fit = all.filter(m => picked.includes(m.type)), rest = fit.filter(before), lim = Math.min(Math.max(a.p_limit || 30, 1), 100), rows = rest.slice(0, lim), end = rows[rows.length - 1];
    return { rows, next: rest.length > lim ? { p_before: end.created_at, p_before_id: end.id } : null, total: fit.length, types: Object.fromEntries(INBOX_TYPES.map(x => [x, all.filter(m => m.type === x).length])), unread: inboxUnread() }; },
  inbox_count() { return { unread: inboxUnread() }; },
  inbox_read(a) { const m = inbox().find(x => x.id === a.p_id); if (m) m.read = true; return { found: !!m, unread: inboxUnread() }; },
  inbox_done(a) { const m = inbox().find(x => x.id === a.p_id); if (m) m.done = a.p_on !== false; return { found: !!m, unread: inboxUnread() }; },
  my_notifications(a) { if (S.oldDb && 'p_all' in a) return noFn('my_notifications'); return (S.notes || []).filter(n => a.p_all || n.kind !== 'holiday_over').slice(0, a.lim || 40); },
  my_notification_count(a) { if (S.oldDb && 'p_all' in a) return noFn('my_notification_count'); return (S.notes || []).filter(n => !n.seen && (a.p_all || n.kind !== 'holiday_over')).length; },
  notifications_seen(a) { if (S.oldDb && 'p_all' in a) return noFn('notifications_seen'); (S.notes || []).forEach(n => { if (a.p_all || n.kind !== 'holiday_over') n.seen = true; }); return null; }
};
const INBOX_TYPES = ['mentions', 'events', 'boards', 'connections', 'wires', 'other'];
const INBOX_KINDS = { team_invite: ['priority', 'other'], board_request: ['priority', 'boards'], board_report: ['priority', 'boards'], board_reply: ['priority', 'boards'], board_approved: ['priority', 'boards'],
  wire_cover_due: ['priority', 'wires'], business_claim: ['priority', 'wires'], board_mention: ['everything', 'mentions'], business_mention: ['everything', 'mentions'], board_invite: ['everything', 'boards'],
  board_answer: ['everything', 'boards'], holiday_over: ['everything', 'other'] };
function inbox() {
  if (S.inbox) return S.inbox;
  return S.inbox = (S.notes || S.rpc.my_notifications || []).map(n => { const [place, type] = INBOX_KINDS[n.kind] || ['everything', 'other'], gone = /^gone_/.test(n.actor_handle || '');
    return { id: n.id, kind: n.kind, type, place, created_at: n.created_at, read: !!n.seen, done: false, gone: false, count: n.count || 1, others: n.others || 0,
      from: gone ? { former: true } : n.actor ? { former: false, name: n.actor, handle: n.actor_handle || null, avatar_path: null } : null,
      business: n.business ? { id: n.business_id, name: n.business, handle: n.business_handle || null, logo_path: null } : null, event: null,
      board: n.board_id ? { id: n.board_id, name: n.board } : null, post: n.post_id ? { id: n.post_id, title: n.post } : null, reply_id: n.reply_id || null,
      points: n.kind === 'team_invite' && n.detail ? { kind: 'team_invite', id: n.detail.invite } : null, detail: n.detail || {} }; });
}
const inboxUnread = () => inbox().filter(m => m.place === 'priority' && !m.read && !m.done).length;
// new-look 120: an ask lasts six weeks from the day it was made, and holds the next one that long after its asker took it back
const againFrom = c => new Date((c.created_at ? Date.parse(c.created_at) : Date.now()) + 42 * 864e5).toISOString();
const askLive = c => Date.parse(againFrom(c)) > Date.now();
const waitFor = id => { const u = (S.waits || {})[id]; return u && Date.parse(u) > Date.now() ? u : null; };
// why: your own block took your last ask back (S.waitsByBlock: ids), as private.ask_wait_why()
const waitWhy = id => (S.waitsByBlock || []).includes(id) ? { because: 'block' } : {};
const cardOwner = a => S.noCard || S.cardHeld ? null : (S.tables.profiles || []).find(p => p.handle === a.p_handle && !p.deleting_at && !p.backoffice);
// an ask you pressed Not now on is gone from what you read, as private.ask_put_off()
const putOff = (c, uid) => c.status === 'pending' && c.addressee === uid && (S.notNows || []).includes(c.id);
// as private.shown_on_screen(): the tag is of a code its owner showed on screen, for this same card, since the card's
// last new code. A share with no card_id is of the owner's own card, whose code never changed.
function onScreen(a, o) {
  const T = S.tables, face = (T.work_emails || []).some(w => w.id === a.p_face && w.profile_id === o.id) ? a.p_face : null;
  return (T.card_shares || []).some(s => {
    if (!a.p_tag || s.tag !== a.p_tag || s.method !== 'show' || s.sharer_id !== o.id) return false;
    const k = s.card_id ? [...(T.cards || []), ...(S.cards || [])].find(x => x.id === s.card_id) : { kind: 'personal' };
    return !!k && (!k.profile_id || k.profile_id === o.id) && (face ? k.kind === 'work' && k.work_email_id === face : k.kind === 'personal')
      && (!k.code_changed_at || Date.parse(s.created_at) > Date.parse(k.code_changed_at));
  });
}
// new-look 58 part 2: the signed-in member's block on someone; and whether that person has blocked them
function blockOf(id) { return (S.blocks || []).find(b => b.member === id); }
function shutOut(id) { return (S.blockedBy || []).includes(id); }
// how many requests are left today ({ limit, used, left, resets_at }), from S.requests (tickets 15 and 16)
function requestsNow() { const r = S.requests || { used: 0 }, left = Math.max(0, 20 - r.used); return { limit: 20, used: r.used, left, resets_at: left ? null : (r.resets_at || null) }; }
// S.oldDb (or window.__oldInvites, its older name for invites only): the database before 20261209153442_directory_no_spam.sql, as in
// the moment between deploys. Its new functions, and the old ones asked with p_all, are missing (PGRST202), whatever a
// test put in S.rpc; business_contacts_table ignores the "stopped" filter and has no stopped, invitable or how fields;
// my_boards says nothing about businesses. Answers { data, error } for those, or null to carry on as usual.
const BATCH3 = ['directory_table', 'connect_request', 'my_requests', 'invite_people_to_event', 'board_invite_people', 'business_list_reach',
  'business_contacts_import', 'business_contact_add', 'business_imports_list', 'my_business_links', 'admin_request_flags'];
function beforeBatch3(name, a) {
  if (BATCH3.includes(name) || ('p_all' in a && ['my_notifications', 'my_notification_count', 'notifications_seen'].includes(name))) return { data: null, error: noFn(name).__error };
  const strip = (o, keys) => { if (o && typeof o === 'object') keys.forEach(k => delete o[k]); return o; };
  if (name === 'business_contacts_table') {
    const f = Object.assign({}, a.p_filters || {}); delete f.stopped;
    const d = S.rpc[name] ?? derived[name](Object.assign({}, a, { p_filters: f }));
    if (d && d.__error) return { data: null, error: d.__error };
    const out = JSON.parse(JSON.stringify(d));
    strip(out.counts, ['stopped']);
    (out.rows || []).forEach(r => { strip(r, ['stopped', 'invitable']); (r.links || []).forEach(l => strip(l, ['how', 'import'])); });
    return { data: out, error: null };
  }
  if (name === 'my_boards') {
    const d = S.rpc[name] ?? (derived[name] ? derived[name](a) : null);
    if (!d || d.__error) return null;
    const out = JSON.parse(JSON.stringify(d));
    ['mine', 'others'].forEach(k => (out[k] || []).forEach(b => strip(b, ['business_id', 'business'])));
    return { data: out, error: null };
  }
  return null;
}
export function createClient(url, key, options) {
  window.__client = window.__client || options;   // a test asks its global.fetch, which the stub itself never uses
  return {
    auth: {
      getSession: () => Promise.resolve({ data: { session: S.session } }),
      // kept so a test can play a sign-out the app didn't start (an expired session, another tab): window.__authCb('SIGNED_OUT', null)
      onAuthStateChange: cb => { window.__authCb = cb; return { data: { subscription: {} } }; },
      // Sign-in emails: every call is kept in window.__otp (its options carry captchaToken when one was sent). Switches:
      // window.__RL (rate limit, first), window.__captchaRequired (refuses a call with no captchaToken), window.__noAccount
      // (sign-ups off and the email isn't a member's). The refusals are GoTrue's own codes and words.
      signInWithOtp: a => { (window.__otp = window.__otp || []).push(JSON.parse(JSON.stringify(a || {})));
        const o = (a && a.options) || {};
        if (window.__RL) return Promise.resolve({ error: { status: 429, message: 'email rate limit exceeded' } });
        if (window.__captchaRequired && !o.captchaToken) return Promise.resolve({ error: { status: 400, code: 'captcha_failed', message: 'captcha protection: request disallowed (no captcha response)' } });
        if (window.__noAccount) return Promise.resolve({ error: { status: 422, code: 'otp_disabled', message: 'Signups not allowed for otp' } });
        return Promise.resolve({ error: null }); },
      // Codes: every call is kept in window.__verifies, and all are refused; a test plays a sign-in that worked with window.__authCb.
      verifyOtp: a => { (window.__verifies = window.__verifies || []).push(JSON.parse(JSON.stringify(a || {}))); return Promise.resolve({ error: { message: 'bad' } }); }, signOut: () => { if (S.gone || window.__goneFor) S.session = null; return Promise.resolve({}); },
      // Authenticator codes: '123456' is right; tests set S.mfa to change what is enrolled.
      // S.mfa.failFactors = n: the next n reads of the authenticators fail, as with no connection.
      mfa: {
        listFactors: () => { if (S.mfa && S.mfa.failFactors > 0) { S.mfa.failFactors--; return Promise.resolve({ data: null, error: { message: 'Failed to fetch' } }); }
          const v = (S.mfa && S.mfa.verified) ?? true, f = v ? [{ id: 'f1', factor_type: 'totp', status: 'verified' }] : [];
          return Promise.resolve({ data: { totp: f, all: f }, error: null }); },
        getAuthenticatorAssuranceLevel: () => Promise.resolve({ data: { currentLevel: S.adm && S.adm.unlocked === false ? 'aal1' : 'aal2', nextLevel: 'aal2',
          currentAuthenticationMethods: [{ method: 'totp', timestamp: Math.floor(Date.now() / 1000) - ((S.mfa && S.mfa.ageSec) || 0) }] }, error: null }),
        enroll: () => { (window.__rpcs = window.__rpcs || []).push({ fn: 'mfa:enroll' });
          return Promise.resolve({ data: { id: 'f-new', totp: { qr_code: 'data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg"/>', secret: 'JBSWY3DPEHPK3PXP', uri: 'otpauth://totp/x' } }, error: null }); },
        unenroll: () => Promise.resolve({ data: {}, error: null }),
        challengeAndVerify: (a) => { (window.__rpcs = window.__rpcs || []).push({ fn: 'mfa:verify', args: a });
          if (a.code !== '123456') return Promise.resolve({ data: null, error: { message: 'Invalid TOTP code entered' } });
          S.adm = Object.assign({}, S.adm, { unlocked: true }); if (S.mfa) S.mfa.ageSec = 0;
          return Promise.resolve({ data: {}, error: null }); }
      },
      setSession: (x) => { (window.__rpcs = window.__rpcs || []).push({ fn: 'auth:setSession' }); return Promise.resolve({ data: {}, error: null }); },
      // window.__updateUserError = 'words' refuses the next change with that message
      updateUser: (u) => { (window.__writes = window.__writes || []).push({ table: 'auth', op: 'updateUser', r: u }); const e = window.__updateUserError; window.__updateUserError = null;
        return Promise.resolve({ data: {}, error: e ? { message: e } : null }); }
    },
    from: q,
    functions: { invoke: (name, opts) => { (window.__rpcs = window.__rpcs || []).push({ fn: 'function:' + name, args: opts && opts.body }); return Promise.resolve({ data: (S.fn || {})[name] ?? { ok: true, deleted: true }, error: null }); } },
    storage: { from: () => ({ upload: (path, blob) => { (window.__writes = window.__writes || []).push({ table: 'storage', op: 'upload', r: { path, type: blob.type, size: blob.size } }); return answer(Promise.resolve({ data: { path }, error: null }), 'storage'); }, remove: paths => answer(storageRemove(paths), 'storage remove'), list: (folder, o) => answer(storageList(folder, o), 'storage list') }) },
    // as supabase-js: a function call goes out at its builder's first then(), so one nobody awaits or chains is never
    // sent, and never recorded (review-fixes 70)
    rpc: (name, args) => { let sent; return Object.assign(answer(null, name), { _go: () => sent || (sent = rpcAnswer(name, args)) }); },
  };
}
// ---- Lists (lists-rename 04): the database knows only the list names ----
// Six functions take their list as p_list / p_lists. A call without that argument finds no function (PGRST202), as
// PostgREST answers. The stub's functions and fake tables speak list throughout, and a test's own S.rpc answer goes
// out as it is.
const LIST_ARGS = { invite_people_to_event: 'p_list', invite_to_event: 'p_list', board_invite_people: 'p_list', board_invite: 'p_list',
  business_audience_address_new: 'p_list', wire_audience_count: 'p_lists' };
function wrongListArgs(name, a) {
  const k = LIST_ARGS[name]; return !!k && !(k in a);
}
// ---- Hidden events 03: the link to a hidden event ----
// A test gives S.rpc.public_event a full event with visibility: 'hidden'. public_event then answers as the database
// does for someone who isn't a reader: only { private, host, signed_in }. S.reader = true makes the caller a reader
// (the full event). guest_invite_view and guest_rsvp, for an invite to that event, gain `event`: the event as a reader
// gets it, address null. The key visibility itself is never in an answer. This switch never asks the tables who can see it; who
// reads an event held in the tables is readsEvent() above (ticket 06), used when a test gives no S.rpc.public_event.
// Hidden events 11: S.guestEmail is the address the guest invite went to. A signed-in member (a profile in the tables)
// who isn't a reader and whose address it isn't gets the private answer with not_yours from guest_invite_view, and
// guest_rsvp answers not_found, as for a link it doesn't know. S.guestFrom is the id of the member who made the invite:
// on any event, a member whose own invite it is, with no connection or request between the two, gets connect_to.
function connectTo(name, data) {
  const uid = S.session && S.session.user.id, T = S.tables, by = (T.profiles || []).find(p => p.id === S.guestFrom);
  if (!data || !data.event_id || !['guest_invite_view', 'guest_rsvp'].includes(name) || !uid || !by || by.id === uid || !(T.profiles || []).some(p => p.id === uid)
    || addressMember(S.guestEmail) !== uid || (T.connections || []).some(c => !putOff(c, uid) && [c.requester, c.addressee].includes(uid) && [c.requester, c.addressee].includes(by.id))) return data;
  return Object.assign({}, data, { connect_to: { id: by.id, first_name: by.first_name } });
}
function hiddenEvent(name, data) {
  const e = S.rpc.public_event;
  if (!e || e.visibility !== 'hidden' || !data || data.__error) return data;
  const full = Object.assign({}, e); delete full.visibility;
  const uid = S.session && S.session.user.id, host = e.host || {};
  const shut = { private: true, host: { name: host.name, handle: host.handle, logo_path: host.logo_path ?? null, business: true }, signed_in: !!uid };
  if (name === 'public_event') return S.reader && !(S.session && S.onHold && !S.noHolds) ? full : shut;   // on hold: lookOnly() says
  const notYours = !!uid && !S.reader && (S.tables.profiles || []).some(p => p.id === uid) && addressMember(S.guestEmail) !== uid;
  if (notYours && data.event_id === e.id && name === 'guest_invite_view') return Object.assign(shut, { not_yours: true });
  if (notYours && data.event_id === e.id && name === 'guest_rsvp') return { ok: false, why: 'not_found' };
  if ((name === 'guest_invite_view' || name === 'guest_rsvp') && data.event_id === e.id) return Object.assign({}, data, { event: Object.assign(full, { address: null }) });
  return data;
}
// What someone on hold gets from the calls a signed-out visitor may make (20261230225344_hold_answers.sql): on_hold beside what
// a visitor sees, and no answer to an event. A private event they're still going to (20261231023504_hold_last_answers.sql): the event a
// test gives with visibility 'hidden', as someone going sees it, with no description
function lookOnly(name, data) {
  if (!S.session || !S.onHold || S.noHolds) return data;
  if (name === 'guest_rsvp') return raised(HOLD.message, HOLD.code);
  if (!data || data.__error || !['open_card', 'public_business', 'public_event'].includes(name)) return data;
  const e = S.rpc.public_event;
  if (name === 'public_event' && data.private && e && e.visibility === 'hidden' && S.onHold.rsvp === 'going') {
    const full = Object.assign({}, e); delete full.visibility;
    return Object.assign(full, { on_hold: true, private_going: true, my_rsvp: 'going', member: false, members_only: false, signed_in: true, description: null,
      translations: Object.fromEntries(Object.entries(e.translations || {}).map(([k, { description, ...rest }]) => [k, rest])) });
  }
  return Object.assign({}, data, { on_hold: true }, name !== 'public_event' ? {} : { my_rsvp: S.onHold.rsvp || data.my_rsvp || null }, name !== 'public_event' || data.private ? {} : { member: false, address: (S.onHold.rsvp || data.my_rsvp) === 'going' ? data.address || null : null });
}
function rpcAnswer(name, args) {
  { (window.__rpcs = window.__rpcs || []).push({ fn: name, args });
      if (goneFor(name)) return Promise.resolve({ data: null, error: GONE });   // the gate, as in q()
      if (holdRefuses(name)) return Promise.resolve({ data: null, error: HOLD, status: 400 });
      if (hangs(window.__rpcHang, name)) return never();
      if (wrongListArgs(name, args || {})) return Promise.resolve({ data: null, error: noFn(name).__error });
      if (!knows(name) || (S.noHolds && HOLD_FNS.includes(name))) return Promise.resolve({ data: null, error: noFn(name).__error });   // no such function (ticket 07)
      // window.__rpcError = { fn: { code, message, status } } answers that function with that error and HTTP status (a 401, say)
      if ((window.__rpcError || {})[name]) { const e = window.__rpcError[name]; return Promise.resolve({ data: null, error: { code: e.code, message: e.message }, status: e.status }); }
      const counted = window.__rpcFail > 0 && !['my_hold', 'my_sounds'].includes(name);   // read beside every page as the app opens: they would use up the count
      if (counted || (window.__rpcFailIf && window.__rpcFailIf(name, args || {}))) { if (counted) window.__rpcFail--; return Promise.resolve({ data: null, error: { message: 'network' } }); }
      if (S.oldDb || (window.__oldInvites && /^(invite_people_to_event|board_invite_people)$/.test(name))) { const o = beforeBatch3(name, args || {});
        if (o) return Promise.resolve(o); }
      const data = lookOnly(name, connectTo(name, hiddenEvent(name, S.rpc[name] ?? (derived[name] ? derived[name](args || {}) : null))));
      if (data && data.__error) return Promise.resolve({ data: null, error: data.__error });   // a derived function refusing, with its SQLSTATE
      // window.__rpcSlow = { fn: ms } holds that function's answer back, like a slow connection
      const res = { data: JSON.parse(JSON.stringify(data)), error: null }, ms = (window.__rpcSlow || {})[name];
      return ms ? new Promise(r => setTimeout(() => r(res), ms)) : Promise.resolve(res); }
}
