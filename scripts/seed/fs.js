// Firestore REST helper that reuses the local Firebase CLI login (project owner).
// No passwords or service-account keys: tokens come from `firebase login`.
const path = require('path');
const { execSync } = require('child_process');
const G = execSync('npm root -g').toString().trim();
const auth = require(path.join(G, 'firebase-tools', 'lib', 'auth.js'));
const PROJECT = 'holyparish';
const BASE = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
let _tok = null;
async function token() {
  if (_tok && _tok.exp > Date.now() + 60000) return _tok.v;
  const acct = auth.getGlobalDefaultAccount();
  const t = await auth.getAccessToken(acct.tokens.refresh_token, ['https://www.googleapis.com/auth/cloud-platform']);
  _tok = { v: t.access_token, exp: Date.now() + 50 * 60000 };
  return _tok.v;
}
async function api(url, opts = {}) {
  const res = await fetch(url, { ...opts, headers: { Authorization: 'Bearer ' + await token(), 'Content-Type': 'application/json', ...(opts.headers || {}) } });
  const txt = await res.text();
  if (!res.ok) throw new Error(`${res.status} ${url}\n${txt.slice(0, 500)}`);
  return txt ? JSON.parse(txt) : {};
}
function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(enc) } };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } };
}
function dec(f) {
  if (!f) return f;
  const [t, v] = Object.entries(f)[0];
  if (t === 'mapValue') return Object.fromEntries(Object.entries(v.fields || {}).map(([k, x]) => [k, dec(x)]));
  if (t === 'arrayValue') return (v.values || []).map(dec);
  if (t === 'integerValue') return Number(v);
  return v;
}
const docOf = (d) => ({ id: d.name.split('/').pop(), ...Object.fromEntries(Object.entries(d.fields || {}).map(([k, x]) => [k, dec(x)])) });
async function list(col, pageSize = 300) {
  const out = []; let pt = '';
  do {
    const r = await api(`${BASE}/${col}?pageSize=${pageSize}${pt ? '&pageToken=' + pt : ''}`);
    (r.documents || []).forEach((d) => out.push(docOf(d)));
    pt = r.nextPageToken || '';
  } while (pt);
  return out;
}
async function set(col, id, data) {
  const body = JSON.stringify({ fields: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, enc(v)])) });
  return api(`${BASE}/${col}/${id}`, { method: 'PATCH', body });
}
async function del(col, id) { return api(`${BASE}/${col}/${id}`, { method: 'DELETE' }); }
async function lookupUsers(emails) {
  const r = await api(`https://identitytoolkit.googleapis.com/v1/projects/${PROJECT}/accounts:lookup`, { method: 'POST', body: JSON.stringify({ email: emails }), headers: { 'x-goog-user-project': PROJECT } });
  return (r.users || []).map((u) => ({ uid: u.localId, email: u.email, name: u.displayName }));
}
module.exports = { token, api, list, set, del, lookupUsers, BASE };
