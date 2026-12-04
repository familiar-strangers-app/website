// The activity log: visits, the pages opened in them, and what members did. Nobody sees it but Tim's stats.
// Entries wait in a short queue and go to the database in batches, so tracking never slows the app or blocks a save.
// Never records which member's page someone looked at, or what they searched for.
import { sb } from './lib.js?v=20261204025131';
import { locale } from './i18n.js?v=20261204025131';

const IDLE = 30 * 60e3;   // a visit ends after 30 minutes with nothing happening
let on = false, queue = [], timer = null, visit = null;

function currentVisit() {
  const now = Date.now();
  if (!visit) { try { visit = JSON.parse(sessionStorage.getItem('fs_visit') || 'null'); } catch (e) {} }
  const fresh = !visit || now - visit.at > IDLE;
  if (fresh) visit = { id: crypto.randomUUID(), at: now };
  visit.at = now;
  try { sessionStorage.setItem('fs_visit', JSON.stringify(visit)); } catch (e) {}
  return fresh;
}
const pageName = () => (location.hash.replace(/^#\/?/, '').split('/')[0] || 'profile').slice(0, 40);

// kind: a short name like 'rsvp' or 'share_copy'. target: an event, business or card kind, never a person.
export function track(kind, target) {
  if (!on || !/^[a-z_]{2,40}$/.test(kind)) return;
  if (currentVisit()) queue.push({ kind: 'open', page: pageName() });
  queue.push({ kind, target: target == null ? null : String(target).slice(0, 80), page: pageName() });
  if (queue.length >= 20) flush(); else if (!timer) timer = setTimeout(flush, 8000);
}
export function flush() {
  clearTimeout(timer); timer = null;
  if (!on || !queue.length || !visit) return;
  const items = queue.splice(0, 50), vid = visit.id;
  const device = matchMedia('(max-width: 800px)').matches ? 'phone' : 'desktop';
  sb.rpc('log_activity', { p_visit: vid, p_items: items, p_device: device, p_locale: locale() })
    .then(({ error }) => { if (error && queue.length < 200) queue.unshift(...items); }, () => {});
}
// Started once a member is signed in; stopped on sign-out
export function startTracking() { on = true; }
export function stopTracking() { flush(); on = false; queue = []; visit = null; try { sessionStorage.removeItem('fs_visit'); } catch (e) {} }
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flush(); });
