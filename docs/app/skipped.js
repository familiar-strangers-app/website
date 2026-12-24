// Inviting people, saying who was skipped and why (tickets 17 and 19; contract: the header of
// supabase/migrations/20261209153442_directory_no_spam.sql). Every invite to an event or a board goes through here, so each screen
// (People, a list's page, Business contacts, the event's invite box, a board's invite) says the same thing: how many
// were invited, how many were already, and one short line per reason anyone was skipped. Never who, when it's a member:
// why someone on the app was skipped is theirs. The one exception is the host's own contacts who aren't on the app, left
// out of an event that's in the app only (hidden events 04): those are named, so the host can ask them another way.
// Nothing here ever mentions a holiday: the database counts it as "unavailable", with reasons a business isn't told.
import { sb, noSuchFn as missing } from './lib.js?v=20261224181247';
import { t } from './i18n.js?v=20261224181247';

const SKIPS = ['not_linked', 'stopped', 'unavailable', 'daily_limit', 'app_only'];
const num = v => typeof v === 'number' && isFinite(v) ? v : 0;
// The old function is still there for the moment between deploys: if the new one isn't in the database yet
// (PostgREST: no such function), the old one answers with a number and nothing is said about skips.

// A result in one shape whichever function answered: { invited, already, skipped: { not_linked, stopped, unavailable,
// daily_limit, app_only }, left_out, total }. `invited` counts everyone invited now (for an event: members and your
// contacts by email). `left_out`: up to 50 names of the people counted in app_only; empty when the answer has none
// (another kind of event, a board, or a database without it yet).
function shape(d) {
  if (typeof d === 'number' || d == null) return { invited: num(d), already: 0, skipped: {}, left_out: [], total: num(d), old: true };
  const s = d.skipped || {};
  const invited = d.total != null ? num(d.total) : num(d.invited) + num(d.guests);
  return { invited, already: num(d.already), skipped: Object.fromEntries(SKIPS.map(k => [k, num(s[k])])),
    left_out: Array.isArray(d.left_out) ? d.left_out.filter(n => typeof n === 'string' && n.trim()) : [], total: invited };
}

// invite_people_to_event(p_event, p_list, p_ids, p_message): { data: result } or { error }
export async function inviteToEvent(args) {
  // the older function only when the newer one isn't in the database at all, so the invite goes once
  let r = await sb.rpc('invite_people_to_event', args);
  if (missing(r.error)) r = await sb.rpc('invite_to_event', args);
  return r.error ? { error: r.error } : { data: shape(r.data) };
}
// board_invite_people(p_board, p_ids, p_list, p_as_moderator): { data: result } or { error }
export async function inviteToBoard(args) {
  let r = await sb.rpc('board_invite_people', args);   // as inviteToEvent: the newer function, then the older one
  if (missing(r.error)) r = await sb.rpc('board_invite', args);
  return r.error ? { error: r.error } : { data: shape(r.data) };
}

// Reasons the screen knows before sending, from the rows ticked (never from the database): people not on the app on
// Business contacts (the row doesn't carry the contact an invite would go to), contacts with no email, and people not
// on the app for a board. Each is its own line, the same before sending and after.
const SCREEN = [['not_on_app', 'skip.not_on_app'], ['no_email', 'skip.no_email'], ['board_off_app', 'skip.board_off_app']];

// One line per reason that applies. `business`: the business's name when the event or board is a business's (the
// "follow the business" advice and the stopped line need it); null for a personal one.
export function skipLines(skipped, business) {
  const s = skipped || {}, out = [];
  // the same for every inviter: no link yet (only saved, or a request still waiting), so connect first
  if (num(s.not_linked)) out.push(t('skip.not_linked', { count: num(s.not_linked) }));
  if (num(s.stopped)) out.push(t('skip.stopped', { count: num(s.stopped), business: business || t('skip.this_business') }));
  for (const [k, key] of SCREEN) if (num(s[k])) out.push(t(key, { count: num(s[k]) }));
  if (num(s.unavailable)) out.push(t('skip.unavailable', { count: num(s.unavailable) }));
  if (num(s.daily_limit)) out.push(t('skip.daily_limit', { count: num(s.daily_limit) }));
  if (num(s.app_only)) out.push(t('skip.app_only', { count: num(s.app_only) }));   // last: the names follow it
  return out;
}

// Before sending: how many of the people picked will be skipped, as far as the screen can tell.
// `known`: { stopped, unavailable, not_on_app, no_email, board_off_app } counts.
export const skipAheadLines = (known, business) => !known ? [] : [
  num(known.stopped) ? t('skip.ahead_stopped', { count: known.stopped, business: business || t('skip.this_business') }) : '',
  ...SCREEN.map(([k, key]) => num(known[k]) ? t(key, { count: known[k] }) : ''),
  num(known.unavailable) ? t('skip.ahead_other', { count: known.unavailable }) : ''].filter(Boolean);
const anyKnown = known => !!known && Object.values(known).some(v => num(v) > 0);

// Who was left out of an event in the app only; past the names given, how many more.
function leftOutLine(res) {
  const names = res.left_out || [], more = num((res.skipped || {}).app_only) - names.length;
  return names.length ? t('skip.left_out', { names: names.join(', ') + (more > 0 ? ' ' + t('rsvp.and_others', { count: more }) : '') }) : '';
}

// The whole message after inviting. `kind`: 'event' or 'board'. `extra`: skips the screen already knew about before
// sending, added to the database's own counts.
export function inviteSaid(res, { kind = 'event', business = null, extra = null } = {}) {
  const sk = Object.assign({}, res.skipped);
  for (const [k, v] of Object.entries(extra || {})) sk[k] = num(sk[k]) + num(v);
  // the old function says nothing about who was skipped: keep today's line
  if (res.old && !anyKnown(extra)) return t(kind === 'board' ? 'boards.invited_n' : 'lists.invited_n', { count: res.invited });
  return [res.invited ? t('skip.invited', { count: res.invited }) : t('skip.none_new'),
    res.already ? t(kind === 'board' ? 'skip.already_board' : 'skip.already', { count: res.already }) : '',
    ...skipLines(sk, business), leftOutLine(res)].filter(Boolean).join(' ');
}
