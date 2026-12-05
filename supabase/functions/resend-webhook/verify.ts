// Resend signs webhooks the Svix way: HMAC-SHA256 of `id.timestamp.body` with the whsec_ secret, base64,
// sent as "v1,<sig>" (space separated when there are several). Calls older than 5 minutes are refused.
const enc = new TextEncoder();

function b64ToBytes(s: string): Uint8Array {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export async function verify(secret: string, id: string, ts: string, body: string, sigHeader: string, now = Math.floor(Date.now() / 1000)): Promise<boolean> {
  const t = parseInt(ts, 10);
  if (!id || !t || Math.abs(now - t) > 300) return false;
  const key = await crypto.subtle.importKey('raw', b64ToBytes(secret.replace(/^whsec_/, '')), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(`${id}.${ts}.${body}`)));
  const expected = btoa(String.fromCharCode(...mac));
  return sigHeader.split(' ').some(part => {
    const [v, sig] = part.split(',');
    if (v !== 'v1' || !sig || sig.length !== expected.length) return false;
    let diff = 0;
    for (let i = 0; i < sig.length; i++) diff |= sig.charCodeAt(i) ^ expected.charCodeAt(i);
    return diff === 0;
  });
}

