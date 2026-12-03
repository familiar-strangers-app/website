const S = window.__MOCK || { session: null, tables: {}, rpc: {} };
function q(table) {
  let rows = (S.tables[table] || []).slice();
  const api = {
    select() { return api; }, eq(k, v) { rows = rows.filter(r => r[k] === v); return api; },
    in(k, vs) { rows = rows.filter(r => vs.includes(r[k])); return api; }, gte() { return api; },
    order() { return api; }, lt() { return api; }, ilike(k, v) { rows = rows.filter(r => String(r[k]).toLowerCase() === v.toLowerCase()); return api; },
    limit() { return api; },
    maybeSingle() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    single() { return Promise.resolve({ data: rows[0] || null, error: null }); },
    insert(r) { (window.__writes = window.__writes || []).push({ table, op: 'insert', r }); (S.tables[table] = S.tables[table] || []).push(Object.assign({ id: 'new-' + Math.random() }, r)); rows = [S.tables[table].at(-1)]; return api; },
    update(r) { (window.__writes = window.__writes || []).push({ table, op: 'update', r }); if (r && Object.prototype.hasOwnProperty.call(r, 'id')) { window.__badUpdate = table; console.error('update sends id on ' + table); } return api; }, upsert(r) { const a = Array.isArray(r) ? r : [r]; (S.tables[table] = S.tables[table] || []).push(...a); (window.__writes = window.__writes || []).push({ table, op: 'upsert', r }); return Promise.resolve({ error: null }); }, delete() { return api; },
    then(res, rej) { return Promise.resolve({ data: rows, error: null }).then(res, rej); }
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
    rpc: (name, args) => { (window.__rpcs = window.__rpcs || []).push({ fn: name, args }); return Promise.resolve({ data: S.rpc[name] ?? null, error: null }); }
  };
}
