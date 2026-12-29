// What a card link or a scanned code opens. Signed out, the card is drawn here, under the public header, with ways to sign
// in, join or save it. Signed in, the app draws it inside its frame (scan.js draws both; new-look 120). If the app
// couldn't (it says so, stayOnCardPage), the card is drawn here for them too, so the link always opens the card (rule 1).
import { sb, h, savePendingCard, isGone, forgetGoneSession, untilLoaded } from './lib.js?v=20261230094022';
import { loadLocale, pickLocale } from './i18n.js?v=20261230094022';
import { pubHeader } from './pubhead.js?v=20261230094022';
import { noteJoinLink } from './doors.js?v=20261230094022';
import { cardAt, cardHash, openCard, scanCard, toldToStay } from './scan.js?v=20261230094022';

const root = document.getElementById('app');
const params = new URLSearchParams(location.search);
const p = cardAt(params.get('h'), params.get('k'), params.get('f'), params.get('t'));

// The language file, through db.js. If it can't be loaded: "Couldn't connect" with Try again, in the chosen language
// (never a page of raw keys, never a dead link), until it can.
const words = code => untilLoaded(() => loadLocale(code),
  el => root.replaceChildren(el ? h('main', { class: 'wrap' }, el) : h('p', { class: 'boot' }, '…')));

let got = null, session = null;
const joinHref = card => '../join.html?i=' + encodeURIComponent(card.handle) + '&k=' + encodeURIComponent(p.token) + (p.tag ? '&t=' + p.tag : '');
const keep = () => savePendingCard(p.handle, p.token, p.face, p.tag, session && session.user.id);   // kept while signed in: only for this person
const keepAndGo = () => { keep(); location.href = './'; };
let drawn = 0, noted = false;
function show() {
  const mine = ++drawn, card = got && got.data;
  return scanCard({ p, got, who: !session ? 'out' : card && card.member === false ? 'new' : 'member', live: () => mine === drawn,
    draw: node => root.replaceChildren(pubHeader(async code => { await words(code); show(); }), h('main', { class: 'wrap' }, node)),
    signIn: keepAndGo, addName: keepAndGo, keep, joinHref, again: () => location.reload(),
    // signed out: this card is a door, noted as its own Join link would note it, the single credit too (ticket 45)
    shown: c => { if (!session && !noted) { noted = true; noteJoinLink(joinHref(c)); } } });
}

(async function () {
  const stay = toldToStay();
  await words(pickLocale());
  const { data } = await sb.auth.getSession();
  session = data.session;
  if (session && p.ok && !stay) { location.replace('./' + cardHash(p)); return; }
  if (p.ok) {
    got = await openCard(p);
    // a sign-in left from a deleted account: forget it here and open the card as a stranger
    if (got.state === 'refused' && isGone(got.error) && session) { await forgetGoneSession(); session = null; got = await openCard(p); }
  }
  show();
})();
