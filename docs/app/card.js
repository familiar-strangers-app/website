// What a card link or a scanned code opens. Signed out, the card is drawn here, under the public header, with ways to sign
// in, join or save it. Signed in, the app draws it inside its frame (scan.js draws both; new-look 120). If the app
// couldn't (the address says stay=1), the card is drawn here for them too, so the link always opens the card (rule 1).
import { h, savePendingCard, isGone, forgetGoneSession, untilLoaded, sessionSoon, asStranger } from './lib.js?v=20270101170525';
import { loadLocale, pickLocale } from './i18n.js?v=20270101170525';
import { pubHeader } from './pubhead.js?v=20270101170525';
import { noteJoinLink } from './doors.js?v=20270101170525';
import { cardAt, cardHash, openCard, scanCard } from './scan.js?v=20270101170525';

const root = document.getElementById('app');
const params = new URLSearchParams(location.search);
const p = cardAt(params.get('h'), params.get('k'), params.get('f'), params.get('t'));
const stay = params.get('stay') === '1';
// The app, at this release's own address: a browser may still hold the app page of the release before, which doesn't know
// a card's address, but never one with this tag (the ?v= this file was loaded with; the app itself reads nothing from it)
const release = new URL(import.meta.url).searchParams.get('v');
const APP = './' + (release ? '?v=' + release : '');

// The language file, through db.js. If it can't be loaded: "Couldn't connect" with Try again, in the chosen language
// (never a page of raw keys, never a dead link), until it can.
const words = code => untilLoaded(() => loadLocale(code),
  el => root.replaceChildren(el ? h('main', { class: 'wrap' }, el) : h('p', { class: 'boot' }, '…')));

let got = null, session = null, known = true;   // known: false when it couldn't be told in time who's signed in
const joinHref = card => '../join.html?i=' + encodeURIComponent(card.handle) + '&k=' + encodeURIComponent(p.token) + (p.tag ? '&t=' + p.tag : '');
const keep = () => savePendingCard(p.handle, p.token, p.face, p.tag, session && session.user.id);   // kept while signed in: only for this person
const keepAndGo = () => { keep(); location.href = APP; };
// Sign in to connect. If it wasn't known who they are when the card opened and it is now, this is their own press on
// Connect: the card as it stands for them, and the press goes on (add your name first, with no profile yet).
async function signIn(e) {
  const b = e.currentTarget;
  if (known) return keepAndGo();
  if (b.hasAttribute('aria-busy')) return;
  b.setAttribute('aria-busy', 'true');
  const now = await sessionSoon(500), r = now && await openCard(p);
  if (!now || r.state !== 'answered') {
    if (now && isGone(r.error)) await forgetGoneSession(); else session = now || null;
    return keepAndGo();
  }
  known = true; session = now; got = r;
  await show();
  const go = root.querySelector('.scancard .connect'); if (go) go.click();
}
let drawn = 0, noted = false;
function show() {
  const mine = ++drawn, card = got && got.data;
  let on = false;   // drawn once: an answer to a press replaces the card alone, and leaves the rest of the page
  return scanCard({ p, got, who: !session ? 'out' : card && card.on_hold ? 'held' : card && card.member === false ? 'new' : 'member', live: () => mine === drawn,
    draw: node => { const old = on && root.querySelector('main > .scancard'); on = true; if (old) return old.replaceWith(node);
      root.replaceChildren(pubHeader(async code => { await words(code); show(); }), h('main', { class: 'wrap' }, node)); },
    signIn, addName: keepAndGo, keep, joinHref, again: () => location.reload(),
    // signed out: this card is a door, noted as its own Join link would note it, the single credit too (ticket 45)
    shown: c => { if (!session && !noted) { noted = true; noteJoinLink(joinHref(c)); } } });
}

(async function () {
  await words(pickLocale());
  // A sign-in that can't be renewed on this connection never holds the card up: it's read and drawn as for a stranger, and
  // stays as drawn if the renewal is answered later (signIn). With stay=1 the app has waited already.
  const now = await sessionSoon(stay ? 2000 : 6000);
  known = now !== undefined; session = now || null;
  if (session && p.ok && !stay) { location.replace(APP + cardHash(p)); return; }
  if (p.ok) {
    got = await (known ? openCard(p) : openCard(p, asStranger()));
    // a sign-in left from a deleted account: forget it here and open the card as a stranger
    if (got.state === 'refused' && isGone(got.error) && session) { await forgetGoneSession(); session = null; got = await openCard(p); }
  }
  show();
})();
