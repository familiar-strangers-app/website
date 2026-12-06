// The hostile test emails for the News wire pipeline (W1). Each case is an email as Resend hands it over (From,
// subject, HTML or text, check results, the raw headers) plus what must come out. wire_pipeline_check.mjs runs
// them all through the same code the edge function uses. Add a case whenever a real promo trips something up.

const H = (lines) => lines.join('\r\n') + '\r\n\r\nbody';
const pass = { spf: 'pass', dkim: 'pass', dmarc: 'pass' };
const label = (extra = []) => H(['From: "Northside Records" <news@northside.co.nz>', 'DKIM-Signature: v=1; a=rsa-sha256; d=northside.co.nz; s=k1; b=x', ...extra]);
const page = (inner) => `<!doctype html><html><head><meta charset="utf-8"><title>x</title></head><body>${inner}</body></html>`;
const text = (r) => r.result ? r.result.text : '';
const blocksOf = (r, t) => r.result ? r.result.blocks.filter(b => b.type === t) : [];
const allHrefs = (r) => r.result ? r.result.blocks.flatMap(b => [...('runs' in b ? b.runs.map(x => x.href) : []), b.href, b.url, b.stream, b.download]).filter(Boolean) : [];

export const cases = [
  // ---------- who sent it ----------
  { name: 'a label with DMARC passing', email: { from: 'news@northside.co.nz', subject: 'Night Bus', html: page('<p>Out Friday.</p>'), authentication: pass, raw: label() },
    expect: (r) => r.check.result === 'pass' && r.from_name === 'Northside Records' },
  { name: 'spoofed From with DMARC failing', email: { from: 'news@universalmusic.com', subject: 'New Taylor single', html: page('<p>hi</p>'), authentication: { spf: 'fail', dkim: 'fail', dmarc: 'fail' }, raw: H(['From: Universal <news@universalmusic.com>']) },
    expect: (r) => r.check.result === 'fail' },
  { name: 'DKIM passes but for another domain', email: { from: 'news@biglabel.com', subject: 'x', html: page('<p>x</p>'), authentication: { spf: 'pass', dkim: 'pass', dmarc: 'none' }, raw: H(['From: news@biglabel.com', 'DKIM-Signature: v=1; d=sendy-cheap-host.net; s=a']) },
    expect: (r) => r.check.result === 'fail' && r.check.how === 'dkim not aligned' },
  { name: 'DKIM aligned to a subdomain still counts', email: { from: 'news@northside.co.nz', subject: 'x', html: page('<p>x</p>'), authentication: { spf: 'none', dkim: 'pass', dmarc: 'none' }, raw: H(['From: news@northside.co.nz', 'DKIM-Signature: v=1; d=mail.northside.co.nz; s=a']) },
    expect: (r) => r.check.result === 'pass' && r.check.how === 'dkim aligned' },
  { name: 'lookalike domain (northside.co.nz.evil.test)', email: { from: 'news@northside.co.nz.evil.test', subject: 'x', html: page('<p>x</p>'), authentication: { spf: 'pass', dkim: 'pass', dmarc: 'none' }, raw: H(['DKIM-Signature: v=1; d=northside.co.nz; s=a']) },
    expect: (r) => r.check.result === 'fail' },
  { name: 'no check results at all', email: { from: 'a@b.test', subject: 'x', html: page('<p>x</p>'), authentication: null, raw: null },
    expect: (r) => r.check.result === 'unknown' },
  { name: 'came through the Workspace forward, Google says DMARC passed', email: { from: 'news@northside.co.nz', subject: 'Night Bus', html: page('<p>x</p>'),
      authentication: { spf: 'pass', dkim: 'fail', dmarc: 'fail' },
      raw: H(['Return-Path: <send-it-to+bncBAA@familiarstrangers.org>', 'Authentication-Results: mx.google.com; dkim=pass header.i=@northside.co.nz; spf=pass smtp.mailfrom=northside.co.nz; dmarc=pass (p=NONE) header.from=northside.co.nz', 'From: news@northside.co.nz']) },
    expect: (r) => r.check.result === 'pass' && r.check.via_forward && r.check.how === 'google dmarc' },
  { name: 'a forged Google header lower down is ignored', email: { from: 'news@biglabel.com', subject: 'x', html: page('<p>x</p>'),
      authentication: { spf: 'pass', dkim: 'fail', dmarc: 'fail' },
      raw: H(['Return-Path: <send-it-to+bnc@familiarstrangers.org>', 'Authentication-Results: mx.google.com; dkim=fail; spf=softfail; dmarc=fail header.from=biglabel.com', 'Received: by x', 'Authentication-Results: mx.google.com; dmarc=pass header.from=biglabel.com']) },
    expect: (r) => r.check.result === 'fail' },
  { name: 'a forged Google header sent straight to us (not through Google) is ignored', email: { from: 'news@biglabel.com', subject: 'x', html: page('<p>x</p>'),
      authentication: { spf: 'fail', dkim: 'none', dmarc: 'fail' },
      raw: H(['Return-Path: <x@spammer.test>', 'Authentication-Results: mx.google.com; dmarc=pass header.from=biglabel.com']) },
    expect: (r) => r.check.result === 'fail' && !r.check.via_forward },

  // ---------- robots ----------
  { name: 'out-of-office reply', email: { from: 'ana@x.test', subject: 'Out of office: back Monday', html: page('<p>away</p>'), authentication: pass, raw: H(['Auto-Submitted: auto-replied']) },
    expect: (r) => r.ignored === 'auto-submitted' },
  { name: 'bounce', email: { from: 'MAILER-DAEMON@mail.test', subject: 'Undelivered Mail Returned to Sender', text: 'gone', authentication: pass, raw: H(['Content-Type: multipart/report; report-type=delivery-status']) },
    expect: (r) => !!r.ignored },
  { name: 'a promo called "Out of office party" is not a robot', email: { from: 'news@northside.co.nz', subject: 'Out of office party lineup', html: page('<p>x</p>'), authentication: pass, raw: label() },
    expect: (r) => !r.ignored },

  // ---------- nasty content ----------
  { name: 'scripts, handlers, iframes, forms and javascript: links', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(), html: page(`
      <script>alert(1)</script><img src="x" onerror="alert(2)"><iframe src="https://evil.test"></iframe>
      <form action="https://evil.test"><input name="p"><button>Go</button></form>
      <p>Hello <a href="javascript:alert(3)">click</a> <a href="JaVaScRiPt:alert(4)">two</a> <a href="data:text/html,<script>alert(5)</script>">three</a>
      <a href="vbscript:x">four</a> <a href=" java&#x09;script:alert(6)">five</a></p><meta http-equiv="refresh" content="0;url=https://evil.test">
      <object data="x.swf"></object><embed src="x"><svg onload="alert(7)"><script>alert(8)</script></svg><math><mi>x</mi></math>`) },
    expect: (r) => !/alert|evil\.test|<script/i.test(JSON.stringify(r.result)) && allHrefs(r).length === 0 && text(r).includes('Hello') },
  { name: 'no HTML ever survives: markup in text stays text', email: { from: 'news@northside.co.nz', subject: '<img src=x onerror=alert(1)>', authentication: pass, raw: label(), html: page('<p>&lt;b&gt;not bold&lt;/b&gt; &lt;script&gt;</p>') },
    expect: (r) => r.result.blocks.every(b => !('runs' in b) || b.runs.every(x => typeof x.text === 'string' && Object.keys(x).every(k => ['text', 'href', 'b', 'i'].includes(k)))) && text(r).includes('<b>not bold</b>') },
  { name: 'right-to-left override and zero-width characters', email: { from: 'news@northside.co.nz', subject: 'Free‮gnp.exe​ track', authentication: pass, raw: label(), html: page('<p>Pay​pal‮ and ﻿friends⁦</p>') },
    expect: (r) => !/[​‮﻿⁦]/.test(JSON.stringify(r.result)) && r.result.title === 'Freegnp.exe track' },
  { name: 'hidden preheader and display:none text', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<div style="display:none;max-height:0;overflow:hidden">SECRET PREVIEW</div><span class="preheader">ALSO HIDDEN</span><div style="font-size:0px">TINY</div><p>Visible</p>') },
    expect: (r) => !/SECRET|HIDDEN|TINY/.test(text(r)) && text(r).includes('Visible') },
  { name: 'broken, unclosed and deeply nested HTML', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: '<table><tr><td><p>One<p>Two<div><b>Three</table>' + '<div>'.repeat(3000) + 'Deep' + '</div>'.repeat(10) + '<a href="https://ok.test/a">Four' },
    expect: (r) => ['One', 'Two', 'Three', 'Deep', 'Four'].every(w => text(r).includes(w)) },
  { name: 'entities and odd characters', email: { from: 'news@northside.co.nz', subject: 'Caf&eacute; &amp; more', authentication: pass, raw: label(),
      html: page('<p>Caf&eacute; &#x1F3B5; &#128512; &bogus; &#0; &#xD800; &nbsp;</p>') },
    expect: (r) => text(r).includes('Café 🎵 😀 &bogus;') && !text(r).includes('\u0000') },
  { name: 'a 4 MB email is cut short, not choked on', email: { from: 'news@northside.co.nz', subject: 'big', authentication: pass, raw: label(), html: page('<p>' + 'word '.repeat(800000) + '</p>') },
    expect: (r) => r.result.warnings.includes('truncated') && r.result.text.length <= 50000 },
  { name: 'empty body', email: { from: 'news@northside.co.nz', subject: 'Nothing', authentication: pass, raw: label(), html: '', text: '' },
    expect: (r) => r.result.warnings.includes('no_content') },
  { name: 'text-only email gets paragraphs and links', email: { from: 'ana@ruiz.test', subject: 'New song', authentication: pass, raw: null,
      text: 'Hi all,\n\nMy new song is out: https://soundcloud.com/ana/night-bus\n\nDownload: https://www.dropbox.com/s/x/night.wav?dl=1\n\nAna' },
    expect: (r) => blocksOf(r, 'track').length >= 1 || (r.result.links.some(l => l.provider === 'soundcloud') && r.result.links.some(l => l.kind === 'download')) },

  // ---------- pictures ----------
  { name: 'tracking pixels and 200 pictures', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<img src="https://n.list-manage.com/track/open.php?u=1&id=2" width="1" height="1"><img src="https://ct.sendgrid.net/wf/open?upn=x"><img src="https://x.test/o/abc.gif" style="width:1px;height:1px">'
        + Array.from({ length: 200 }, (_, k) => `<img src="https://cdn.test/p${k}.jpg" width="300">`).join('')) },
    expect: (r) => r.result.images.length === 30 && r.result.warnings.includes('too_many_images') && !r.result.images.some(i => /open|\/o\//.test(i.src)) },
  { name: 'pictures inside the email (data URIs) are kept; other schemes are not', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAAAIAQMAAAD+wSzIAAAABlBMVEX///+/v7+jQ3Y5AAAADklEQVQI12P4AIX8EAgALgAD/aNpbtIAAAAASUVORK5CYII=" width="300"><img src="data:image/svg+xml;base64,PHN2Zz4="><img src="cid:abc"><img src="file:///etc/passwd"><img src="http://127.0.0.1/x.png"><img src="//cdn.test/ok.jpg">') },
    expect: (r) => r.result.images.length === 2 && r.result.images[0].data && r.result.images[1].src === 'https://cdn.test/ok.jpg' },

  // ---------- links: streaming, download, trackers ----------
  { name: 'DISCO listen button and Dropbox download become one track', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<table><tr><td bgcolor="#111111"><a href="https://northside.disco.ac/p/12345/abc" style="color:#fff">Listen</a></td></tr><tr><td bgcolor="#111111"><a href="https://www.dropbox.com/s/abc/x.wav?dl=0" style="color:#fff">Download</a></td></tr></table>') },
    expect: (r) => { const t = blocksOf(r, 'track'); return t.length === 1 && t[0].stream.includes('disco.ac') && t[0].download.includes('dropbox') && r.result.warnings.includes('download_links') && r.result.warnings.includes('disco_check'); } },
  { name: 'a DISCO embed with download=true goes in the download slot', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<a href="https://northside.disco.ac/e/p/999?download=true&s=abc" style="background-color:#222;color:#fff;padding:10px">Get the playlist</a>') },
    expect: (r) => { const t = blocksOf(r, 'track'); return t.length === 1 && !t[0].stream && t[0].download.includes('download=true'); } },
  { name: 'WeTransfer, Google Drive and .wav links are downloads', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<p><a href="https://we.tl/t-abc">stems</a> <a href="https://drive.google.com/file/d/1/view">folder</a> <a href="https://files.northside.test/night.wav">wav</a> <a href="https://open.spotify.com/track/1">Spotify</a></p>') },
    expect: (r) => r.result.links.filter(l => l.kind === 'download').length === 3 && r.result.links.find(l => l.provider === 'spotify').kind === 'stream' },
  { name: 'click trackers are marked to be opened; Outlook safe links are unwrapped', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<p><a href="https://northside.us1.list-manage.com/track/click?u=1&id=2">Listen</a> <a href="https://nam02.safelinks.protection.outlook.com/?url=https%3A%2F%2Fopen.spotify.com%2Ftrack%2F9&data=x">Spotify</a></p>') },
    expect: (r) => r.result.links.some(l => l.tracker) && r.result.links.some(l => l.url === 'https://open.spotify.com/track/9' && l.kind === 'stream') && r.result.warnings.includes('tracked_links') },
  { name: 'YouTube thumbnail becomes a video', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<a href="https://www.youtube.com/watch?v=abc"><img src="https://img.test/thumb.jpg" width="560"></a>') },
    expect: (r) => blocksOf(r, 'video').length === 1 && blocksOf(r, 'video')[0].img === 0 },
  { name: 'links with passwords, IP addresses or localhost are dropped', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<p><a href="https://user:pw@evil.test/">a</a> <a href="http://10.0.0.1/admin">b</a> <a href="http://localhost:5432">c</a> <a href="https://ok.test/fine">d</a></p>') },
    expect: (r) => allHrefs(r).length === 1 && allHrefs(r)[0] === 'https://ok.test/fine' },

  // ---------- boilerplate ----------
  { name: 'footer, unsubscribe and "view in browser" are dropped', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<p><a href="https://x.test/web">View this email in your browser</a></p><p>The real news.</p><p style="font-size:11px">You are receiving this email because you opted in. Our mailing address is: 1 Street. <a href="https://x.test/u">Unsubscribe</a> | <a href="https://x.test/p">Update your preferences</a></p><p>Copyright © 2026 Northside, All rights reserved.</p>') },
    expect: (r) => text(r) === 'The real news.' },
  { name: 'Spanish and Japanese footers are dropped too', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<p>Noticias.</p><p><a href="https://x.test/u">Darse de baja</a></p><p>配信停止はこちら</p>') },
    expect: (r) => text(r) === 'Noticias.' },

  // ---------- forwards ----------
  { name: 'Gmail forward: the original sender is found and the header removed', email: { from: 'tim@familiarstrangers.org', subject: 'Fwd: Night Bus', authentication: pass, raw: H(['From: Tim <tim@familiarstrangers.org>']),
      html: page('<div>Worth a look</div><div class="gmail_quote"><div>---------- Forwarded message ---------<br>From: <b>Northside Records</b> &lt;news@northside.co.nz&gt;<br>Date: Fri, 4 Dec 2026<br>Subject: Night Bus<br>To: &lt;tim@familiarstrangers.org&gt;<br></div><br><p>Out Friday on Northside.</p></div>') },
    expect: (r) => r.result.forward && r.result.forward.from_address === 'news@northside.co.nz' && r.result.forward.from_name === 'Northside Records'
      && r.result.title === 'Night Bus' && text(r).includes('Out Friday') && !/Forwarded message|Subject:|Worth a look/.test(text(r)) },
  { name: 'Apple Mail forward', email: { from: 'ana@ruiz.test', subject: 'Fwd: Tour dates', authentication: pass, raw: null,
      text: 'Begin forwarded message:\n\nFrom: Bookings <bookings@venue.test>\nSubject: Tour dates\nDate: 3 December\nTo: ana@ruiz.test\n\nWe are playing Auckland on Friday.' },
    expect: (r) => r.result.forward && r.result.forward.from_address === 'bookings@venue.test' && text(r).includes('Auckland') && !/Begin forwarded/.test(text(r)) },
  { name: 'Outlook forward', email: { from: 'ana@ruiz.test', subject: 'FW: Sync brief', authentication: pass, raw: null,
      html: page('<p>fyi</p><div style="border-top:solid #E1E1E1 1pt"><p><b>From:</b> Music Sup &lt;sup@studio.test&gt;<br><b>Sent:</b> Thursday<br><b>To:</b> Ana<br><b>Subject:</b> Sync brief</p></div><p>Looking for upbeat indie.</p>') },
    expect: (r) => r.result.forward && r.result.forward.from_address === 'sup@studio.test' && text(r).includes('upbeat indie') },
  { name: 'a plain email that mentions "From:" is not a forward', email: { from: 'news@northside.co.nz', subject: 'From: the archive', authentication: pass, raw: label(), html: page('<p>From: the vaults, a rare track.</p>') },
    expect: (r) => !r.result.forward },

  // ---------- the look ----------
  { name: 'brand colours, font and button shape are suggested', email: { from: 'news@northside.co.nz', subject: 'x', authentication: pass, raw: label(),
      html: page('<style>h1{font-family:"Bebas Neue",Impact,sans-serif}</style><table bgcolor="#ffffff"><tr><td bgcolor="#ff3366"><h1>Night Bus</h1><p style="color:#ffffff">Out Friday, a long paragraph of text that makes the pink the main colour of the email.</p></td></tr><tr><td><a href="https://x.test" style="background-color:#1a1aff;color:#ffffff;border-radius:4px;padding:12px">Pre-save</a></td></tr></table>') },
    expect: (r) => r.result.look.colors[0] === '#ff3366' && r.result.look.button_bg === '#1a1aff' && r.result.look.font === 'Bebas Neue' && r.result.look.font_kind === 'display' && r.result.look.button_shape === 'rounded' },
];
