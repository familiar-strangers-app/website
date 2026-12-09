// Inviting people, saying who was skipped and why (tickets 17 and 19; contract: the header of
// supabase/migrations/directory_no_spam.sql). Every invite to an event or a board goes through here, so each screen
// (People, a group's page, Business contacts, the event's invite box, a board's invite) says the same thing: how many
// were invited, how many were already, and one short line per reason anyone was skipped. Never who.
// Nothing here ever mentions a holiday: the database counts it as "unavailable", with reasons a business isn't told.
import { sb } from './lib.js?v=20261209145452';
import { t } from './i18n.js?v=20261209145452';

const SKIPS = ['not_linked', 'stopped', 'unavailable', 'daily_limit'];
const num = v => typeof v === 'number' && isFinite(v) ? v : 0;
// The old function is still there for the moment between deploys: if the new one isn't in the database yet
// (PostgREST: no such function), the old one answers with a number and nothing is said about skips.
const missing = e => !!e && (e.code === 'PGRST202' || /could not find the function/i.test(e.message || ''));

// A result in one shape whichever function answered: { invited, already, skipped: { not_linked, stopped, unavailable,
// daily_limit }, total }. `invited` counts everyone invited now (for an event: members and your contacts by email).
function shape(d) {
  if (typeof d === 'number' || d == null) return { invited: num(d), already: 0, skipped: {}, total: num(d), old: true };
  const s = d.skipped || {};
  const invited = d.total != null ? num(d.total) : num(d.invited) + num(d.guests);
  return { invited, already: num(d.already), skipped: Object.fromEntries(SKIPS.map(k => [k, num(s[k])])), total: invited };
}

// invite_people_to_event(p_event, p_group, p_ids, p_message): { data: result } or { error }
export async function inviteToEvent(args) {
  let r = await sb.rpc('invite_people_to_event', args);
  if (missing(r.error)) r = await sb.rpc('invite_to_event', args);
  return r.error ? { error: r.error } : { data: shape(r.data) };
}
// board_invite_people(p_board, p_ids, p_group, p_as_moderator): { data: result } or { error }
export async function inviteToBoard(args) {
  let r = await sb.rpc('board_invite_people', args);
  if (missing(r.error)) r = await sb.rpc('board_invite', args);
  return r.error ? { error: r.error } : { data: shape(r.data) };
}

// One line per reason that applies. `business`: the business's name when the event or board is a business's (the
// "follow the business" advice and the stopped line need it); null for a personal one.
export function skipLines(skipped, business) {
  const s = skipped || {}, out = [];
  if (num(s.not_linked)) out.push(t(business ? 'skip.not_linked_biz' : 'skip.not_linked', { count: num(s.not_linked) }));
  if (num(s.stopped)) out.push(t('skip.stopped', { count: num(s.stopped), business: business || t('skip.this_business') }));
  if (num(s.unavailable)) out.push(t('skip.unavailable', { count: num(s.unavailable) }));
  if (num(s.daily_limit)) out.push(t('skip.daily_limit', { count: num(s.daily_limit) }));
  return out;
}

// Before sending (Business contacts): how many of the people picked will be skipped, as far as the list can tell.
// `known`: { stopped, unavailable } counts.
export const skipAheadLines = (known, business) => [
  num(known && known.stopped) ? t('skip.ahead_stopped', { count: known.stopped, business: business || t('skip.this_business') }) : '',
  num(known && known.unavailable) ? t('skip.ahead_other', { count: known.unavailable }) : ''].filter(Boolean);

// The whole message after inviting. `kind`: 'event' or 'board'. `extra`: skips the screen already knew about before
// sending (Business contacts), added to the database's own counts.
export function inviteSaid(res, { kind = 'event', business = null, extra = null } = {}) {
  const sk = Object.assign({}, res.skipped);
  for (const [k, v] of Object.entries(extra || {})) sk[k] = num(sk[k]) + num(v);
  // the old function says nothing about who was skipped: keep today's line
  if (res.old && !extra) return t(kind === 'board' ? 'boards.invited_n' : 'groups.invited_n', { count: res.invited });
  return [t('skip.invited', { count: res.invited }),
    res.already ? t(kind === 'board' ? 'skip.already_board' : 'skip.already', { count: res.already }) : '',
    ...skipLines(sk, business)].filter(Boolean).join(' ');
}
