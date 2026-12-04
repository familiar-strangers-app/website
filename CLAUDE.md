# Familiar Strangers: working notes for Claude

Read this first in any new chat. Tim runs Familiar Strangers. This repo is the website (familiarstrangers.org, served by GitHub Pages from `docs/`) and the invite-only members app at `/app/`. The database is the Supabase project `wbxeqxogzdcguwahoqnp`.

## Rules that never bend
1. **Links never fail unless that's intended.** Card links (`/app/card.html?h=&k=&f=`), scan-to-connect, event links (`/app/#/event/<id>`) and RSVPs must always work.
   - A card link is found by its code (`k`) alone. The handle in the link is only for show, so changing your @handle can't break a link.
   - Only "Make a new code" is meant to kill an old link.
   - A link to a removed business face falls back to the personal card.
   - Every load or save on those paths retries before it gives up. A connection failure must never look like a dead link.
2. **Test before every push, and again after:**
   - `python3 tools/stamp.py` (version tags, so phones fetch the new files)
   - `sh tools/check.sh` (screen tests at phone and desktop sizes, against a stub, plus `critical_check.py`)
   - The real-database smoke test: `python3 tools/smoke.py`, then run the printed SQL with execute_sql (`python3 tools/smoke.py | python3 tools/smoke_compact.py` gives the same checks in a shorter query). It acts as Tim, rolls everything back, and must end `SMOKE ok=… problems=none`. It also calls `link_health()`.
   - After the push, GitHub's "Live link check" workflow (`.github/workflows/live-check.yml`) checks the live site and database. It also runs every 30 minutes, and Tim gets an email if it fails.
   - GitHub's own schedules don't fire for this repo, so Supabase starts both workflows: pg_cron jobs `live-link-check` (:07 and :37) and `weekly-usage-check` call `private.dispatch_workflow()`, using a fine-grained GitHub token in Supabase Vault (`github_dispatch_token`, Actions read and write on this repo only). The weekly usage check fails if the link check hasn't run on its timer for 2 hours, which is how an expired token shows up.
3. **Database changes:**
   - There are no automatic grants. Every new column needs its GRANT, including SELECT. A missing SELECT grant once broke sign-in.
   - Members can't update `id`. Strip it from update payloads.
   - Write policies with `(select auth.uid())`, not a bare `auth.uid()`.
   - Index every foreign key.
   - Security-definer functions live in `public`, helpers in `private`.
4. **Privacy:**
   - Never show members' emails publicly.
   - Search is opt-in (`profiles.searchable`).
   - Network views show only your own relationships, or a business's to its admins.
   - Maps are city level only.
   - Never put the Supabase secret key or the Resend key in the repo or in chat.
5. **Words:**
   - Every new string goes into `docs/app/i18n/en.json`, `ja.json` and `es-419.json`.
   - Tone is plain, relaxed and direct, not salesy. Use sentence case for headings.
6. **Pushing:** push to `main` when Tim asks to build or publish. He wants every change tested first.

## Docs and changelog
The background doc, changelog, wireframes and public support center live in Tim's Obsidian vault on his Mac: `~/HD docs/Obsidian Vault/Familiar Strangers` (`Changelog.md`, `Background.md`, `App/`, `Website/`, `Support center/`). They're kept out of this repo because the repo is public.
- After any meaningful change, add an entry to the top of `Changelog.md` with three headings: built, decided, bugs (with the cause).
- If a change affects how members use the app, update the matching support center page.
- If the folder isn't connected to the chat, ask Tim to connect it.

## Where things are
- `docs/app/`: the app, as plain ES modules.
  - `app.js` is the main file.
  - `lib.js` holds `h()`, `fullName` and `cardUrl`.
  - `card.js` is the public card page.
  - The others: `media.js` (pictures), `places.js` (venue finder), `notes.js` (rich text), `network.js` (web, maps, RSVP chart).
- `supabase/app.md` describes the tables. `supabase/email-invite.html` is the sign-in email that Tim pastes into Supabase.
- `tools/` holds the tests. `stub-supabase.js` fakes the database for the screen tests.

## Roadmap
What to build next, in order, is in the vault at `App/Roadmap.md` (a copy for chats without the vault is the Claude project doc `claude/roadmap.md`). That list wins if it disagrees with the notes below, which keep the technical detail of what's built. Pull before starting and before pushing, since more than one chat works on these files.

## Known next steps (as of Dec 2026)
- **Done:**
  - Sign-in emails go through Resend (custom SMTP in Supabase Auth, limit 100 an hour). The link and the code in one email share a single use.
  - Supabase Pro plan, with daily backups.
  - Search: `private.search_text` holds a normalized copy of everything searchable, kept current by triggers (`private.search_text_sync`), with a trigram index. Any new searchable column must be added to that trigger and its backfill. See `supabase/migrations/fulltext_search.sql`.
  - Weekly usage check (`.github/workflows/usage-check.yml`, `usage_report()`): fails once anything passes half the Pro plan.
  - Lists in pages: Contacts (`my_contacts_page`, 50, A–Z keyset), Following (`my_following_page`), Events (30 via `.range`, search via `find_events`), `intros_for_me`. See `supabase/migrations/paged_lists.sql`. The old `my_following()` stays because `my_following_page` reads from it.
- **Before a few hundred members:**
  - Cap or group the network web.
  - Send reminder emails in batches.
- **Round 2, in this order** (design canvas "Profile and card redesign"; rules in the vault at `App/Usage tracking and in-app support plan.md`):
  1. Per-card codes, the Settings page (including delete account) and share tags. The database side is live (`card_codes_and_shares.sql`, `account_settings.sql`, edge function `account-delete`, pg_cron `account-delete-due`). Pushed as `7c96e11`.
  2. Show a contact's card (pass-on), connections in common, and the public business page `/app/business.html?h=` (`business.js`). Database side live (`pass_on_common_business.sql`, `link_health_hidden.sql`); pushed as `7c96e11`.
  3. The activity log (`activity.js`, `track()`; migration `activity_log.sql`: `visits`, `activity`, `activity_monthly`, `log_activity`, pg_cron `activity-rollup`). Pushed as `7c96e11`. Never log which member a page is about, or search text.
  4. Feedback inbox done (`feedback_inbox.sql`; Settings → Feedback about the app, Admin → Feedback). Help center done (`help_center.sql`, `help.js`):
     - Articles live in `help_articles`, one row per article per language, synced from the vault's `Support center/` (English), `ja/` and `es-419/` by `python3 tools/help_sync.py "<folder>"`. Section, order, Try it link and public/members-only are set in that script.
     - Tim's Mac can't reach the database from Claude's shell, so the sync makes SQL files that Tim runs in the Supabase SQL editor (or Claude pastes them for small changes).
     - Getting started and Privacy are public (`#/help/<slug>` works signed out). Reads by strangers go to `help_anon_reads`; help searches with no results go to `help_missed_searches` (words only, no name).
     - Admin stats done (`admin_stats.sql`, Admin → Stats): one call, `admin_stats(from, to, city)`, admins only, totals only.
     Notes for step 4 (canvas row "Next: admin stats and help in the app"; plan sections "Feedback inbox" and "In-app support center"):
     - Feedback is linked to the member who sent it.
     - Tags rank the most-requested features by number of members.
     - Replies go by email, never as a chat in the app.
     - A member sees "Tim read your feedback" only after Tim marks it read.
  5. Event cards, part two (canvas rows "Public event card and tall posters" and "Poster template"; Changelog, 4 Dec). The show-and-share view and Save image are live (`848ef70`).
     - A public event page anyone can open without signing in. It shows the area only; the exact address appears after RSVP. Buttons: Sign in to RSVP, Add to my calendar, Join Familiar Strangers. The event QR and links point at it.
     - Per-event Look settings stored with the event: poster layout (beside, black band, or full poster underneath; the default comes from the poster's shape). With no poster, our template: pink with our logo for Familiar Strangers events; other hosts pick a background (black, white or their colour as hex), a highlight (black, white or their colour), and logo shown or hidden.
     - The event page, event card, saved image and printed poster all follow the same Look.
  6. support@familiarstrangers.org: the Google Workspace alias exists (Dec 2026). Connect it to the feedback inbox once that is built.
- **Decided but not built:** the enterprise team book plus owner and coordinator roles, and Stripe plans (Free, Connector $15, Business $50, Enterprise).
