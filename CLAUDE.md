# Familiar Strangers: working notes for Claude

Read this first in any new chat. Tim runs Familiar Strangers. This repo is the website (familiarstrangers.org, served by GitHub Pages from `docs/`) and the invite-only members app at `/app/`. The database is the Supabase project `wbxeqxogzdcguwahoqnp`.

## What the app is for
Tracking how relationships start, grow and end. So by default, anything that brings people together records who brought whom in, how, through what (card code, share, event, invite, group, board) and when, without being asked. That covers sign-ups, connections, invites, groups, boards and anything new. A chain that wasn't recorded at the time can't be rebuilt later. Members never edit these records. (Tim, 5 Dec 2026.)

## Rules that never bend
1. **Links never fail unless that's intended.** Card links (`/app/card.html?h=&k=&f=`), scan-to-connect, event links (`/app/event.html?id=<id>`, and the older `/app/#/event/<id>`, which still works) and RSVPs must always work.
   - A card link is found by its code (`k`) alone. The handle in the link is only for show, so changing your @handle can't break a link.
   - Only "Make a new code" is meant to kill an old link.
   - A link to a removed business face falls back to the personal card.
   - Every load or save on those paths retries before it gives up. A connection failure must never look like a dead link.
2. **Test before every push, and again after:**
   - `python3 tools/stamp.py` (version tags, so phones fetch the new files)
   - `sh tools/check.sh` (screen tests at phone and desktop sizes, against a stub, plus `critical_check.py`). It runs three tests at a time and takes about 15 minutes; `JOBS=1 sh tools/check.sh` runs them one by one if a test looks flaky
   - The real-database smoke test: `python3 tools/smoke.py`, then run the printed SQL with execute_sql (through `tools/sql_send.py`, since it's long). It acts as Tim, rolls everything back, and must end `SMOKE ok=… problems=none` (a ` known=…` tail lists holes left open on purpose for a later ticket). It tries every write the app makes for real, the stranger pages as a stranger, the argument names the app sends, a list of things members must not be able to do, and `link_health()`. It prints counts and check names only, never member details.
   - `link_health()` answers from a 60-second cache, and its `checks` count is part of the smoke test's `ok`. After reading `link_health()` on a database, wait a minute before running the smoke test there (15 Dec: 717 instead of 735, same `problems=none`).
   - **After each migration is applied** (staging, then production), run the smoke test the live app is on: `python3 tools/smoke.py --from main [<user id>]` (pull `main` first). Post its last line on the status board with the migration. A migration that breaks a call the live app makes shows up here.
   - On the pull request, GitHub's "Pull request check" (`.github/workflows/pr-check.yml`, job `pr-check`) runs the same as `check.sh` on GitHub's machines, against the stub only.
   - After the push, GitHub's "Live link check" workflow (`.github/workflows/live-check.yml`) checks the live site and database. It also runs every 30 minutes, and Tim gets an email if it fails.
   - GitHub's own schedules fire only now and then, so Supabase starts both workflows: pg_cron jobs `live-link-check` (:07 and :37) and `weekly-usage-check` call `private.dispatch_workflow()`, using a fine-grained GitHub token in Supabase Vault (`github_dispatch_token`, Actions read and write on this repo only). The weekly usage check fails if the link check hasn't run on its timer for 2 hours, which is how an expired token shows up.
3. **Database changes:**
   - No migration is applied without its file in the same pull request (Tim, 11 Dec). The files build the whole database from nothing: `20261201000001_baseline.sql` holds what existed before the files began, and `supabase/BY_HAND.md` lists the steps no file can do. `python3 tools/baseline_static_check.py` (in `check.sh`) checks every name production had on 11 Dec is made by one file, the baseline refuses to run on a built database, and every other file can run twice. New migrations may add or change things without touching its names list; one that drops something from before 11 Dec says so on its own line, `-- baseline: drops <kind> <schema.name>`.
   - A file never uses a table, view, function or type it makes itself above the statement that makes it. Staging already has the object, so it runs there and stops on production. `python3 tools/use_before_create_check.py` (in `check.sh`) checks this, including inside DO blocks and `language sql` bodies; a plpgsql body is fine, since it's read only when called.
   - Migrations only add. New columns are nullable. Drops and renames (of a table, column, function or argument) go a batch after the app stops using them (Tim, 11 Dec).
   - Migration files have dated names (`<version>_<name>.sql`, the version from the migration history). Give a new one its date with `python3 tools/date_migrations.py --new <name>=<version>`; `build.py` still takes the short name.
   - Supabase stamps its own version when a migration is applied, and staging's differs from production's. The file takes production's. When production is applied after the merge, the file ships with a placeholder version and the rename goes in the next pull request (add it to `LATER` in `tools/date_migrations.py`, never to `VERSIONS`, then run the tool); post production's versions on the status board when you apply.
   - There are no automatic SELECT, INSERT, UPDATE or DELETE grants. Every new column needs its GRANT, including SELECT. A missing SELECT grant once broke sign-in.
   - Until 5 Dec 2026 new tables did get TRUNCATE, REFERENCES, TRIGGER and MAINTAIN for anon and authenticated by default; `20261204214417_groups_2a_grants_message_source.sql` took them away and changed the default. Never grant those to anon or authenticated.
   - Members can't update `id`. Strip it from update payloads.
   - Write policies with `(select auth.uid())`, not a bare `auth.uid()`.
   - Index every foreign key.
   - Security-definer functions live in `public`, helpers in `private`.
4. **Privacy:**
   - Never show members' emails publicly.
   - Search is opt-in (`profiles.searchable`).
   - Network views show only your own relationships, or a business's to its admins.
   - Maps are city level only.
   - Any new kind of message, by email or in the app, is registered in `private.message_kinds` and asks the one check, `private.send_verdict` (or `private.may_send`), before it's made or sent. Nothing reads consent, blocks or stops on its own (`20261212060651_may_send_check.sql`).
   - Never put the Supabase secret key or the Resend key in the repo or in chat.
5. **Words:**
   - Every new string goes into `docs/app/i18n/en.json`, `ja.json` and `es-419.json`.
   - Tone is plain, relaxed and direct, not salesy. Use sentence case for headings.
6. **Pushing:** `main` is protected, so a direct push is refused. Each batch goes on its own branch and becomes a pull request; Tim reads and merges it, and the merge is what goes live. Sessions push and open pull requests as the GitHub account `familiar-strangers-build`, the only account `gh` on the Mac is signed in as; it has Write on this repo and nothing more. `main` needs one approval from Tim, given in the browser as himself, and a new push wipes it. A session never approves or merges, and never signs `gh` in as anyone else (Tim, 18 Dec). Open the PR when Tim asks to build or publish, and only after every test passes. The pull request must show the `pr-check` job passing before Tim merges; if it fails, fix it on the branch and push again, never ask to merge past it. A pull request with a migration is pushed only after production has the migration (staging, then production, then the push), and says so in its first line; the merge must never put the app ahead of the database (Tim, 13 Dec, after pull request 50).

## Working fast without breaking things
Agreed with Tim, Dec 2026, while there are few members:
- **Database changes are live the moment they're applied,** so each one still gets a rolled-back test first (`do $wrap$ … raise exception 'TEST …' $wrap$`). Never skip this.
  - The test lives beside the migration: `tools/rollback_tests/<name>_checks.sql`, built into one block by `python3 tools/rollback_tests/build.py <name>`.
  - **The whole suite re-runs any time** (on staging, after each migration): `python3 tools/rollback_tests/suite.py` writes every test's checks, without their migrations, as a few rolled-back blocks. On staging, `python3 tools/staging_send.py --suite` (same `--only` and `--max-kb`) builds them and stores them on staging from the Mac, so their text never passes through an agent; it prints one line per block (`ok` when the md5 matches), the commit they were built from, and a `sql_send.py run <name>` call per block. Send each run call with execute_sql, paste the answers into a file, and `python3 tools/rollback_tests/suite.py --summary < answers.txt` says which failed. `--only <names>` runs some; `build.py <name> --checks-only` gives one. So a check must hold on a database that already has its migration and later ones, not only on the day it was written. A check that can't run where it is (say, it needs production's token) adds to `skipped`, never to `ok`. Never write `return` in a checks file: the builders refuse it, since it would end the block without its rolling-back raise.
  - Make test members with `pg_temp.test_member('<key>', ...)` (`tools/rollback_tests/test_member.sql`, in every block): it goes through the join form, approval, sign-in and the profile form like a real member, optionally with a business and a work email.
  - **Staging first:** once the staging branch exists (its ref is on the status board), a migration is applied there, tested for real, and only then applied to production. Staging is the Supabase branch `staging` (ref `qdybanmddwohqfnthvzb`), seeded by `supabase/seed/staging.sql` (its header says how to rebuild the branch); the smoke test there runs as the seed admin: `python3 tools/smoke.py 5eed0000-0000-4000-8000-000000000001`.
  - **Scheduled jobs never name a project's address.** pg_cron jobs call edge functions through `private.call_edge('<function>')`, which reads this project's address from the vault secret `project_url` (set by hand on each project, never in a migration). A new function called by a job must be added to `call_edge`'s list. Only production (`private.is_production()`) starts GitHub workflows.
  - **Long SQL goes through `tools/sql_send.py`:** a migration or built test too long for one call is loaded into a scratch table in pieces, checked there by md5 against the file, then run from the table (`run` for a rolled-back test, `apply` for the wrapper given to apply_migration). Load from the branch being tested, never reuse a block left from an earlier build, and drop the scratch table when the batch is settled. Load with inserts only: never begin a load with `delete`, and a piece that arrived wrong is loaded again under a new name, not deleted (14 Dec, after a `delete` at the start of a load raised a confirmation overnight and stalled a reviewer for hours).
    - **On staging, blocks reach the table from the Mac (15 Dec):** `python3 tools/staging_send.py <name>=<file> …` stores each file on staging over HTTPS through the helper `public.zz_scratch_put` (made by the staging seed, `supabase/seed/staging_helper.sql`), checks its md5 there, and prints only names, counts, md5s and the commit; then send the short `sql_send.py run <name>` with execute_sql as before. The helper stores text, never runs it, and refuses a name already loaded. The script talks to staging only. Its key is staging's secret key, kept in the Mac's Keychain (`fs-staging-key`) and nowhere else: never in the repo, a brief, chat or a file. **Production keeps the md5-checked loads through `sql_send.py pieces` and Tim's yes.**
  - **Edge functions deploy from the repo's files (16 Dec):** `python3 tools/deploy_functions.py <function> --staging|--production [--record <file>]` deploys one function from the commit (production only from a clean `main` equal to `origin/main`), keeps its `verify_jwt` as the target has it, and prints one line with the version. `--dry-run`, `--diff <function>` (file names and md5s against what's deployed) and `--list` read only. Staging first, and each deploy is Tim's yes. Its token is the Keychain item `fs-supabase-token`, read by the script only: never by an agent, in a brief, chat or a file.
  - **Agents' working folders sit outside the repo** (the session's scratch folder), so nothing of theirs can be committed. Never `git add -A` while an agent is working in the checkout: add files by name (13 Dec, after a checker's scratch folder went into a commit).
- **Simplest thing first (Tim, 13 Dec, after the deletion batch):** before designing for a case, check whether members can do it in the app. If only the API reaches it, close that path instead of building a state for it. Be strict about a person's own information and relaxed about rare cases: do our best, and never write code that searches or rewrites text other people wrote. A choice members will notice goes to Tim before it's built.
- **Reviews have a stopping rule:** every review brief names the few things that block the ticket (what would hurt a member or break its point). Anything else a reviewer finds comes back as a one-line leftover for the changelog, not as another round.
  - **Every review brief for a ticket with a migration carries one standing blocker:** with this migration on production, does the front end that is live at that moment (`main`, not the branch) still show and do everything? A smoke test only proves calls don't error; read the front end's code for rows it filters or links it builds from data the migration empties (14 Dec, after ticket 53 emptied handles and the live request list dropped rows with no handle).
  - **A brief for anything that alerts or alarms** carries a sample of real answers from the thing it watches and a table of cases (a blip, a failure that flaps, one that stands, one whose message changes) with the expected result for each. Tim sees the table before the build (15 Dec, after the alarm rule took three builds because it was designed from the ticket's words).
  - **A test file passes review only once it has run.** On a ticket with a migration, the worker and the reviewer each store the built rolled-back test on staging with `python3 tools/staging_send.py`, run it with `sql_send.py run`, and report its last line; any older test the ticket edits is run the same way. Staging only, never production, and nothing is applied: applies stay with Tim's yes. A test with `delete` or `revoke` can raise a confirmation, so the agent sends its parent "Confirmation needed at the Mac" first (15 Dec, after a `case` inside an `if` passed a reading-only review and stopped the suite on staging).
- **Everything else is tested once per batch** (a roadmap step, or a clear chunk of one), not after every edit: while building, run only the screen test for the part you're touching (`python3 tools/<name>_check.py`); run `stamp.py`, the full `check.sh` and the smoke test once, just before the push.
- **One pull request per batch,** with one changelog entry.
- **Support pages wait for step 5 (decided 5 Dec, before launch):** during the core roadmap steps, don't update the support center per batch. Instead each changelog entry's "built" section lists what changed for members, in a few lines. Step 5 ("Ready for the first wave") does one support center pass from those notes, alongside the help pictures and the translator check, with one `help_sync` run.
- **One migration per batch where possible:** show Tim the rolled-back test and the migration together so he approves once.
- **Member roles and boards v1 ship as one batch (decided 5 Dec):** build roles first inside it, since boards depends on them.
- **After a merge,** switch to `main` and pull before anything else, then remove that batch's worktrees and branches once they show as merged into `main`, the merged branch on GitHub included (only this batch's own, never another session's). Check the live check's file and database steps, then carry on. The browser step takes about 14 minutes, so don't wait on it; look at the result later, and Tim gets an email if it fails.
- **Supabase confirmations show only at Tim's Mac** (not his phone) and expire after 10 minutes. SQL with drop, revoke or delete can raise one, rolled-back tests included. Before such a call, write "Confirmation needed at the Mac" and what it's for; a subagent sends its parent that line first. If one expires, say so and wait; never retry in a loop or work around it.
- **Testing as a stranger in SQL:** clear the claims first (`set_config('request.jwt.claims', '{"role":"anon"}', true)` then `set local role anon`). `set local role anon` alone still leaves `auth.uid()` as whoever was set before.
- **Grants:** some tables had table-wide grants from before the column-grant rule (anon SELECT on `events` and authenticated UPDATE on `businesses` were swapped for column lists in Dec 2026). A column `revoke` does nothing while a table-wide grant exists, so check `information_schema.role_table_grants` first.
- Ask Tim before building only when a choice is his to make (wording he'll see, privacy, what members can do). Pick sensible defaults for the rest and list them in the changelog's "Decided".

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
  - The others: `media.js` (pictures), `places.js` (venue finder), `notes.js` (rich text), `network.js` (web, maps, RSVP chart), `boards.js` (boards, the library, notes for you, admin roles).
- `supabase/app.md` describes the tables. `supabase/email-invite.html` is the sign-in email that Tim pastes into Supabase.
- `tools/` holds the tests. `stub-supabase.js` fakes the database for the screen tests. They run on Linux and on Tim's Mac: `tools/chrome.py` picks the browser, and keep the shell scripts to what macOS's tools support (no `xargs -d`, no `sed -i` without a suffix). On the Mac, Node 22 and `gh` are in `~/.local/bin`; the screen tests use port 8791, so don't start a second server on it while `check.sh` runs.

## Roadmap
What to build next, in order, is in the vault at `App/Roadmap.md` (a copy for chats without the vault is the Claude project doc `claude/roadmap.md`). That list wins if it disagrees with the notes below, which keep the technical detail of what's built. Pull before starting and before pushing, since more than one chat works on these files.

**Other sessions:** Claude Code sessions build; Claude chats in the "Familiar Strangers App" project do product (the roadmap) and design (the canvases). One roadmap (the vault's `App/Roadmap.md`, mirrored in the project's `claude/roadmap.md`) and one status board (the vault's `App/Status.md`) are the shared truth. The vault is private and this repo is public, so security details go on the board or in the changelog, never here.
- Read the status board at the start of a session, before starting a roadmap step and before every push.
- **Decisions:** when Tim decides something in your session, put it on the status board in the same turn, before carrying on. A decision only in one session doesn't count.
- **Pushes:** before pushing, pull and read the board; right after, post the commit hash and what went out in your section.
- **Database changes:** post each applied migration in your section straight away. The database is shared and live.
- **Who edits what:** the backend owns `docs/app/`, `supabase/` and `tools/`. Design works on the `launch-site` branch and the canvases. If two Claude Code sessions build at once, each works on its own branch in its own git worktree, and Tim merges. Anything outside your patch: ask on the board first.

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
     - Tim's Mac can't reach the database from Claude's shell, so the sync makes SQL files that Tim runs in the Supabase SQL editor (or Claude pastes them for small changes).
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

## Agent skills

These files live in `agents/` at the repo root, not the skills' default `docs/agents/`, because `docs/` is the live website. For the same reason ADRs go in `adr/`, not `docs/adr/`.

### Issue tracker

Issues and specs are markdown files in the vault at `App/Tickets/<feature>/`, never GitHub issues (the repo is public). See `agents/issue-tracker.md`.

### Triage labels

The five default names (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`), written as a `Status:` line in each issue file. See `agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `adr/` at the repo root, created only when needed. See `agents/domain.md`.
