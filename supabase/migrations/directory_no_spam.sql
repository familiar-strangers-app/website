-- Batch 3 (the directory, no spam, import), tickets 15 to 21, database side.
-- Spec: vault App/Tickets/contacts-groups-businesses/spec.md, "Rules that change in the database", user stories 48-70.
--
-- What changes
--   * connection_requests (new): the record of every connection request a member makes (who, to whom, from where, the
--     optional message, when, and how it ended: accepted, declined or withdrawn; none yet = waiting, or "ignored" once a
--     week old). Written only by triggers on connections and by connect_request(); members can't read or write it. A
--     withdrawn or declined request's connections row is deleted as before; this record stays. It is what the daily limit
--     counts, so withdrawing a request doesn't give it back. Either person's account going deletes their rows.
--   * The daily limit: 20 requests per member in any 24 hours (rolling), enforced by a trigger on connections, so it holds
--     for today's screens (which insert into connections directly) and for connect_request(). Card scans and card links
--     (connect_by_card: connected at once, source 'scan') are never requests and never counted, even at the limit. Rows
--     written without a signed-in member (seeds, the service key, hand-run SQL) are not requests either. A waiting
--     request can't call itself a scan: its source becomes 'app'.
--     Trigger order: Postgres runs a table's BEFORE triggers by name. aa_connection_request_limit runs before
--     backoffice_refuse and connections_auto_accept (public.connections_before_insert(), whose body isn't in this repo),
--     so the limit judges the row as the member sent it, and its decision reads only requester, source and status, which
--     auto-accept can't have changed yet. The record of the request is written AFTER insert, from the final row (an
--     auto-accepted request is recorded as accepted at once). If backoffice_refuse refuses the row, nothing is recorded.
--   * connections.source gains 'directory' (the check keeps 'app', 'scan', 'event'). A request made from the directory
--     keeps it after it's accepted (accepting, or a later card scan, only changes the status), so how they met stays
--     recorded. The members' insert policy ("send a request": app or event) is unchanged: 'directory' is only written by
--     connect_request.
--   * saved_contacts.source gains 'directory' (Save from the directory); the existing values stay.
--   * Invites need a real link (ticket 17). Who counts as linked depends on who is inviting:
--     - For an event or board of a business, when the inviter is that business's staff (admin or team): connected to
--       the inviter, or a follower, a guest (batch 2's rule: going or maybe or checked in at one of its events not
--       cancelled, an anonymous RSVP only if the inviter can manage that event) or a stored contact of the business.
--     - Anyone else inviting (a host who isn't staff, a board moderator who isn't staff), and personal events and boards:
--       personal rules only: connected to the inviter, or a guest (going or checked in) at one of the inviter's own
--       personal events.
--     - The business's own team (admins and team) always count as linked for its events and boards.
--     Someone only saved, or with a request waiting, is skipped. This closes the route through search: find them in
--     Contacts, Save, then invite them (or the personal group they're in) to an event or a board. They can still go in
--     personal groups. Business groups and Business contacts already needed a link (private.group_pool); unchanged.
--   * Stop means stop (ticket 19). A member has STOPPED a business when they muted its invites (or everything) in Who you
--     hear from or by an email link, or they follow it with Event invites off (what the email link does for followers).
--     They're ON HOLIDAY from it while a snooze on its invites (or everything) hasn't ended. Someone not on the app has
--     stopped a business through that business's stop link, or stopped every Familiar Strangers email. Every invite to a
--     business's event or board skips people who stopped it or are on holiday from it. The business sees "Stopped emails"
--     on its list and the stopped count; it is never told about a holiday (those are counted as "unavailable", with other
--     reasons it doesn't learn either; with one person invited, "unavailable" can hint at a holiday: accepted). Nothing a
--     business or an admin can call changes a member's stop; only the member can switch it back on.
--   * Promos: today nothing pushes a promo to anyone (no email, no note; the weekly issue is switched off and the wire is
--     read in the app). private.wire_route decides who may OPEN a promo (wire_promo, reactions, shared links, the cover),
--     so it is left exactly as it is: a member who stopped a business can still open a promo they were sent. When a push
--     (email or note) to a business's groups is built, it must skip private.biz_quiet(member, business); until then
--     business_group_reach() is where the screen learns how many a promo to a group would reach and how many are skipped.
--   * Holiday over: when a holiday from a business ends on its own (its end time passes), the member gets one in-app
--     note (notifications kind 'holiday_over') with how many of its events took place and how many of its promos came
--     out meanwhile, and none if nothing did. A holiday the member ends early gives no note (they chose to come back:
--     Settings deletes the snooze row, and a row whose end was set at or after the moment it was changed is not a
--     holiday that ran out). pg_cron job 'holiday-notes' (hourly, SQL only, no address) runs private.holiday_notes_due();
--     running it twice never makes a second note (hear_from.missed_note_for remembers which holiday was handled).
--   * The member switch "Let businesses I'm linked to add me" (profile_private.business_groups) already governs group_add
--     and Business contacts for anyone who doesn't follow; it now also governs import (below).
--   * business_imports (new) and business_contacts.how 'import': admins of a business can add people straight to
--     Business contacts, one at a time or from a spreadsheet. Each run, dry runs included, records who, when, the file
--     name and the counts (never an address). An email that belongs to a member makes a member row only if the member
--     rules allow it, including a real link: connected to the admin importing (rule C: no link, no adding).
--     People imported who aren't on the app are a LIST ONLY for now: no path emails or invites them (guest invites need
--     the inviter's own contact). Inviting them is later work. business_contacts_table marks every row "invitable" so
--     the screens offer Invite only where it would work.
--   * notifications gains 'holiday_over' and a `detail` column (its counts). my_notifications, my_notification_count and
--     notifications_seen gain an optional p_all; called as today, they ignore holiday_over notes.
--   * my_boards gains which business each board belongs to.
--
-- Tables: connection_requests and business_imports have RLS on, no policies and no grants for members or strangers.
-- New columns: business_contacts.import_id, hear_from.missed_note_for, notifications.detail. None is read directly by a
-- screen, so none gets a member grant (no screen selects these tables with '*'; connections, which today's screens do
-- read with '*', gets no new column).
--
-- ---------------------------------------------------------------------------------------------------------------------
-- CONTRACT for the screens. Every function needs a signed-in member: a stranger gets SQLSTATE 42501 (permission denied
-- for function) from the database itself. "42501 'not allowed'" below is the function's own refusal.
--
-- directory_table(p_q text = null, p_filters jsonb = '{}', p_sort text = 'name', p_dir text = 'asc', p_limit int = 50,
--                 p_offset int = 0) returns jsonb
--   People › Everyone findable. Every member with "findable" on (profiles.searchable), except the caller, accounts being
--   deleted, accounts blocked in Auth, and the Familiar Strangers office account. A member with it off is never here, not
--   even for people already connected to them (My contacts is unchanged). Only what that member's public card shows:
--   never an email or phone, the photo only if they show it on their card. A signed-in user with no profile: 42501.
--   p_filters: {"city": text, "role": text, "state": "none"|"saved"|"request_sent"|"request_received"|"connected"},
--   all optional, combined. Role matches whole roles, any case (profile roles and business-link titles, as People).
--   p_q: every word must match name, handle, aka, company, roles or city (their public details; never anyone's notes).
--   p_sort: 'name' | 'city' | 'role' | 'business'; p_dir 'asc' | 'desc'; p_limit at most 500.
--   {
--     "counts": {"all": n, "none": n, "saved": n, "request_sent": n, "request_received": n, "connected": n},
--                                                         -- after q, city and role; before the state filter
--     "total": n,                                         -- after the state filter too
--     "rows": [{                                          -- the my_contacts_table row shape, as far as it fits
--       "kind": "member", "id": uuid, "handle": text, "first_name": text|null, "last_name": text|null, "name": text,
--       "aka": text|null, "roles": text|null, "city": text|null,
--       "avatar_path": text|null,                         -- only if they show their photo on their card
--       "business": text|null, "business_handle": text|null,
--       "email": null, "email_hidden": true, "phone": null, "how_met": null, "added": null, "met": null,   -- always
--       "state": "none"|"saved"|"request_sent"|"request_received"|"connected",
--       "request": "sent"|"received"|null,                -- as in my_contacts_table
--       "saved": boolean,                                 -- in your contacts without a connection
--       "groups": [{"id": uuid, "name": text, "business_id": uuid|null}]|null   -- your own groups (and your business
--                                                         --   groups) they're in, as in my_contacts_table
--     }],
--     "facets": {"cities": [text], "roles": [text]},      -- after q, before city, role and state
--     "requests": {"limit": 20, "used": n, "left": n, "resets_at": timestamptz|null}   -- see connect_request
--   }
--
-- connect_request(p_member uuid, p_message text = null, p_source text = 'app') returns jsonb
--   Ask to connect. p_source 'directory' from Everyone findable (recorded only if they're findable; anything else is
--   recorded as 'app'). p_message: trimmed, empty becomes null, more than 200 characters: SQLSTATE 22023
--   'message length'. Yourself, nobody, or an account being deleted: P0002 'no such member'.
--   Already connected, or already asked: nothing new, not counted. If THEY already asked YOU, this accepts their request.
--   The 21st request in 24 hours: SQLSTATE FS429, message 'daily request limit', detail = when the next one frees up
--   (ISO timestamp). The same rule refuses today's Connect buttons (a direct insert into connections) with the same
--   SQLSTATE, but today's screens don't know it and show their generic error, not this message.
--   {"state": "request_sent"|"connected", "connection_id": uuid, "new": boolean,    -- new: a request was made just now
--    "requests": {"limit": 20, "used": n, "left": n, "resets_at": timestamptz|null}} -- resets_at only when left is 0
--   A member with auto-accept on connects at once ("connected"). Either way it counts as a request.
--
-- my_requests() returns jsonb
--   Requests waiting, both ways, with the message. Rows are other members: deleted and office accounts left out.
--   {"received": [{"connection_id": uuid, "id": uuid, "handle": text, "first_name": text|null, "last_name": text|null,
--                  "name": text, "aka": text|null, "roles": text|null, "city": text|null, "avatar_path": text|null,
--                  "business": text|null, "business_handle": text|null,
--                  "message": text|null, "source": text, "sent_at": timestamptz}],          newest first
--    "sent": [same shape],
--    "requests": {"limit": 20, "used": n, "left": n, "resets_at": timestamptz|null}}
--   Requests made before this migration have no record: message null, source as the connection has it.
--   (Accept, withdraw and decline are unchanged: today's direct update or delete of the connections row.)
--
-- invite_people_to_event(p_event uuid, p_group uuid = null, p_ids uuid[] = null, p_message text = null) returns jsonb
--   As invite_to_event, saying who was skipped and why. Same refusals as today: P0001 'not allowed' if you can't
--   manage the event or edit the group. Members and (your own) contacts not on the app, as before.
--   {"invited": n,        -- members invited now
--    "guests": n,         -- your contacts not on the app invited now (email only)
--    "total": n,          -- invited + guests: what invite_to_event returns
--    "already": n,        -- already invited, or already answered the event
--    "skipped": {"not_linked": n,    -- only saved, a request waiting, or no link at all (see "Invites need a real link")
--                "stopped": n,       -- stopped this business (members, and people not on the app): business events only
--                "unavailable": n,   -- can't be reached, reason not given: on holiday, took themselves out of the
--                                    --   business, switch off with no personal link, or the account is going
--                "daily_limit": n}}  -- people not on the app over your 200 a day (as before)
--
-- board_invite_people(p_board uuid, p_ids uuid[] = null, p_group uuid = null, p_as_moderator boolean = false) returns jsonb
--   As board_invite, saying who was skipped. A board that belongs to a business follows the business rules.
--   P0001 'not allowed' if you don't moderate it or can't edit the group. Only members (as before).
--   {"invited": n, "already": n,        -- already a member, or invited and not answered yet
--    "skipped": {"not_linked": n, "stopped": n, "unavailable": n}}
--
-- business_group_reach(p_group uuid) returns jsonb       -- admins and team of the group's business only, else 42501
--   Who a promo to this group would reach once promos are pushed (today the wire is read in the app; see "Promos"):
--   {"members": n, "reachable": n, "skipped": {"stopped": n, "unavailable": n}} (on holiday counts as unavailable).
--
-- business_contacts_table: as in business_contacts_notes.sql, plus (fields added only)
--   p_filters gains "stopped": true (only people who stopped) | false (only people who haven't);
--   "counts" gains "stopped" (after q/city/role/group, before link and stopped);
--   each row gains "stopped": boolean ("Stopped emails"; never anything about a holiday) and "invitable": boolean
--   (the caller could invite them to this business's events today: a member the invite rules let through, or the
--   caller's own contact not on the app with an email who hasn't stopped the business; false for imported people not
--   on the app, who are a list only for now);
--   the "added" link gains "how": "group"|"import" and "import": {"id": uuid, "file_name": text|null}|null
--   (an imported person shows link "added" by whoever imported them, "via_group" null).
--
-- business_contact_remove: as before; also takes imported people off the list.
--
-- business_contacts_import(p_business uuid, p_rows jsonb, p_file_name text = null, p_dry_run boolean = true) returns jsonb
--   Admins of the business only (team: 42501 'not allowed'). p_rows: an array of {"name": text, "email": text} as the
--   browser parsed the file; not an array: 22023 'rows'; more than 1,000: 22023 'too many rows'.
--   A business may check at most 5,000 rows in any 24 hours, dry runs included: past that, SQLSTATE FS430, message
--   'daily import limit', detail = when enough frees up (ISO timestamp). Nothing is checked or saved then.
--   p_dry_run true (the default) adds nobody and answers the same way, for the preview; it records only that it ran.
--   A real run stores the import record and the rows. p_file_name null means "added one at a time" (source 'one').
--   Per row, in order: no valid email, or name over 200 characters: "invalid"; an address earlier in the same batch, or
--   already on the list (stored, follower or guest): "already"; otherwise "skipped" or "added". "skipped" is one verdict
--   for every reason the business isn't told: the address bounced, complained or stopped every Familiar Strangers
--   email; it stopped this business; or it belongs to a member (sign-in email or a business-link email) the member
--   rules refuse (took themselves out, stopped the business, switch off, or not connected to the admin importing).
--   A name is optional (the email stands in for it). An added member shows on the list as the member they are.
--   {"import_id": uuid|null,                  -- null on a dry run
--    "dry_run": boolean,
--    "counts": {"rows": n, "added": n, "already": n, "skipped": n, "invalid": n},
--    "rows": [{"row": n,                       -- 1-based position in p_rows
--              "verdict": "added"|"already"|"skipped"|"invalid",
--              "reason": "email"|"name"}]}     -- reason only for "invalid"
--
-- business_contact_add(p_business uuid, p_name text, p_email text) returns jsonb
--   One person, the same rules and limit (a real run of business_contacts_import with one row, source 'one').
--   {"import_id": uuid, "row": 1, "verdict": ..., "reason": ...}
--
-- business_imports_list(p_business uuid) returns jsonb   -- admins of the business only, else 42501
--   [{"id": uuid, "created_at": timestamptz, "by_id": uuid|null, "by_name": text|null, "source": "one"|"file",
--     "file_name": text|null, "counts": {"rows", "added", "already", "skipped", "invalid"}}]
--   real runs only (not dry runs), newest first, the last 100.
--
-- my_business_links() returns jsonb
--   Settings: each business that has the caller as a contact, and how. Never a group's name or id.
--   [{"business_id": uuid, "name": text, "handle": text, "logo_path": text|null,
--     "links": [{"type": "follower", "since": timestamptz},
--               {"type": "guest", "events": n, "last_at": timestamptz},
--               {"type": "added", "by_name": text|null,   -- null: "someone who has left" (their account is gone)
--                "at": timestamptz, "how": "group"|"import"}],   -- in this order, each only if it applies
--     "can_remove": boolean,       -- someone else added you: offer "Remove me" (leave_business_groups)
--     "left": boolean,             -- you took yourself out (allow_business_groups lets them add you again)
--     "stopped": boolean,          -- you stopped its emails
--     "holiday_until": timestamptz|null}]   -- your holiday from it, while it lasts
--   sorted by name. A business shows while you follow it, went to its events, are on its stored list, or took yourself out.
--
-- leave_business_groups(p_business uuid): unchanged. "Remove me": takes you out of its groups, marks your stored row
--   removed by you (recorded, not erased), deletes its notes about you, and stops it adding you again. Works the same
--   when you're in none of its groups.
--
-- my_notifications(lim int = 40, p_all boolean = false) returns jsonb
-- my_notification_count(p_all boolean = false) returns int
-- notifications_seen(p_all boolean = false) returns void
--   As before; each note gains "detail" (jsonb|null). 'holiday_over' notes are listed, counted and marked seen only
--   with p_all = true (today's Updates page and badge don't know them, so called as today they leave them alone):
--   {"kind": "holiday_over", "business_id", "business", "business_handle",
--    "detail": {"events": n, "promos": n, "from": timestamptz, "until": timestamptz}, ...}
--
-- my_boards(): each board in "mine" and "others" gains "business_id": uuid|null and
--   "business": {"id": uuid, "name": text, "handle": text}|null.
--
-- admin_request_flags() returns jsonb         -- admins with the authenticator code only (private.is_admin), else 42501
--   Members who hit the daily limit (sent their 20th request within 24 hours) on 2 or more days (UTC) in the last 7, or
--   whose last 20 settled requests (accepted, declined, or waiting more than 7 days = ignored; withdrawn ones left out)
--   are more than half ignored or declined, with at least 6 settled. Counts only, never a message. Logged in the
--   admin audit.
--   {"rules": {"daily_limit": 20, "limit_days": 2, "window_days": 7, "last": 20, "min": 6, "ignored_after_days": 7},
--    "members": [{"id": uuid, "handle": text, "first_name": text|null, "last_name": text|null, "name": text,
--                 "flags": ["daily_limit"|"ignored_or_declined"],
--                 "limit_days": n, "sent_7d": n,
--                 "last_requests": {"considered": n, "ignored": n, "declined": n, "accepted": n}}]}
--
-- Changed functions, and why today's screens are unaffected:
--   * invite_to_event(uuid, uuid, uuid[], text): same arguments, still returns how many were invited (members plus
--     people not on the app). It now skips people with no real link, and people who stopped or are on holiday from the
--     business, so the number can be smaller; today's screen just shows the number.
--   * board_invite(uuid, uuid[], uuid, boolean): same arguments and return (how many invited); skips the same people.
--     With a group it now checks each member (before, a group went in whole).
--   * contact_save: also takes p_source 'directory'.
--   * business_contacts_table, business_contact_remove, private.business_contact_links: fields and filters added only.
--   * my_notifications, my_notification_count, notifications_seen: dropped and made again with an optional p_all;
--     today's calls (no p_all) behave exactly as before, apart from the extra "detail" field.
--   * my_boards: fields added only.
--   * connections: a trigger refuses the 21st request in 24 hours (today's Connect buttons show their generic error)
--     and records each request; another records how it ended. Accepting, withdrawing and removing work as before.
--   * private.wire_route: not changed (see "Promos").
--
-- Activity log (track()): new action names only, never who a page is about and never search text. Suggested:
--   directory_open, directory_filter, connect_request (target 'directory'), contact_save (target 'directory'),
--   request_limit_hit, business_remove_me, holiday_set, holiday_end, contacts_import_preview, contacts_import,
--   contact_add_one, import_limit_hit, admin_request_flags.
-- ---------------------------------------------------------------------------------------------------------------------

-- 1. Connection requests: the record, the source, the limit -------------------------------------------------------------
create table if not exists public.connection_requests (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid,                      -- the connections row; no foreign key: that row is deleted on withdraw or decline
  requester uuid not null references public.profiles(id) on delete cascade,
  addressee uuid not null references public.profiles(id) on delete cascade,
  source text not null default 'app' check (source ~ '^[a-z_]{1,30}$'),
  message text check (message is null or (length(message) between 1 and 200 and message = trim(message))),
  created_at timestamptz not null default now(),
  outcome text check (outcome in ('accepted', 'declined', 'withdrawn')),
  outcome_at timestamptz,
  check ((outcome is null) = (outcome_at is null)),
  check (requester <> addressee)
);
create index if not exists connection_requests_requester_idx on public.connection_requests (requester, created_at desc);
create index if not exists connection_requests_addressee_idx on public.connection_requests (addressee);
create index if not exists connection_requests_connection_idx on public.connection_requests (connection_id) where connection_id is not null;
alter table public.connection_requests enable row level security;
-- no policies and no grants: written by triggers and connect_request only, read only through functions
revoke all on table public.connection_requests from public, anon, authenticated;

-- connections.source gains 'directory' (today: app, scan, event)
alter table public.connections drop constraint if exists connections_source_check;
alter table public.connections add constraint connections_source_check check (source = any (array['app', 'scan', 'event', 'directory']));

-- The quota: 20 in any 24 hours. resets_at: when the next one frees up, only once none are left.
create or replace function private.request_quota(p uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('limit', 20, 'used', count(*), 'left', greatest(20 - count(*), 0),
    'resets_at', case when count(*) >= 20 then
      (select r.created_at + interval '24 hours' from public.connection_requests r
       where r.requester = p and r.created_at > now() - interval '24 hours' order by r.created_at desc offset 19 limit 1) end)
  from public.connection_requests q where q.requester = p and q.created_at > now() - interval '24 hours';
$$;
revoke all on function private.request_quota(uuid) from public, anon, authenticated;

-- Before a connections row goes in: the limit. Named aa_ so it runs before backoffice_refuse and connections_auto_accept
-- (BEFORE triggers run by name): it judges the row as the member sent it, reading only requester, source and status.
create or replace function private.connection_request_limit() returns trigger
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); q jsonb;
begin
  -- only a member asking for themselves; a card scan (connected at once, source 'scan') is never a request
  if uid is null or new.requester is distinct from uid then return new; end if;
  if new.source = 'scan' and new.status = 'accepted' then return new; end if;
  if new.source = 'scan' then new.source := 'app'; end if;   -- a request waiting for an answer is never a scan
  q := private.request_quota(uid);
  if (q ->> 'left')::int <= 0 then
    raise exception 'daily request limit' using errcode = 'FS429', detail = coalesce(q ->> 'resets_at', '');
  end if;
  return new;
end $$;
revoke all on function private.connection_request_limit() from public, anon, authenticated;
drop trigger if exists aa_connection_request_limit on public.connections;
create trigger aa_connection_request_limit before insert on public.connections
  for each row execute function private.connection_request_limit();

-- After: record the request, and how it ended. Withdrawn = deleted by the person who asked; declined = deleted (or
-- answered with anything but accepted) by the person asked. Rows deleted by anyone else (an account going) aren't marked.
create or replace function private.connection_request_log() returns trigger
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if tg_op = 'INSERT' then
    if uid is null or new.requester is distinct from uid or (new.source = 'scan' and new.status = 'accepted') then return null; end if;
    insert into public.connection_requests (connection_id, requester, addressee, source, outcome, outcome_at)
    values (new.id, new.requester, new.addressee, coalesce(new.source, 'app'),
            case when new.status = 'accepted' then 'accepted' end, case when new.status = 'accepted' then now() end);
  elsif tg_op = 'UPDATE' then
    if old.status = 'pending' and new.status is distinct from 'pending' then
      update public.connection_requests set outcome = case when new.status = 'accepted' then 'accepted' else 'declined' end, outcome_at = now()
      where connection_id = new.id and outcome is null;
    end if;
  elsif tg_op = 'DELETE' then
    if old.status = 'pending' and uid is not null and uid in (old.requester, old.addressee) then
      update public.connection_requests set outcome = case when uid = old.requester then 'withdrawn' else 'declined' end, outcome_at = now()
      where connection_id = old.id and outcome is null;
    end if;
  end if;
  return null;
end $$;
revoke all on function private.connection_request_log() from public, anon, authenticated;
drop trigger if exists connection_requests_log on public.connections;
create trigger connection_requests_log after insert or update of status or delete on public.connections
  for each row execute function private.connection_request_log();

create or replace function public.connect_request(p_member uuid, p_message text default null, p_source text default 'app')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); msg text := nullif(trim(coalesce(p_message, '')), ''); c record; cid uuid; st text; src text;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(msg) > 200 then raise exception 'message length' using errcode = '22023'; end if;
  if p_member is null or p_member = uid
     or not exists (select 1 from public.profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  select x.id, x.status, x.requester into c from public.connections x
  where (x.requester = uid and x.addressee = p_member) or (x.requester = p_member and x.addressee = uid)
  order by x.status = 'accepted' desc limit 1;
  if c.id is not null then
    if c.status = 'pending' and c.requester = p_member then
      update public.connections set status = 'accepted', accepted_at = now() where id = c.id;   -- they asked you: accept
      st := 'connected';
    else
      st := case when c.status = 'accepted' then 'connected' else 'request_sent' end;
    end if;
    return jsonb_build_object('state', st, 'connection_id', c.id, 'new', false, 'requests', private.request_quota(uid));
  end if;
  src := case when p_source = 'directory' and exists (select 1 from public.profiles p where p.id = p_member and p.searchable)
              then 'directory' else 'app' end;
  insert into public.connections (requester, addressee, status, source) values (uid, p_member, 'pending', src)
  returning id, status into cid, st;
  update public.connection_requests set message = msg where connection_id = cid and requester = uid;
  return jsonb_build_object('state', case when st = 'accepted' then 'connected' else 'request_sent' end, 'connection_id', cid,
    'new', true, 'requests', private.request_quota(uid));
end $$;

create or replace function public.my_requests() returns jsonb
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  pend as (
    select c.id as cid, case when c.requester = me.uid then 'sent' else 'received' end as dir,
           case when c.requester = me.uid then c.addressee else c.requester end as pid, c.source, c.created_at
    from public.connections c, me
    where c.status = 'pending' and me.uid in (c.requester, c.addressee)),
  rows_ as (
    select x.dir, x.created_at, jsonb_build_object('connection_id', x.cid, 'id', p.id, 'handle', p.handle,
      'first_name', p.first_name, 'last_name', p.last_name, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'aka', p.aka, 'roles', p.roles, 'city', p.city, 'avatar_path', p.avatar_path,
      'business', coalesce(wb.name, p.company), 'business_handle', wb.handle,
      'message', (select r.message from public.connection_requests r where r.connection_id = x.cid order by r.created_at desc limit 1),
      'source', x.source, 'sent_at', x.created_at) as j
    from pend x
    join public.profiles p on p.id = x.pid and p.deleting_at is null and not p.backoffice
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true)
  select case when (select uid from me) is null then null else jsonb_build_object(
    'received', coalesce((select jsonb_agg(j order by created_at desc) from rows_ where dir = 'received'), '[]'::jsonb),
    'sent', coalesce((select jsonb_agg(j order by created_at desc) from rows_ where dir = 'sent'), '[]'::jsonb),
    'requests', private.request_quota((select uid from me))) end;
$$;

-- 2. The directory ----------------------------------------------------------------------------------------------------
create or replace function public.directory_table(p_q text default null, p_filters jsonb default '{}'::jsonb, p_sort text default 'name',
  p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare
  uid uuid := (select auth.uid());
  words text[];
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 500);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  f_city text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'city'), '');
  f_role text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'role'), '');
  f_state text := case when coalesce(p_filters, '{}'::jsonb) ->> 'state' in ('none', 'saved', 'request_sent', 'request_received', 'connected')
                       then p_filters ->> 'state' end;
  srt text := case when p_sort in ('name', 'city', 'role', 'business') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
begin
  if uid is null or not exists (select 1 from public.profiles where id = uid and deleting_at is null) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(p_q, ''))), '\s+') w where w <> '' limit 6);
  with
  listed as (
    select p.* from public.profiles p join auth.users au on au.id = p.id
    where p.searchable and p.deleting_at is null and not p.backoffice and p.id <> uid
      and (au.banned_until is null or au.banned_until <= now())),
  people as (
    select l.id, l.handle, l.first_name, l.last_name, l.aka, l.roles, l.city,
      trim(coalesce(l.first_name, '') || ' ' || coalesce(l.last_name, '')) as name,
      case when l.card_photo then l.avatar_path end as avatar_path,
      coalesce(wb.name, l.company) as business, wb.handle as business_handle,
      rel.connected, rel.sent, rel.received, rel.saved,
      case when rel.connected then 'connected' when rel.received then 'request_received' when rel.sent then 'request_sent'
           when rel.saved then 'saved' else 'none' end as state,
      private.role_terms(variadic array_prepend(l.roles, array(select w.title from public.work_emails w where w.profile_id = l.id))) as role_terms,
      (select s.txt from private.search_text s where s.kind = 'profile' and s.key = l.id) as txt
    from listed l
    cross join lateral (select
      exists (select 1 from public.connections c where c.status = 'accepted'
              and ((c.requester = uid and c.addressee = l.id) or (c.addressee = uid and c.requester = l.id))) as connected,
      exists (select 1 from public.connections c where c.status = 'pending' and c.requester = uid and c.addressee = l.id) as sent,
      exists (select 1 from public.connections c where c.status = 'pending' and c.requester = l.id and c.addressee = uid) as received,
      exists (select 1 from public.saved_contacts s where s.owner = uid and s.member = l.id and s.removed_at is null) as saved) rel
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = l.id order by w.position, w.created_at limit 1) wb on true),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0 or coalesce(x.txt, '') like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = lower(f_role)))),
  shown as (select * from filtered x where f_state is null or x.state = f_state),
  ranked as (
    select x.*, row_number() over (order by
      case when asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) when 'business' then lower(x.business) end end asc nulls last,
      case when not asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) when 'business' then lower(x.business) end end desc nulls last,
      case when srt = 'name' and not asc_ then x.name end collate "und-x-icu" desc,
      x.name collate "und-x-icu", x.id) as rn
    from shown x),
  page as (select * from ranked where rn > v_off and rn <= v_off + v_lim)
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from filtered),
      'none', (select count(*) from filtered where state = 'none'),
      'saved', (select count(*) from filtered where state = 'saved'),
      'request_sent', (select count(*) from filtered where state = 'request_sent'),
      'request_received', (select count(*) from filtered where state = 'request_received'),
      'connected', (select count(*) from filtered where state = 'connected')),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', 'member', 'id', x.id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', null, 'email_hidden', true, 'phone', null, 'how_met', null, 'added', null, 'met', null,
        'state', x.state, 'request', case when x.connected then null when x.sent then 'sent' when x.received then 'received' end,
        'saved', x.saved,
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id) order by g.name, g.id)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where gm.profile_id = x.id
                     and ((g.owner = uid and g.business_id is null)
                          or (g.business_id is not null and private.is_business_staff(g.business_id)))))
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb)),
    'requests', private.request_quota(uid)
  ) into res;
  return res;
end $$;

-- Save from the directory
alter table public.saved_contacts drop constraint if exists saved_contacts_source_check;
alter table public.saved_contacts add constraint saved_contacts_source_check
  check (source in ('member_page', 'search', 'card', 'event', 'contacts', 'follow', 'directory'));

create or replace function public.contact_save(p_member uuid, p_source text default 'member_page', p_event uuid default null)
returns boolean language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or p_member is null or p_member = uid then return false; end if;
  if not exists (select 1 from profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then return false; end if;
  insert into saved_contacts (owner, member, source, event_id)
  values (uid, p_member, case when p_source in ('member_page', 'search', 'card', 'event', 'contacts', 'directory') then p_source else 'member_page' end,
          case when p_event is not null and exists (select 1 from events e where e.id = p_event) then p_event end)
  on conflict (owner, member) do update set removed_at = null where saved_contacts.removed_at is not null;
  return true;
end $$;

-- 3. Who has stopped or is on holiday from a business; who may be invited ---------------------------------------------
create or replace function private.biz_stopped(p_profile uuid, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and (
    exists (select 1 from public.hear_from h where h.profile_id = p_profile and h.sender_kind = 'business' and h.sender_id = p_business
            and h.kind in ('all', 'invites') and h.state = 'muted')
    or exists (select 1 from public.business_follows f where f.profile_id = p_profile and f.business_id = p_business and not f.event_invites));
$$;
create or replace function private.biz_holiday(p_profile uuid, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and exists (select 1 from public.hear_from h where h.profile_id = p_profile and h.sender_kind = 'business'
    and h.sender_id = p_business and h.kind in ('all', 'invites') and h.state = 'snoozed' and h.until > now());
$$;
create or replace function private.biz_quiet(p_profile uuid, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and (private.biz_stopped(p_profile, p_business) or private.biz_holiday(p_profile, p_business));
$$;
-- someone not on the app: this business's stop link, or "stop every Familiar Strangers email"
create or replace function private.guest_stopped(p_email text, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and nullif(trim(p_email), '') is not null and (
    exists (select 1 from public.guest_email_stops s where s.email = lower(trim(p_email)) and s.sender_kind = 'business' and s.sender_id = p_business)
    or exists (select 1 from public.email_blocks b where b.email = lower(trim(p_email)) and b.cleared_at is null and b.reason = 'unsubscribed'));
$$;

-- For each member id, may the signed-in member invite them to something run by p_business (null: personal)?
-- 'ok', 'not_linked', 'stopped' or 'unavailable'. Ids that aren't members, and the caller, are left out.
-- The business's links (followers, guests, stored contacts) count only when the caller is its staff; anyone else
-- inviting goes by personal links (connected, or a guest at one of the caller's own personal events). The business's
-- own team always counts as linked for its events and boards.
create or replace function private.invite_check(p_business uuid, p_ids uuid[])
returns table (profile_id uuid, verdict text) language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid, p_business is not null and private.is_business_staff(p_business) as staff),
  ids as (select distinct x as pid from unnest(coalesce(p_ids, '{}'::uuid[])) x, me where x is not null and x is distinct from me.uid),
  ppl as (
    select i.pid, p.deleting_at is null and not p.backoffice as alive,
      exists (select 1 from public.connections c, me where c.status = 'accepted'
              and ((c.requester = me.uid and c.addressee = i.pid) or (c.addressee = me.uid and c.requester = i.pid))) as connected,
      exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id, me
              where r.profile_id = i.pid and e.business_id is null and e.host_id = me.uid
                and (r.status = 'going' or r.checked_in_at is not null)) as my_guest,
      p_business is not null and exists (select 1 from public.business_members bm where bm.business_id = p_business and bm.profile_id = i.pid) as team,
      p_business is not null and exists (select 1 from public.business_follows f where f.business_id = p_business and f.profile_id = i.pid) as follows,
      (select me.staff from me) and exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id
              where r.profile_id = i.pid and e.business_id = p_business and not coalesce(e.cancelled, false)
                and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
                and (r.visibility = 'public' or private.can_manage_event(e.id))) as guest,
      (select me.staff from me) and exists (select 1 from public.business_contacts bc
              where bc.business_id = p_business and bc.member_id = i.pid and bc.removed_at is null) as contact,
      p_business is not null and exists (select 1 from public.group_optouts o where o.profile_id = i.pid and o.business_id = p_business) as has_left,
      coalesce((select pp.business_groups from public.profile_private pp where pp.id = i.pid), true) as switch_on
    from ids i join public.profiles p on p.id = i.pid),
  judged as (
    select x.*, x.connected or x.my_guest or x.team or ((select me.staff from me) and (x.follows or x.guest or x.contact)) as linked
    from ppl x)
  select x.pid, case
      when not x.alive then 'unavailable'
      when not x.linked then 'not_linked'
      when p_business is null then 'ok'
      when x.has_left and not x.team then 'unavailable'
      when not (x.connected or x.follows or x.team) and not x.switch_on then 'unavailable'
      when private.biz_stopped(x.pid, p_business) then 'stopped'
      when private.biz_holiday(x.pid, p_business) then 'unavailable'
      else 'ok' end
  from judged x;
$$;
revoke all on function private.biz_stopped(uuid, uuid), private.biz_holiday(uuid, uuid), private.biz_quiet(uuid, uuid),
  private.guest_stopped(text, uuid), private.invite_check(uuid, uuid[]) from public, anon, authenticated;

-- 4. Invites ----------------------------------------------------------------------------------------------------------
create or replace function public.invite_people_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int; today int;
  m int; g_already int; g_st int; g_lim int;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_group is not null and not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  cand := case when p_group is not null
               then array(select gm.profile_id from public.group_members gm where gm.group_id = p_group and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(eb, cand)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id, message)
    select p_event, f.profile_id, uid, eb, p_group, msg from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email, at most 200 a day (as before); for a business's event,
  -- not anyone who stopped that business or every Familiar Strangers email
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
  with cands as (
    select o.id, o.email, o.created_at from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
      and case when p_group is not null then exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end),
  judged as (
    select c.*, exists (select 1 from public.guest_invites gi where gi.event_id = p_event and gi.offline_id = c.id) as already,
           private.guest_stopped(c.email, eb) as stopped
    from cands c),
  ok_ as (select * from judged where not already and not stopped order by created_at limit greatest(200 - today, 0)),
  ins as (
    insert into public.guest_invites (event_id, offline_id, invited_by, business_id, group_id, message)
    select p_event, k.id, uid, eb, p_group, msg from ok_ k
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from judged where already) + (select count(*) from ok_) - (select count(*) from ins),
         (select count(*) from judged where stopped and not already),
         (select count(*) from judged where not already and not stopped) - (select count(*) from ok_)
  into m, g_already, g_st, g_lim;
  return jsonb_build_object('invited', n, 'guests', m, 'total', n + m, 'already', v_already + g_already,
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st + g_st, 'unavailable', v_un, 'daily_limit', g_lim));
end $$;

create or replace function public.invite_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null, p_message text default null)
 returns integer language plpgsql security definer set search_path to '' as $$
begin
  return (public.invite_people_to_event(p_event, p_group, p_ids, p_message) ->> 'total')::int;
end $$;

create or replace function public.board_invite_people(p_board uuid, p_ids uuid[] default null, p_group uuid default null,
  p_as_moderator boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); bb uuid; cand uuid[]; ids uuid[]; v_ok int; v_nl int; v_st int; v_un int;
begin
  if uid is null or p_board is null or not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if p_group is not null and not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id into bb from public.boards where id = p_board;
  cand := case when p_group is not null
               then array(select gm.profile_id from public.group_members gm where gm.group_id = p_group and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(bb, cand)),
  added as (
    insert into public.board_invites (board_id, profile_id, invited_by, via_group, as_moderator)
    select p_board, c.profile_id, uid, p_group, coalesce(p_as_moderator, false) from chk c
    where c.verdict = 'ok' and not exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = c.profile_id)
    on conflict do nothing returning profile_id)
  select (select array_agg(a.profile_id) from added a), (select count(*) from chk where verdict = 'ok'),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into ids, v_ok, v_nl, v_st, v_un;
  perform private.notify(x, 'board_invite', p_board, null, null) from unnest(coalesce(ids, '{}')) x;
  return jsonb_build_object('invited', coalesce(cardinality(ids), 0), 'already', v_ok - coalesce(cardinality(ids), 0),
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un));
end $$;

create or replace function public.board_invite(p_board uuid, p_ids uuid[] default null, p_group uuid default null, p_as_moderator boolean default false)
 returns integer language plpgsql security definer set search_path to '' as $$
begin
  return (public.board_invite_people(p_board, p_ids, p_group, p_as_moderator) ->> 'invited')::int;
end $$;

-- Who a promo to a business group would reach, once promos are pushed (nothing pushes them today; see the header)
create or replace function public.business_group_reach(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare b uuid; res jsonb;
begin
  select g.business_id into b from public.groups g where g.id = p_group;
  if (select auth.uid()) is null or b is null or not private.is_business_staff(b) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select jsonb_build_object('members', count(*),
    'reachable', count(*) filter (where alive and not stopped and not holiday),
    'skipped', jsonb_build_object('stopped', count(*) filter (where alive and stopped),
                                  'unavailable', count(*) filter (where not alive or (holiday and not stopped))))
  into res
  from (select p.deleting_at is null and not p.backoffice as alive, private.biz_stopped(gm.profile_id, b) as stopped,
               private.biz_holiday(gm.profile_id, b) as holiday
        from public.group_members gm join public.profiles p on p.id = gm.profile_id
        where gm.group_id = p_group) x;
  return res;
end $$;


-- 5. Business contacts: imports, the "import" link, "Stopped emails" ---------------------------------------------------
create table if not exists public.business_imports (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  imported_by uuid references public.profiles(id) on delete set null,
  source text not null check (source in ('one', 'file')),
  dry_run boolean not null default false,       -- a preview: only who, when and how many rows (it counts toward the daily cap)
  file_name text check (length(file_name) <= 200),
  created_at timestamptz not null default now(),
  total int not null default 0,
  added int not null default 0,
  already int not null default 0,
  skipped_blocked int not null default 0,
  skipped_stopped int not null default 0,
  invalid int not null default 0
);
create index if not exists business_imports_business_idx on public.business_imports (business_id, created_at desc);
create index if not exists business_imports_imported_by_idx on public.business_imports (imported_by);
alter table public.business_imports enable row level security;
revoke all on table public.business_imports from public, anon, authenticated;

alter table public.business_contacts add column if not exists import_id uuid references public.business_imports(id) on delete set null;
create index if not exists business_contacts_import_idx on public.business_contacts (import_id) where import_id is not null;
-- 'import' joins 'group' and 'guest'; a member row may be 'group' or 'import' (business_contacts_check1, "a guest row
-- never holds an email", stays as it is)
alter table public.business_contacts drop constraint if exists business_contacts_how_check;
alter table public.business_contacts add constraint business_contacts_how_check check (how in ('group', 'guest', 'import'));
alter table public.business_contacts drop constraint if exists business_contacts_check;
alter table public.business_contacts add constraint business_contacts_check check (
  case when member_id is not null then name is null and email is null and offline_id is null and how in ('group', 'import')
       else nullif(trim(name), '') is not null end);
alter table public.business_contacts drop constraint if exists business_contacts_import_check;
alter table public.business_contacts add constraint business_contacts_import_check check (import_id is null or how = 'import');
revoke all on table public.business_contacts from public, anon, authenticated;

-- Everyone on a business's list (as in business_contacts_notes.sql): "added" now also covers imported people
create or replace function private.business_contact_links(p_business uuid)
returns table (person uuid, member_id uuid, contact_id uuid, offline_id uuid, link text, since timestamptz,
               event_id uuid)
language sql stable security definer set search_path to '' as $$
  with managed as (
    select e.id from public.events e
    where e.business_id = p_business and not coalesce(e.cancelled, false) and private.can_manage_event(e.id)),
  stored_off as (
    select distinct on (c.offline_id) c.id, c.offline_id from public.business_contacts c
    where c.business_id = p_business and c.member_id is null and c.offline_id is not null
    order by c.offline_id, (c.removed_at is null) desc, c.added_at desc)
  select f.profile_id, f.profile_id, null::uuid, null::uuid, 'follower'::text, f.created_at, null::uuid
  from public.business_follows f where f.business_id = p_business
  union all
  select r.profile_id, r.profile_id, null, null, 'guest', e.starts_at, e.id
  from public.rsvps r join public.events e on e.id = r.event_id
  where e.business_id = p_business and not coalesce(e.cancelled, false)
    and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
    and (r.visibility = 'public' or e.id in (select m.id from managed m))
  union all
  select coalesce(c.member_id, c.id), c.member_id, c.id, c.offline_id, 'added', c.added_at, null
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how in ('group', 'import')
  union all
  select c.id, null, c.id, c.offline_id, 'guest', c.added_at, null
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how = 'guest'
  union all
  select coalesce(so.id, gi.offline_id), null, so.id, gi.offline_id, 'guest', e.starts_at, e.id
  from public.guest_invites gi join public.events e on e.id = gi.event_id
  left join stored_off so on so.offline_id = gi.offline_id
  where e.id in (select m.id from managed m) and gi.rsvp in ('going', 'maybe');
$$;
revoke all on function private.business_contact_links(uuid) from public, anon, authenticated;

-- The Business contacts table (as in business_contacts_notes.sql), with "stopped" and the import on the added link
create or replace function public.business_contacts_table(p_business uuid, p_q text default null, p_filters jsonb default '{}'::jsonb,
  p_sort text default 'name', p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare
  uid uuid := (select auth.uid());
  words text[];
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 500);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  f_link text := case when coalesce(p_filters, '{}'::jsonb) ->> 'link' in ('follower', 'guest', 'added', 'not_on_app') then p_filters ->> 'link' end;
  f_city text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'city'), '');
  f_group uuid := case when (coalesce(p_filters, '{}'::jsonb) ->> 'group') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'group')::uuid end;
  f_role text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'role'), '');
  f_stopped boolean := case when jsonb_typeof(coalesce(p_filters, '{}'::jsonb) -> 'stopped') = 'boolean' then (p_filters ->> 'stopped')::boolean end;
  srt text := case when p_sort in ('name', 'city', 'role', 'since', 'notes') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
begin
  if uid is null or p_business is null or not private.is_business_staff(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(p_q, ''))), '\s+') w where w <> '' limit 6);
  with
  l as (select * from private.business_contact_links(p_business)),
  per as (
    select l.person,
      (array_agg(l.member_id) filter (where l.member_id is not null))[1] as member_id,
      (array_agg(l.contact_id) filter (where l.contact_id is not null))[1] as contact_id,
      (array_agg(l.offline_id) filter (where l.offline_id is not null))[1] as offline_id,
      bool_or(l.link = 'follower') as follower,
      min(l.since) filter (where l.link = 'follower') as follow_since,
      bool_or(l.link = 'guest') as guest,
      count(distinct l.event_id) as guest_events,
      bool_or(l.link = 'added') as added,
      min(l.since) as since
    from l where l.person <> uid   -- a business's contacts are other people: never the caller
    group by l.person),
  people as (
    select x.person as id, 'member'::text as kind, p.handle, p.first_name, p.last_name,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, p.aka, p.roles, p.city, p.avatar_path,
      coalesce(wb.name, p.company) as business, wb.handle as business_handle,
      case when coalesce((pp.card_shows ->> 'email')::boolean, false) then au.email::text end as email,
      not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business) as has_left,
      not exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business)
        and (x.follower or coalesce(pp.business_groups, true)) as can_add,
      private.biz_stopped(p.id, p_business) as stopped,
      private.role_terms(variadic array_prepend(p.roles, array(select w.title from public.work_emails w where w.profile_id = p.id))) as role_terms,
      (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id) as txt
    from per x
    join public.profiles p on p.id = x.member_id and p.deleting_at is null and not p.backoffice
    join auth.users au on au.id = p.id
    left join public.profile_private pp on pp.id = p.id
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    -- name and email from a stored row only while it's live (email only on a row a teammate added or imported);
    -- otherwise the name from the guest invite's contact and no email
    select x.person, 'not_on_app', null, null, null, v.nm, null, null, null, null, null, null,
      v.em, v.em is null,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      false, false,
      private.guest_stopped(coalesce(c.email, oc.email), p_business),
      '{}'::text[], private.search_norm(v.nm, v.em)
    from per x
    left join public.business_contacts c on c.id = x.contact_id
    left join public.offline_contacts oc on oc.id = x.offline_id
    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else oc.name end as nm,
                               case when c.removed_at is null and c.how in ('group', 'import') then c.email end as em) v
    where x.member_id is null and nullif(trim(v.nm), '') is not null),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0 or coalesce(x.txt, '') like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = lower(f_role)))
      and (f_group is null or exists (select 1 from public.group_members gm join public.groups g on g.id = gm.group_id
                                      where gm.group_id = f_group and g.business_id = p_business and gm.profile_id = x.id))),
  shown as (
    select x.*,
      (select count(*) from public.business_notes bn
       where bn.business_id = p_business
         and (bn.member_id = x.id or bn.contact_id = x.id
              or (x.kind = 'not_on_app' and x.contact_id is not null
                  and bn.contact_id in (select private.business_contact_same(p_business, x.contact_id))))) as notes
    from filtered x
    where (f_link is null
       or (f_link = 'follower' and x.follower) or (f_link = 'guest' and x.guest)
       or (f_link = 'added' and x.added) or (f_link = 'not_on_app' and x.kind = 'not_on_app'))
      and (f_stopped is null or x.stopped = f_stopped)),
  ranked as (
    select x.*, row_number() over (order by
      case when asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) end end asc nulls last,
      case when not asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) end end desc nulls last,
      case when srt = 'since' and asc_ then x.since end asc,
      case when srt = 'since' and not asc_ then x.since end desc,
      case when srt = 'notes' and asc_ then x.notes end asc,
      case when srt = 'notes' and not asc_ then x.notes end desc,
      case when srt = 'name' and not asc_ then x.name end collate "und-x-icu" desc,
      x.name collate "und-x-icu", x.id) as rn
    from shown x),
  page as (select * from ranked where rn > v_off and rn <= v_off + v_lim)
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from filtered),
      'follower', (select count(*) from filtered where follower),
      'guest', (select count(*) from filtered where guest),
      'added', (select count(*) from filtered where added),
      'not_on_app', (select count(*) from filtered where kind = 'not_on_app'),
      'stopped', (select count(*) from filtered where stopped)),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'kind', x.kind, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', x.email, 'email_hidden', x.email_hidden, 'since', x.since,
        'links', (select coalesce(jsonb_agg(z.v order by z.k), '[]'::jsonb) from (values
            (1, case when x.follower then jsonb_build_object('type', 'follower', 'since', x.follow_since) end),
            (2, case when x.guest then jsonb_build_object('type', 'guest', 'events', x.guest_events,
                  'last_event', (select jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations,
                                                           'starts_at', e.starts_at, 'timezone', e.timezone)
                                 from l join public.events e on e.id = l.event_id
                                 where l.person = x.id and l.link = 'guest' order by e.starts_at desc, e.id limit 1)) end),
            (3, case when x.added then (
                  select jsonb_build_object('type', 'added', 'by_id', c.added_by,
                    'by_name', nullif(trim(coalesce(ap.first_name, '') || ' ' || coalesce(ap.last_name, '')), ''),
                    'at', c.added_at, 'how', c.how,
                    'via_group', case when g.id is not null then jsonb_build_object('id', g.id, 'name', g.name) end,
                    'import', case when bi.id is not null then jsonb_build_object('id', bi.id, 'file_name', bi.file_name) end)
                  from public.business_contacts c
                  left join public.profiles ap on ap.id = c.added_by and ap.deleting_at is null
                  left join public.groups g on g.id = c.via_group
                  left join public.business_imports bi on bi.id = c.import_id
                  where c.id = x.contact_id) end),
            (4, case when x.kind = 'not_on_app' then jsonb_build_object('type', 'not_on_app') end)) z(k, v)
          where z.v is not null),
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where gm.profile_id = x.id and g.business_id = p_business),
        'notes', x.notes, 'left', x.has_left, 'can_add', x.can_add, 'stopped', x.stopped,
        'invitable', case when x.kind = 'member'
                            then coalesce((select v.verdict = 'ok' from private.invite_check(p_business, array[x.id]) v), false)
                          else exists (select 1 from public.offline_contacts o where o.id = x.offline_id and o.owner = uid
                                       and nullif(trim(o.email), '') is not null and not private.guest_stopped(o.email, p_business)) end)
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                          from public.groups g where g.business_id = p_business), '[]'::jsonb))
  ) into res;
  return res;
end $$;

-- An admin takes someone off the list (as before; imported people too)
create or replace function public.business_contact_remove(p_business uuid, p_person uuid) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); n int; m int;
begin
  if uid is null or p_business is null or not private.is_biz_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  update public.business_contacts set removed_at = now(), removed_by = uid
  where business_id = p_business and removed_at is null and how in ('group', 'import')
    and (member_id = p_person or (member_id is null and (id = p_person or offline_id = p_person)));
  get diagnostics n = row_count;
  delete from public.group_members gm using public.groups g
  where g.id = gm.group_id and g.business_id = p_business and gm.profile_id = p_person;
  get diagnostics m = row_count;
  return jsonb_build_object('removed', n > 0, 'groups', m);
end $$;

-- Importing. A member found by address follows the member rules (see the contract). Internally 'blocked' or 'stopped'
-- (kept apart in business_imports for the record); the business only ever sees 'skipped'.
create or replace function private.import_member_verdict(p_business uuid, p_member uuid) returns text
language sql stable security definer set search_path to '' as $$
  select case
    when p_member = (select auth.uid()) then 'already'
    when exists (select 1 from private.business_contact_links(p_business) l where l.member_id = p_member) then 'already'
    when exists (select 1 from public.group_optouts o where o.profile_id = p_member and o.business_id = p_business) then 'stopped'
    when private.biz_stopped(p_member, p_business) then 'stopped'
    when not coalesce((select pp.business_groups from public.profile_private pp where pp.id = p_member), true) then 'stopped'
    when exists (select 1 from public.connections c where c.status = 'accepted'
                 and ((c.requester = (select auth.uid()) and c.addressee = p_member) or (c.addressee = (select auth.uid()) and c.requester = p_member)))
      then 'added'
    else 'stopped' end;
$$;
revoke all on function private.import_member_verdict(uuid, uuid) from public, anon, authenticated;

create or replace function public.business_contacts_import(p_business uuid, p_rows jsonb, p_file_name text default null,
  p_dry_run boolean default true)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); dry boolean := coalesce(p_dry_run, true); nrows int; used int; frees timestamptz;
  rec uuid; r record; em_raw text; em text; nm text; v text; why text; mid uuid; done_ int;
  seen text[] := '{}'; out_rows jsonb := '[]'::jsonb;
  c_added int := 0; c_already int := 0; c_blocked int := 0; c_stopped int := 0; c_invalid int := 0;
begin
  if uid is null or p_business is null or not private.is_biz_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'rows' using errcode = '22023'; end if;
  nrows := jsonb_array_length(p_rows);
  if nrows > 1000 then raise exception 'too many rows' using errcode = '22023'; end if;
  -- at most 5,000 rows checked per business in any 24 hours, dry runs included; one run at a time per business
  perform pg_advisory_xact_lock(hashtextextended('business_contacts_import:' || p_business::text, 0));
  select coalesce(sum(total), 0) into used from public.business_imports where business_id = p_business and created_at > now() - interval '24 hours';
  if used + nrows > 5000 then
    select min(w.created_at) + interval '24 hours' into frees
    from (select i.created_at, used - sum(i.total) over (order by i.created_at, i.id) as left_after
          from public.business_imports i where i.business_id = p_business and i.created_at > now() - interval '24 hours') w
    where w.left_after + nrows <= 5000;
    raise exception 'daily import limit' using errcode = 'FS430', detail = coalesce(to_jsonb(frees) #>> '{}', '');
  end if;
  insert into public.business_imports (business_id, imported_by, source, dry_run, file_name, total)
  values (p_business, uid, case when nullif(trim(p_file_name), '') is null then 'one' else 'file' end, dry,
          left(nullif(trim(p_file_name), ''), 200), nrows)
  returning id into rec;
  for r in select x.value as val, x.ordinality as n from jsonb_array_elements(p_rows) with ordinality as x(value, ordinality) loop
    em_raw := trim(coalesce(case when jsonb_typeof(r.val) = 'object' then r.val ->> 'email' end, ''));
    em := lower(em_raw);
    nm := nullif(trim(coalesce(case when jsonb_typeof(r.val) = 'object' then r.val ->> 'name' end, '')), '');
    v := null; why := null; mid := null;
    if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em) > 320 then v := 'invalid'; why := 'email';
    elsif length(nm) > 200 then v := 'invalid'; why := 'name';
    elsif em = any(seen) then v := 'already';
    elsif exists (select 1 from public.email_blocks b where b.email = em and b.cleared_at is null) then v := 'blocked';
    else
      select p.id into mid from auth.users au join public.profiles p on p.id = au.id
      where lower(au.email) = em and p.deleting_at is null and not p.backoffice limit 1;
      if mid is null then
        select p.id into mid from public.work_emails w join public.profiles p on p.id = w.profile_id
        where lower(w.email) = em and p.deleting_at is null and not p.backoffice order by w.created_at limit 1;
      end if;
      if mid is not null then
        v := private.import_member_verdict(p_business, mid);
      elsif exists (select 1 from public.business_contacts c where c.business_id = p_business and c.member_id is null
                    and c.removed_at is null and c.email is not null and lower(c.email) = em) then
        v := 'already';
      elsif private.guest_stopped(em, p_business) then
        v := 'stopped';
      else
        v := 'added';
      end if;
    end if;
    if v <> 'invalid' then seen := seen || em; end if;
    if v = 'added' and not dry then
      if mid is not null then
        insert into public.business_contacts (business_id, member_id, how, added_by, import_id)
        values (p_business, mid, 'import', uid, rec) on conflict do nothing;
      else
        insert into public.business_contacts (business_id, name, email, how, added_by, import_id)
        values (p_business, left(coalesce(nm, em_raw), 200), left(em_raw, 320), 'import', uid, rec) on conflict do nothing;
      end if;
      get diagnostics done_ = row_count;
      if done_ = 0 then v := 'already'; end if;
    end if;
    case v when 'added' then c_added := c_added + 1; when 'already' then c_already := c_already + 1;
           when 'blocked' then c_blocked := c_blocked + 1; when 'stopped' then c_stopped := c_stopped + 1;
           else c_invalid := c_invalid + 1; end case;
    out_rows := out_rows || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('row', r.n,
      'verdict', case when v in ('blocked', 'stopped') then 'skipped' else v end, 'reason', why)));
  end loop;
  update public.business_imports set added = c_added, already = c_already,
    skipped_blocked = c_blocked, skipped_stopped = c_stopped, invalid = c_invalid where id = rec;
  return jsonb_build_object('import_id', case when not dry then rec end, 'dry_run', dry,
    'counts', jsonb_build_object('rows', nrows, 'added', c_added, 'already', c_already,
                                 'skipped', c_blocked + c_stopped, 'invalid', c_invalid),
    'rows', out_rows);
end $$;

create or replace function public.business_contact_add(p_business uuid, p_name text, p_email text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare j jsonb;
begin
  j := public.business_contacts_import(p_business, jsonb_build_array(jsonb_build_object('name', p_name, 'email', p_email)), null, false);
  return jsonb_build_object('import_id', j -> 'import_id') || (j -> 'rows' -> 0);
end $$;

create or replace function public.business_imports_list(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null or p_business is null or not private.is_biz_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'created_at', i.created_at, 'by_id', i.imported_by,
      'by_name', nullif(trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
      'source', i.source, 'file_name', i.file_name,
      'counts', jsonb_build_object('rows', i.total, 'added', i.added, 'already', i.already,
                                   'skipped', i.skipped_blocked + i.skipped_stopped, 'invalid', i.invalid))
      order by i.created_at desc, i.id)
    from (select * from public.business_imports where business_id = p_business and not dry_run
          order by created_at desc limit 100) i
    left join public.profiles p on p.id = i.imported_by and p.deleting_at is null), '[]'::jsonb);
end $$;

-- 6. Settings: which businesses have you, and how -------------------------------------------------------------------
create or replace function public.my_business_links() returns jsonb
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  follows as (select f.business_id, f.created_at from public.business_follows f, me where f.profile_id = me.uid),
  guests as (
    select e.business_id, count(distinct e.id) as events, max(e.starts_at) as last_at
    from public.rsvps r join public.events e on e.id = r.event_id, me
    where r.profile_id = me.uid and e.business_id is not null and not coalesce(e.cancelled, false)
      and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
    group by e.business_id),
  added as (
    select distinct on (c.business_id) c.business_id, c.added_by, c.added_at, c.how
    from public.business_contacts c, me
    where c.member_id = me.uid and c.removed_at is null and c.how in ('group', 'import')
    order by c.business_id, c.added_at),
  lefts as (select o.business_id from public.group_optouts o, me where o.profile_id = me.uid),
  biz as (select business_id from follows union select business_id from guests union select business_id from added
          union select business_id from lefts)
  select case when (select uid from me) is null then null else coalesce(jsonb_agg(jsonb_build_object(
      'business_id', b.id, 'name', b.name, 'handle', b.handle, 'logo_path', b.logo_path,
      'links', (select coalesce(jsonb_agg(z.v order by z.k), '[]'::jsonb) from (values
          (1, case when f.business_id is not null then jsonb_build_object('type', 'follower', 'since', f.created_at) end),
          (2, case when g.business_id is not null then jsonb_build_object('type', 'guest', 'events', g.events, 'last_at', g.last_at) end),
          (3, case when a.business_id is not null then jsonb_build_object('type', 'added',
                'by_name', (select nullif(trim(coalesce(ap.first_name, '') || ' ' || coalesce(ap.last_name, '')), '')
                            from public.profiles ap where ap.id = a.added_by and ap.deleting_at is null),
                'at', a.added_at, 'how', a.how) end)) z(k, v) where z.v is not null),
      'can_remove', a.business_id is not null,
      'left', l.business_id is not null,
      'stopped', private.biz_stopped((select uid from me), b.id),
      'holiday_until', (select max(h.until) from public.hear_from h where h.profile_id = (select uid from me) and h.sender_kind = 'business'
                        and h.sender_id = b.id and h.kind in ('all', 'invites') and h.state = 'snoozed' and h.until > now()))
      order by lower(b.name), b.id), '[]'::jsonb) end
  from biz x join public.businesses b on b.id = x.business_id
  left join follows f on f.business_id = b.id
  left join guests g on g.business_id = b.id
  left join added a on a.business_id = b.id
  left join lefts l on l.business_id = b.id;
$$;

-- 7. Holiday over: one note on what you missed ----------------------------------------------------------------------
alter table public.hear_from add column if not exists missed_note_for timestamptz;   -- the holiday end already handled
alter table public.notifications add column if not exists detail jsonb check (detail is null or jsonb_typeof(detail) = 'object');
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind = any (array['board_mention', 'board_reply', 'board_answer',
  'board_request', 'board_approved', 'board_invite', 'board_report', 'business_mention', 'business_claim', 'wire_cover_due', 'holiday_over']));

-- Ended holidays from a business (in the last 3 days) not handled yet. Each is marked first, so a second run, or two at
-- once, never makes a second note. No note if the member is still away from it, has stopped it, ended the holiday
-- early (Settings deletes the row; a row whose end was set at or after its last change didn't run out), or nothing
-- happened.
create or replace function private.holiday_notes_due() returns int
language plpgsql security definer set search_path to '' as $$
declare r record; n int := 0; ev int; pr int; due_ jsonb;
begin
  -- marked in one statement first (a cursor can't hold an update), then handled
  with due as (
    update public.hear_from h set missed_note_for = h.until
    where h.sender_kind = 'business' and h.state = 'snoozed' and h.kind in ('all', 'invites')
      and h.until <= now() and h.until > now() - interval '3 days'
      and h.until > h.updated_at + interval '1 minute'   -- ran out, not ended early by the member
      and h.missed_note_for is distinct from h.until
    returning h.profile_id, h.sender_id, h.until, h.updated_at)
  select coalesce(jsonb_agg(jsonb_build_object('profile_id', z.profile_id, 'business_id', z.business_id, 'until_at', z.until_at,
                                               'from_at', z.from_at)), '[]'::jsonb)
  into due_
  from (select d.profile_id, d.sender_id as business_id, max(d.until) as until_at, min(d.updated_at) as from_at
        from due d group by d.profile_id, d.sender_id) z;
  for r in select * from jsonb_to_recordset(due_) as x(profile_id uuid, business_id uuid, until_at timestamptz, from_at timestamptz)
  loop
    continue when not exists (select 1 from public.profiles p where p.id = r.profile_id and p.deleting_at is null);
    continue when not exists (select 1 from public.businesses b where b.id = r.business_id);
    continue when private.biz_quiet(r.profile_id, r.business_id);
    select count(*) into ev from public.events e
    where e.business_id = r.business_id and not coalesce(e.cancelled, false) and e.starts_at >= r.from_at and e.starts_at < r.until_at;
    select count(*) into pr from public.wire_promos w
    where w.business_id = r.business_id and w.state = 'published' and w.published_at >= r.from_at and w.published_at < r.until_at
      and (w.audience = 'open' or exists (select 1 from public.wire_promo_groups pg join public.group_members gm on gm.group_id = pg.group_id
                                          where pg.promo_id = w.id and gm.profile_id = r.profile_id));
    continue when ev + pr = 0;
    insert into public.notifications (profile_id, kind, business_id, detail)
    values (r.profile_id, 'holiday_over', r.business_id,
            jsonb_build_object('events', ev, 'promos', pr, 'from', r.from_at, 'until', r.until_at));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function private.holiday_notes_due() from public, anon, authenticated;

drop function if exists public.my_notifications(integer);
create or replace function public.my_notifications(lim integer default 40, p_all boolean default false)
returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'created_at', n.created_at, 'seen', n.seen_at is not null,
      'board_id', n.board_id, 'board', b.name, 'post_id', n.post_id, 'post', p.title, 'reply_id', n.reply_id, 'count', n.count,
      'others', coalesce(array_length(array_remove(n.others, n.actor), 1), 0),
      'actor', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), 'actor_handle', a.handle,
      'business_id', n.business_id, 'business', z.name, 'business_handle', z.handle, 'detail', n.detail)
      order by n.created_at desc), '[]'::jsonb)
  from (select * from public.notifications where profile_id = auth.uid() and (coalesce(p_all, false) or kind <> 'holiday_over')
        order by created_at desc limit least(greatest(coalesce(lim, 40), 1), 100)) n
  left join public.boards b on b.id = n.board_id left join public.board_posts p on p.id = n.post_id
  left join public.profiles a on a.id = n.actor left join public.businesses z on z.id = n.business_id;
$function$;

drop function if exists public.my_notification_count();
create or replace function public.my_notification_count(p_all boolean default false) returns int
language sql stable security definer set search_path to 'public' as $$
  select count(*)::int from public.notifications
  where profile_id = (select auth.uid()) and seen_at is null and (coalesce(p_all, false) or kind <> 'holiday_over');
$$;
drop function if exists public.notifications_seen();
create or replace function public.notifications_seen(p_all boolean default false) returns void
language sql security definer set search_path to 'public' as $$
  update public.notifications set seen_at = now()
  where profile_id = (select auth.uid()) and seen_at is null and (coalesce(p_all, false) or kind <> 'holiday_over');
$$;

select cron.schedule('holiday-notes', '17 * * * *', $cron$ select private.holiday_notes_due() $cron$);

-- 8. Admin: members working the directory too hard ----------------------------------------------------------------
create or replace function public.admin_request_flags() returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare res jsonb;
begin
  if not private.is_admin() then raise exception 'not allowed' using errcode = '42501'; end if;
  with
  win as (
    select r.requester, r.created_at,
      count(*) over (partition by r.requester order by r.created_at range between interval '24 hours' preceding and current row) as in_day
    from public.connection_requests r where r.created_at > now() - interval '8 days'),
  limits as (
    select w.requester,
      count(distinct (w.created_at at time zone 'UTC')::date) filter (where w.in_day >= 20 and w.created_at > now() - interval '7 days') as limit_days,
      count(*) filter (where w.created_at > now() - interval '7 days') as sent_7d
    from win w group by w.requester),
  settled as (
    select r.requester, r.outcome, row_number() over (partition by r.requester order by r.created_at desc) as k
    from public.connection_requests r
    where r.outcome in ('accepted', 'declined') or (r.outcome is null and r.created_at < now() - interval '7 days')),
  shares as (
    select s.requester, count(*) as considered, count(*) filter (where s.outcome is null) as ignored,
      count(*) filter (where s.outcome = 'declined') as declined, count(*) filter (where s.outcome = 'accepted') as accepted
    from settled s where s.k <= 20 group by s.requester),
  joined as (
    select coalesce(l.requester, s.requester) as pid, coalesce(l.limit_days, 0) as limit_days, coalesce(l.sent_7d, 0) as sent_7d,
      coalesce(s.considered, 0) as considered, coalesce(s.ignored, 0) as ignored, coalesce(s.declined, 0) as declined,
      coalesce(s.accepted, 0) as accepted
    from limits l full join shares s on s.requester = l.requester),
  flagged as (
    select j.*, j.limit_days >= 2 as f_limit, j.considered >= 6 and (j.ignored + j.declined) * 2 > j.considered as f_share
    from joined j)
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name,
      'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'flags', to_jsonb(array_remove(array[case when f.f_limit then 'daily_limit' end, case when f.f_share then 'ignored_or_declined' end], null)),
      'limit_days', f.limit_days, 'sent_7d', f.sent_7d,
      'last_requests', jsonb_build_object('considered', f.considered, 'ignored', f.ignored, 'declined', f.declined, 'accepted', f.accepted))
      order by f.limit_days desc, f.ignored + f.declined desc, p.id), '[]'::jsonb)
  into res
  from flagged f join public.profiles p on p.id = f.pid
  where f.f_limit or f.f_share;
  perform private.admin_audit_add('admin_request_flags', '{}'::jsonb);
  return jsonb_build_object(
    'rules', jsonb_build_object('daily_limit', 20, 'limit_days', 2, 'window_days', 7, 'last', 20, 'min', 6, 'ignored_after_days', 7),
    'members', res);
end $$;

-- 9. my_boards (as in roles_boards_2.sql), with the business a board belongs to ------------------------------------
create or replace function public.my_boards() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'visibility', b.visibility, 'tags', private.board_tags_of(b.id),
        'role', m.role, 'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'new', (select count(*) from public.board_posts p where p.board_id = b.id and p.hidden_at is null and p.author is distinct from auth.uid()
                and p.created_at > coalesce(m.last_seen_at, m.joined_at)),
        'latest', (select jsonb_build_object('id', p.id, 'title', p.title, 'answered', p.answer_reply is not null) from public.board_posts p
                   where p.board_id = b.id and p.hidden_at is null order by p.created_at desc limit 1),
        'business_id', b.business_id,
        'business', (select jsonb_build_object('id', z.id, 'name', z.name, 'handle', z.handle) from public.businesses z where z.id = b.business_id))
        order by lower(b.name))
      from public.boards b join public.board_members m on m.board_id = b.id and m.profile_id = auth.uid()
      where b.archived_at is null), '[]'::jsonb),
    'others', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'visibility', b.visibility, 'tags', private.board_tags_of(b.id),
        'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null),
        'business_id', b.business_id,
        'business', (select jsonb_build_object('id', z.id, 'name', z.name, 'handle', z.handle) from public.businesses z where z.id = b.business_id))
        order by lower(b.name))
      from public.boards b
      where b.archived_at is null and (b.visibility = 'public' or private.is_staff())
        and not exists (select 1 from public.board_members m where m.board_id = b.id and m.profile_id = auth.uid())), '[]'::jsonb),
    'invites', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'board_id', b.id, 'board', b.name, 'as_moderator', i.as_moderator,
        'from', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, ''))) order by i.created_at desc)
      from public.board_invites i join public.boards b on b.id = i.board_id left join public.profiles p on p.id = i.invited_by
      where i.profile_id = auth.uid() and i.answered_at is null and b.archived_at is null), '[]'::jsonb),
    'can_create', public.can_create_board(),
    'staff', private.is_staff(),
    'digest', coalesce((select board_digest from public.profile_private where id = auth.uid()), true)) end;
$$;

-- 10. Grants: members only for the functions they call; strangers none; helpers closed -----------------------------
revoke all on function public.connect_request(uuid, text, text), public.my_requests(),
  public.directory_table(text, jsonb, text, text, int, int),
  public.invite_people_to_event(uuid, uuid, uuid[], text), public.board_invite_people(uuid, uuid[], uuid, boolean),
  public.business_group_reach(uuid), public.business_contacts_import(uuid, jsonb, text, boolean),
  public.business_contact_add(uuid, text, text), public.business_imports_list(uuid), public.my_business_links(),
  public.my_notifications(integer, boolean), public.my_notification_count(boolean), public.notifications_seen(boolean),
  public.admin_request_flags() from public, anon;
grant execute on function public.connect_request(uuid, text, text), public.my_requests(),
  public.directory_table(text, jsonb, text, text, int, int),
  public.invite_people_to_event(uuid, uuid, uuid[], text), public.board_invite_people(uuid, uuid[], uuid, boolean),
  public.business_group_reach(uuid), public.business_contacts_import(uuid, jsonb, text, boolean),
  public.business_contact_add(uuid, text, text), public.business_imports_list(uuid), public.my_business_links(),
  public.my_notifications(integer, boolean), public.my_notification_count(boolean), public.notifications_seen(boolean),
  public.admin_request_flags() to authenticated;
-- replaced in place, so these keep their grants; said again so the file stands on its own
revoke all on function public.invite_to_event(uuid, uuid, uuid[], text), public.board_invite(uuid, uuid[], uuid, boolean),
  public.contact_save(uuid, text, uuid), public.business_contacts_table(uuid, text, jsonb, text, text, int, int),
  public.business_contact_remove(uuid, uuid), public.my_boards() from public, anon;
grant execute on function public.invite_to_event(uuid, uuid, uuid[], text), public.board_invite(uuid, uuid[], uuid, boolean),
  public.contact_save(uuid, text, uuid), public.business_contacts_table(uuid, text, jsonb, text, text, int, int),
  public.business_contact_remove(uuid, uuid), public.my_boards() to authenticated;
