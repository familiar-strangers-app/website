# Familiar Strangers: working notes for Claude

Tim runs Familiar Strangers. This repo is the website (familiarstrangers.org, served by GitHub Pages from `docs/`) and the invite-only members app at `/app/`. The database is the Supabase project `wbxeqxogzdcguwahoqnp`.

**Read `supabase/MIGRATIONS.md` before writing, testing or applying any migration or edge function,** and before writing a brief for one, or for a ticket that calls an outside service. A rule's story (which pull request, what it cost) goes in `supabase/RULE_STORIES.md`, never here: history, not reading for a build.

## What the app is for
Tracking how relationships start, grow and end. So by default, anything that brings people together records who brought whom in, how, through what (card code, share, event, invite, group, board) and when, without being asked. That covers sign-ups, connections, invites, groups, boards and anything new. A chain that wasn't recorded at the time can't be rebuilt later. Members never edit these records. (Tim, 5 Dec 2026.)

## Rules that never bend
1. **Links never fail unless that's intended.** Card links (`/app/card.html?h=&k=&f=`), scan-to-connect, event links (`/app/event.html?id=<id>`, and the older `/app/#/event/<id>`, which still works) and RSVPs must always work. A link always opens a page that helps, even when what it was for is over (Tim, 26 Dec).
   - A scan always reaches the card. It asks, and both people say yes (Tim, 23 Dec); joining from a card will too (new-look 121 part 3b).
   - Meant to stop: RSVPs that have closed, an uninvited RSVP to a full event, one from someone the event isn't for, and a named invite's link that has ended. The link still opens a page that says so. A printed door code (new-look 119) always opens a page that helps too.
   - A card link is found by its code (`k`) alone. The handle in the link is only for show, so changing your @handle can't break a link.
   - Only "Make a new code" is meant to kill an old card link.
   - A link to a removed business face falls back to the personal card.
   - Every load or save on those paths retries before it gives up. A connection failure must never look like a dead link.
2. **Test before every push, and again after** (the build phase's lines: Tim, 26 Dec, until the roadmap's gate, "the first small groups of people", restores that day's). Stamp with `python3 tools/stamp.py` only when the branch changes something under `docs/` (Tim, 19 Dec). Before a push, run the screen tests for the part the branch touched and `sh tools/check.sh quick`. `pr-check` must pass before the merge; when `main` moves under a branch, it is the run on the new head (Tim, 19 Dec). A batch with a migration or an edge function also runs the rolled-back smoke test on production, which needs no yes of its own; the session says so as it starts (Tim, 19 Dec). How each is run: `supabase/MIGRATIONS.md`, "Tests before a push".
3. **Database changes:** no migration is applied without its file in the same pull request (Tim, 11 Dec). Migrations only add. New columns are nullable. Drops and renames (of a table, column, function or argument) go a batch after the app stops using them (Tim, 11 Dec). There are no automatic grants: every new column needs its GRANT, including SELECT. The rest (grants, policies, indexes, where functions live, production loads, deploys) is in `supabase/MIGRATIONS.md`, "Rules for every migration".
4. **Privacy:**
   - Never show members' emails publicly. The one exception: an email a member puts on their own card shows to anyone who opens their card link (Tim, 26 Dec).
   - Search is opt-in (`profiles.searchable`). "Find me by email" is its own switch: it starts off for everyone today; from new-look 121 part 1b it starts on only for someone joining (Tim, 26 Dec).
   - Network views show only your own relationships, or a business's to its admins. People you both know may show by name, only ones you're connected to (Tim, 29 Dec).
   - Maps are city level only.
   - Any new kind of message, by email or in the app, is registered in `private.message_kinds` and asks the one check, `private.send_verdict` (or `private.may_send`), before it's made or sent. Nothing reads consent, blocks or stops on its own (`20261212060651_may_send_check.sql`).
   - Never put the Supabase secret key or the Resend key in the repo or in chat.
5. **Words:**
   - Every new string goes into `docs/app/i18n/en.json`, `ja.json` and `es-419.json`.
   - For words people read, use the vault's `App/Tone guide.md`. Build drawn words as drawn.
6. **Pushing:** `main` is protected. Each batch goes on its own branch and becomes a pull request, and the merge is what goes live. For the build phase (Tim, 26 Dec, until that gate restores this rule as it was that day), once a fresh reviewer agent has read the change, the session that opened the pull request merges it with `gh pr merge --auto --merge`, which waits for `pr-check`. A session never approves a pull request, never signs `gh` in as anyone else (Tim, 18 Dec) and never changes a GitHub setting. A pull request that touches a file named in `CODEOWNERS` waits for Tim's review. Push and open the pull request without asking once rule 2's tests pass and no open pull request changes a file this branch changes; otherwise tell Tim why first (Tim, 20 Dec). If `pr-check` fails, fix it on the branch, never merge past it. A pull request with a migration is pushed only after production has the migration, and says so in its first line (Tim, 13 Dec). The rest: `supabase/MIGRATIONS.md`, "Pushing and merging".

## Working fast without breaking things
Agreed with Tim, Dec 2026, while there are few members:
- **Database changes are live the moment they're applied,** so each one still gets a rolled-back test first (`do $wrap$ … raise exception 'TEST …' $wrap$`). Never skip this.
- **Agents' working folders stay out of git** (the session's scratch folder, or `.claude/worktrees/`, ignored on this Mac). Never `git add -A` while an agent is working in the checkout: add files by name.
- **Every brief for a worker or reviewer subagent** forbids searching or reading outside the repo and its worktrees, the vault folder the brief names, and the session's scratch folder: no `find /`, `find ~`, `mdfind` or home-wide grep (12 Dec: such a search makes macOS ask Tim for access to his private folders).
- **Simplest thing first (Tim, 13 Dec, after the deletion batch):** before designing for a case, check whether members can do it in the app. If only the API reaches it, close that path instead of building a state for it. Be strict about a person's own information and relaxed about rare cases: do our best, and never write code that searches or rewrites text other people wrote. A choice members will notice goes to the designer (privacy: to Tim) before it's built.
- **Everything else is tested once per batch** (a roadmap step, or a clear chunk of one), not after every edit: while building, run only the screen test for the part you're touching; the rest of rule 2 once, just before the push.
- **One pull request per batch,** with one changelog entry.
- **Support pages wait for the gate (decided 5 Dec, before launch):** until then each changelog entry's "built" section lists what changed for members, in a few lines.
- **After a merge,** switch to `main` and pull before anything else, remove this batch's own worktrees and branches, and see the live check through to its last step (`supabase/MIGRATIONS.md`, "Pushing and merging").
- **Supabase's prompt shows only at Tim's Mac** (not his phone) and expires after 10 minutes. Before a call that raises it, write "Confirmation needed at the Mac" and what it's for. If one expires or comes back cancelled, say so and wait; never retry in a loop or work around it. Which calls raise it: `supabase/MIGRATIONS.md`, "Supabase's prompt".
- **The builders' go-ahead (Tim, 2 Jan, for the build phase):** a build applies its migrations to production, deploys its edge functions and removes its own leftovers (worktrees, branches, scratch blocks, what it stored on staging) without asking, once every step before that one has passed. It says what it is about to do and posts the result. Any other delete on production gets its own question, never joined to another.
- **A link that expires is sent on its own, first in the message.**
- **Drawings (Tim, 28 Dec):** the newest drawing wins over a ticket and today's app; never ask whether to keep it (`App/Drawings.md`). Questions about how a screen looks or works go to the designer: a file in `App/Design questions/` with a picture, and a line each on the board and to Tim. The designer's brief, then the spec; never Tim's earlier answers (30 Dec).
- **Not in the drawings (Tim, 30 Dec):** what the app does today for links, privacy, security or people's saved information is kept, and asked about before it is removed.
- **Backend health pass:** `supabase/HEALTH.md` says when (Tim, 2 Jan).
- Ask Tim before building only when a choice is his to make (privacy, the order of features). Pick sensible defaults for the rest and list them in the changelog's "Decided".

## Docs and changelog
The background doc, changelog, wireframes and public support center live in Tim's Obsidian vault on his Mac: `~/HD docs/Obsidian Vault/Familiar Strangers` (`Changelog.md`, `Background.md`, `App/`, `Website/`, `Support center/`).
- After any meaningful change, add an entry to the top of `Changelog.md` with three headings: built, decided, bugs (with the cause).

## Where things are
`docs/app/` is the app, as plain ES modules (`app.js` is the main file). `supabase/app.md` describes the tables. `tools/` holds the tests. The other modules, and running the tools on the Mac: `supabase/built.md`.

## Roadmap
What to build next, in order, is in the vault at `App/Roadmap.md` (a copy for chats without the vault is the Claude project doc `claude/roadmap.md`). That list wins if it disagrees with `supabase/built.md`, which keeps the technical detail of what's built. Pull before starting and before pushing, since more than one chat works on these files.

**Other sessions:** Claude Code sessions build; the design chat does design. A build starts from its tickets or the last done note in `App/Build notes/` (Tim, 2 Jan). The roadmap, the status board (`App/Status.md`, what is happening now only) and the decisions log (`App/Decisions.md`) are the shared truth. The vault is private and this repo is public, so security details go on the board or in the changelog, never here.
- Read the board with `tools/board.py`: `now` at the start of a session; before every push, `find <branch> <ticket>` with `--also` the decisions log, and say in the push post that you did. Never read the log or the archive whole.
- **Decisions:** when Tim decides something in your session, log it the same turn (`board.py … decide`, starting `Everyone:` or `Only <what>:`); an `Everyone` one also goes into the rule file it changes. A decision only in one session doesn't count.
- **Pushes:** pull first; right after, post the commit hash and what went out in your section.
- **Database changes:** post each applied migration in your section straight away.
- **Who edits what:** the backend owns `docs/app/`, `supabase/` and `tools/`. Design works on the `launch-site` branch and the canvases. Each build works on its own branch in its own git worktree. Anything outside your patch: ask on the board first.

## Agent skills

In `agents/`, and ADRs in `adr/`, at the repo root, because `docs/` is the live website.
- **Issue tracker:** markdown files in the vault at `App/Tickets/<feature>/`, never GitHub issues (the repo is public). `agents/issue-tracker.md`.
- **Triage labels:** a `Status:` line in each issue file. `agents/triage-labels.md`.
- **Domain docs:** single-context, `GLOSSARY.md` and `adr/` at the repo root, created only when needed. `agents/domain.md`.
