# Issue tracker: markdown in the vault

Issues and specs for this repo live as markdown files in Tim's Obsidian vault, not in this repo and not in GitHub Issues. The repo is public; the vault is private.

Folder: `~/HD docs/Obsidian Vault/Familiar Strangers/App/Tickets/`

If the vault isn't connected to the chat, ask Tim to connect it. Never write tickets into this repo or create GitHub issues instead.

## Conventions

- One feature per directory: `App/Tickets/<feature-slug>/`
- The spec is `App/Tickets/<feature-slug>/spec.md`
- Implementation issues are one file per ticket at `App/Tickets/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`, never a single combined tickets file
- Triage state is recorded as a `Status:` line near the top of each issue file (see `triage-labels.md` for the role strings)
- Comments and conversation history append to the bottom of the file under a `## Comments` heading

The roadmap (`App/Roadmap.md`) still decides what gets built and in what order, and the status board (`App/Status.md`) is still where decisions, pushes and migrations are posted. Tickets are the working detail under a roadmap step; they don't replace either.

## When a skill says "publish to the issue tracker"

Create a new file under `App/Tickets/<feature-slug>/` in the vault (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. Tim will normally pass the path or the issue number directly.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `App/Tickets/<effort>/map.md` (the Notes / Decisions-so-far / Fog body).
- **Child ticket**: `App/Tickets/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); a `Status:` line records `claimed`/`resolved`.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A ticket is unblocked when every file it lists is `resolved`.
- **Frontier**: scan `App/Tickets/<effort>/issues/` for files that are open, unblocked, and unclaimed; first by number wins.
- **Claim**: set `Status: claimed` and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, set `Status: resolved`, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.
