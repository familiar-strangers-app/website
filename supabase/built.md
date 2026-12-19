# What is built

The technical detail of what's built, moved out of `CLAUDE.md`. What to build next is the roadmap's (`CLAUDE.md`, "Roadmap").

## Known next steps (as of Dec 2026)
- **Done:**
  - Sign-in emails go through Resend (custom SMTP in Supabase Auth, limit 100 an hour). The link and the code in one email share a single use.
  - Supabase Pro plan, with daily backups.
  - Search: `private.search_text` holds a normalized copy of everything searchable, kept current by triggers (`private.search_text_sync`), with a trigram index. Any new searchable column must be added to that trigger and its backfill. See `supabase/migrations/20261203232637_fulltext_search.sql`.
  - Weekly usage check (`.github/workflows/usage-check.yml`, `usage_report()`): fails once anything passes half the Pro plan.
  - Lists in pages: Contacts (`my_contacts_page`, 50, A–Z keyset), Following (`my_following_page`), Events (30 via `.range`, search via `find_events`), `intros_for_me`. See `supabase/migrations/20261204000935_paged_lists.sql`. The old `my_following()` stays because `my_following_page` reads from it.
- **Before a few hundred members:**
  - Cap or group the network web.
  - Send reminder emails in batches.
- **Round 2, in this order** (design canvas "Profile and card redesign"; rules in the vault at `App/Usage tracking and in-app support plan.md`):
  1. Per-card codes, the Settings page (including delete account) and share tags. The database side is live (`20261204010653_card_codes_and_shares.sql`, `20261204011453_account_settings.sql`, edge function `account-delete`, pg_cron `account-delete-due`). Pushed as `7c96e11`.
  2. Show a contact's card (pass-on), connections in common, and the public business page `/app/business.html?h=` (`business.js`). Database side live (`20261204014614_pass_on_common_business.sql`, `20261204014547_link_health_hidden.sql`); pushed as `7c96e11`.
  3. The activity log (`activity.js`, `track()`; migration `20261204020039_activity_log.sql`: `visits`, `activity`, `activity_monthly`, `log_activity`, pg_cron `activity-rollup`). Pushed as `7c96e11`. Never log which member a page is about, or search text.
  4. Feedback inbox done (`20261204024738_feedback_inbox.sql`; Settings → Feedback about the app, Admin → Feedback). Help center done (`20261204030151_help_center.sql`, `help.js`):
     - Articles live in `help_articles`, one row per article per language, synced from the vault's `Support center/` (English), `ja/` and `es-419/` by `python3 tools/help_sync.py "<folder>"`. Section, order, Try it link and public/members-only are set in that script.
     - Tim's Mac can't reach production's database from Claude's shell (staging it can, through `tools/staging_send.py`), so the sync makes SQL files that Tim runs in the Supabase SQL editor (or Claude pastes them for small changes).
     - Getting started and Privacy are public (`#/help/<slug>` works signed out). Reads by strangers go to `help_anon_reads`; help searches with no results go to `help_missed_searches` (words only, no name).
     - Admin stats done (`20261204063945_admin_stats.sql`, Admin → Stats): one call, `admin_stats(from, to, city)`, admins only, totals only.
     Notes for step 4 (canvas row "Next: admin stats and help in the app"; plan sections "Feedback inbox" and "In-app support center"):
     - Feedback is linked to the member who sent it.
     - Tags rank the most-requested features by number of members.
     - Replies go by email, never as a chat in the app.
     - A member sees "Tim read your feedback" only after Tim marks it read.
  5. Event cards, part two (canvas rows "Public event card and tall posters" and "Poster template"; Changelog, 4 Dec). The show-and-share view and Save image are live (`848ef70`).
     - A public event page anyone can open without signing in. It shows the area only; the exact address appears after RSVP. Buttons: Sign in to RSVP, Add to my calendar, Join Familiar Strangers. The event QR and links point at it.
     - Per-event Look settings stored with the event: poster layout (beside, black band, or full poster underneath; the default comes from the poster's shape). With no poster, our template: pink with our logo for Familiar Strangers events; other hosts pick a background (black, white or their colour as hex), a highlight (black, white or their colour), and logo shown or hidden.
     - The event page, event card, saved image and printed poster all follow the same Look.
     - **Database side live** (`20261204070529_event_look_public_page.sql`): `events.look` and `poster_line` (also on `event_series`, copied to every night), `businesses.is_house` (our own businesses, set by Tim only), and `public_event(p_id)` (anyone can call it). The street address comes back only to someone who RSVPed going or maybe, or who manages the event. Strangers can no longer read `address`, `lat` or `lng` straight from `events`.
     - Tim's decisions (4 Dec): members-only events show strangers a short page (title, date, host, area, poster, Sign in and Join; no description, no one who's going). The pink template is for events hosted by a business with `is_house` (Familiar Strangers and its city pages); our events can also pick black. The short line on the template comes from a new optional "Poster line" field (up to 120 characters, left out if empty).
     - **Front end built** (changelog 4 Dec, "Event cards part two"):
       - `event.html` + `event.js`: the public page, from `public_event()`. Retries three times; a dead connection never says "removed". Signed-in members are sent straight to `./#/event/<id>`. Sign in to RSVP sets `fs_return`. Add to my calendar builds an .ics in the browser (address only if `public_event` returned it).
       - `poster.js`: the one renderer. `lookOf(ev, house)` reads `events.look`; `layoutFor(w, h)` is the shape rule (≥1.2 full, ≥0.7 beside, else band); `drawEvent()` / `eventImageBlob()` make the 600px picture (template when there's no poster); `posterBlock()` is the on-screen version. The QR library loads lazily so the page shows even if esm.sh is slow.
       - `lookEditor()` in `app.js`: the Look section of the event and series forms. `layout` is saved only once the host changes it. `imageField` now fires `imgchange` and has `has()` / `currentUrl()`.
       - `eventUrl(id)` in `app.js` makes the public link; the show card, QR, Save image and Print poster use it. Signed out, `#/event/<uuid>` redirects to `event.html?id=`.
       - Members also had a table-wide INSERT on `businesses` (so they could set `is_house`); swapped for a column list (`businesses_insert_columns`, noted at the end of `20261204070529_event_look_public_page.sql`).
       - Tests: `tools/eventpage_check.py`; `critical_check.py`, `live_check.mjs` and `live_browser.mjs` cover the public page.
     - Members still see the street address in the app without RSVPing. Tim decided (4 Dec) that's fine; don't build the members-RSVP-first version unless he asks.
  6. support@familiarstrangers.org is an alias of Tim's own address for now (Dec 2026). Tim will add a separate inbox on GoDaddy once things are up and running; connect that to the feedback inbox then, not before.
- **Decided but not built:** the enterprise team book plus owner and coordinator roles, and Stripe plans (Free, Connector $15, Business $50, Enterprise).

## Decided earlier
- **Member roles and boards v1 ship as one batch (decided 5 Dec):** build roles first inside it, since boards depends on them.

## The app's modules (`docs/app/`)
- `lib.js` holds `h()`, `fullName` and `cardUrl`.
- `card.js` is the public card page.
- `db.js` is the one way to read (ticket 09): `read(signal => sb.rpc(…).abortSignal(signal))` tries three times, gives each try 8 seconds (aborting it), pauses 700 ms then 1.4 s between, and answers `{ state }`: `answered` (`data`, maybe null: no such row), `refused` (the database said no, e.g. not allowed or PGRST202; at once, no retry) or `failed` (no answer). Never show `failed` as "not found". Reads only, never writes. The card page, the event page and the member page use it; a screen test shortens the numbers with `window.__dbTiming` (`tools/reads_check.py`), and the stub's `window.__rpcHang` / `window.__tableHang` hold a call open until it is aborted.
- Kept shares (review-fixes 21): `recordShare` in `app.js` puts every share on a list in the browser (`localStorage` `fs_unsaved_shares`: card, method, tag, `who` the sharer's id, `at` when made; the newest 200) before its first try, and takes it off once saved. The two tries 1.5 s apart are as before. `flushShares()`, beside `startTracking()` at boot and after a sign-in, sends the signed-in member's kept shares in the background through `read()` (a write, allowed there because `card_shares.tag` is unique: a repeat is refused with 23505, which counts as saved). Off the list: saved, 23505, or a refusal for good (not your card, not allowed, card not found); kept: no answer, a 5xx/408/429, or a run-out sign-in (401, JWT). Another member's entries stay; sign-out doesn't clear the list. A late save gets the time it was saved as `created_at`. `db.js` exports `temporary` for this. Test: `tools/sharekept_check.py` (the stub's `record_share` keeps rows in `card_shares`).
- First reads (ticket 38): the app's `loadMe()` (your profile and `profile_private`) and the language file (`loadLocale` in `i18n.js`, used by the app, `card.js` and `event.js`) read through `db.js`. If one still fails, "Couldn't connect" with Try again (`loadFailedCard` / `untilLoaded` in `lib.js`), never "…" or the first-profile form; only an answered "no row" for `profiles` means no profile yet. The screen's two words are built into `i18n.js` (`BUILT_IN`, checked against the files by `words_check.py`), so it shows in the chosen language with no file. Private details are written only once read (`privLoaded`, `privReady()` in `app.js`): a failed re-read keeps the last good copy, and the profile save, the card switches and the edit form read them again first or refuse. The other pages (`business.js`, `claim.js`, `email.js`) keep `setLocale`: English if their language can't be loaded. Test: `tools/firstreads_check.py`.
- Navigations (review-fixes 39): each `render()` starts one (`startNav` in `app.js`), and a stale one draws nothing and moves no address. A view's first line is `const nav = here(), { page } = nav;` (modules: `ctx.here()`, handed in by `init…`), it draws with that `page` (or `nav.show` / `nav.whole`), moves the address with `nav.go` / `nav.swap` after an await, and calls any view, itself included, through `nav.run(() => …)`. A helper that draws is handed `page`. There's no module-wide `page`. `tools/nav_check.py` checks this shape; `tools/navcontext_check.py` holds a read back with the stub's `window.__hold` / `window.__release(name)`. A return address after sign-in (`takeReturn`, `finishPendingScan`) draws once: when it moves the address, boot and sign-in leave the drawing to the hashchange.
- The others: `media.js` (pictures), `places.js` (venue finder), `notes.js` (rich text), `network.js` (web, maps, RSVP chart), `boards.js` (boards, the library, notes for you, admin roles).

## Running the tools (`tools/`)
They run on Linux and on Tim's Mac: `tools/chrome.py` picks the browser, and keep the shell scripts to what macOS's tools support (no `xargs -d`, no `sed -i` without a suffix). On the Mac, Node 22 and `gh` are in `~/.local/bin`; the screen tests use port 8791, so don't start a second server on it while `check.sh` runs.
`check.sh` takes 8791 when it's free and otherwise a free port of its own, and prints which; `FS_TEST_PORT` names one instead, and a busy one is refused. `python3 tools/check_port_check.py` tests this (not in `checks.txt`, since it runs `check.sh` itself).
