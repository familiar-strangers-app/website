> A description of the tables, not the source of truth: the migration files build them (20261201000001_baseline.sql holds everything from before the files began, including what the app_phase1 migrations below made).

<!-- index: made by tools/app_md_index_check.py --write -->
## Index of tables
One line per table: the heading it is under, then the start of its entry, as the file has it. Find the entry with `grep -nF` on that start and read to the next line that starts `- ` or `## `; don't read the file whole. A table in the `private` schema is written `private.<name>`.
- `activity_monthly`: A count for each member, each day (new-look 128 part 1, Dec 2026) › - `public.activity_monthly`
- `board_bells`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_bells`: a bell on
- `board_favs`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_bells`: a bell on
- `board_invites`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `board_members`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `board_mentions`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_posts` (kind rights,
- `board_posts`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_posts` (kind rights,
- `board_replies`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_posts` (kind rights,
- `board_reports`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_posts` (kind rights,
- `board_requests`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `board_tag_links`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `board_tags`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `board_useful`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `board_posts` (kind rights,
- `boards`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `boards` (public or private),
- `business_contacts`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Business contacts and business
- `business_follows`: Businesses and event log (Dec 2026) › - businesses (one level of
- `business_imports`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - The directory, no spam
- `business_inbox`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `private.message_make(kind,
- `business_members`: Businesses and event log (Dec 2026) › - businesses (one level of
- `business_notes`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Business contacts and business
- `businesses`: Businesses and event log (Dec 2026) › - businesses (one level of
- `cities`: Tables › - cities: the one list of
- `connection_requests`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - The directory, no spam
- `connections`: Tables › - connections: who's connected
- `contact_notes`: Tables › - contact_notes: your own
- `conversation_links`: Follows, conversations, search, recurring events (Dec 2026) › - conversations + conversation_links:
- `conversations`: Follows, conversations, search, recurring events (Dec 2026) › - conversations + conversation_links:
- `email_confirms`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Invite emails (6 Dec 2026,
- `email_consents`: Tables › - signups: the join list.
- `event_handovers`: Deleting an account (ticket 28, Dec 2026) › - A business's events and
- `event_invites`: Tables › - events: posted by members.
- `event_organizers`: Businesses and event log (Dec 2026) › - Events belong to a business;
- `event_series`: Follows, conversations, search, recurring events (Dec 2026) › - event_series makes each
- `events`: Tables › - events: posted by members.
- `first_links`: Tables › - first_links: the first
- `guest_invites`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Contacts › People and Lists
- `hear_from`: Tables › - signups: the join list.
- `industry_roles`: Tables › - What people do (new-look
- `list_members`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Lists: a member's or a
- `list_optouts`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Lists: a member's or a
- `member_prefs`: Tables › - member_prefs: how a member
- `member_roles`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `member_roles`, `member_roles_log`:
- `member_roles_log`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `member_roles`, `member_roles_log`:
- `met_at`: Businesses and event log (Dec 2026) › - Personal, private: my_log_events,
- `my_log_events`: Businesses and event log (Dec 2026) › - Personal, private: my_log_events,
- `notifications`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `notifications`: a member's
- `offline_contacts`: Businesses and event log (Dec 2026) › - Personal, private: my_log_events,
- `person_follows`: Follows, conversations, search, recurring events (Dec 2026) › - person_follows: one-way
- `private.account_delete_failures`: Deleting an account (ticket 28, Dec 2026) › - Failures are kept in `private.account_delete_failures`
- `private.account_deletes_asked`: Tables › - **An account on hold**
- `private.account_emails`: Tables › - **The app owner's reply
- `private.account_holds`: Tables › - **An account on hold**
- `private.admin_audit`: The admin log (new-look 126 part 2, 30 Dec 2026)
- `private.admin_kind_can`: App admin: who may do what (new-look 126 part 1, 30 Dec 2026) › - An app admin is a row in
- `private.admin_kinds`: App admin: who may do what (new-look 126 part 1, 30 Dec 2026) › - An app admin is a row in
- `private.admins`: App admin: who may do what (new-look 126 part 1, 30 Dec 2026) › - An app admin is a row in
- `private.adoption_settings`: A count for each member, each day (new-look 128 part 1, Dec 2026) › - `private.daily_count_days`:
- `private.block_attempts`: Tables › - **A block between two members**
- `private.business_follow_endings`: Tables › - private.business_follow_endings:
- `private.business_handles`: Tables › - signup_doors: one row per
- `private.connection_endings`: Tables › - private.connection_endings:
- `private.connection_not_nows`: Tables › - connections: who's connected
- `private.daily_count_days`: A count for each member, each day (new-look 128 part 1, Dec 2026) › - `private.daily_count_days`:
- `private.daily_counts`: A count for each member, each day (new-look 128 part 1, Dec 2026) › - `private.daily_counts`:
- `private.email_lookups`: Follows, conversations, search, recurring events (Dec 2026) › - One whole email address
- `private.email_reporting`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - `email_reporting_on('emails'
- `private.email_tries`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - `private.email_tries`:
- `private.former_member_rules`: Tables › - profile_story (new-look
- `private.job_calls`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - `private.call_edge(fn,
- `private.job_latest`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - `private.call_edge(fn,
- `private.job_problems`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - `private.call_edge(fn,
- `private.join_form_settings`: Tables › - signups: the join list.
- `private.kept_hold_reports`: Tables › - **A hold kept after the
- `private.kept_hold_settings`: Tables › - **A hold kept after the
- `private.kept_holds`: Tables › - **A hold kept after the
- `private.member_city_adds`: Tables › - Other cities (new-look
- `private.member_other_cities`: Tables › - Other cities (new-look
- `private.member_other_roles`: Tables › - What people do (new-look
- `private.member_plans`: Plans, part 1 (new-look 81, Dec 2026) › - `private.member_plans`:
- `private.message_kinds`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - `notifications`: a member's
- `private.person_blocks`: Tables › - **A block between two members**
- `private.person_report_replies`: Tables › - **The app owner's reply
- `private.person_reports`: Tables › - **A report one member makes
- `private.plan_limits`: Plans, part 1 (new-look 81, Dec 2026) › - `private.plan_limits`:
- `private.plans`: Plans, part 1 (new-look 81, Dec 2026) › - `private.plans`: five keys,
- `private.real_start`: Sandbox members and businesses, part 1 (new-look 133, Dec 2026) › - `private.real_start`: the
- `private.role_offers_answered`: Tables › - What people do (new-look
- `private.sandbox_marks`: Sandbox members and businesses, part 1 (new-look 133, Dec 2026) › - `private.sandbox_marks`:
- `private.search_text`: Follows, conversations, search, recurring events (Dec 2026) › - `search_v2(q, p_kind, p_filters,
- `profile_private`: Tables › - profile_private: work email,
- `profile_story`: Tables › - profile_story (new-look
- `profiles`: Tables › - profiles: one per member.
- `reminders_sent`: Follows, conversations, search, recurring events (Dec 2026) › - event_series makes each
- `rsvps`: Tables › - rsvps: going / maybe /
- `saved_contacts`: Tables › - connections: who's connected
- `series_regulars`: Follows, conversations, search, recurring events (Dec 2026) › - series_regulars + edge
- `signup_doors`: Tables › - signup_doors: one row per
- `signups`: Tables › - signups: the join list.
- `wire_audit`: The admin log (new-look 126 part 2, 30 Dec 2026) › - `private.admin_audit_add(action,
- `wire_cover_reminders`: Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026) › - The News wire's cover reminder
- `wire_download_lists`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Lists: a member's or a
- `wire_promo_lists`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Lists: a member's or a
- `wire_promos`: Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026) › - Lists: a member's or a
- `work_email_links`: Tables › - work_email_links (new-look
- `work_email_requests`: Tables › - work_emails: a member's
- `work_emails`: Tables › - work_emails: a member's
- Made by a migration and not described below: `activity`, `business_inbox_notes`, `business_types`, `card_opens`, `card_shares`, `cards`, `contact_tags`, `email_blocks`, `email_links`, `feedback`, `feedback_tag_links`, `feedback_tags`, `former_contacts`, `guest_email_links`, `guest_email_stops`, `help_anon_reads`, `help_articles`, `help_missed_searches`, `introductions`, `lists`, `private.health_runs`, `private.retired_handles`, `team_invites`, `team_places_ended`, `visits`, `wire_audience_addresses`, `wire_business_settings`, `wire_claims`, `wire_covers`, `wire_disco_playlists`, `wire_events`, `wire_following_log`, `wire_images`, `wire_inbound`, `wire_issue_items`, `wire_notes`, `wire_prefs`, `wire_promo_tags`, `wire_reach`, `wire_reactions`, `wire_senders`, `wire_settings`, `wire_shares`, `wire_tag_values`, `work_email_messages`.
<!-- index ends -->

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
  `src_doors` is every door the visitor's browser saw before signing up (`docs/track.js`, localStorage `fs_doors`:
  card or share, event, guest invite, personal invite, News wire, business page (`b`, ticket 45), each with the browser's time; at most 20, the
  oldest dropped by the browser to make room, each kept 60 days). anon may send it; nobody reads it. The `src_*` columns still hold the latest door, and `came_via` /
  `brought_by` (what Join requests shows) still come from them alone.
- signup_doors: one row per door a sign-up came through, written by the database when the sign-up is inserted
  (ticket 44, `20261219015720_every_door_kept.sql`): from `src_doors`, or from the `src_*` columns when the form sent
  no list (older copies of the page). Each door is credited on its own, by the same rules as `came_via`/`brought_by`:
  the person (`credited_profile`), a business where the database knows one (`credited_business`: a business face's
  business, a business event, a guest invite's business), the ids it found, the raw values as sent, and `proof`:
  `proven` (the database found the card, share, event or guest invite named and took the credit from it; that proves
  the thing exists, not that this person opened it), `claimed` (a personal invite handle, credited to whoever holds it
  now, or a door whose card, event or invite wasn't found: kept with no credit), or `carried_over` (sign-ups from before
  19 Dec 2026, from their single credit). `member_id` is filled once, when the member's profile is made. Nobody reads
  or writes it but the database; a trigger refuses every change and delete except that one fill. It stays when a
  member leaves.
  Ticket 45 (`20261219225958_join_links_door.sql`): kind `business` (a business page; the handle as the link gave it in
  `src_business`, resolved through `private.business_handles`: found, `proven` and `credited_business`, no person;
  not found, `claimed`). `repeat_of` marks doors sent by a second sign-up from an email already on the list
  (`public.signup_repeat_doors(p_email, p_doors)`, anon only, called by the join form after its insert is refused;
  answers nothing whatever the email, at most 20 a call, 100 a sign-up, within the join form's brake): `repeat_of` is
  the first sign-up, `signup_id` that attempt's own id (no sign-up row has it), `member_id` set when a profile already
  exists. Repeats never change the sign-up's credit, `brought_in_by` or any first door, and connect nobody.
  When a profile is made (`private.signup_doors_connect`, after insert on profiles), each `proven` `card` or `share`
  door of its sign-up (not repeats), in order, connects the new member to the card's owner with the row an accepted
  scan leaves (source `scan`, `via_share`, the pass-on introduction). Skipped: an owner who is former, going or
  the office account, the member's own card, a pair already connected. Never stops the profile being made.
- profiles: one per member. Handle, name, city, what you do, where you work,
  language, auto-accept setting. The card token
  (what the QR code carries) can't be read directly, only through my_card_token().
  - Four old columns, `about`, `interests`, `host_interest` and `share_interest`, stay in the table but nobody reads or
    writes them through the API, the member included: `authenticated` and `anon` hold no grant on them (new-look 78b,
    migration `old_answers_closed`). Never grant them again; a later batch drops them. `profile_story` holds a member's
    answers now. `private.make_former_member` still empties the four. Rolled-back test
    `tools/rollback_tests/old_answers_closed_checks.sql`; the smoke test tries each one.
- profile_private: work email, ways to reach me (usernames only), what shows on
  your card, your birthday (day, month and, once saved, the year) and some switches. Only you can read or write your row; what other
  people see of it comes through functions: `contact_emails()` (the people you're connected to), `my_contacts_table()`,
  a business's contacts table, your card, and `my_contact_dates()`.
  - `birthday_shown` (new-look 104, migration `birthday_switch`) is the switch in Settings, "Show it to people I'm
    connected to". Empty or false is off. `my_contact_dates()`, the Birthdays view in Contacts, gives a connection's
    day and month only while that person's switch is on. The two people searches ask it too: a birthday they can see
    finds the person, and comes back as the words in `found_text` (new-look 111 part 1c).
  - `birth_year` (new-look 121 part 1a, migration `birth_year`) is empty until the member saves a full date of birth. Only
    the member reads it; nothing gives it to anyone else, `my_contact_dates()` and the card included. Members have no write
    grant on it. The one way in is `birthday_save(p_day, p_month, p_year)`, for the signed-in member's own row: it saves
    the three together, once, and answers `{state}`: `saved`, or why nothing was stored (`not_member`, `office`,
    `leaving`, `locked`, `missing`, `not_a_date`, `out_of_range`). It says nothing about age. No screen calls it yet.
  - The lock: while a year is stored, the trigger `birth_date_lock` keeps the stored day, month and year on any write a
    member makes to the row, without an error, so the profile form (which always sends day and month) still saves the
    rest. A function that runs as the table's owner can change a date; none does yet (new-look 126 part 9). The check
    `birth_date_real` refuses a date that can't be, whoever writes it.
  - `card_shows` (jsonb) is what your card link shows, read by `private.card_json`. Keys, each true or false: `email`,
    `work_email`, `channels`, and since new-look 91 (migration `card_way_switches`) one for each way, `instagram`,
    `signal`, `whatsapp`, `telegram` and `linkedin`, and `work_emails`, an object from a work email's id (lower-case
    text) to true or false.
    - A way's own key wins when it's there. Without it, the four channels follow `channels`, and show when that is
      missing too; LinkedIn shows. `email` is off when missing.
    - A work card shows its address when its own entry in `work_emails` is true. Once the row holds a `work_emails`
      object, a work email with no entry is off, whatever `work_email` says. Without the object the card follows
      `work_email`, off when missing. The personal card never carries a work email.
    - A value that isn't true or false counts as a missing key, and a `work_emails` that isn't an object as no object, so
      the card always opens.
    - **A member's update to this column merges:** keys the new value doesn't carry are kept from the old one (trigger
      `profile_private_card_shows_keep`), so a page that knows only some of the keys keeps the rest. One level deep:
      `work_emails` is replaced whole by the one sent. A write by the database's owner, or a function that runs as it,
      is stored as sent; so is one where the old or new value isn't an object.
    - It's only about who opens a card link. People you're connected to see every way to reach you and every email
      through `contact_emails()`, which doesn't read it; `my_contacts_table()` and a business's contacts table read
      `email` only. Rolled-back test `tools/rollback_tests/card_way_switches_checks.sql`.
- member_prefs: how a member likes the app, one row a member, no grants and no policies: functions only, each for the
  member signed in. `table_prefs` is their tables' columns (`my_table_prefs`, `set_table_prefs`). `sound_on` and
  `sound_kind` (new-look 104 part 3, migration `sounds`) are the speaker and "Play sounds", and which kind; empty reads
  as off and jazzy. Read by `my_sounds()`, saved by `my_sounds_save(p_on, p_kind)`, which leaves what it isn't given.
- work_emails: a member's confirmed work emails, each with its own card. `business_id` is its page, if any. Since new-look
  93 (migration `work_email_typed_name`):
  - `business_typed` is the business's name as typed, 1 to 120 characters with nothing blank at either end (what the
    browser's `trim()` takes off), or null. It is kept
    when a page is linked, and shows only while there is none: `private.card_json` sends it as `company` with `face` null,
    and `member_work()` as `name` with no page id, handle or logo. No page is made from it.
  - `said_no_to` is the ids of the pages the member said no to for this work email, 50 at most.
  - A new address waits in `work_email_requests`, which has its own `business_typed`. `work_email_name_set(p_request,
    p_name)` sets it (`{status: 'saved'}`, or `'gone'` once confirmed or withdrawn), and `work_email_confirm` copies it to
    the new row. A changed address (`replaces`) copies nothing. On a confirmed row both columns are the member's own update.
  - `private.make_former_member` empties both when the account is deleted.
- What people do (new-look 103 part 4a, migration `roles_store`). Not `member_roles`, which is what someone may do in the app.
  - `industry_roles`: the list members pick from: `id`, `name_en`, `name_ja`, `name_es`. Signed-in people read it; no API
    writes. A pick is kept by id, so a name can be corrected: the English name follows for whoever picked it, and no pick changes.
  - The main role is the words in `profiles.roles`, as before. `profiles.role_id` is the role on the list they are the
    English name of, or null for typed words. Saving other words straight on the column empties it (a trigger).
  - Other roles are in `private.member_other_roles`. One that becomes the main role is taken out of them.
  - The role at a business is one for each member and business page, kept in `work_emails.title` and
    `business_members.title`, each with a `role_id`. A save on one work email changes the rest and the team place (triggers).
    A work email that arrives at a business takes the role the member has set there. `business_members.title_own` is false
    for words that came with an invite, or from before; they count only until the member sets a role.
    `private.role_at(member, business)` reads it: work email first, then the team. A work email with no page keeps its own.
  - `private.role_offers_answered`: a member was asked whether typed words are a role on the list, once for each match.
    `private.role_listed(words)` is the match: the three names, any capitals and spaces.
  - Calls, each answering with `my_roles()`: `role_main_set`, `role_other_add`, `role_other_remove`, `role_other_to_main`,
    `role_business_set`, `role_offer_answer`. Rolled-back test `tools/rollback_tests/roles_store_checks.sql`.
- work_email_links (new-look 93): each time a work email and a page were linked or unlinked, written by a trigger on
  work_emails (`private.work_email_link_write`), never changed or deleted. `id` gives the order. `action` is `linked` or
  `unlinked`; `how` is `confirm` (picked while adding), `update` (the owner's change), `email_removed`, `page_removed` or
  `other` (by hand, outside the app). `typed_first` is true when a page was linked to a row that had a typed name and no
  page. It holds ids only, with no foreign key on the work email or the page, so it outlives both. Members read their own
  rows; nothing shows them yet. Rolled-back test `tools/rollback_tests/work_email_typed_name_checks.sql`.
- profile_story (new-look 82, migration `profile_story`): a member's two optional answers for introductions, at most one
  row each, keyed by their profile (`id`): `good_at` ("What are you really good at?") and `how_got_good` ("How did you get
  good at it?"), 1 to 300 characters or null. Only the member reads or writes the row: not their contacts, not a stranger,
  not an admin's screen. The app upserts `id` and the four columns it owns; nobody deletes a row (save an answer empty
  instead), and it goes when the account is deleted (`private.former_member_rules`).
  - `good_at_show` and `how_got_good_show` are the ticks "Show this on my profile later". They show nothing yet, and
    nothing reads them. `good_at_show_at` and `how_got_good_show_at` say when each was ticked; members can't read or
    write them.
  - The trigger `profile_story_set` trims both answers, stores an empty one as null, sets a tick's time from the
    database's clock when it goes on, keeps it while it stays on, clears it when it goes off, and sets `updated_at`.
  - `intro_stories(p_a, p_b)` is the only other way to read the answers: for a signed-in member connected (accepted) to
    both people. It returns `profile_id, good_at, how_got_good`, one row for each of the two in the order asked, nulls where
    nothing is written. It returns no rows, never an error, for anything else: the same person twice, the caller as one of
    them, a pending connection, a null, or anyone of the three whose account is being deleted or is gone. It never gives
    the ticks or their times. Nothing calls it yet (new-look 83 will).
  - Rolled-back test `tools/rollback_tests/profile_story_checks.sql`; the smoke test has a pass through both.
- connections: who's connected (`accepted`) and who has asked (`pending`: an ask, waiting for the other person). A scan
  asks through `ask_by_card` (`20261230023052_scan_asks.sql`, whose header has every answer; new-look 120), an in-app
  request through `connect_request`, which connects at once when the other person auto-accepts. `connect_by_card`,
  which only pages from before `ask_by_card` call, hands its arguments to it (`20261230034819_scan_old_call_asks.sql`): it
  answers the id of the pair's row, or null when the wait or the day's limit holds the ask. `not signed in`, `card not
  found` and `own card` are its own errors; any other fault goes up as it is. Joining through a card's link
  still connects both ways straight away.
  - **An ask** has source `scan` (its card, share and event on the row) or `app`, `directory`, `event_invite`. Its record is
    in `connection_requests`, with `in_person`: the link's tag is of a share made by showing that same card's
    code on its owner's own screen, since the card's latest new code (`private.shown_on_screen`). In person isn't counted in the 20 a day, isn't held by the wait, and on an ask
    already waiting makes it a fresh one. The row names the event only when both are down for it by name; the record has
    it either way, and the connection takes it from there. `auto_accept` never applies to an ask from a card.
  - **Answering.** `connection_accept(p_connection)` connects; gone or past six weeks is P0002, detail `gone`. **Not now**
    is `connection_decline(p_connection)`, or `connection_remove` from the person asked: a row in
    `private.connection_not_nows`, and the `connections` row isn't touched or locked. Only functions that answer the member
    who pressed it look there (and the admin's flags): a new read of a waiting ask leaves it out for them with
    `private.ask_put_off(connection)`, and never lets the one who asked tell. Asking them later connects the two.
  - **Taking back** is `connection_take_back(p_connection)` (or `connection_remove` from the one who asked, which also ends a
    connection). The next ordinary ask waits until six weeks after that ask was made (`private.ask_wait_until`).
  - **Six weeks** is `private.ask_wait()`. The nightly job `asks-run-out` (15:13 UTC, `private.asks_run_out`) ends older asks,
    outcome `ran_out`.
  - Every call takes `private.pair_lock(a, b)` first, then reads the row again, so whichever lands first counts.
  - On Accept, by whichever call, triggers write the first link, `met_at` for both when the ask had an event, and the
    introduction when a contact had passed the card on.
  - Reads: `asks_for_me(p_connection)` (asks waiting for you, or one of them), `card_state(...)` (where you stand with a
    card), `my_requests()`.
  Members and strangers hold no direct insert, update or delete on it, and it has no
  write rules (`20261214023337_connections_no_direct_writes.sql`); members read their own rows.
  Ending an accepted one leaves each in the other's `saved_contacts` (source `disconnected`, or put back with its first
  source if they had taken the person out); taking back a waiting request saves nobody.
- **A block between two members** (`20261230061209_person_blocks.sql`, whose header has every answer; new-look 58 part 2).
  It is member to member: a block never changes what a business does, its lists included.
  - private.person_blocks: a row for each block (`blocker`, `blocked`, `blocked_at`, `ended_at`), one open row at most per
    pair and direction. private.block_attempts: each time a blocked person asked to connect (`member`, `to_member`, `at`,
    `through`: `request` or `card`), once a minute at most. Neither is ever in `connection_requests` or the 20 a day, no
    member or business reads either, and nothing a member can read may say there is a block on them.
  - **`private.person_blocked(by, who)` is the one read** for two people. What lists many people reads the caller's blocks
    once a call, as a set (`private.blocks_of`, `private.blockers_of`), and never asks per row. Anything new that one member does to another as themselves asks it,
    and answers a state, never an error (an error would undo the attempt's record).
  - `member_block(p_member)` ends the connection through `connection_remove`, puts their waiting ask off (a row in
    `private.connection_not_nows`; they still see it as sent) and takes your own waiting ask back through
    `connection_take_back`, so after an unblock its ordinary six-week wait holds; it names the boards and teams you share
    (`private.shared_places`, which leaves out someone whose account is being deleted, as each one's own list does). `block_question(p_member)` gives the same for the question before it, and `businesses`:
    where they work or are on the team, when you see them in full.
    `member_unblock(p_member)` brings nothing back. `my_blocks()` is your own list.
  - Asked in `connect_request`, `ask_by_card` (`unavailable` to the one blocked, `blocked` to the one who blocked),
    `connect_by_card` (null), `connection_accept` (`gone`), `card_state` (`blocked`, with `member`, for the one who blocked only),
    `my_contacts_table` (leaves out whom you block, counts too), `directory_table`, `search_v2`, `search_all` and
    `find_member` (leave them out, counts and filters too, unless every word typed is in their name, their "also known
    as" or their handle: `private.named_by`; then `blocked` is true on the row, except in `find_member`),
    `contact_save` (false), `private.list_pool` (a member's own lists only). Who introduced whom is recorded and
    shown as ever, block or no block: a missing row would tell the one blocked.
  - `wait` has `because: 'block'` when your own block took your last ask back (`person_blocks.took_back`,
    `private.ask_wait_why`), in `connect_request`, `ask_by_card` and `card_state`.
  - The note on an event invite (`message`) is null for someone who blocks its sender: `my_invites`, `invite_emails_due`,
    `guest_invite_emails_due` and `guest_invite_view` ask `private.note_held_back` (by address: `note_held_back_at`). No member reads the column itself.
  - `private.send_verdict` answers `stopped` for a person as sender whom the receiver blocks, for every kind but
    `team_invite`, transactional ones included (`20261230061224_person_blocks_notices.sql`). A new caller that names a
    person as sender gets this; one acting for a business names the business.
  - Deleting an account: the blocker's blocks stay, pointing at the emptied profile; the blocked person's go, with their
    attempts (`private.former_member_rules`, the one place to change it). Before that, `private.block_before_account_goes`
    clears the notes a block held back, so they stay away. The blocker's saved contact of them, with what they wrote,
    is the blocker's own and stays, as anyone's does. Any other member's words a block hides are cleared there too.
- **A report one member makes about another** (`20261230112759_person_reports.sql`, whose header has every answer; new-look
  58 part 3). It goes to the app owner; the person reported isn't told and nothing changes for them.
  - private.person_reports: `reporter`, `about`, `reason` (`unwanted`, `unsafe`, `pretending`, `other`), `note` (null, or up
    to 2,000 characters), `sent_at`, `first_opened_at` (null: new), `done_at` (null: open), and `send_id`, the id the app
    made for that send: with `reporter` it is unique, so a send tried again is one report
    (the same id with other words is refused: `already used`). No grants: no member, business
    or staff admin reads any of it, a count included, and nothing a member can read may say there is one.
  - `member_report(p_id, p_member, p_reason, p_note)`: whom you can report is whom you can block.
  - In App admin, `admin_can('reports')`: `admin_reports_page` (rows, `total`, `counts`), `admin_report_open` (the note, and
    how many reports and how many different people's blocks there are on them, ended ones counted; the first open stamps
    it), `admin_report_done`, `admin_reports_open_count` (null for anyone else).
  - Deleting an account: the reports about them go; the ones they sent stay, pointing at the emptied profile
    (`private.former_member_rules`, the one place to change it).
  - Rolled-back test `tools/rollback_tests/person_reports_checks.sql`.
- **An account on hold** (`20261230225317_account_holds.sql`, whose header has every answer; new-look 58 part 4). The app owner
  puts it on and takes it off. The person can sign in and sees only that; everyone else sees their name. Nothing of theirs is
  ended or changed: connections, posts, RSVPs, events, businesses, and what others wrote about them.
  - private.account_holds: a row for each hold (`member`, the sign-in's id, since there may be no profile; `started_at`,
    `started_by`, `message`, `report`, `email`, `ended_at`, `ended_by`). One open row at most each. No grants. A row goes when
    the account is deleted.
  - private.account_deletes_asked: when someone with no profile, on hold now or before, asked for their account to be deleted
    (`member`, the sign-in's id, and `asked_at`). By person, not by hold, so a hold that ends or starts again never touches the
    date. Anyone with a profile has it in `profiles.deleting_at`, which no hold touches either; a profile made later takes the
    date with it (trigger `profile_takes_delete_date`). No grants. **Read either through `private.delete_asked_at(id)`.**
  - **`private.on_hold(id)` is the one question**, and `private.held_ids()` is the same as a set, for a list. A new function
    that shows a member's details gets this from `private.sees_in_full`; one that gives details to a connection without it
    (an email, a phone, a birthday, a card) asks `on_hold` itself.
  - `my_hold()`: `on_hold` and `deleting_at`. In App admin, `admin_can('reports')`: `admin_hold_put(member, report, message)` and
    `admin_hold_end(member)`, never on an app owner or the office account. Each queues its email in the same transaction, once
    for a press that changed something, none when a hold with no message starts, and none at
    all for a hold that ends before its first email was tried (`20261230225324_hold_tells.sql`). `admin_hold_put` adds
    `already: true` when they were on hold with another message: the new one is neither kept nor sent. `admin_reports_page` takes the
    status `hold` and gives `on_hold`, `hold_message` (what was written to them for the hold they're on) and `counts.hold`; `admin_report_open` gives `hold_since`, `hold_email` (what became of that hold's email:
    `waiting`, `sent`, `not_sent`, or null when it had none), and `deleting_at`, the day they asked for the account to be deleted, only while they're on hold.
  - `member_unavailable(member, handle)`, members only, one of the two: true only for someone on hold whom the caller isn't
    connected to, hasn't saved, and has no block with either way; false for everything else, with no reason. By handle, only
    one the caller would find were there no hold (`private.found_by_handle_off_hold`, the rule itself; `private.found_by_handle`
    is that and not on hold).
  - `member_away(member, handle)`, members only, one of the two (`20261230225344_hold_answers.sql`, whose header has every answer): what the
    app asks for the page of someone it can't read. null unless they're on hold; else `state`: `details` (connected or saved), `request`
    (they asked the caller), `asked` (the caller asked them), or `card`, never why. `member_unavailable` stays for an app opened before it.
  - **A function that gives other members a photo beside a name asks `private.photo_of(member, path)`**, null while they're on hold,
    or leaves out `private.held_ids()` for a long list. That takes in a business's own contacts and network. What only App admin reads shows it.
  - Meanwhile a request they sent is in nobody's list or count and `connection_accept` answers P0002 `away`; an introduction to them waits;
    `connect_request` answers `unavailable` and `contact_save` false, as for a block. No row changes, so all of it is there when the hold ends.
  - Signed in, they may look at a card, an event and a business's page: `open_card`, `public_event` and `public_business` add `on_hold`
    (and `my_rsvp`) for them alone, and `guest_rsvp` refuses them with `FS001`. An RSVP from before stays, and `check_in` takes it.
    A private event they're still going to answers with its title, day and place and `private_going`, no description and no guest
    (`20261231023504_hold_last_answers.sql`); any other private event stays `private`.
  - `my_hold` adds `email_failed`, and `admin_hold_put` `email: not_sent`, when the email couldn't be sent. `admin_report_open` has
    `reporters` (how many people) and `only_admin` (businesses with no other admin).
  - The gate, `api_request_gate`, asks `private.hold_lets_through(path)`. It refuses their calls with
    `FS001`, but for what a signed-out visitor may run and `my_hold`, `set_account_deleting`, `my_delete_check` and `am_i_approved`. **A function anyone signed out may run is open to someone on hold too.** Storage
    doesn't pass the gate: `private.can_write_media` and `private.is_admin` ask for themselves.
  - Their cards are shut (`private.resolve_card`); `open_card` raises `FS002`. `private.card_by_link` says whose card it is all the
    same. Someone who joins through one is connected to nobody, and who brought them in is recorded.
  - `private.profile_view` answers `name`. `business_contacts_table` alone asks `private.profile_view_off_hold`: a business's
    contacts show as they did, but for the photo (`hold_answers`).
  - `private.send_verdict` answers `on_hold` for every kind but sign-in and class `account`. A wire they email waits for a yes, always.
  - What lists people leaves them out, or gives the name only: the directory, `search_v2`, `find_member`, contacts, dates, emails,
    `member_work`, `pass_on_card`, `common_connections`, `intro_stories`, `board_mention_search` and `private.list_pool`. The live
    link check, `link_health`, doesn't count their cards as broken.
  - Deleting: the 30-day way only. `set_account_deleting` keeps the first date while they are on hold. A hold that ends leaves the
    date: the deletion carries on as an ordinary one, they can keep the account, and a new hold finds the same date.
    `accounts_due_for_delete` has those with no profile too. `private.delete_waits` stops anything sooner in the trigger on
    auth.users, and such a refusal isn't recorded as a failure.
  - Rolled-back tests `tools/rollback_tests/account_holds_checks.sql`, `hold_tells_checks.sql` and `hold_answers_checks.sql`.
- **Closing an account that is on hold, for good** (`20261230233501_account_closing.sql`, whose header has every answer; new-look 58
  part 4). `admin_account_close(member, name)`, `admin_can('reports')`: the name is checked here too, in any capitals. It queues the email, writes one
  line in the admin log and deletes the sign-in, in one transaction, with the hold still open.
  - Answers: `closed` (with `already` for one closed before, or `email: not_sent` when the address is known not to work:
    `20261231023504_hold_last_answers.sql`, which has the function as it is now) and `only_admin`, with `count` and `businesses`, by name, that have no
    other admin: nothing is changed then. `private.only_admin_names` says which, here and in `admin_report_open` (an admin who
    is on hold doesn't count). In Reports: `askClose` in `areports.js`.
  - `account_holds.closing` holds the transaction doing it, and `private.delete_waits` lets only that one past. Nothing else sets it.
  - It asks `account-delete` for its run, which takes the pictures, and any account already past its 30 days.
  - `private.account_was_closed(id)` reads the line in the admin log: nothing else says an account was closed. The gate adds the detail
    `closed` to `this account was deleted` for one, and the app shows its page (`closedView`) while that phone's sign-in lasts, an hour at most.
  - Rolled-back test `tools/rollback_tests/account_closing_checks.sql`.
- **The app owner's reply to a report, and the emails about a hold or a closed account** (`20261230213716_hold_emails.sql`, whose
  header has every answer; new-look 58 part 4). No grants on either table.
  - private.person_report_replies: `send_id` (made by the app, one for each send), `report`, `message` (1 to 2,000
    characters), `member` (who it was written to), `sent_by`, `sent_at`. It goes with the report, and with the account of
    whoever it was written to: their report stays without their name, and the reply may hold it (Tim, 31 Dec).
  - private.account_emails: the queue. `kind`, and what it's about: `member` (the sign-in) with `hold` or `reply`, or for a
    closed account an `address`, `first_name` and `locale`; the address and the name are cleared together, once it's sent or given up. What was typed is never in it. What became
    of it: `sent_at`, `resend_id`, `bounced_at`, `stopped`.
  - The five kinds are class `account` in private.message_kinds: `private.send_verdict` stops them only for an address that
    bounced, complained or isn't there, or a sign-in that has gone. Nothing the person turned off, a hold or a delete stops them.
  - `private.tell_on_hold(hold)`, `tell_off_hold(hold)`, `tell_hold_ended(hold)`, `tell_account_closed(member)` (before the
    account goes) and `tell_report_reply(reply)` queue one each, once. What became of it is kept with what it was about,
    written by the trigger `private.account_email_told` on every change to the queue: `waiting`, `sent` or `not_sent`, on
    `person_report_replies.email`, and on `account_holds.told_on` and `told_off` (null: none asked for).
  - Only the app owner may know there is one: `admin_jobs` leaves the kind out for other admins, `job_health` doesn't count
    it, and the `emails` function's answer says nothing about it.
  - `admin_report_reply(p_id, p_report, p_message)`, app owner only. `admin_report_open` gives `can_reply` and `replies`.
  - The `emails` function takes them from `account_emails_due` (ledger kind `account`, ref the row's id), replies to
    support@. Each row has `first_name`, who the email greets (`private.account_first_name`: the profile's, or the one they
    joined the list with; null greets nobody by name). The words are all in `supabase/functions/emails/account_template.ts`.
  - Rolled-back test `tools/rollback_tests/hold_emails_checks.sql`.
- **A hold kept after the account is deleted** (`20261231002643_kept_holds.sql`, whose header has every answer; new-look 58 part 4).
  **Switched off:** private.kept_hold_settings, one row, `is_on` (false) and `months` (12). Only Tim's own yes turns it on.
  - private.kept_holds (`email`, `started_at`, `why`, `deleted_at`, `ends_at`) and private.kept_hold_reports (`reporter` is an id).
    No grants. Written by `private.hold_keep` inside the deletion, only for someone on hold then; if it can't be, the deletion fails.
    `ends_at` is worked out that day, so new `months` move nobody's date. **Every deletion of a held account has to pass there with
    the hold still open**, as `admin_account_close` does: closing keeps the same.
  - Joining with that email: two triggers on auth.users, at the first confirmation only (`private.kept_hold_joins`; a fault never
    stops a sign-in). The new account's row in private.account_holds has `kept` and `until`; `private.on_hold` asks the time, so it
    ends at its date without the nightly job (`kept-holds-end`), which deletes what was kept. Switched off with nothing kept, the job does nothing and leaves no record. Deleting the new account keeps nothing new.
  - Emails: none when an account starts on hold this way. Taken off is `account_off_hold`; ended by the night's job is `account_hold_ended`.
  - `my_hold` gives `until` and `kept_months`, and `admin_report_open` has `kept_months` for an account on hold that's being deleted. Reports has rows of `kind` `kept` (by email) and `joined`; `admin_hold_end` on the new
    account, or `admin_kept_hold_end(id)`, deletes everything kept on that email, and takes off hold whoever joined with it (`joined`, their names, in a kept one's `admin_report_open`). The address is in those two reads only, never in the log.
  - Rolled-back test `tools/rollback_tests/kept_holds_checks.sql`.
- private.connection_endings: one row each time an accepted connection ends (`20261229204007_connection_endings.sql`), written
  by the trigger `private.connection_ended()` on the delete, whoever or whatever deletes it: the pair, `ended_by` (null
  when it wasn't one of the two), when, `how` (`removed`, `account_gone`, `other`) and how the connection had started.
- private.business_follow_endings: the same for a follow of a business (`how` is `removed` or `other`). The follows that go
  with a deleted account leave no row; one the member stopped earlier stays. **`private.business_follow_ended()` is the one place
  that acts when a follow ends:** anything else that has to happen then goes in that function, not in a second trigger.
  No member and no business reads either table, and rows are only added.
- first_links: the first time two members linked in the app, one row per pair
  (`member_a` < `member_b`): who asked, the source, the event, face or share it came
  through, and when (the database's clock). Written once by a trigger on connections
  when a pair first becomes connected; removing and reconnecting leave it as it was.
  Nobody changes or deletes a row. Rows carried over from connections that existed on
  14 Dec 2026 are marked `carried_over`. Members read their own pairs; nothing shows it yet.
- contact_notes: your own private notes and "how we met" for each contact.
  `ext_id` (new-look 105 part 2, migration `person_page`) is your own number or code for the person, from another system, 1 to 100
  characters or null; `offline_contacts.ext_id` is the same for someone not on the app. Only the owner reads or writes either.
  Your own search finds the person by it. Each goes where the row goes; when an account is deleted and one of its typed-in contacts is kept
  for someone else's record, its Ext ID is emptied.
- What a person's page reads (the same migration), signed-in members only: `boards_together(other)` (boards both are on: id, slug,
  name), `other_roles_of(other)` (their roles besides the main one, for whoever sees them in full), `common_connections(other, lim)`
  (people connected to both, for a non-connection too, without anyone on hold, leaving, or with a block between them and you),
  and `events_together(other)` (past events both were checked in at, connected people only, events you can see). Someone's
  hold, or a block of theirs on you, doesn't change the boards or the people both know.
- events: posted by members. "members" or "public" visibility. `translations`
  holds other-language titles and descriptions, e.g. {"ja": {"title": "..."}}.
  - On the public event page the translated descriptions go to whoever is given the description, and to nobody else
    (`private.event_page_json`, `20261231023500_event_translations_with_description.sql`).
  - Hidden events (21 Dec 2026, migration `hidden_events_helper`): a third visibility, `hidden`
    (only people invited), which needs a business (`events_hidden_has_business`). `email_guests` (nullable boolean):
    null or true, an email link is enough; false, in the app only. Members read it through their table-wide select;
    strangers don't. It means nothing on an event that isn't hidden.
  - Setting them (22 Dec 2026, migration `hidden_event_settings`, ticket 04, which took off the trigger that held
    `hidden` shut): insert, an admin of the business. Update, whoever `private.can_manage_event` passes, but since
    migration `hidden_admin_only` (ticket 09) only an admin of the business changes `visibility` or `email_guests` on an
    event that is hidden before the change or after it: the trigger `events_who_sees_admin_only` refuses anyone else
    (42501, "only an admin changes who sees a hidden event"). The same value sent again passes (null and true are the
    same `email_guests`), and so does a call with no member behind it. A series has the same two settings (below), and one
    night of a series that isn't hidden can be hidden on its own, if it is `detached`: the trigger `events_hidden_night_detached` refuses (P0001) a
    hidden night that isn't, while its series isn't hidden, since an edit of the series would open it again. `event_visibility_counts(event)`, for those who may manage it: `going_maybe`
    (members and email guests) and `email_guests` (all on the list, answered or not), for the form's warnings.
    `invite_people_to_event` on a hidden event with `email_guests` false puts nobody new on the guest list: its answer
    has `skipped.app_only` (how many of the caller's contacts were left out) and `left_out` (up to 50 names, or the
    email where there's no name); on any other event 0 and `[]`. A guest already on the list keeps their link and
    answer. Nothing is sent, and no answer changes, when a setting changes.
  - `private.can_see_event(e)`: the one "can the signed-in person see this event" check, for read rules and
    security-definer functions (no viewer argument: it answers for `(select auth.uid())`). Public: yes. Members: any
    member. Hidden: a member invited to it (`event_invites`); going or maybe; an organizer who holds their place
    (`private.event_organizer_holds`); an admin or team member of its own business (`is_business_admin`,
    `is_business_staff`; an office's event is its own team's, never the main business's); an email guest who joined
    through their invite link (the profile's `joined_signup` whose `signups.guest_invite_id` is the invite, or a
    `signup_doors` row with their `member_id` and that `guest_invite_id`), when the invite was sent to an address of theirs; and, on a
    night of a series that is itself hidden, anyone invited to any night of it (in the app or as a joined email guest)
    or a regular of it (`series_regulars`); a hidden night of an open series has only its own readers. App admins get nothing extra. Each reader is its own arm, so members an event is shared
    with later are one more arm, with no change to callers.
  - Members' read rule on events: everything not hidden, as before; a hidden event when `can_see_event` says yes, or
    to an admin of its business from the row itself (the same people; the app's `insert … returning id` needs it,
    since the helper can't find a row still being inserted).
    Strangers' rule unchanged (public only).
  - What else asks the helper (21 Dec 2026, migration `hidden_events_follow`): the read rules on `rsvps` ("see own
    and public rsvps": the helper first, then own, public or those who run it, as before) and `event_organizers`.
    `private.can_see_series(s)`, decided from the series' own `visibility` (22 Dec 2026, migration `hidden_series`,
    ticket 05), never from its nights: a series that isn't hidden, any member; a hidden one, an admin or team member of
    its business, a regular, or anyone invited to any night of it (in the app, or as an email guest who joined through
    their own invite). Going to one night, or organizing one, gives that night only. The series read rule (which also
    passes a business admin from the row itself, for `insert … returning id`), `series_regular_count` and "become a
    regular" ask it. Write rules ask the helper for the new row's event, so
    nobody holding an id makes themselves a reader or puts a hidden event on their own record: "rsvp yourself",
    "change own rsvp" (an uninvited "not going" can't become "going"), "become a regular". A member's own `met_at`
    (event_id), `conversations` (event_id) and `conversation_links` (an 'event' target) are checked by the trigger
    `private.own_record_event_check` instead of their rules, on direct member writes only: it asks only when a row is
    new or its event changes to another, so an unchanged event (or a link sent again) and taking the event off always
    pass, and a record already on an event that later became hidden stays editable and deletable. Rows already there
    are left alone. Search asks it in `find_events`, `private.sv_events`, `search_v2` (the events' cities and hosts it
    offers as filters) and `search_all` (its event hits, which also pull in notes and contacts met there).
    `business_network` asks it (a main business's admins don't get an office's hidden events or guests);
    `contact_save` keeps a hidden event the caller can't see as no event; `private.holiday_notes_due` (a job, nobody
    signed in) counts only events that aren't hidden. No change, since they name only events on the caller's own
    records once those writes are shut: the `*_hay` search texts, `my_contacts_table`, `my_contacts_page`,
    `my_contact_dates`, `events_together`, `my_network`, `my_following`, `private.sv_people`, `private.sv_notes`.
    No change either: `event_invites_read` and "see own regular status" (your own rows, or those who run it); the
    runners' and business team's reads (`event_insights`, `event_invite_people`, `event_invite_stats`,
    `business_contacts_table`, `private.business_contact_links`: a hidden event's guests count as guests); the
    service-role jobs (reminders go to going, maybe and a series' regulars through `private.may_send`; since
    `hidden_event_settings`, to the regulars for a hidden night only when the series itself is hidden).
    Admin screens (migration `hidden_admin_reads`, ticket 07): app admins get no special reading. `admin_stats` counts
    hidden events, their RSVPs and check-ins in its totals, and its list of events names one only when the helper says
    yes for the admin asking; `admin_signups_page` gives a join request's `event` as null in the same case (the stored
    row keeps its event). `link_health()` opens a hidden test event's link as a stranger: the private answer is healthy;
    no answer, the event itself, an error, or strangers not allowed to ask is a problem each.
    The Stats download (29 Dec 2026, migration `admin_stats_file`, new-look 126 part 20a): `admin_stats_file(from, to, city)`,
    for the super admin only (`admin_can('export_all')`), gives `admin_stats`' own answer less what the file doesn't have
    (`opens`, `feedback`, `cities`, the events' ids), and writes one row in `private.admin_audit` in the same call
    (`stats_download`, `{"from", "to", "city"}`, the city `true` when one was picked, null for all). Staff admins read the page, with no download.
    The office account's open step (24 Dec 2026, migration `admin_event_open`, ticket 12): two functions for the office
    account (`profiles.backoffice`) with admin unlocked, refused for every other admin, a super included. They don't ask
    the helper, which still says no for that account. `admin_hidden_events()`: every hidden event, past, coming and
    cancelled, newest date first, at most 200, as `id`, `starts_at`, `timezone`, `cancelled` and `business`; no title,
    not logged. `admin_event_open(event)`: `status` is `not_found`, `not_hidden`, or `ok` with the event, its organizers,
    `people` (members invited or who answered; `invited` when there's no answer; an anonymous answer has no name and
    `anonymous: true`) and `guests` (the name the host typed, and the answer). No email address, link token or handle.
    Each `ok` writes one row in the admin log before it returns (`event_open`, `{"event": id}`), and so does the list.
    `tools/event_reads_check.py` (in the quick check) fails when a function, view or policy names an events table
    without asking the helper, unless its list says in one line why it needn't; its header says what it can't check.
  - A hidden series (22 Dec 2026, migration `hidden_series`, ticket 05): `event_series.visibility` allows `hidden`, and
    `event_series.email_guests` means what it means on events. Every night the series makes takes both
    (`private.fill_series`), and so does every future night that isn't detached when the series is edited
    (`private.series_changed`). Past nights and detached nights keep what they have, both when a series is hidden and
    when it is opened up. No message goes out when a night is made. Only an admin of its business edits a series.
    Leaving or being taken off a team (`private.team_place_end`, migration `hidden_admin_only`, ticket 09) also deletes
    that person's `series_regulars` rows on the business's series that are hidden now, except a series they hold an
    invite to a night of (the invite tests of `can_see_series`). Open series are left alone, and nobody is told.
  - A form opened before someone else's change (23 Dec 2026, migration `stale_form_save`, hidden events 10): `events.rev`
    counts the row's changes, whoever or whatever makes them; empty until the first. The database keeps it (trigger
    `events_stale_save`, `private.refuse_stale_save`). An update that names a `rev` other than the row's is refused with
    `FS409` and writes nothing; one that doesn't name it always passes. A change of host alone isn't counted.
  - The link to a hidden event (21 Dec 2026, migration `hidden_private_page`, ticket 03): `public_event(id)` answers
    null for no such event, as before; for a hidden event `can_see_event` says no to (a stranger, someone signed in
    with no profile, a member who isn't a reader), only `{"private": true, "host": {name, handle, logo_path,
    business: true}, "signed_in"}`, the business that runs it, with no title, dates, place, description, pictures or
    look; for anything else (an event that isn't hidden, a hidden one for a reader) the event, key for key as before.
    The event's answer itself is `private.event_page_json(id)` (no grants), shared with `guest_invite_view(token)`,
    which for a hidden event only adds `event`: that answer with `address` null (the guest's own `address` stays at
    the top level, by their answer). The token alone lets a signed-out guest through, whatever `email_guests` says.
    `guest_rsvp` returns `guest_invite_view` and so carries `event` too. For an event that isn't hidden neither
    function's answer changed.
  - Whose invite a guest link is (hidden events 11, migration `guest_link_member`): a guest invite is a member's own when
    `private.address_member` finds that member by the address it was sent to (`private.guest_invite_own`). On a hidden
    event a signed-in member who isn't a reader and whose own it isn't gets `public_event`'s private answer plus
    `not_yours: true` from `guest_invite_view`, and `{ok: false, why: 'not_found'}` with nothing written from
    `guest_rsvp`. Signed out, signed in with no profile, a reader, the member it was sent to, and any event that isn't
    hidden: as before. On any event, a member whose own it is and who has no connection or request, either way, with the
    member who made it also gets `connect_to: {id, first_name}`; `connect_request` takes the source `event_invite`.
  - An invite to a member's address (same migration): `invite_people_to_event` invites a contact whose address
    `private.address_member` finds as that member, when that member can be found by email (`private.found_by_email`:
    the "Find me by email" switch on, and not on 'nobody'), also on an event in the app only. The address counts as being linked
    (`private.invite_check_known`), every other verdict stands, and `event_invites.offline_id` (no grant; set null if the
    contact goes) keeps the contact it came from. `event_invites.by_address` (no grant) is true when only the address let the invite
    through (the inviter wasn't linked to them); those and guest invites share 200 a day, counted on that mark because
    `offline_id` empties when the contact is deleted. What is over is left out and counted in `daily_limit`. Any other address, one waiting to be confirmed, or one already on the event's guest list,
    is a guest's.
- rsvps: going / maybe / not going, each public or anonymous. Anonymous RSVPs
  are seen only by the host. Only the host can check people in.

- cities: the one list of cities, each with its country (new look 33 and 65a, migrations `cities_store` and `cities_main`).
  `name` in English, `region` (state or region, empty where the map gives none), `country_code` (two capitals, ISO 3166-1),
  `osm_type` / `osm_id` (the map service's id, one row each) and `main` (true for a main city, empty for any other). The same
  name, region and country is one row, whatever the capitals. The join form's 125 cities are the main ones, all with a map id.
  Anyone signed in reads `id`, `name`, `region`, `country_code` and `main` of every row (migration `cities_read_columns`; a new
  column is granted by name); strangers read `id`, `name` and `country_code` of main cities only, never a city that isn't
  one (it can say where a member is or a private event is held). Nobody writes it straight through the API; it grows only
  through `other_city_add_searched` (next entry), never by a main city.
  - `city_id` (a link to the list; a city in use can't be deleted) and `country_code` are on profiles, businesses,
    event_series, events and signups, both nullable. `city` stays on all five and is what everything reads.
  - One trigger on each of the five (`private.city_link`) keeps the three in step. A link given sets `city` and
    `country_code` from the list (on a sign-up only a main city's; any other is emptied and the name decides). Otherwise,
    if the row has no link or its `city` changed, the link and country become those of the one main city of that name
    (trimmed, any capitals), or empty. So a row with no link gets one the next time it is saved with its city, and a link
    can't be emptied while the city is a main city's name. It refuses nothing, so an old page that sends `city` alone
    still saves. It runs only when one of the three columns is in the update: a change of a series' host alone must not
    set it off, or the series' future nights are remade. Save `city` beside `city_id`: the search text is only rebuilt when `city` is in the update.
  - Rows from before: the migrations matched typed cities the same way on profiles, businesses, signups and events.
    event_series was never filled, since an update of a series remakes its future nights under new ids. A series with no
    link gets one the next time its form is saved; its nights are linked by name until then.
    `private.fill_series` and `private.series_changed` give nights the series' link and country.
  - Members read both columns (not on signups) and may write `city_id` on their profile, events and series, not on
    businesses; strangers may send it on a sign-up. Nobody writes `country_code`. `my_signup()` returns `city_id`. The
    app uses them for a member's main city (`docs/app/cities.js`: the profile, `#/profile/cities`, the page for your name
    and the first-time form), not yet for events, series, search or filters. Deleting an account empties both with the city, on the profile
    (`private.make_former_member`) and the sign-up (`private.former_member_signup`).
- Other cities (new-look 104 part 4, migration `other_cities`): a member's cities besides the main one, links to `cities`.
  Tags on the profile and on `#/profile/cities` (new-look 103 part 1, `docs/app/cities.js`: `cityFinder`, `otherCities`). Only the member reads or changes them, through the calls; no business and no app owner does.
  - `private.member_other_cities`: `profile_id`, `city_id`, `place` (the order added). At most 200 each. A main city can be
    one, the member's own main city included.
  - `private.member_city_adds`: when a member put a new city on the shared list, for the day's limit only, not which city.
    Rows over a day old go when the member next adds one. Both tables are emptied for a deleted account.
  - Calls, each answering `{state, cities}` with the whole list (`id`, `name`, `region`, `country_code`, `main`), in the order
    added: `my_other_cities()`, `other_city_add(city)`, `other_city_remove(city)`, and `other_city_add_searched(name, region,
    country, osm_type, osm_id, kind)` for one the city search found. `state` is `ok`, `limit` (ten new to the shared list in
    the last 24 hours) or `full` (200); the last two add nothing.
  - A searched city is matched on its map id, then on name, region and country, so it is on the shared list once. A row that
    is there is never changed. Only `city` and `town` are taken. What the map service said comes through the browser, so the
    kind, name, region, country and map id are the browser's word, checked for shape only.
  - Rolled-back test `tools/rollback_tests/other_cities_checks.sql`.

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
- An accepted ask from a card, whichever call made it, records met_at automatically when both people RSVP'd to an event happening at the scan.

## Follows, conversations, search, recurring events (Dec 2026)
- person_follows: one-way follows; members can end one but no longer make one (`person_blocks` took the insert away). my_following() returns followed businesses (with opt-ins) and people, each with the latest engagement.
- conversations + conversation_links: private dated notes (one word for them in the app: "notes"). `conversation_links.pinned_at` marks the main note for that person, business or event; at most one per thing, set only through `note_pin(conversation, kind, target, on)` (batch B, 6 Dec 2026). The old single boxes (`contact_notes.note`, `offline_contacts.notes`) were folded into pinned notes and the app no longer writes them. Body is plain text with marks (**bold**, *italic*, - lists, [text](url), @[Name](m|o|b:id), #[Title](e|l:id)); never HTML. Links drive backlinks on each person/business/event page.
- search_all(q): every word must match (substring, so Japanese works). Searches people (incl. your notes, conversations, where you met, where they work), your non-members, your conversations, events, your log, businesses.
- `search_v2(q, p_kind, p_filters, p_sort, off, lim)` (new-look 111 part 1, `20261231210143_search_wires.sql`) is the search page's read: people, businesses, events, boards (posts), notes, wires and help, each from its own `private.sv_<kind>`.
  - `counts` is how many match the words, `found` how many match the words and the filters, each by kind; `total` is the picked kind's `found`; `cities` is the cities among what was found by the words, for the city filter; `facets` is the picked kind's other choices. With `p_kind` 'all' each kind gives three rows.
  - The sheet's filters work under 'all': `city` (people, businesses, events), `when` (`month`, `past`), `linked` (people: `contact`, `offline`), and the sort (`name`, `latest`). A kind a filter means nothing for is left as it is.
  - `near`: up to four single words to offer when the words found nothing of any kind (`private.search_near`), read off the rows the caller can find, so never a hint at anything else; no part of an email address.
  - A wire comes from `private.sv_wires`: open, with a way to the caller by `private.wire_route`, the sender not muted, copies once. Limited wires are never in search, not even for the people on their list.
  - `private.sv_people` is the one place a person is let into results. No email address or phone number is returned for a member, and one is matched only for the caller's own contacts (next line).
  - Your own contacts come up by anything on their card (new-look 111 part 1b, migration `own_contacts_search`), the same in `search_v2` and `my_contacts_table`. `private.contact_hay()` gives, for whoever is signed in, the text and the phone digits that find each person: what the caller wrote (how they met, notes, Ext ID, tags, events and lists by name) and, for a connection, what `contact_emails()` and `other_roles_of()` give their page, with LinkedIn, work by `member_work()`'s rule (a typed business name only while no page is linked: change the two together) and teams. Only WhatsApp and Signal are read as numbers, and only when what's there is one, not a username. It asks those two what may be seen, so a new thing on the page is added there and here, never decided here. `private.search_number` reads words as one phone number (three digits or more, leading zeros dropped) and `private.search_hit` is the match. `private.number_hit` also finds a number stored without its country's code by the number with it (the typed digits end with the stored ones, from seven digits up). `contact_emails()` starts from the caller's own connections, not from every profile. Each person's row in both has `found_by`, the name of the field the words were in (never what it holds), null when it was the name or nothing was typed: the names and their order are at the top of the migration. Nothing is stored in `private.search_text`, which everyone's search shares. Contacts also matches what its own row holds: so a business's list the caller can see, and an address a saved member's card shows. A word the app makes (a kind's label, a date) isn't matched. `find_member` and `search_all` are as they were.
- event_series makes each night as its own event 8 weeks ahead (cron fill-series, daily). Editing a series rebuilds future nights with no RSVP, no invite and no reminder sent (`reminders_sent`, ticket 59); the others are updated in place and keep their id; nights edited on their own are marked detached. Ending a series cancels later nights that have RSVPs.
- Ending a series (migration `series_end`, review-fixes 65): `series_end(p)`, for the business's admins, whether or not the first night has come. It sets `event_series.ended_at` and `ends_on` (today in the series' own time zone, or the first night's date if that is later, since `event_series_check` refuses an earlier one). No night is made or goes ahead after the day in `ended_at`: `private.fill_series` makes none and `private.series_changed` cancels the kept ones. Members read `ended_at` and can't write it. A save that changes `ends_on` empties it (trigger `series_end_undone`) and the series runs again; nights already cancelled stay cancelled.
- event_series.rev (migration `stale_form_save`) counts a series' changes as `events.rev` does (trigger `series_stale_save`), and an update from an older one is refused the same way, before any night is touched. A night rewritten by a series edit counts it as its own change. A change of host alone must never move it: `private.series_changed` would then remake the future nights under new ids.
- series_regulars + edge function `reminders` (cron hourly, guarded by vault secret cron_secret) emails going/maybe RSVPs and regulars the day before. Needs the RESEND_API_KEY edge function secret.
- Organizers can no longer change an event's host or business.
  - The words that say why someone came up (new-look 111 part 1c, migration `exact_email_search`): `found_text`, beside `found_by`, on a person's row in both reads: the one entry that matched, as their page shows it to the reader, in the reader's language where it has one (`profiles.locale`); for a note, how they met or an event, about 80 letters around the match (`private.search_piece`). It comes from `private.own_hay()` and from what the row is made of, never from another read. Null when `found_by` is, and for someone who isn't a connection found by a business their row doesn't show. `private.search_found` picks both; `private.search_field` is no longer called. A birthday is searched as the page writes it ("12 March", "3月12日", "12 de marzo"; `private.birthday_words` and the app's `birthWords`: change the two together), for whoever `my_contact_dates()` gives the reader. `private.own_hay(words)` adds them to `contact_hay()`'s text, and only for words with a digit or part of a month's name in the reader's language.
- One whole email address (new-look 111 part 1c): `member_by_email(p_email)` answers `{"state": "again"}`, `{"state": "found", "person": {id, handle, name, avatar_path}}`, `{"state": "nobody"}` or `{"state": "limit"}`.
  - **Two calls.** The first call for a new address only writes the try down and says `again`, the same for every address and without looking. The page calls once more at once with the same address, showing nothing in between, and gets the answer; that call counts nothing. If the second call fails, ask it again: it's free all day. An address already asked that day answers at once. `again` to both calls is no answer: the page says it couldn't look them up, with Try again. An answer never comes in the transaction that wrote a try (`private.email_lookups.added_in`), so a request undone after its answer undoes no try.
  - Found when the address is someone's sign-in email or a work email they proved (`work_emails.confirmed_how = 'link'`; `private.proved_address_member`, where `address_member` counts unproved ones too) and their switch lets it (`private.found_by_email`), unless they're under 18 (`private.is_under_18`, which knows only a full saved date of birth), on hold, leaving or gone, the office account, blocked either way, or the caller. Of two people with one address it's the one who signs in with it; a proved work email has one owner. Every other case is `nobody`, after the same questions. A connection is found by the same rule. Something that isn't one whole address is `nobody`, in one call, and no try.
  - 20 different addresses a day, Pacific/Auckland; one asked for already that day is free. `private.email_lookups` (a salted hash for each, a row per member and day, no member reads it) keeps the count and goes the next day with `private.email_tries_prune()`. The people looked up are never told. `find_member` is as it was.
- Who can find you (ticket 32): profiles.find_level is 'anyone' (directory and search), 'exact' (not listed; an exact @handle finds you) or 'nobody'. profiles.find_by_email is the switch "Find me by email" (new-look 104 part 2): on, an event invite to your address is yours, and find_member finds you by an exact email, but only for someone who sees you in full: to a stranger the answer is the one for an address nobody has. Off, or on 'nobody', no email finds you (private.found_by_email). profiles.find_by_handle is no longer read and stays true. New members start on 'exact' with the switch off. The first-time profile form sends the choice; after that it's changed in Settings. profiles.searchable is kept equal to find_level = 'anyone' by a trigger until the old app stops writing it; search still also shows people you're connected to, have met, or have notes on.
- Reading another member: `private.profile_view(viewer, target)` answers 'full' (your own row, anyone on 'anyone', or someone you're connected to), 'name' (any other living member) or nothing. The profiles read rule lets a row through only on 'full', and then only the columns members hold a grant on (never the four old answers, above). Elsewhere a name shows through `member_names(ids)` (members only, up to 200 ids: id, first and last name, picture). `find_member` keeps its exact matches to the levels.
- Details beyond the name (ticket 53, `20261213213819_details_with_connections.sql`): every function that returns other members asks `private.sees_in_full(viewer, target)` (profile_view = 'full'; not callable by members) per row. Someone you can't see in full comes back with id, name and picture only: no handle, role, company, city, aka, business or email, however you came by them (saved, followed, a request, a list, a board, a business's contacts or inbox, an introduction). Your own notes, how-you-met and tags on them stay. Search (`search_all`, `search_v2`) never returns them; filters, sorts and facets treat their details as empty. Notes are never found by such a person's company, and show their name without a handle; notes for you, invites and a business's lists likewise. Screens link to them by id (`#/m/<id>`). A new function that returns people must do the same.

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
2. `python3 tools/smoke.py`: runs every read the app makes against the real database as a signed-in member (rolled back), and `--grants` lists anything the app saves that members aren't allowed to. Both must come back clean before a push for which `CLAUDE.md`, rule 2, asks for the smoke test.

## Pictures (Dec 2026)
- Storage bucket `media` (public read, random file names). Folders: u/<profile>, b/<business>, e/<event>, s/<series>. private.can_write_media decides who can upload where; an app admin whose kind has `photos` can delete any profile picture (`private.may_remove_photos()`, which the storage rules ask). Storage removes only what the caller can also see, so "members see their own pictures" lets a member list their own `u/` folder, and an admin with `photos` (and the code) anyone's `u/` folder. Nobody can list, so nobody can delete, anything in `b/`, `e/` or `s/`: a file's name there gives away the event, private ones too.
- A replaced or removed profile picture's file goes once the profile row is saved (`removePictures` in `media.js`; `clearPictures` in `app.js` first reads the profile again and never removes the picture it names). `remove()` answers an empty list, with no error, when it took nothing, so the app then looks at the public address. What's left after three tries is said on the profile, or to the admin, with Try again; a save waits for it 2 seconds at most. Files left from before go when a member opens their own Edit profile (`tidyOldPhotos`): those in their own `u/` folder that the profile doesn't name and that are over an hour old by the server's time, in the background and without a word. When in doubt a file stays. `tools/oldphoto_check.py`; on staging, `tools/photo_probe.py`.
- profiles.avatar_path + card_photo (show on the public card), businesses.logo_path, events/event_series cover_path, poster_path, partners (sponsors/collaborators jsonb). Series pictures and partners copy to every night.
- The app resizes on the phone (webp, falls back to jpeg/png), which strips location data. Croppers zoom out to fit any shape; logos and posters keep their shape.
- `python3 tools/media_check.py 390` tries the uploads with test pictures.
3. `python3 tools/stamp.py` before a push that changes something under `docs/` (`CLAUDE.md`, rule 2), so browsers and the home-screen app load the new files instead of cached ones.

## App admin: who may do what (new-look 126 part 1, 30 Dec 2026)
Migration `admin_own_ability`; the kinds and the list come from `20261207023022_admin_lockdown_1.sql`.
- An app admin is a row in `private.admins` with a kind (`private.admin_kinds`: `super`, `staff`). What a kind may do is rows in `private.admin_kind_can`: one ability each, `*` for everything. `super` has `*`. `staff` has `signups`, `directory`, `block`, `jobs`, `roles`, `feedback`, `stats`, `photos`, `boards`, `plans`, `wire`, `claims`, `adoption`, `export_one` (nothing asks the last two yet). A new kind gets only what it has a row for.
- **Every App admin function asks for its own ability,** `private.admin_can('<ability>')`: on the list, the code entered in the last 12 hours, and the kind has it. `private.is_admin()` says only that the caller is some kind of admin with the code entered. `python3 tools/admin_ability_check.py` (in the quick check) stops a function, view, policy or other statement that asks `is_admin()`, `am_i_admin()` or `admin_status()`, or reads `private.admins` itself, and a patch or DO block naming one of them that it can't read; its short list says what may and why. It also stops a function that asks an ability and has no line in the rolled-back test (`zz126_case`).

| Ability | Who has it | Asked by |
|---|---|---|
| `signups` | staff, super | `admin_signups_page`, `admin_signup_decide`, `admin_set_approved`, `admin_signups_inner`; `may_answer_signups()` for the `welcome` edge function |
| `directory` | staff, super | `admin_request_flags` |
| `block` | staff, super | `admin_email_blocks_page`, `admin_email_blocks_inner` |
| `unblock` | super | `admin_email_block_clear` and its inner function |
| `jobs` | staff, super | `admin_jobs` |
| `roles` | staff, super | `admin_member_roles_inner`, `admin_set_role` and its inner function |
| `staff_level` | super | `admin_set_role`, for the `staff` role |
| `feedback` | staff, super | `admin_feedback_page`, `admin_feedback_set`, `admin_feedback_tag`, `admin_feedback_tag_edit`, `admin_feedback_inner` |
| `stats` | staff, super | `admin_stats` and its inner function |
| `export_all` | super | `admin_stats_file` |
| `photos` | staff, super | `admin_clear_photo`; `private.may_remove_photos()` for the storage rule on `media` |
| `boards` | staff, super | `private.is_staff()` (every board function goes through it; the member role `staff` counts too), `can_create_board` (or the member role `moderator` or `staff`) |
| `plans` | staff, super | `admin_plans`, `admin_plan_set`, `admin_plan_extra_set` |
| `wire` | staff, super | `admin_wire_counts`, `_decide`, `_publish`, `_take_down`, `_business_suggest`, `_cover`, `_cover_set`, `_covers_past`, `_settings`, `_pen_page`, `_pen_inner`, `_item_inner`, `_raw_path_inner`, `admin_taste_makers_inner`; for a business's wire pages, its team or `wire`: `wire_sender_stats`, `wire_promo_stats`, `wire_promo_people_inner`, `wire_stats_export_inner` |
| `claims` | staff, super | `admin_wire_claims_page`, `admin_wire_claims_inner`, `admin_wire_claim_decide` and its inner function |
| `claims_failed` | super | `admin_wire_claim_decide`, for a yes to a claim that failed its checks |
| `settings` | super | `admin_wire_set_auto_publish` and its inner function, `admin_wire_set_weekly` |
| `audit` | super | `admin_audit` |
| `reports` | super | `admin_reports_page`, `admin_report_open`, `admin_report_done`, `admin_reports_open_count`, `admin_hold_put`, `admin_hold_end`, `admin_kept_hold_end` |

- By the super kind, not an ability: `admin_plan_limit_set`, `admin_rename_business`. By the office account too: `admin_hidden_events`, `admin_event_open`.
- An `_inner` function is run by the public one of the same name without `_inner`; nobody else may run it.
- `private.admin_kind_has(person, ability)` asks whether the person's kind has the ability, and nobody may run it: `private.wire_downloads_ok` (an admin whose kind has `wire` gets a wire's download links) and `private.wire_cover_tick` (who is reminded to pick the cover).
- Members may not run `admin_can`. What a rule or an edge function asks as the caller is a small function about the caller only: `private.may_remove_photos()`, `public.may_answer_signups()`. `am_i_admin()` stays until the `welcome` that no longer asks it is live.
- Rolled-back test: `tools/rollback_tests/admin_own_ability_checks.sql`, run again when a kind is added.

## The admin log (new-look 126 part 2, 30 Dec 2026)
Migration `admin_log_store`. `private.admin_audit`: one row each time someone who runs the app opens, changes or downloads something in App admin. No link to the person's account, so a row outlives it. No grants: nobody reads or changes a row through the API.
- Columns: `actor`, `at`, `action` (the function's own name for it), `did` (`opened`, `changed`, `downloaded`), `page`, `thing` (the kind of thing), `thing_id`, and `args` (a few plain facts).
- **One writer: `private.admin_log(action, did, page, thing, id, facts)`.** The function that hands people or businesses over, or makes the change, calls it in the same call. It raises, and so stops its caller, when the caller isn't an admin with the code entered, when an id or a fact isn't plain (ids, numbers, dates, yes or no, single lower-case words), and when the row can't be written. Never a name, an address, a title or what somebody typed: a search is `"q": true`, the city Stats was read for is `"city": true`. A choice or a number the caller sent goes through `private.admin_log_one_of` or `private.admin_log_count`: one that isn't the function's own is stored as `other`, and the call answers as it would without the log. It gives back when the row was written. A function that calls it is `volatile`.
- `private.admin_audit_add(action, args)` is the writer's old name, a call to it. New functions use `admin_log`. `private.admin_log_names(action, args)` says what each action name from before 30 Dec has in `did`, `page`, `thing` and `thing_id`; an action it doesn't know keeps its row, with those empty.

| Page (`page`) | Opened, downloaded | Changed |
|---|---|---|
| `join_requests` | `admin_signups_page`, `admin_signups` | `admin_signup_decide` (one row; the ids in `args`), `admin_set_approved` |
| `directory_requests` | `admin_request_flags` | |
| `blocked_addresses` | `admin_email_blocks_page`, `admin_email_blocks` | `admin_email_block_clear` (the id is the row's key, as the page has it) |
| `private_events` | `admin_hidden_events`, `event_open` | |
| `member_roles` | `admin_member_roles`, `admin_plans` | `admin_set_role`, `admin_plan_set`, `admin_plan_extra_set` |
| `plan_limits` | | `admin_plan_limit_set` |
| `member`, `business` | | `admin_clear_photo`; `admin_rename_business` (without the handle) |
| `support` | `admin_feedback_page`, `admin_feedback` | `admin_feedback_set`, `admin_feedback_tag`, `admin_feedback_tag_edit` |
| `wires_in`, `claims`, `cover`, `taste_makers` | `admin_wire_pen_page`, `admin_wire_pen`, `admin_wire_item`, `admin_wire_raw_path`, `admin_wire_business_suggest`; `admin_wire_claims_page`, `admin_wire_claims`; `admin_wire_cover`, `admin_wire_covers_past`; `admin_taste_makers` | in `public.wire_audit`, not here |
| `business_wires` | `wire_sender_stats`, `wire_promo_stats`, `wire_promo_people`; downloaded: `wire_stats_export`. Only when the admin isn't on the business's team | |
| `stats` | `admin_stats`; downloaded: `stats_download` (`admin_stats_file`). Both read `private.admin_stats_inner`, so a file is one row | |
| `reports` | `admin_reports_page`, `admin_report_open` (the id is the report's, or the kept hold's) | `admin_report_done`, `admin_kept_hold_end`; `admin_hold_put` and `admin_hold_end` (the id is the member's) |
| `admin_log` | `admin_audit` | |

- A change that changed nothing writes no row in `admin_set_role`, `admin_email_block_clear` and `admin_feedback_tag` (a role they had already). It does write one in `admin_signup_decide`, `admin_set_approved`, `admin_clear_photo`, `admin_rename_business`, `admin_feedback_set` and `admin_feedback_tag_edit` (a photo that was gone already), and in the plan functions, where every save is a new row. `admin_report_done` writes one each time, with `already` true when it was done before. No row either: Jobs and emails, the count of open reports, the wire's counts and settings, opening or looking after a board.
- **Thirteen months.** `private.admin_log_prune()` deletes older rows here, and older lines of `public.wire_audit` that are an FS app owner's (`private.wire_line_by_owner`: by what was done; lines by the app, a claimant or a business's own team stay). Each run is on Jobs and emails as `admin-log-prune`. The migration doesn't schedule it: turning it on is Tim's own yes, by the line at the top of its file.
- `tools/admin_log_check.py` (in `check.sh`) stops a function that asks an admin question and writes no line. Rolled-back test: `tools/rollback_tests/admin_log_store_checks.sql`.

## Member roles and boards (roadmap steps 3 and 4, 5 Dec 2026)
Migrations `20261205013528_roles_boards.sql` and `20261205020518_roles_boards_2.sql`. Members have no table grants on any of these; everything goes through the functions.
- `member_roles`, `member_roles_log`: internal roles Tim gives (collective_member, super_connector, trusted_source, moderator, taste_maker, staff). Only admins read them (`admin_member_roles`, `admin_set_role`). `moderator` can create boards; `staff` moderates every board.
- `boards` (public or private), `board_tags` and `board_tag_links` (subjects, reused by normalized name), `board_members` (role, how they joined, who brought them in, via which list, who made them moderator), `board_requests`, `board_invites`.
- `board_posts` (kind rights, brief, job or discussion; `fields`; answer; pin; hidden), `board_replies` (`parent_id`: one level of replies to replies), `board_useful`, `board_mentions` (who mentioned whom), `board_reports`.
- `board_bells`: a bell on a post (scope `top` or `all`), a reply, or a person in a thread. `board_favs`: saved posts and replies. Both feed `board_library()`.
- `notifications`: a member's messages (migration `inbox_store`, new-look 106 part 1). `seen_at` is read; `done_at` is Done; `place` is `priority` or `everything` (empty on a message from before: it counts as everything); `event_id`; `points_kind` and `points_id`, the thing that waits for an answer (`team_invite`, `board_invite`, `board_request`, `board_report`, `wire_claim`); `gone_at`, when that thing stopped being available. `kind` points at `private.message_kinds`.
- `private.message_make(kind, p_to => member | p_to_business => business, ...)` is the only function that makes a row in `notifications` or `business_inbox`. It raises for a kind that isn't registered or has no place, asks the one check first, and answers true (made, or folded in) or false. What each argument is: the comment above it in `inbox_store`. `p_sender_kind` and `p_sender` are who the check is asked about; `p_actor` is who the row shows. With `p_fold`, more of the same kind about the same post, event, board and business go on one line (`count`, `others`), also after it was read or Done: it is unread again, out of Done, and counts from one.
  - A new kind: one row in `private.message_kinds` with its `place` and `filter_type` (`mentions`, `events`, `boards`, `connections`, `wires`, `other`; both, or neither for a kind that is email only), and one call. A new kind for a business's inbox also needs `business_inbox_kind_check` widened, until 106 part 4.
  - A business's inbox: the check is asked on the channel `business_inbox` with the business as its first argument, and answers `ok`, or `gone` for no such business. `business_inbox.kind` keeps its own names: `business_mention` is stored as `board_mention`, `business_claim` as `wire_claim`.
  - Who names whom as the sender: `private.notify` (all board messages) the person who acts, but nobody for `board_request`, `board_approved` and `board_report`, so someone the receiver blocks makes no other board message; `team_invite` the business (it also asks about the inviter itself first; a holiday lets a place on a team through); each admin's copy of `business_mention` and `business_claim`, `holiday_over` and `wire_cover_due` nobody. Mutes and holidays never apply to a transactional kind; `holiday_notes_due` still reads `private.biz_quiet` itself.
  - The app's calls, members only, each about the caller's own messages: `inbox_page(p_tab, p_types, p_for, p_before, p_before_id, p_limit)`, `inbox_count()`, `inbox_read(p_id)`, `inbox_done(p_id, p_on)`, `inbox_welcome()`. What each takes and answers: the comments above them in `inbox_store`.
  - A function that answers what a message points at calls `private.message_settled(points kind, id)`: every copy is Done. One that takes it back, or finds it ran out, calls `private.message_gone(points kind, id)`: the message stays, its action is off, and it never says why (nothing calls it yet).
  - The rolled-back test `in_app_notices_ask_check` reads `pg_proc` and fails on any other function that makes a row in either table, and on one that changes a row and isn't in its short list.
- Screens: `docs/app/boards.js` (`#/boards`, `#/boards/<id>`, `#/post/<id>[/<reply>]`, `#/boards/library`, `#/admin/roles`). Test: `tools/boards_check.py`. The inbox is `docs/app/inbox.js` (`#/notes`): a kind of message is one line in its `KINDS`, with its label (`inbox.k_<kind>`) and its line (`notes_page.<kind>`); it also counts the number in the menu. Test: `tools/inbox_check.py`.
- Lists: a member's or a business's private set of people, used to pick who gets an event invite, a board invite, a promo or a download link. Nobody on a list is told, and nobody on it sees who else is. The app calls `list_save`, `list_drop`, `list_add`, `list_remove`, `my_lists(business)`, `leave_business_lists`, `allow_business_lists`, `businesses_listing_me`, `business_list_reach(list)`, and for the settings switch `business_lists_setting()` and `business_lists_set(on)`; it reads the tables `lists`, `list_members` (`list_id`) and `list_optouts` directly (select only; members write to none of them). Every name in the database is a list name since the rename's last step (`20261218210000_lists_old_names_gone.sql`, ticket 04): the tables `lists`, `list_members`, `list_optouts`, `wire_promo_lists` and `wire_download_lists`; the columns `list_id`, `via_list` and `profile_private.business_lists`; the stored values `'list'` and `'list_invite'`; the JSON keys `lists`, `download_lists`, `via_list` and the filter key `list`; the arguments `p_list` and `p_lists`; the private helpers `can_edit_list`, `list_pool` and `list_members_offline_check`. The old names are gone (the two functions that picked candidates by filter went with no list twin). Not this feature, and kept: `wire_promos.dup_group_id` (duplicate promos).
- Contacts › People and Lists (9 Dec 2026, migration `people_filters_last_invited`, functions only). `my_contacts_table(kind, q, filters, sort, dir, limit, offset)` takes filters `city`, `list`, `event` (where you recorded meeting them), `role` and `attended`, all combined; its `facets` are `cities`, `lists`, `roles` and `attended`. Role matches whole roles, any case, from the profile's `roles`, each business link's `work_emails.title` and your own contacts' `roles`, split at `, ; | ·` (`private.role_terms`). Events attended counts only what you could already see: events that have started and weren't cancelled, where they RSVPed going or were checked in, and either you went too (going or checked in) and their RSVP is public, or you run the event (`private.can_manage_event`); plus your own `met_at` records. The Lists column, the list filter and the `lists` facet cover your own lists and the lists of businesses you're on the team of (`private.is_business_staff`); each list comes with its `business_id` (null for your own). Rows are still only your own contacts. `my_lists(business)` gives each list `last_invited`: the latest `event_invites`, `guest_invites` or `board_invites` row made with it, or null. Test: `tools/peoplefilters_check.py`; rolled-back test `tools/rollback_tests/people_filters_last_invited_checks.sql`.
  - Since 1 Jan 2027 (migration `contacts_filter`) `kind`, `city`, `role`, `list` and `attended` each take one value or an array: picks under one heading widen, headings narrow each other. With `choices: true` the answer also has `choices`: `all`, and under each of the five a list of `{ value, count, whole }`; `count` is who would show with only that choice under its heading, `whole` who has it whatever is picked. The top of the migration has the whole shape. Test: `tools/rollback_tests/contacts_filter_checks.sql`.
- Business contacts and business notes (batch 2 of "Contacts, lists, businesses", migration `business_contacts_notes`). Two tables with no grants for members or strangers and RLS on with no policies; everything goes through functions (arguments and the exact JSON they return are in the comment at the top of the migration).
  - `business_contacts`: people a teammate added to a business: a member (`member_id`), or someone not on the app (a copy of `name` and `email` only, plus `offline_id`, the adder's own contact, set null if that's deleted). `how` ('list': put in a business list by a teammate; or 'guest': see below), `added_by`, `added_at`, `via_list`, `removed_at`, `removed_by`. At most one live row per business and person; removal is recorded, never erased. The person's account going deletes their rows; the adder's leaves them (`added_by` null).
  - `business_notes`: a business's dated notes (`noted_on`, `body` up to 2,000) on a member (`member_id`) or a `business_contacts` row (`contact_id`) only, never on someone's own contact not on the app directly, with `author` (null once their account is gone). Deleted when the person deletes their account or uses `leave_business_lists`.
  - `business_contacts_table(business, q, filters, sort, dir, limit, offset)`: admins and team only (anyone else gets SQLSTATE 42501). The caller is never in their own list (rows, counts, total or facets), even if they follow the business or came to its events. One row per person with `links`: `follower`, `guest` (RSVPed going or maybe, or checked in, at one of its events not cancelled; anonymous RSVPs and guest invites only where `private.can_manage_event` says the caller runs the event), `added` (who, when, which list) and `not_on_app`. Filters `link`, `city`, `role`, `list`; counts per link. A member's email only if their card shows it; people not on the app: name and stored email (a guest-invite guest: name only). Never phone or anyone's own notes. Each row has `notes` (a count).
    - What an admin reads and the rest of the team doesn't (migration `team_reads`, new-look 114 part 1): for a caller who isn't an admin, `left` and `stopped` are null on every row, `can_add` and `invitable` are true for every member (`list_add` and the invites still leave out who they must, and say how many), the filter `stopped: true` finds nobody and `stopped: false` everyone, and `counts.stopped` counts the members who stopped, whatever is searched or filtered, less anyone whose only link is that the caller added them (a member who also follows, came to an event the caller can see them at, or was added by a teammate counts); someone not on the app is never in it. An admin's count has everyone, narrowed by a search or a filter as the other counts are. The email of someone not on the app comes back, and matches a search, only on a row the caller added; a name that is only that address comes back null. Rolled-back test `tools/rollback_tests/team_reads_checks.sql`.
  - Putting people in a business list (`list_add`) records each as a business contact unless they have a live row; your own contacts not on the app become business contacts but don't go in the list. The switch (`profile_private.business_lists`) and `list_optouts` still refuse people unless they follow. `list_pool` for a business also takes its live business contacts and guests who said maybe. Taking someone out of a list leaves them in the business contacts. `business_contact_remove(business, person)` (admins) marks the row removed and takes them out of the business's lists; their notes stay.
  - A guest not on the app known only through a guest invite gets a `business_contacts` row with `how = 'guest'` (name only, never the email) when the first note is written about them, so notes never hang off the inviter's own contact. The row keeps `guest_invite_id`, the invite it was made from (ticket 46), so it still finds the guest once the inviter deletes that contact: `private.business_contact_links` takes a guest as the inviter's contact while it's there, then as the stored row made from one of their invites (that invite, or the same address), else their earliest invite at that business. `business_contacts_table` names such a guest from the invite. `list_pool` for a business reads RSVPs like the list: events not cancelled, anonymous RSVPs only for someone who can manage the event. Rows carry `left` and `can_add`. `private.business_contacts_backfill()` gave everyone already in a business list a row.
  - Before a few thousand contacts per business: `business_contacts_table` builds role terms and search text for every person before filtering; revisit when a business passes a few thousand contacts.
  - `business_notes_list(business, person)`, `business_note_add(business, person, body, noted_on)`, `business_note_delete(note)` (the author or an admin): staff of that business only. Notes about yourself are refused for reading, writing and deleting (42501), even on the team or as an admin. A note can't be dated after today (22023, 'note date'). Rolled-back test `tools/rollback_tests/business_contacts_notes_checks.sql`.
- The directory, no spam and import (batch 3 of "Contacts, lists, businesses", tickets 15-21, migration `directory_no_spam`). The contract for the screens (arguments, exact JSON, every error) is the comment at the top of the migration. New tables have RLS on, no policies and no grants; everything goes through functions.
  - `connection_requests`: one row per connection request a member makes (`requester`, `addressee`, `source`, optional `message` up to 200, `created_at`, `outcome` accepted / declined / withdrawn / ran_out / asked_again with `outcome_at`; none = waiting, "ignored" after 7 days). `connection_id` points at the `connections` row without a foreign key, because that row is deleted when an ask is taken back or runs out. Written by triggers on `connections` (`aa_connection_request_limit` before insert, `connection_requests_log` after) and `connect_request`. Scans that connect at once and rows written without a signed-in member are never requests; a waiting scan is one, with `in_person`, `face_id`, `via_share` and `event_id` (new-look 120). Either person's account going deletes the rows.
  - The daily limit: 20 requests in any 24 hours, asks in person not counted: SQLSTATE `FS429`, 'daily request limit', detail = when the next frees up. `private.request_quota(member)` gives `{limit, used, left, resets_at}`.
  - `connections.source` and `saved_contacts.source` gain 'directory' (`saved_contacts.source` also takes 'disconnected', new-look 58); accepting keeps the source. `connections.source` also takes 'event_invite' (hidden events 11).
  - Functions: `directory_table(q, filters, sort, dir, limit, offset)` (findable members only; the public card's details; `state` none / saved / request_sent / request_received / connected), `connect_request(member, message, source)`, `my_requests()`.
  - Invites need a real link: `private.invite_check(business, ids)` gives each person `ok`, `not_linked`, `stopped` or `unavailable`. A business's followers, guests and stored contacts count as links only when the inviter is its staff; anyone else (a host or board moderator who isn't staff) goes by personal links (connected, or a guest at their own personal events). The business's own team always counts as linked for its events and boards. `invite_people_to_event` and `board_invite_people` return the counts; `invite_to_event` and `board_invite` wrap them and still return a number. Someone only saved, or with a request waiting, is `not_linked`. `skipped.stopped` is for an admin of the business the event or board belongs to; anyone else gets 0 there and those people in `skipped.unavailable` (migration `team_reads`). An event or board with no business has no `stopped`.
  - An emailed wire we can't place (its `send-it-to+<tag>` matches no list of the sender's business, or none of our addresses is in To) is held: `wire_promos.list_missing_at` is set when it's made and never cleared, and the wire is a draft, limited, with no list, until someone on the business's team picks who gets it (`private.wire_held`; which addresses are ours: `private.wire_our_address`; `held` in `wire_promo_edit` and `admin_wire_item` is 'list', 'address' or null; the approval email, `wire_approval_emails_due`, waits while all a sender's wires are held; migration `wire_list_not_found`).
  - Stopped and holiday: `private.biz_stopped(member, business)` (hear_from muted for all or invites, or following with event invites off), `private.biz_holiday` (a snooze on all or invites not ended yet), `private.guest_stopped(email, business)` (that business's stop link, or every Familiar Strangers email). Invites and board invites skip both. Nothing pushes promos to anyone yet, and `private.wire_route` (who may open a promo) is unchanged, so someone who stopped a business can still open a promo sent to their list; a future push must skip `private.biz_quiet`. `business_list_reach(list)` counts who a promo would reach, with `stopped` apart for the business's admins and inside `unavailable` for the rest of its team. A business's admins see "stopped" (row field, count, filter on `business_contacts_table`), its team the count only; nobody sees a holiday.
  - Holiday over: `hear_from.missed_note_for` remembers the holiday end already handled; `private.holiday_notes_due()` (pg_cron `holiday-notes`, hourly, SQL only) writes one `notifications` row of kind 'holiday_over' with `detail` `{events, promos, from, until}`, only if something happened; none for a holiday the member ended early. `my_notifications(lim, p_all)`, `my_notification_count(p_all)` and `notifications_seen(p_all)` list, count and mark those only with `p_all`; `notifications.detail` is new.
  - Import: `business_imports` (who, when, `source` one / file, `dry_run`, `file_name`, counts, with the skips split into blocked and stopped for the record only; dry runs recorded too, never an address) and `business_contacts.import_id` with `how = 'import'` (a member row may be 'list' or 'import'). `business_contacts_import(business, rows, file_name, dry_run)` (admins; up to 1,000 rows; dry run by default), `business_contact_add(business, name, email)`, `business_imports_list(business)`. An address that's a member's is added only if they're connected to the admin importing and haven't stopped, left or switched off; otherwise it reads "skipped". The business sees one "skipped" verdict and count for every refusal (bounced or stopped all email, stopped the business, or a member the rules refuse). At most 5,000 rows checked per business in 24 hours, dry runs included (SQLSTATE `FS430`). People imported who aren't on the app are a list only: nothing emails or invites them yet. `business_contacts_table` rows carry `invitable`.
  - Settings: `my_business_links()` lists each business that has you and how (follower, guest, added by whom and how), with `can_remove`, `left`, `stopped`, `holiday_until`; never a list. Remove me is `leave_business_lists`.
  - `my_boards()` gives each board `business_id` and `business`. `admin_request_flags()` (admin with the authenticator code, audited): members who hit the limit on 2 of the last 7 days, or whose last 20 settled requests were mostly ignored or declined (at least 6); counts only.
  - Rolled-back test `tools/rollback_tests/directory_no_spam_checks.sql`; the smoke test has a pass through the new functions.
- Guest invites (`guest_invites`, ticket 46, migration `guest_list_event_owned`): someone not on the app whom a host invited to an event by email. The row is the event's guest list entry and holds the guest's own `guest_name` and `guest_email` (copied from the inviter's contact when invited; later edits to the contact don't reach it). `offline_id` only records which contact it came from: nullable, set null when the contact is deleted, so the guest, their answer, their link and `signups.guest_invite_id` stay. One address is on an event's list once (unique on the event and the lower-cased address; a second invite is counted as `already`). A row inserted with only `offline_id` takes the name and address from that contact (trigger `guest_invites_fill`). The guest's page, their RSVP, the host's list, the counts and the email queue all read the row; the host's list and the business's contacts show a guest by name only. Deleting an account no longer keeps the member's contact for a guest list. No member or stranger reads or writes the table.
- Invite emails (6 Dec 2026, migration `invite_emails`): pg_cron `invite-emails` calls edge function `emails` every minute. It sends what `invite_emails_due()` returns (claimed first; only invites from the last 2 days for events not started; `private.can_email` decides) and confirm emails from `confirm_emails_due()`. Words and layout in `supabase/functions/emails/template.ts` (tested by `tools/emails_check.mjs`, sends nothing). Footer links open `/app/email.html` (`?stop=`, `?t=`, `?confirm=`); the List-Unsubscribe header posts to edge function `email-stop`. Resend calls `resend-webhook` (Svix signature with `RESEND_WEBHOOK_SECRET`) → `record_email_event`. Turning anything back on from outside the app goes through `email_confirms` (a confirm email). Settings → Who you hear from uses `my_email_prefs`, `set_sender_email`, `set_hear_from`, `set_email_kind`, `set_email_snooze`; Admin → Blocked addresses uses `admin_email_blocks` / `admin_email_block_clear` (keys are md5 hashes; addresses come back partly hidden).

## Plans, part 1 (new-look 81, Dec 2026)
Migration `plans_store`. Nothing is limited or charged, and there is no trial: the plans and their limits are kept, and an FS app owner can give someone a plan by hand. No member, stranger or edge function has any grant on the three tables (RLS on, no policies).
- `private.plans`: five keys, `free`, `tier1` (the default), `tier2`, `tier3`, `team`, with a `sort`. Keys are not names and there is no price; names are in the language files (`plan.name.*`).
- `private.plan_limits`: one row per plan and limit. A count is in `n` (null: no limit; 0: none), with `period` when it is so many a `month` or `week`. A yes or no is in `yes`. Counts: `businesses`, `team_places`, `groups`, `events` (running at once), `boards`, `wires`, `named_invites_out`. Yes or no: `contacts_off_app`, `lists`, `connect_any`, `read_all_wires`, `sell_tickets`. `series_repeat` is a yes or no with a period: no, a series can't repeat; yes with `month` or `week`, at most that often; yes with no period, no limit. Nothing reads them yet.
- `private.member_plans`: a person's plan as set by hand, one full snapshot per change (`plan_key`, `how`, `starts_at`, `until`, `extra_businesses`, `extra_team_places`, `set_by`, `set_at`). Rows are only added, never changed; the newest (`set_at`, then `id`) is how things stand. One exception: when a person deletes their account, `make_former_member` deletes their own rows (`private.former_member_rules`); rows they set for others stay, `set_by` unchanged. A null `plan_key` means no plan set by hand any more. `how` is `comp` (given at no cost); `trial` and `paid` are room for later.
- `private.plan_of(profile)`: the plan a person counts as on; no row, a cleared one or one that has ended is the default. Nothing calls it yet. `my_plan()`: the signed-in member's own `{plan, how, from, until}`, or null unless one was set by hand and hasn't ended; never who set it.
- `may_start(what, business)`: may the signed-in member start this? `{"ok": true}` for all twelve words (`business`, `office`, `event`, `series`, `board`, `group`, `team_invite`, `event_invite`, `list`, `contact`, `wire`, `organizer`), an error for any other. A no will be `{"ok": false, "reason": <a key the app translates>}`. The logic is in `private.may_start(profile, what, business)`, the one place 47 changes. Only `private.may_make_business` asks it. Never ask it on a card read, `connect_by_card`, an RSVP, `guest_rsvp`, an event link or following.
- Admin, with the authenticator code, each logged in the admin log: `admin_plans(profiles)` (`plans`, the keys in order; `people`, the newest row of each person asked for who has one; `none`, those asked for who can't have one: former members and the office account), `admin_plan_set(profile, plan, until)` and `admin_plan_extra_set(profile, businesses, team_places)` ask `admin_can('plans')` (staff and super); `admin_plan_limit_set(plan, limit, n, yes, period)` is super only and has no screen.
- Rolled-back test `tools/rollback_tests/plans_store_checks.sql`; screens `tools/plans_check.py`; the smoke test has a pass through the functions.

### What starts something, for plans (47 part 3)
Direct writes the app makes, with no function between, so 47 part 3 binds each by an insert policy, a trigger or a function (lines in `docs/app/app.js` as of 28 Dec 2026):
- a business: the business form (line 4510) and "new business" in the work-emails editor (1119), and an office (5136). All three go through the policy "members create businesses", which calls `private.may_make_business`, so they are bound already; an office is asked about as a `business`.
- an event (4656), a series (4646), an organizer (4307): not bound.

Functions later tickets bind, each in its own ticket: `team_invite`, `invite_people_to_event`, `invite_to_event`, `board_create`, `board_invite_people`, `list_save`, `list_add`, `business_contact_add`, `business_contacts_import`, `business_note_add`, `wire_promo_new` and its publish, `event_hand_on`.

RSVPs and following are not on the list, and never will be: they always work.

## Sandbox members and businesses, part 1 (new-look 133, Dec 2026)
Migration `sandbox_mark`. A sandbox is a member or business that is made up or for testing, so nothing of theirs counts as real use; everyone else is real. Someone's first moment is when they start to count. All of it is in `private`, with no grant to `anon` or `authenticated`. Nothing calls it yet and nothing in the app sets it; both stores are empty, so everyone is a sandbox. Nothing here runs when someone joins or is approved.
- `private.real_start`: the start, the one moment real people start (`starts_at`, `set_by`, `set_at`). Now or earlier, never ahead.
- `private.sandbox_marks`: a member (`profile_id`) or a business (`business_id`), never both, set by hand: `sandbox` true, or false with a `first_moment`, which is never ahead either; `set_by`, `set_at`.
- In both, rows are only added and the newest holds, by `id`, never by a time. A trigger (`private.sandbox_rows_stay`) stamps `set_at` and refuses updates and deletes, the owner's too; a business that is removed takes its own marks with it. When an account is deleted, its mark, the marks it set and the start it set all stay (`private.former_member_rules`, `keep`), so a test account doesn't turn real.
- `private.who_counts(members, businesses)`: one row for each that counts (`member_id` or `business_id`, and `first_moment`); a sandbox has no row. With no arguments, everyone: ask it once for a total and join to it, never once for each row. With ids, only those.
- `private.counts_from(p_member => …)` or `(p_business => …)`: one first moment, or null for never.
- A member: the newest row; with none, from joining, if that was at the start or after. The office account never counts.
- A business: whoever made it (`created_by`) must count, and a row that says real changes nothing for a sandbox's business. Then the latest of its making, its maker's first moment and its own row, if there is one; a row that says sandbox wins. With no maker, or the office account's: its own row, or its date against the start. It never counts from before it was made. An office needs its main page to count too; one with no maker (or the office account's) and no row needs only that, and counts from the later of its main page's moment and its own making. Who owns or runs it changes nothing. Main pages in a circle can't hang it: the walk up keeps each page once.
- **The null trap:** Postgres's `greatest()` skips nulls, so `greatest(sandbox's null, a real moment)` is the real moment. Leave out whoever has no row first (a plain join to `who_counts()`), then compare the date. A thing with nobody named goes by the start, so with no start set it has no moment: before an event's or a board's moment goes into `greatest()` for an RSVP or an invite to it, require it to be not null.
- **Things are the caller's to compare.** An event, series, board, list, wire, connection, introduction, invite or RSVP has no mark. It counts only when every person and business in it counts, whoever made it included, even for a real business, and its date is at or after the latest first moment. The query for each is in `tools/rollback_tests/sandbox_mark_checks.sql`, section 8, and its header lists who is in each kind: copy them. Who made it, where one column doesn't say:
  - An event: `host_id` is only who runs it now. For a night of a series, the first `from_host` of the series in `event_handovers` (`event_id` null, the same `series_id`), since `private.fill_series` makes later nights in the current host's name with no row of their own; then the first `from_host` of the event's own rows; then `host_id`. A series: its own first `from_host`, then `host_id`. The venue and partners named on an event are not compared.
  - A wire: `created_by` when built in the app; by email, `forwarded_by`, the sender row's `profile_id`, and any member whose sign-in or work address is the sender row's `address` or the email's `from_address` (the first two are filled only if the member was known when the email was read). All of them must count. Who published, edited, approved or claimed it isn't compared. With no person and no business it goes by its date against the start. One known only by its address loses its sandbox when that account is deleted (the address goes with it), and then goes by its business or its date.
  - A list of people: `created_by` and its `owner` or business. An invite: who sent it, who it is to, and the people and business of the event, board or team it is to.
  - Joining goes by the person who joined, never by who brought them; the same for a connection and the event, share or introduction it came through. Following a person and an event's organizers aren't in the pattern.
  - **The office account:** a thing it made, sent or forwarded has no maker, as a business it made hasn't. It goes by whatever else is named on it (its business, another person), or by its date against the start when nothing is. So a real member's RSVP to an event the office hosts counts, and a newsletter it forwards for a real business is that business's. The office itself is never counted as a person: a connection or an introduction with it doesn't count.
- Former members and accounts being deleted are still in the answers: a count leaves them out itself.

## A count for each member, each day (new-look 128 part 1, Dec 2026)
Migration `daily_counts`; its header has the whole contract, with where each number comes from and what each source can't say. All in `private`, no grant to anyone, and nothing in the app shows it yet.
- `private.app_day(moment)`, `private.app_day_start(day)`: the one day all counting uses, Pacific/Auckland. New-look 125's counts use the same.
- `private.daily_counts`: `member_id`, `day`, `activity`, `device` (phone, desktop, unknown), `times`, `counted`. Never which card, event, board, wire or person. The activities: `used_app` (visits, by when they began) and the nine in `private.counted_activities()`: `card_shared`, `connection`, `contact_added`, `event_made`, `rsvp`, `check_in`, `invite_sent`, `board_post`, `wire_reaction`. They come from the rows the doing made, not the log.
- `times` is everything. `counted` leaves out what was done with a person or business that didn't count as real when the day was counted (who made a thing: as in "Sandbox members and businesses" above). Neither says anything about the member: **for a total, join `private.who_counts()` once, take the days from `private.app_day(first_moment)` on, add up `counted`, and leave out accounts being deleted.** Office and former members have no rows.
- `private.daily_count_days`: the days that have been counted, quiet ones too. `private.adoption_settings.super_user_percent`: 10.
- `private.count_days()`, pg_cron `daily-counts`, 12:33 UTC daily: every day since the last counted, and yesterday again. A number is only raised, so an event, post or connection deleted later changes nothing. Rows and days go after 13 months. `private.daily_things(from, to)` is the one place that reads the sources (check-ins change there with 119 part 1).
- **`private.count_days_again(from, to)`: whatever sets a sandbox mark or the start calls it afterwards (new-look 133 part 2),** with the first day that changed, or nothing for every day held. It counts days already counted again and raises `counted` where more of it is real now, for everyone; it adds no row, lowers nothing, and leaves `times` and the monthly totals alone. What it can't put right: a thing whose row is gone, and what others did with someone who is now a sandbox.
- `public.activity_monthly` has the nine as `did:<name>`, for the whole app, from the rows of people who count and whose account isn't being deleted (`private.activity_rollup` does the same for the log's kinds); `members` is empty when fewer than five did it. A finished month isn't worked out again, so it stays when an account goes or a mark is set; the month still running is.
- `private.activity_rollup()` (16:23 UTC) leaves sandboxes out of the log's own kinds, visits and card opens too, for this month and last; a kind with nobody left is zero. It never deletes visits or activity from a day `count_days` hasn't counted, so if that job stops, nothing is lost and it catches up by itself.
- `private.member_counts(member)`: one person's last 30 days, first 90 as running totals, and the average of others with the same typed role (none under five others). For new-look 126 part 17's logged read only: it checks nobody itself. It doesn't say whether someone is a super user: whoever builds 126 part 17 adds that to it.
- When an account is deleted its rows go (`private.former_member_rules`). Rolled-back test `tools/rollback_tests/daily_counts_checks.sql`.

## Email tries and job answers (tickets 16 and 17, review fixes, Dec 2026)
Migration `emails_retried_jobs_kept`; the header of the migration file has the full contract. No member or stranger reads or writes any of it.
- `private.email_tries`: one row per email a queue handed out, keyed by `kind` (invite, guest_invite, confirm, work_confirm, thanks, cover_reminder, wire_approval, wire_claim, account, reminder) and `ref` (`private.email_ref`: ids, never a token or address; confirm tokens as md5). `tries`, `last_try_at`, `next_try_at`, `last_error` (at most 200 characters, no address, id or token: `private.email_error_clean`), `gave_up_at`, `sent_at`, `let_go_at` (the queue let it go after a try; never stuck).
- A try is counted when a `*_due` function hands a row out. A failure waits 1 minute, 10 minutes, 1 hour, then 6 hours; the 5th failure gives up. Nothing sent, given up or waiting is handed out again. The old `*_sent` and `*_retry` keep their arguments and go through `private.email_mark`; the new edge functions call `email_sent(kind, key, resend_id)` and `email_failed(kind, key, error)` (service role only; `key` holds the old functions' argument names; a second `email_sent` and an `email_failed` after a send change nothing).
- `email_reporting_on('emails' | 'reminders')` (service role) records once when a deployed function first reports every result (`private.email_reporting`). Only after that does a handed-out row with no answer come back 10 minutes on, and do failed reminders come back until the event starts. Before it, queues behave as they did.
- Stuck: not sent, not let go, and given up or last tried over 12 hours ago (`private.emails_stuck(within)`; the live check counts one for 2 hours after it became stuck, `private.email_alarm_window()`).
- Forgetting and pruning (tickets 55 and 56, migration `tries_forget_cover_in_app`): deleting an account (`private.make_former_member`, same transaction) removes every invite, reminder and cover_reminder row whose ref ends `:<their id>` (`private.email_tries_forget`; matched on the end of the ref, never by joining on the queues' tables, since a series edit can delete the night a reminder was for). pg_cron `email-tries-prune` (daily, SQL only) runs `private.email_tries_prune()`: rows sent or let go more than 30 days ago go, and earlier days' `private.email_lookups` with them (not in the number it returns). Stuck rows stay (pruning one would hand a stuck wire approval or claim out again), and a row inside its retry window has neither date, so it can't be pruned. No alarm watches the job.
- The News wire's cover reminder is in the app only (Tim, 15 Dec). `private.wire_cover_tick` asks `private.may_send(admin, null, null, null, 'wire_cover_due', 'app')` before it writes the `wire_cover_reminders` row and the `wire_cover_due` notice, which `private.message_make` makes (kind `wire_cover_due` in `private.message_kinds`, transactional: only an account being deleted is refused in the app), and the row is never due for email. The email queue's three functions (`wire_cover_reminders_due`, `wire_cover_reminder_sent`, `wire_cover_reminder_retry`) were dropped by `20261216103318_cover_queue_functions_dropped.sql` (ticket 60 step 2), a batch after the `emails` function stopped calling them. `wire_cover_reminders` keeps its email columns and `cover_reminder` stays a kind in `private.email_ref`, for ledger rows from before (pruned after 30 days).
- `private.call_edge(fn, timeout_ms)` keeps each request id in `private.job_calls` and, on each call, collects the answers of earlier calls from `net._http_response` into `private.job_latest` (one row per job) and `private.job_problems` (one row per run of the same problem, kept 30 days; calls kept 2 days). `private.job_problem_of` turns an answer into a problem or none (an error status, a timeout, `skipped`, an error field, a `wire` message saying something isn't set); no answer after 2 minutes, or after its own timeout, is "no answer". The account-delete job calls with a 60-second timeout.
- `job_health()` (owner and service role only): `{ok, problems, jobs, stuck_emails}`, counts and job names only. The alarm: a job counts when its problem answers in the last 10 minutes add up to 3 or more (any text, even if its latest answer is fine), or when its latest answer is a problem first seen between 10 minutes and 2 hours ago. So a single timeout is a blip, and a steady failure with one text goes quiet after 2 hours. Known and accepted: a job that flaps or keeps changing its error text for hours keeps raising the alarm, since each new run counts as new; the rule errs toward telling the owner. A stuck email counts for 2 hours after it became stuck. "job answers could not be read" counts at once. `admin_jobs()` shows everything, blips and old trouble included. `link_health()` adds job problems and stuck emails on production only (`private.is_production()`); staging has no sending key.
- `admin_jobs()`: admins with the authenticator code only (42501 otherwise, like `admin_request_flags`): each job's latest answer, problems and stuck emails of the last 30 days, open failed deletions. Nothing about any member.
- Rolled-back tests `tools/rollback_tests/emails_retried_jobs_kept_checks.sql` and `tries_forget_cover_in_app_checks.sql` (which also checks that every queue for a kind `private.email_ref` knows asks the one check); the smoke test tries `admin_jobs` as an admin and a member, and checks members and strangers can't call `email_sent`, `email_failed`, `email_reporting_on` or `job_health`.
