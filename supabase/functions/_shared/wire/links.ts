// Sorting links in a promo (News wire). Tim's decisions, 6 Dec 2026: every track or music link has a streaming
// slot and a download slot, and the pipeline sorts each link it finds into one of them. Links that aren't music
// stay ordinary links. Only http(s) and mailto links survive; everything else is dropped.

export type LinkKind = 'stream' | 'download' | 'link' | 'mailto';
export type Provider = 'disco' | 'spotify' | 'soundcloud' | 'bandcamp' | 'youtube' | 'vimeo' | 'apple' | 'tidal' | 'deezer' | 'audiomack' | 'smartlink' | null;

export type LinkInfo = {
  url: string;          // cleaned URL
  kind: LinkKind;
  provider: Provider;
  host: string;
  tracker: boolean;     // a mailing tool's click-tracking redirect (the real address is behind it)
  disco?: { kind: 'playlist' | 'track' | 'other'; id: string | null; downloads: 'yes' | 'no' | 'unknown' };
};

const hostIs = (h: string, d: string) => h === d || h.endsWith('.' + d);

// Click trackers of the common mailing tools. Opening one counts as one click on the sender's side, so the
// pipeline follows each at most once per promo, and only to read where it points.
const TRACKERS = [
  'list-manage.com', 'ct.sendgrid.net', 'sendgrid.net', 'mandrillapp.com', 'mailchimp.com', 'klclick.com', 'klclick1.com', 'klclick2.com', 'klclick3.com',
  'klaviyomail.com', 'convertkit-mail.com', 'convertkit-mail2.com', 'ck.page', 'hubspotlinks.com', 'hs-sites.com', 'r.sendibt2.com', 'r.sendibt3.com', 'sendibt3.com',
  'sendinblue.com', 'brevo.com', 'mlsend.com', 'mailerlite.com', 'mlsend2.com', 'cmail19.com', 'cmail20.com', 'createsend.com', 'createsend1.com',
  'awstrack.me', 'beehiiv.com', 'substack.com', 'mailjet.com', 'mjt.lu', 'emltrk.com', 'rs6.net', 'constantcontact.com', 'mailgun.org', 'mg.mail',
  'urldefense.com', 'urldefense.proofpoint.com', 'safelinks.protection.outlook.com', 'google.com', 'bit.ly', 'ow.ly', 'buff.ly',
];
const isTrackerUrl = (u: URL) => {
  const h = u.hostname;
  if (hostIs(h, 'google.com')) return u.pathname === '/url';
  if (hostIs(h, 'substack.com')) return u.pathname.startsWith('/redirect/');
  if (hostIs(h, 'beehiiv.com')) return h.startsWith('link.') || u.pathname.startsWith('/ss/c/');
  if (hostIs(h, 'mailchimp.com')) return false;
  return TRACKERS.some(d => hostIs(h, d)) && !hostIs(h, 'mailchi.mp');
};

// Some wrappers carry the real address in the query string, so there's no need to open them.
function unwrapInline(u: URL): string | null {
  if (hostIs(u.hostname, 'safelinks.protection.outlook.com')) return u.searchParams.get('url');
  if (hostIs(u.hostname, 'google.com') && u.pathname === '/url') return u.searchParams.get('q') || u.searchParams.get('url');
  if (hostIs(u.hostname, 'urldefense.com')) { const m = /__(https?:\/\/[^_]+?)__/.exec(u.href); return m ? m[1] : null; }
  return null;
}

const STREAM: [string, Provider][] = [
  ['disco.ac', 'disco'], ['spotify.com', 'spotify'], ['spotify.link', 'spotify'], ['soundcloud.com', 'soundcloud'], ['on.soundcloud.com', 'soundcloud'],
  ['bandcamp.com', 'bandcamp'], ['youtube.com', 'youtube'], ['youtu.be', 'youtube'], ['music.youtube.com', 'youtube'], ['vimeo.com', 'vimeo'],
  ['music.apple.com', 'apple'], ['itunes.apple.com', 'apple'], ['tidal.com', 'tidal'], ['deezer.com', 'deezer'], ['deezer.page.link', 'deezer'],
  ['audiomack.com', 'audiomack'], ['ffm.to', 'smartlink'], ['lnk.to', 'smartlink'], ['found.ee', 'smartlink'], ['linkfire.com', 'smartlink'],
  ['distrokid.com', 'smartlink'], ['hypeddit.com', 'smartlink'], ['song.link', 'smartlink'], ['album.link', 'smartlink'], ['odesli.co', 'smartlink'],
  ['feature.fm', 'smartlink'], ['smarturl.it', 'smartlink'], ['push.fm', 'smartlink'], ['orcd.co', 'smartlink'], ['soundplate.com', 'smartlink'],
];
const DOWNLOAD_HOSTS = ['dropbox.com', 'dropboxusercontent.com', 'db.tt', 'wetransfer.com', 'we.tl', 'drive.google.com', 'box.com', 'app.box.com',
  'mega.nz', 'mega.io', 'sendspace.com', 'hightail.com', 'mediafire.com', 'pcloud.com', 'onedrive.live.com', '1drv.ms', 'sharepoint.com', 'filemail.com',
  'smashwt.com', 'fromsmash.com', 'transfernow.net', 'swisstransfer.com', 'icloud.com'];
const AUDIO_FILE = /\.(wav|wave|mp3|aif|aiff|flac|m4a|aac|ogg|zip|rar|7z|stem|stems)(?:$|[?#])/i;
const DOWNLOAD_WORDS = /\b(download|downloads|dl|descarga|descargar|ダウンロード|wav|stems|hi-?res)\b/i;

export function cleanUrl(raw: string): string | null {
  const s = raw.replace(/[\s\u0000-\u001f\u007f]+/g, '').replace(/^["']|["']$/g, '');
  if (!s) return null;
  if (/^mailto:/i.test(s)) return /^mailto:[^@\s]+@[^@\s]+$/i.test(s.split('?')[0]) ? s.split('?')[0] : null;
  let u: URL;
  try { u = new URL(s.startsWith('//') ? 'https:' + s : s); } catch { return null; }
  if (u.protocol !== 'https:' && u.protocol !== 'http:') return null;
  if (u.username || u.password) return null;
  if (!u.hostname.includes('.') || /^[\d.]+$/.test(u.hostname) || u.hostname.endsWith('.local') || u.hostname === 'localhost') return null;
  return u.href;
}

export function discoInfo(u: URL): LinkInfo['disco'] {
  const p = u.pathname.split('/').filter(Boolean);
  let kind: 'playlist' | 'track' | 'other' = 'other', id: string | null = null;
  const at = (k: string) => { const i = p.indexOf(k); return i >= 0 && p[i + 1] ? p[i + 1] : null; };
  if (p[0] === 'e' && (p[1] === 'p' || p[1] === 't')) { kind = p[1] === 'p' ? 'playlist' : 'track'; id = p[2] || null; }
  else if (at('p') || at('playlist') || at('playlists')) { kind = 'playlist'; id = at('p') || at('playlist') || at('playlists'); }
  else if (at('t') || at('track') || at('tracks')) { kind = 'track'; id = at('t') || at('track') || at('tracks'); }
  const dl = u.searchParams.get('download');
  // A DISCO link doesn't say whether its playlist allows downloads (Tim, 6 Dec); the embed's download=true is the
  // one exception. Everything else is "unknown" until the page check or the sender says.
  return { kind, id, downloads: dl === 'true' || dl === '1' ? 'yes' : dl === 'false' || dl === '0' ? 'no' : 'unknown' };
}

export function classify(raw: string, label = ''): LinkInfo | null {
  let url = cleanUrl(raw);
  if (!url) return null;
  if (url.startsWith('mailto:')) return { url, kind: 'mailto', provider: null, host: '', tracker: false };
  let u = new URL(url);
  const inner = unwrapInline(u);
  if (inner) { const c = cleanUrl(inner); if (c && !c.startsWith('mailto:')) { url = c; u = new URL(c); } }
  const host = u.hostname.toLowerCase().replace(/^www\./, '');
  const tracker = isTrackerUrl(u);
  const out: LinkInfo = { url, kind: 'link', provider: null, host, tracker };
  if (tracker) return out;
  const hit = STREAM.find(([d]) => hostIs(host, d));
  if (hit) {
    out.kind = 'stream'; out.provider = hit[1];
    if (hit[1] === 'disco') { out.disco = discoInfo(u); if (out.disco!.downloads === 'yes') out.kind = 'download'; }
    // a "download" button on a streaming site (Bandcamp, SoundCloud) is still a download
    if (hit[1] !== 'disco' && DOWNLOAD_WORDS.test(label)) out.kind = 'download';
    return out;
  }
  if (DOWNLOAD_HOSTS.some(d => hostIs(host, d)) || AUDIO_FILE.test(u.pathname) || DOWNLOAD_WORDS.test(label)) out.kind = 'download';
  return out;
}

// Links in one promo that point at the same place count once.
export function sameTarget(a: string, b: string): boolean {
  try {
    const x = new URL(a), y = new URL(b);
    const strip = (u: URL) => { for (const k of [...u.searchParams.keys()]) if (/^(utm_|mc_|fbclid|gclid|_hs|mkt_tok|ref$)/i.test(k)) u.searchParams.delete(k); u.hash = ''; return u.href.replace(/\/$/, ''); };
    return strip(x) === strip(y);
  } catch { return a === b; }
}
