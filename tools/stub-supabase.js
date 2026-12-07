const S = window.__MOCK || { session: null, tables: {}, rpc: {} };
function q(table) {
  let rows = (S.tables[table] || []).slice(), pending = null, err = null, del = null;
  const PK = { rsvps: ['event_id', 'profile_id'] };
  const api = {
    select() { return api; }, eq(k, v) { if (del) del.where[k] = v; rows = rows.filter(r => r[k] === v); return api; },
    in(k, vs) { rows = rows.filter(r => vs.includes(r[k])); return api; }, gte() { return api; },
    order() { return api; }, lt() { return api; }, ilike(k, v) { rows = rows.filter(r => String(r[k]).toLowerCase() === v.toLowerCase()); return api; },
    limit() { return api; }, range(a, b) { rows = rows.slice(a, b + 1); return api; },
    maybeSingle() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    single() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    insert(r) { (window.__writes = window.__writes || []).push({ table, op: 'insert', r });
      if (window.__failNext > 0) { window.__failNext--; err = { message: 'network' }; return api; }
      if (PK[table] && (S.tables[table] || []).some(x => PK[table].every(k => x[k] === r[k]))) { err = { code: '23505', message: 'duplicate key' }; return api; }
      (S.tables[table] = S.tables[table] || []).push(Object.assign({ id: 'new-' + Math.random() }, r)); rows = [S.tables[table].at(-1)]; return api; },
    update(r) { (window.__writes = window.__writes || []).push({ table, op: 'update', r }); pending = r; if (r && Object.prototype.hasOwnProperty.call(r, 'id')) { window.__badUpdate = table; console.error('update sends id on ' + table); } return api; }, upsert(r) { const a = Array.isArray(r) ? r : [r]; (S.tables[table] = S.tables[table] || []).push(...a); (window.__writes = window.__writes || []).push({ table, op: 'upsert', r }); return Promise.resolve({ error: null }); }, delete() { del = { table, op: 'delete', where: {} }; del.r = del.where; (window.__writes = window.__writes || []).push(del); return api; },
    then(res, rej) { if (pending && !err) rows.forEach(x => Object.assign(x, pending)); return Promise.resolve({ data: err ? null : rows, error: err }).then(res, rej); }
  };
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
// Paged functions, worked out from the fake tables when a test doesn't give them directly.
const derived = {
  my_contacts_page(a) {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const ev = Object.fromEntries((T.events || []).map(e => [e.id, e])), lg = Object.fromEntries((T.my_log_events || []).map(l => [l.id, l]));
    const met = id => (T.met_at || []).filter(m => m.member_id === id || m.offline_id === id).map(m => m.event_id
      ? ev[m.event_id] && { kind: 'event', id: m.event_id, title: ev[m.event_id].title, translations: ev[m.event_id].translations }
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
  my_following_page(a) {
    const f = S.rpc.my_following || {}, all = (a.section === 'people' ? f.people : f.businesses) || [], off = a.off || 0, lim = a.lim || 50;
    return { items: all.slice(off, off + lim), more: all.length > off + lim, total: all.length };
  },
  intros_for_me() {
    const uid = S.session && S.session.user.id, T = S.tables, prof = Object.fromEntries((T.profiles || []).map(p => [p.id, p]));
    const linked = new Set((T.connections || []).flatMap(c => c.requester === uid ? [c.addressee] : c.addressee === uid ? [c.requester] : []));
    return (T.introductions || []).filter(i => [i.person_a, i.person_b].includes(uid)).map(i => ({ i, other: i.person_a === uid ? i.person_b : i.person_a }))
      .filter(x => !linked.has(x.other) && prof[x.other]).map(({ i, other }) => ({ id: i.id, note: i.note, by: prof[i.introducer] || {}, other: prof[other] }));
  },
  find_events() { return []; },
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
    return S.cards;
  },
  new_card_codes(a) {
    derived.my_cards();
    S.cards.forEach(c => { if ((a.p_cards || []).includes(c.id)) { c.code = '00000000-0000-4000-8000-' + String(Math.floor(Math.random() * 1e12)).padStart(12, '0'); c.code_changed_at = new Date().toISOString(); } });
    return S.cards;
  },
  open_card() { return S.rpc.public_card ?? null; },
  my_delete_check() { return { only_admin: [], events_lost: 0 }; },
  set_account_deleting(a) { return a.p_on ? new Date().toISOString() : null; },
  record_share() { return null; },
  // Pinning a note unpins the one pinned before for the same person, business or event
  note_pin(a) {
    const L = S.tables.conversation_links || [];
    L.filter(l => l.kind === a.p_kind && l.target === a.p_target && l.pinned_at && (a.p_on || l.conversation_id === a.p_conversation)).forEach(l => { l.pinned_at = null; });
    if (a.p_on) L.filter(l => l.conversation_id === a.p_conversation && l.kind === a.p_kind && l.target === a.p_target).forEach(l => { l.pinned_at = new Date().toISOString(); });
    return null;
  }
};
export function createClient() {
  return {
    auth: {
      getSession: () => Promise.resolve({ data: { session: S.session } }),
      onAuthStateChange: () => ({ data: { subscription: {} } }),
      signInWithOtp: () => Promise.resolve({ error: window.__RL ? { status: 429, message: 'email rate limit exceeded' } : null }), verifyOtp: () => Promise.resolve({ error: { message: 'bad' } }), signOut: () => Promise.resolve({}),
      // Authenticator codes: '123456' is right; tests set S.mfa to change what is enrolled.
      mfa: {
        listFactors: () => { const v = (S.mfa && S.mfa.verified) ?? true, f = v ? [{ id: 'f1', factor_type: 'totp', status: 'verified' }] : [];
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
      updateUser: (u) => { (window.__writes = window.__writes || []).push({ table: 'auth', op: 'updateUser', r: u }); return Promise.resolve({ data: {}, error: null }); }
    },
    from: q,
    functions: { invoke: (name, opts) => { (window.__rpcs = window.__rpcs || []).push({ fn: 'function:' + name, args: opts && opts.body }); return Promise.resolve({ data: (S.fn || {})[name] ?? { ok: true, deleted: true }, error: null }); } },
    storage: { from: () => ({ upload: (path, blob) => { (window.__writes = window.__writes || []).push({ table: 'storage', op: 'upload', r: { path, type: blob.type, size: blob.size } }); return Promise.resolve({ data: { path }, error: null }); }, remove: () => Promise.resolve({ error: null }) }) },
    rpc: (name, args) => { (window.__rpcs = window.__rpcs || []).push({ fn: name, args }); if (window.__rpcFail > 0) { window.__rpcFail--; return Promise.resolve({ data: null, error: { message: 'network' } }); }
      const data = S.rpc[name] ?? (derived[name] ? derived[name](args || {}) : null);
      return Promise.resolve({ data: JSON.parse(JSON.stringify(data)), error: null }); }
  };
}
