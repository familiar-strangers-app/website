const S = window.__MOCK || { session: null, tables: {}, rpc: {} };
function q(table) {
  let rows = (S.tables[table] || []).slice(), pending = null, err = null;
  const PK = { rsvps: ['event_id', 'profile_id'] };
  const api = {
    select() { return api; }, eq(k, v) { rows = rows.filter(r => r[k] === v); return api; },
    in(k, vs) { rows = rows.filter(r => vs.includes(r[k])); return api; }, gte() { return api; },
    order() { return api; }, lt() { return api; }, ilike(k, v) { rows = rows.filter(r => String(r[k]).toLowerCase() === v.toLowerCase()); return api; },
    limit() { return api; },
    maybeSingle() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    single() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    insert(r) { (window.__writes = window.__writes || []).push({ table, op: 'insert', r });
      if (window.__failNext > 0) { window.__failNext--; err = { message: 'network' }; return api; }
      if (PK[table] && (S.tables[table] || []).some(x => PK[table].every(k => x[k] === r[k]))) { err = { code: '23505', message: 'duplicate key' }; return api; }
      (S.tables[table] = S.tables[table] || []).push(Object.assign({ id: 'new-' + Math.random() }, r)); rows = [S.tables[table].at(-1)]; return api; },
    update(r) { (window.__writes = window.__writes || []).push({ table, op: 'update', r }); pending = r; if (r && Object.prototype.hasOwnProperty.call(r, 'id')) { window.__badUpdate = table; console.error('update sends id on ' + table); } return api; }, upsert(r) { const a = Array.isArray(r) ? r : [r]; (S.tables[table] = S.tables[table] || []).push(...a); (window.__writes = window.__writes || []).push({ table, op: 'upsert', r }); return Promise.resolve({ error: null }); }, delete() { return api; },
    then(res, rej) { if (pending && !err) rows.forEach(x => Object.assign(x, pending)); return Promise.resolve({ data: err ? null : rows, error: err }).then(res, rej); }
  };
  return api;
}
export function createClient() {
  return {
    auth: {
      getSession: () => Promise.resolve({ data: { session: S.session } }),
      onAuthStateChange: () => ({ data: { subscription: {} } }),
      signInWithOtp: () => Promise.resolve({ error: window.__RL ? { status: 429, message: 'email rate limit exceeded' } : null }), verifyOtp: () => Promise.resolve({ error: { message: 'bad' } }), signOut: () => Promise.resolve({})
    },
    from: q,
    storage: { from: () => ({ upload: (path, blob) => { (window.__writes = window.__writes || []).push({ table: 'storage', op: 'upload', r: { path, type: blob.type, size: blob.size } }); return Promise.resolve({ data: { path }, error: null }); }, remove: () => Promise.resolve({ error: null }) }) },
    rpc: (name, args) => { (window.__rpcs = window.__rpcs || []).push({ fn: name, args }); if (window.__rpcFail > 0) { window.__rpcFail--; return Promise.resolve({ data: null, error: { message: 'network' } }); } return Promise.resolve({ data: S.rpc[name] ?? null, error: null }); }
  };
}
