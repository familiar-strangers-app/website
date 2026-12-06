// Checking who really sent a promo (News wire, W1). A promo only gets past the holding pen if its From address
// is proven: DMARC passed, or DKIM passed for a domain that matches the From domain. SPF on its own never counts.
// Mail that came through the Workspace forward (send-it-to@familiarstrangers.org → the in. subdomain) loses SPF
// on the way; for that mail we also read the Authentication-Results header Google added, and only Google's own,
// and only when the mail provably came from Google (Resend saw SPF pass for our own domain).

export type Auth = { spf: string; dkim: string; dmarc: string };
export type Check = {
  result: 'pass' | 'fail' | 'unknown';
  how: string;                    // what decided it, for the pill in the holding pen
  spf: string; dkim: string; dmarc: string;
  via_forward: boolean;           // came through our Workspace forward
  from_domain: string;
  dkim_domains: string[];
};

export const OUR_DOMAIN = 'familiarstrangers.org';
const MULTI = new Set(['co.uk', 'org.uk', 'ac.uk', 'gov.uk', 'me.uk', 'co.nz', 'org.nz', 'net.nz', 'ac.nz', 'govt.nz', 'geek.nz', 'school.nz',
  'com.au', 'net.au', 'org.au', 'edu.au', 'co.jp', 'ne.jp', 'or.jp', 'ac.jp', 'com.br', 'com.mx', 'com.ar', 'com.co', 'co.za', 'co.in', 'co.kr',
  'com.sg', 'com.hk', 'com.tw', 'com.cn', 'co.il', 'com.tr', 'com.es', 'co.id', 'com.my', 'com.ph', 'com.pe', 'com.cl', 'com.uy', 'com.ec']);

// The registrable part of a domain ("mail.northside.co.nz" → "northside.co.nz"). A short list, not the full
// public suffix list; good enough for lining up DKIM with From, and it errs towards "doesn't match".
export function orgDomain(d: string): string {
  const p = d.toLowerCase().replace(/\.$/, '').split('.').filter(Boolean);
  if (p.length <= 2) return p.join('.');
  const last2 = p.slice(-2).join('.');
  return MULTI.has(last2) ? p.slice(-3).join('.') : last2;
}
export const aligned = (a: string, b: string) => !!a && !!b && orgDomain(a) === orgDomain(b);
export const domainOf = (addr: string) => (addr.split('@')[1] || '').toLowerCase().replace(/[>\s]/g, '');

// Headers from the raw email, in order (top first), with folded lines joined.
export function headerList(raw: string): [string, string][] {
  const end = raw.search(/\r?\n\r?\n/);
  const head = (end < 0 ? raw : raw.slice(0, end)).replace(/\r?\n[ \t]+/g, ' ');
  const out: [string, string][] = [];
  for (const line of head.split(/\r?\n/)) {
    const c = line.indexOf(':');
    if (c > 0) out.push([line.slice(0, c).trim().toLowerCase(), line.slice(c + 1).trim()]);
  }
  return out;
}
export const headerValues = (h: [string, string][], name: string) => h.filter(([k]) => k === name).map(([, v]) => v);

const norm = (v: unknown) => String(v ?? '').toLowerCase().trim() || 'none';
const resultIn = (s: string, method: string) => (new RegExp(`\\b${method}=([a-z]+)`, 'i').exec(s)?.[1] || '').toLowerCase();

export function checkSender(fromAddress: string, auth: Partial<Auth> | null, headers: [string, string][]): Check {
  const from_domain = domainOf(fromAddress);
  const dkim_domains = headerValues(headers, 'dkim-signature').map(v => (/\bd=([^;\s]+)/i.exec(v)?.[1] || '').toLowerCase()).filter(Boolean);
  const out: Check = { result: 'unknown', how: 'no results', spf: norm(auth?.spf), dkim: norm(auth?.dkim), dmarc: norm(auth?.dmarc), via_forward: false, from_domain, dkim_domains };
  if (!from_domain) { out.result = 'fail'; out.how = 'no from address'; return out; }

  // Did it come through our Workspace forward? Google re-sends it with our own domain as the envelope sender.
  const returnPath = domainOf(headerValues(headers, 'return-path')[0] || '');
  out.via_forward = out.spf === 'pass' && aligned(returnPath, OUR_DOMAIN) && !aligned(from_domain, OUR_DOMAIN);

  if (out.dmarc === 'pass') { out.result = 'pass'; out.how = 'dmarc'; return out; }
  if (out.dkim === 'pass' && dkim_domains.some(d => aligned(d, from_domain))) { out.result = 'pass'; out.how = 'dkim aligned'; return out; }

  if (out.via_forward) {
    // Google adds its header at the top. Anything further down could have been written by the sender, so only
    // the first Authentication-Results from mx.google.com counts.
    const first = headerValues(headers, 'authentication-results').find(v => /^\s*mx\.google\.com\s*;/i.test(v));
    if (first) {
      const g = { spf: resultIn(first, 'spf'), dkim: resultIn(first, 'dkim'), dmarc: resultIn(first, 'dmarc') };
      const gFrom = (/header\.from=([^;\s]+)/i.exec(first)?.[1] || '').toLowerCase();
      const gDkim = (/header\.(?:i|d)=@?([^;\s]+)/i.exec(first)?.[1] || '').toLowerCase();
      if (g.dmarc === 'pass' && (!gFrom || aligned(gFrom, from_domain))) { out.result = 'pass'; out.how = 'google dmarc'; out.dmarc = 'pass'; return out; }
      if (g.dkim === 'pass' && aligned(gDkim, from_domain)) { out.result = 'pass'; out.how = 'google dkim'; out.dkim = 'pass'; return out; }
      out.result = 'fail'; out.how = 'google says no'; return out;
    }
  }
  if (out.dmarc === 'fail' || out.dkim === 'fail') { out.result = 'fail'; out.how = out.dmarc === 'fail' ? 'dmarc' : 'dkim'; return out; }
  if (out.dkim === 'pass') { out.result = 'fail'; out.how = 'dkim not aligned'; return out; }
  out.how = auth ? 'not signed' : 'no results';
  return out;
}

// Out-of-office replies, bounces and other robots: never promos, never answered.
export function robotReason(fromAddress: string, subject: string, headers: [string, string][]): string | null {
  const from = fromAddress.toLowerCase();
  const auto = (headerValues(headers, 'auto-submitted')[0] || '').toLowerCase();
  if (auto && auto !== 'no') return 'auto-submitted';
  if (headerValues(headers, 'x-autoreply').length || headerValues(headers, 'x-autorespond').length) return 'auto-reply';
  if (/^(mailer-daemon|postmaster|bounce|bounces)@/.test(from)) return 'bounce';
  const ct = (headerValues(headers, 'content-type')[0] || '').toLowerCase();
  if (ct.includes('multipart/report')) return 'bounce';
  if (/^out of (the )?office\s*(:|-|$|reply|auto|until)/i.test(subject.trim())) return 'auto-reply';
  if (/^(automatic reply|auto(matic)?[- ]?reply|autoreply|undeliverable|undelivered mail|delivery status notification|mail delivery failed|returned mail|abwesenheit|fuera de la oficina|respuesta automática|自動返信|不在)/i.test(subject.trim())) return 'auto-reply';
  return null;
}
