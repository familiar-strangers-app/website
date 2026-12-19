# Familiar Strangers: working notes for Claude

Tim runs Familiar Strangers. This repo is the website (familiarstrangers.org, served by GitHub Pages from `docs/`) and the invite-only members app at `/app/`. The database is the Supabase project `wbxeqxogzdcguwahoqnp`.

**Read `supabase/MIGRATIONS.md` before writing, testing or applying any migration or edge function,** and before writing a brief.

## What the app is for
Tracking how relationships start, grow and end. So by default, anything that brings people together records who brought whom in, how, through what (card code, share, event, invite, group, board) and when, without being asked. That covers sign-ups, connections, invites, groups, boards and anything new. A chain that wasn't recorded at the time can't be rebuilt later. Members never edit these records. (Tim, 5 Dec 2026.)

## Rules that never bend
1. **Links never fail unless that's intended.** Card links (`/app/card.html?h=&k=&f=`), scan-to-connect, event links (`/app/event.html?id=<id>`, and the older `/app/#/event/<id>`, which still works) and RSVPs must always work.
   - A card link is found by its code (`k`) alone. The handle in the link is only for show, so changing your @handle can't break a link.
   - Only "Make a new code" is meant to kill an old link.
   - A link to a removed business face falls back to the personal card.
   - Every load or save on those paths retries before it gives up. A connection failure must never look like a dead link.
2. **Test before every push, and again after:**
   - `python3 tools/stamp.py` (version tags, so phones fetch the new files), only when the branch changes something under `docs/`. Stamping rewrites the tag in every app file, so two open pull requests that both stamp must conflict. On a branch with no change under `docs/` the tool changes nothing and says why; `--force` makes it stamp (Tim, 19 Dec, after pull request 73's stamps cost pull request 74 a merge, a restamp and a second full run).
   - `sh tools/check.sh` (screen tests at phone and desktop sizes, against a stub, plus `critical_check.py`). It runs three tests at a time and takes about 15 minutes; `JOBS=1 sh tools/check.sh` runs them one by one if a test looks flaky
   - A pull request that changes only `.md` files outside `docs/` runs the quick check, `sh tools/check.sh quick` (every check that needs no browser and no server, in seconds), before the push instead. `pr-check` is still the full run and must pass before the merge, as now (Tim, 20 Dec, after working-notes 09 waited 15 minutes on screen tests no rule line can change).
   - The real-database smoke test: `python3 tools/smoke.py`, then run the printed SQL with execute_sql (through `tools/sql_send.py`, since it's long). It acts as Tim, rolls everything back, and must end `SMOKE ok=… problems=none` (a ` known=…` tail lists holes left open on purpose for a later ticket). What it tries, and when to run it after a migration: `supabase/MIGRATIONS.md`.
   - Then GitHub's pull request check and live link check (`supabase/MIGRATIONS.md`, "Checks on GitHub").
   - The rolled-back smoke test on production before a push is covered by this rule and needs no yes of its own; the session says so as it starts (Tim, 19 Dec).
   - When `main` moves under a branch after its full `check.sh`, the earlier run stands only if nothing that merged touches a file the branch also changes; the pull request says so, and `pr-check` is the run on the new head. Otherwise the full run is made again. The same test decides a restamp: a merge of `main` that changed nothing under `docs/` needs no new stamp (Tim, 19 Dec, after two sessions chose differently on the same day).
3. **Database changes:**
   - No migration is applied without its file in the same pull request (Tim, 11 Dec).
   - Migrations only add. New columns are nullable. Drops and renames (of a table, column, function or argument) go a batch after the app stops using them (Tim, 11 Dec).
   - There are no automatic SELECT, INSERT, UPDATE or DELETE grants. Every new column needs its GRANT, including SELECT. A missing SELECT grant once broke sign-in.
   - Until 5 Dec 2026 new tables did get TRUNCATE, REFERENCES, TRIGGER and MAINTAIN for anon and authenticated by default; `20261204214417_groups_2a_grants_message_source.sql` took them away and changed the default. Never grant those to anon or authenticated (`table_grants_check.py`).
   - Members can't update `id`. Strip it from update payloads.
   - Write policies with `(select auth.uid())`, not a bare `auth.uid()` (`policy_uid_check.py`).
   - Index every foreign key (`fk_index_check.py`).
   - Security-definer functions live in `public`, helpers in `private`.
   - **Production keeps the md5-checked loads through `sql_send.py pieces` and Tim's yes.**
   - **Edge function deploys** (`supabase/MIGRATIONS.md`). Staging first, and each deploy is Tim's yes.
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
6. **Pushing:** `main` is protected, so a direct push is refused. Each batch goes on its own branch and becomes a pull request; Tim reads and merges it, and the merge is what goes live. Sessions push and open pull requests as the GitHub account `familiar-strangers-build`, the only account `gh` on the Mac is signed in as; it has Write on this repo and nothing more. `main` needs one approval from Tim, given in the browser as himself, and a new push wipes it. A session never approves or merges, and never signs `gh` in as anyone else (Tim, 18 Dec). Open the PR when Tim asks to build or publish, and only after every test passes. The pull request must show the `pr-check` job passing before Tim merges; if it fails, fix it on the branch and push again, never ask to merge past it. A pull request with a migration is pushed only after production has the migration (staging, then production, then the push), and says so in its first line; the merge must never put the app ahead of the database (Tim, 13 Dec, after pull request 50). Before pushing, read the board for another open pull request and tell Tim which should merge first (19 Dec, after pull request 73 merged between pull request 74's push and its merge).

## Working fast without breaking things
Agreed with Tim, Dec 2026, while there are few members:
- **Database changes are live the moment they're applied,** so each one still gets a rolled-back test first (`do $wrap$ … raise exception 'TEST …' $wrap$`). Never skip this.
- **Agents' working folders sit outside the repo** (the session's scratch folder), so nothing of theirs can be committed. Never `git add -A` while an agent is working in the checkout: add files by name (13 Dec, after a checker's scratch folder went into a commit).
- **Every brief for a worker or reviewer subagent** forbids searching or reading outside the repo and its worktrees, the vault folder the brief names, and the session's scratch folder: no `find /`, `find ~`, `mdfind` or home-wide grep (12 Dec, after a reviewer's `find /` made macOS ask Tim for access to his private folders).
- **Simplest thing first (Tim, 13 Dec, after the deletion batch):** before designing for a case, check whether members can do it in the app. If only the API reaches it, close that path instead of building a state for it. Be strict about a person's own information and relaxed about rare cases: do our best, and never write code that searches or rewrites text other people wrote. A choice members will notice goes to Tim before it's built.
- **Everything else is tested once per batch** (a roadmap step, or a clear chunk of one), not after every edit: while building, run only the screen test for the part you're touching (`python3 tools/<name>_check.py`); run `stamp.py`, the full `check.sh` (or the quick check, where rule 2 allows it) and the smoke test once, just before the push.
- **One pull request per batch,** with one changelog entry.
- **Support pages wait for step 5 (decided 5 Dec, before launch):** during the core roadmap steps, don't update the support center per batch. Instead each changelog entry's "built" section lists what changed for members, in a few lines. Step 5 ("Ready for the first wave") does one support center pass from those notes, alongside the help pictures and the translator check, with one `help_sync` run.
- **After a merge,** switch to `main` and pull before anything else, then remove that batch's worktrees and branches once they show as merged into `main`, the merged branch on GitHub included (only this batch's own, never another session's). Check the live check through to its last step, the browser step included, then carry on. A run takes a minute or two, so wait for it; Tim gets an email if it fails (19 Dec: this line used to say the browser step takes about 14 minutes; 29 of the last 30 runs took under two minutes and one took six, and `tools/live_browser.mjs` hasn't changed since 4 Dec).
- **Supabase's prompt shows only at Tim's Mac** (not his phone) and expires after 10 minutes. It comes when a call's own statements hold `drop`, `delete`, `truncate`, `alter … drop` or an `update` with no `where`: anywhere in the call, inside a `do` block too (so a rolled-back test sent as itself), and in text given straight to apply_migration. Before such a call, write "Confirmation needed at the Mac" and what it's for; a subagent sends its parent that line first. No prompt, so no call to the Mac: `sql_send.py run` (the smoke test and stored tests, sent that way), loading pieces, the `apply` wrapper, `staging_send.py`, and calls that only create, insert, grant, revoke, add a column or update with a `where`. A clean-up `drop` or `delete` is sent as itself, never wrapped in a block to avoid the prompt. If one expires or comes back cancelled, say so and wait; never retry in a loop or work around it. If a prompt comes on a call listed here as safe, post it on the status board the same turn. The cases measured: `supabase/MIGRATIONS.md`, "Supabase's prompt".
- **Tim's yes is not a prompt.** Each production apply and each deploy waits for Tim's yes in chat (rule 3), whether or not a prompt follows. When a yes could cover more than one action and one of them is an apply, a deploy or a push, the session confirms which in one line before acting (Tim, 19 Dec, after one yes answered a question that asked for two things). A permanent action (a delete, a drop) gets its own question, never joined to another (19 Dec, ticketing 02: a redeploy and a permanent delete were asked in one message, twice; Tim answered one and the delete waited several turns).
- **A link that expires is sent on its own, first in the message** (19 Dec, ticketing 02: links that last five minutes came at the end of long messages).
- Ask Tim before building only when a choice is his to make (wording he'll see, privacy, what members can do). Pick sensible defaults for the rest and list them in the changelog's "Decided".

## Docs and changelog
The background doc, changelog, wireframes and public support center live in Tim's Obsidian vault on his Mac: `~/HD docs/Obsidian Vault/Familiar Strangers` (`Changelog.md`, `Background.md`, `App/`, `Website/`, `Support center/`). They're kept out of this repo because the repo is public.
- After any meaningful change, add an entry to the top of `Changelog.md` with three headings: built, decided, bugs (with the cause).
- If a change affects how members use the app, update the matching support center page.
- If the folder isn't connected to the chat, ask Tim to connect it.

## Where things are
- `docs/app/`: the app, as plain ES modules.
  - `app.js` is the main file.
  - The other modules, and notes on running the tools on the Mac, are in `supabase/built.md`.
- `supabase/app.md` describes the tables. `supabase/email-invite.html` is the sign-in email that Tim pastes into Supabase.
- `tools/` holds the tests. `stub-supabase.js` fakes the database for the screen tests.

## Roadmap
What to build next, in order, is in the vault at `App/Roadmap.md` (a copy for chats without the vault is the Claude project doc `claude/roadmap.md`). That list wins if it disagrees with `supabase/built.md`, which keeps the technical detail of what's built. Pull before starting and before pushing, since more than one chat works on these files.

**Other sessions:** Claude Code sessions build; Claude chats in the "Familiar Strangers App" project do product (the roadmap) and design (the canvases). One roadmap (the vault's `App/Roadmap.md`, mirrored in the project's `claude/roadmap.md`) and one status board (the vault's `App/Status.md`) are the shared truth. The vault is private and this repo is public, so security details go on the board or in the changelog, never here.
- Read the status board at the start of a session, before starting a roadmap step and before every push.
- **Decisions:** when Tim decides something in your session, put it on the status board in the same turn, before carrying on. A decision only in one session doesn't count.
- **Pushes:** before pushing, pull and read the board; right after, post the commit hash and what went out in your section. Before every push, search the board's Messages and Product sections for your branch name and the day's date, and say in the push post that you did (19 Dec, after a message addressed to a branch by name was missed and its pull request was stamped anyway).
- **Database changes:** post each applied migration in your section straight away. The database is shared and live.
- **Who edits what:** the backend owns `docs/app/`, `supabase/` and `tools/`. Design works on the `launch-site` branch and the canvases. If two Claude Code sessions build at once, each works on its own branch in its own git worktree, and Tim merges. Anything outside your patch: ask on the board first.

## Agent skills

These files live in `agents/` at the repo root, not the skills' default `docs/agents/`, because `docs/` is the live website. For the same reason ADRs go in `adr/`, not `docs/adr/`.

### Issue tracker

Issues and specs are markdown files in the vault at `App/Tickets/<feature>/`, never GitHub issues (the repo is public). See `agents/issue-tracker.md`.

### Triage labels

The five default names (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`), written as a `Status:` line in each issue file. See `agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `adr/` at the repo root, created only when needed. See `agents/domain.md`.
