> A description of the tables, not the source of truth: the migration files build them (20261201000001_baseline.sql holds everything from before the files began, including what the app_phase1 migrations below made).

# Members app: what's in the database

Applied to the "Familiar Strangers App" Supabase project as migrations
app_phase1_core, app_phase1_tighten, app_phase1_private_helpers, app_phase1_grants.

## Tables
- signups: the join list. `approved = true` lets that email make a profile.
  The database takes at most `private.join_form_settings.per_minute` sign-ups a minute (default 20, all addresses
  together); past that the join form says to try again in a minute. The thank-you email goes once a sign-up is
  `thanks_delay` old (default 5 minutes). Change either with an update on that one row; no migration needed.
  The join form has two tick boxes (ticket 52): box 1 (terms, privacy policy, keeping the details) is required and is
  `consent` / `consent_text`; box 2 (event invites, news and promotions) is optional, unticked to start, and is
  `hear_from` / `hear_from_text`. The `signups_consent` trigger turns box 2 into the address's first `email_consents`
  rows for invites and news (on or off, in box 2's words); a sign-up with no box 2 answer (an old copy of the page)
  gets them on, in `consent_text`'s words. Reminders and every functional email don't read these.
  Sign-ups from before the two boxes have `hear_from = true` (Tim, 13 Dec: both boxes ticked) and no `hear_from_text`;
  their consent rows were not touched, so a member's own later Settings choice stands.
- profiles: one per member. Handle, name, city, what you do, where you work,
  background answers (`about`), language, auto-accept setting. The card token
  (what the QR code carries) can't be read directly, only through my_card_token().
- profile_private: work email, ways to reach me (usernames only), what shows on
  your card. Only you and your accepted contacts can read it.
- connections: who's connected. A card scan connects both ways straight away;
  an in-app request waits unless the other person auto-accepts. The app asks,
  accepts and removes through `connect_request`, `connection_accept(p_connection)`
  and `connection_remove(p_connection)` (`connection_decline` has no button yet).
  Members' direct insert and update are narrowed to what the old app sends, on the
  database's clock (`connections_member_door`); they go in the next batch (ticket 43).
- first_links: the first time two members linked in the app, one row per pair
  (`member_a` < `member_b`): who asked, the source, the event, face or share it came
  through, and when (the database's clock). Written once by a trigger on connections
  when a pair first becomes connected; removing and reconnecting leave it as it was.
  Nobody changes or deletes a row. Rows carried over from connections that existed on
  14 Dec 2026 are marked `carried_over`. Members read their own pairs; nothing shows it yet.
- contact_notes: your own private notes and "how we met" for each contact.
- events: posted by members. "members" or "public" visibility. `translations`
  holds other-language titles and descriptions, e.g. {"ja": {"title": "..."}}.
- rsvps: going / maybe / not going, each public or anonymous. Anonymous RSVPs
  are seen only by the host. Only the host can check people in.

## Letting someone in
1. They join the list on the website.
2. In Supabase, Table Editor > signups, tick `approved` on their row.
3. They sign in at /app/ with the same email and make their card.

## Languages
Every word in the app is in docs/app/i18n/<language>.json. English is the
source. ja.json and es-419.json are drafts for the translators to check.
Korean: add ko.json with the same keys, then set ready: true for ko in
docs/app/i18n.js.

## Businesses and event log (Dec 2026)
- businesses (one level of offices via parent_id), business_members (admin/team + title), business_follows (event_invites, news, jobs, creative).
- Events belong to a business; only its admins can post. event_organizers adds co-hosts. can_i_manage_event(p_event) tells the app.
- Personal, private: my_log_events, offline_contacts (non-members), met_at (who you met where; source scan or manual).
- connect_by_card records met_at automatically when both people RSVP'd to an event happening now.

## Follows, conversations, search, recurring events (Dec 2026)
- person_follows: one-way follows. my_following() returns followed businesses (with opt-ins) and people, each with the latest engagement.
- conversations + conversation_links: private dated notes (one word for them in the app: "notes"). `conversation_links.pinned_at` marks the main note for that person, business or event; at most one per thing, set only through `note_pin(conversation, kind, target, on)` (batch B, 6 Dec 2026). The old single boxes (`contact_notes.note`, `offline_contacts.notes`) were folded into pinned notes and the app no longer writes them. Body is plain text with marks (**bold**, *italic*, - lists, [text](url), @[Name](m|o|b:id), #[Title](e|l:id)); never HTML. Links drive backlinks on each person/business/event page.
- search_all(q): every word must match (substring, so Japanese works). Searches people (incl. your notes, conversations, where you met, where they work), your non-members, your conversations, events, your log, businesses.
- event_series makes each night as its own event 8 weeks ahead (cron fill-series, daily). Editing a series rebuilds future nights nobody RSVP'd to; nights edited on their own are marked detached. Ending a series cancels later nights that have RSVPs.
- series_regulars + edge function `reminders` (cron hourly, guarded by vault secret cron_secret) emails going/maybe RSVPs and regulars the day before. Needs the RESEND_API_KEY edge function secret.
- Organizers can no longer change an event's host or business.
- Who can find you (ticket 32): profiles.find_level is 'anyone' (directory and search), 'exact' (not listed; an exact @handle finds you if find_by_handle is on; find_by_email is stored for ticket 33's invitation) or 'nobody'. New members start on 'exact' with the handle tick on. The first-time profile form sends the choice; after that it's changed in Settings. profiles.searchable is kept equal to find_level = 'anyone' by a trigger until the old app stops writing it; search still also shows people you're connected to, have met, or have notes on.
- Reading another member: `private.profile_view(viewer, target)` answers 'full' (your own row, anyone on 'anyone', or someone you're connected to), 'name' (any other living member) or nothing. The profiles read rule lets a row through only on 'full'. Elsewhere a name shows through `member_names(ids)` (members only, up to 200 ids: id, first and last name, picture). `find_member` keeps its exact matches to the levels.

## Former members and the API gate (ticket 27, Dec 2026)
- Deleting an account leaves a former member: the `profiles` row stays (`deleted_at` set, personal columns emptied) so other people's history can point at it. `private.make_former_member()` does it, from a trigger on `auth.users`.
- A member who deletes and rejoins starts with fresh settings: their mutes, including stop links already carried into them, aren't carried again (owner, 12 Dec).
- Every API request first runs `public.api_request_gate()`, named by the `pgrst.db_pre_request` setting on the `authenticator` role. It refuses only a token whose member is a former member, and lets everything else through. Every role the API switches to (anon, authenticated, service_role) must be able to run it.
- Never drop or rename the gate while the setting names it: every API call would fail. Reset the setting first (`supabase/BY_HAND.md`). `link_health()` reports it if the setting names a missing function.

## Deleting an account (ticket 28, Dec 2026)
- "Delete now" and the daily job (`account-delete-due`, accounts hidden more than 30 days) both go through the `account-delete` edge function: first the sign-in is deleted, which makes the former member in one transaction (all or nothing); only after that are the pictures under `media/u/<id>` removed. Nothing runs before the database step: `prepare_account_delete` does its work only inside `make_former_member`.
- A business's events and series the member hosts go to another admin of that business, each move kept in `event_handovers` with `handed_by` empty. A business whose only admin deletes goes to the office account (the one profile with `backoffice = true`; with none or more than one, nothing is handed over), at the end of `prepare_account_delete` (`private.office_takes_businesses`, ticket 30); its upcoming events stay cancelled. Members can't delete an event, a series or a business at all (no DELETE grant or rule since ticket 30); `my_delete_check` says `office` for Settings' words.
- A former member never hosts (Tim, 12 Dec): whatever they still host that hasn't started (their own events, and a business's when no other admin is left) gets `events.cancelled`, the state a cancelled series night already has. People who RSVPed going or maybe still see it in their events, marked cancelled; nobody else finds it in lists or search, new RSVPs are refused (trigger `rsvp_not_cancelled`), reminders and invite emails skip it, and its link still opens, saying it's cancelled. Their series makes no more nights (`fill_series`). Past events stay as they were.
- The member's sign-up row keeps how they came in (`came_via`, `brought_by`, card, share, event, invite, `invited_by`, dates, consent wording) and loses who they are: a random `former-…@former.invalid` email, '-' for names and city, the rest cleared, `approved` false. Its status is `former`: never waiting or counted, shown only under "all", and it can't be approved or declined (trigger `former_signup_stays`). Coming back with the same address is a new sign-up that waits for approval; stops pressed as a guest at that address are carried to the new profile again.
- Failures are kept in `private.account_delete_failures` (database step: nothing changed; pictures: the account is gone, its pictures aren't). `link_health()`, so the live check, reports how many are open (`private.account_delete_failures_open()`):
  - a database failure is open for 2 days while the account is still there. A later deletion that works closes it; a member who keeps the account stops failing, so it closes itself; a hidden account the daily job keeps failing on records a new one each day.
  - a pictures failure is open until the pictures are gone. The daily run sweeps `media/u/<id>` for every former member of the last 7 days and every open pictures failure, and clears the failure once the folder is empty. So a run that stopped between the database step and the pictures is caught the next day.
  - to close one by hand: `update private.account_delete_failures set cleared_at = now() where id = '<id>';`
- Not removed: business, event and series pictures (`b/`, `e/`, `s/`: the business's and event's, ticket 30), News wire images, and the stored originals of mail the member forwarded (`wire-raw`; the email's own text is never edited, Tim, 12 Dec).

## Checks after every change
1. `python3 tools/ui_check.py 390` and `1280`: clicks through every screen with test data (local server on 8791), fails on any script error.
2. `python3 tools/smoke.py`: runs every read the app makes against the real database as a signed-in member (rolled back), and `--grants` lists anything the app saves that members aren't allowed to. Both must come back clean before a push.

## Pictures (Dec 2026)
- Storage bucket `media` (public read, random file names). Folders: u/<profile>, b/<business>, e/<event>, s/<series>. private.can_write_media decides who can upload where; admins can delete any.
- profiles.avatar_path + card_photo (show on the public card), businesses.logo_path, events/event_series cover_path, poster_path, partners (sponsors/collaborators jsonb). Series pictures and partners copy to every night.
- The app resizes on the phone (webp, falls back to jpeg/png), which strips location data. Croppers zoom out to fit any shape; logos and posters keep their shape.
- `python3 tools/media_check.py 390` tries the uploads with test pictures.
3. `python3 tools/stamp.py` before every commit, so browsers and the home-screen app load the new files instead of cached ones.

## Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026)
Migrations `20261205013528_roles_boards.sql` and `20261205020518_roles_boards_2.sql`. Members have no table grants on any of these; everything goes through the functions.
- `member_roles`, `member_roles_log`: internal roles Tim gives (collective_member, super_connector, trusted_source, moderator, taste_maker, staff). Only admins read them (`admin_member_roles`, `admin_set_role`). `moderator` can create boards; `staff` moderates every board.
- `boards` (public or private), `board_tags` and `board_tag_links` (subjects, reused by normalized name), `board_members` (role, how they joined, who brought them in, via which group, who made them moderator), `board_requests`, `board_invites`.
- `board_posts` (kind rights, brief, job or discussion; `fields`; answer; pin; hidden), `board_replies` (`parent_id`: one level of replies to replies), `board_useful`, `board_mentions` (who mentioned whom), `board_reports`.
- `board_bells`: a bell on a post (scope `top` or `all`), a reply, or a person in a thread. `board_favs`: saved posts and replies. Both feed `board_library()`.
- `notifications`: in-app notes. While a reply note in a thread is unseen, more replies fold into it (`count`, `others`).
- Screens: `docs/app/boards.js` (`#/boards`, `#/boards/<id>`, `#/post/<id>[/<reply>]`, `#/boards/library`, `#/notes`, `#/admin/roles`). Test: `tools/boards_check.py`.
- Contacts › People and Groups (9 Dec 2026, migration `people_filters_last_invited`, functions only). `my_contacts_table(kind, q, filters, sort, dir, limit, offset)` takes filters `city`, `group`, `event` (where you recorded meeting them), `role` and `attended`, all combined; its `facets` are `cities`, `groups`, `roles` and `attended`. Role matches whole roles, any case, from the profile's `roles`, each business link's `work_emails.title` and your own contacts' `roles`, split at `, ; | ·` (`private.role_terms`). Events attended counts only what you could already see: events that have started and weren't cancelled, where they RSVPed going or were checked in, and either you went too (going or checked in) and their RSVP is public, or you run the event (`private.can_manage_event`); plus your own `met_at` records. The Groups column, the group filter and the `groups` facet cover your own groups and the groups of businesses you're on the team of (`private.is_business_staff`); each group comes with its `business_id` (null for your own). Rows are still only your own contacts. `my_groups(business)` gives each group `last_invited`: the latest `event_invites`, `guest_invites` or `board_invites` row made with it, or null. Test: `tools/peoplefilters_check.py`; rolled-back test `tools/rollback_tests/people_filters_last_invited_checks.sql`.
- Business contacts and business notes (batch 2 of "Contacts, groups, businesses", migration `business_contacts_notes`). Two tables with no grants for members or strangers and RLS on with no policies; everything goes through functions (arguments and the exact JSON they return are in the comment at the top of the migration).
  - `business_contacts`: people a teammate added to a business: a member (`member_id`), or someone not on the app (a copy of `name` and `email` only, plus `offline_id`, the adder's own contact, set null if that's deleted). `how` ('group': put in a business group by a teammate; or 'guest': see below), `added_by`, `added_at`, `via_group`, `removed_at`, `removed_by`. At most one live row per business and person; removal is recorded, never erased. The person's account going deletes their rows; the adder's leaves them (`added_by` null).
  - `business_notes`: a business's dated notes (`noted_on`, `body` up to 2,000) on a member (`member_id`) or a `business_contacts` row (`contact_id`) only, never on someone's own contact not on the app directly, with `author` (null once their account is gone). Deleted when the person deletes their account or uses `leave_business_groups`.
  - `business_contacts_table(business, q, filters, sort, dir, limit, offset)`: admins and team only (anyone else gets SQLSTATE 42501). The caller is never in their own list (rows, counts, total or facets), even if they follow the business or came to its events. One row per person with `links`: `follower`, `guest` (RSVPed going or maybe, or checked in, at one of its events not cancelled; anonymous RSVPs and guest invites only where `private.can_manage_event` says the caller runs the event), `added` (who, when, which group) and `not_on_app`. Filters `link`, `city`, `role`, `group`; counts per link. A member's email only if their card shows it; people not on the app: name and stored email (a guest-invite guest: name only). Never phone or anyone's own notes. Each row has `notes` (a count).
  - Putting people in a business group (`group_add`, `group_add_filtered`) records each as a business contact unless they have a live row; your own contacts not on the app become business contacts but don't go in the group. The switch (`profile_private.business_groups`) and `group_optouts` still refuse people unless they follow. `group_pool` for a business also takes its live business contacts and guests who said maybe. Taking someone out of a group leaves them on the list. `business_contact_remove(business, person)` (admins) marks the row removed and takes them out of the business's groups; their notes stay.
  - A guest not on the app known only through a guest invite gets a `business_contacts` row with `how = 'guest'` (name only, never the email) when the first note is written about them, so notes never hang off the inviter's own contact. `group_pool` for a business reads RSVPs like the list: events not cancelled, anonymous RSVPs only for someone who can manage the event. Rows carry `left` and `can_add`. `private.business_contacts_backfill()` gave everyone already in a business group a row.
  - Before a few thousand contacts per business: `business_contacts_table` builds role terms and search text for every person before filtering; revisit when a business passes a few thousand contacts.
  - `business_notes_list(business, person)`, `business_note_add(business, person, body, noted_on)`, `business_note_delete(note)` (the author or an admin): staff of that business only. Notes about yourself are refused for reading, writing and deleting (42501), even on the team or as an admin. A note can't be dated after today (22023, 'note date'). Rolled-back test `tools/rollback_tests/business_contacts_notes_checks.sql`.
- The directory, no spam and import (batch 3 of "Contacts, groups, businesses", tickets 15-21, migration `directory_no_spam`). The contract for the screens (arguments, exact JSON, every error) is the comment at the top of the migration. New tables have RLS on, no policies and no grants; everything goes through functions.
  - `connection_requests`: one row per connection request a member makes (`requester`, `addressee`, `source`, optional `message` up to 200, `created_at`, `outcome` accepted / declined / withdrawn with `outcome_at`; none = waiting, "ignored" after 7 days). `connection_id` points at the `connections` row without a foreign key, because that row is deleted on withdraw or decline. Written by triggers on `connections` (`aa_connection_request_limit` before insert, `connection_requests_log` after) and `connect_request`. Card scans (source 'scan', connected at once) and rows written without a signed-in member are never requests; a waiting request's source 'scan' becomes 'app'. Either person's account going deletes the rows.
  - The daily limit: 20 requests in any 24 hours, through `connect_request` or a direct insert alike: SQLSTATE `FS429`, 'daily request limit', detail = when the next frees up. `private.request_quota(member)` gives `{limit, used, left, resets_at}`.
  - `connections.source` and `saved_contacts.source` gain 'directory'; accepting keeps the source.
  - Functions: `directory_table(q, filters, sort, dir, limit, offset)` (findable members only; the public card's details; `state` none / saved / request_sent / request_received / connected), `connect_request(member, message, source)`, `my_requests()`.
  - Invites need a real link: `private.invite_check(business, ids)` gives each person `ok`, `not_linked`, `stopped` or `unavailable`. A business's followers, guests and stored contacts count as links only when the inviter is its staff; anyone else (a host or board moderator who isn't staff) goes by personal links (connected, or a guest at their own personal events). The business's own team always counts as linked for its events and boards. `invite_people_to_event` and `board_invite_people` return the counts; `invite_to_event` and `board_invite` wrap them and still return a number. Someone only saved, or with a request waiting, is `not_linked`.
  - Stopped and holiday: `private.biz_stopped(member, business)` (hear_from muted for all or invites, or following with event invites off), `private.biz_holiday` (a snooze on all or invites not ended yet), `private.guest_stopped(email, business)` (that business's stop link, or every Familiar Strangers email). Invites and board invites skip both. Nothing pushes promos to anyone yet, and `private.wire_route` (who may open a promo) is unchanged, so someone who stopped a business can still open a promo sent to their group; a future push must skip `private.biz_quiet`. `business_group_reach(group)` counts who a promo would reach. A business sees "stopped" (row field, count, filter on `business_contacts_table`), never a holiday.
  - Holiday over: `hear_from.missed_note_for` remembers the holiday end already handled; `private.holiday_notes_due()` (pg_cron `holiday-notes`, hourly, SQL only) writes one `notifications` row of kind 'holiday_over' with `detail` `{events, promos, from, until}`, only if something happened; none for a holiday the member ended early. `my_notifications(lim, p_all)`, `my_notification_count(p_all)` and `notifications_seen(p_all)` list, count and mark those only with `p_all`; `notifications.detail` is new.
  - Import: `business_imports` (who, when, `source` one / file, `dry_run`, `file_name`, counts, with the skips split into blocked and stopped for the record only; dry runs recorded too, never an address) and `business_contacts.import_id` with `how = 'import'` (a member row may be 'group' or 'import'). `business_contacts_import(business, rows, file_name, dry_run)` (admins; up to 1,000 rows; dry run by default), `business_contact_add(business, name, email)`, `business_imports_list(business)`. An address that's a member's is added only if they're connected to the admin importing and haven't stopped, left or switched off; otherwise it reads "skipped". The business sees one "skipped" verdict and count for every refusal (bounced or stopped all email, stopped the business, or a member the rules refuse). At most 5,000 rows checked per business in 24 hours, dry runs included (SQLSTATE `FS430`). People imported who aren't on the app are a list only: nothing emails or invites them yet. `business_contacts_table` rows carry `invitable`.
  - Settings: `my_business_links()` lists each business that has you and how (follower, guest, added by whom and how), with `can_remove`, `left`, `stopped`, `holiday_until`; never a group. Remove me is `leave_business_groups`.
  - `my_boards()` gives each board `business_id` and `business`. `admin_request_flags()` (admin with the authenticator code, audited): members who hit the limit on 2 of the last 7 days, or whose last 20 settled requests were mostly ignored or declined (at least 6); counts only.
  - Rolled-back test `tools/rollback_tests/directory_no_spam_checks.sql`; the smoke test has a pass through the new functions.
- Invite emails (6 Dec 2026, migration `invite_emails`): pg_cron `invite-emails` calls edge function `emails` every minute. It sends what `invite_emails_due()` returns (claimed first; only invites from the last 2 days for events not started; `private.can_email` decides) and confirm emails from `confirm_emails_due()`. Words and layout in `supabase/functions/emails/template.ts` (tested by `tools/emails_check.mjs`, sends nothing). Footer links open `/app/email.html` (`?stop=`, `?t=`, `?confirm=`); the List-Unsubscribe header posts to edge function `email-stop`. Resend calls `resend-webhook` (Svix signature with `RESEND_WEBHOOK_SECRET`) → `record_email_event`. Turning anything back on from outside the app goes through `email_confirms` (a confirm email). Settings → Who you hear from uses `my_email_prefs`, `set_sender_email`, `set_hear_from`, `set_email_kind`, `set_email_snooze`; Admin → Blocked addresses uses `admin_email_blocks` / `admin_email_block_clear` (keys are md5 hashes; addresses come back partly hidden).
