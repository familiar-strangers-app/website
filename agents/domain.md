# Domain docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

This is a single-context repo. Its paths differ from the skills' defaults: `docs/` is the folder GitHub Pages serves as familiarstrangers.org, so nothing for agents goes in there. Wherever a skill says `docs/adr/`, use `adr/` at the repo root; wherever it says `docs/agents/`, use `agents/`.

## Before exploring, read these

- **`CLAUDE.md`** at the repo root: the rules that never bend, and where things are.
- **`GLOSSARY.md`** at the repo root.
- **`adr/`** at the repo root: read ADRs that touch the area you're about to work in.
- **`supabase/app.md`**: what the tables are.

If `GLOSSARY.md` or `adr/` don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `/domain-modeling` skill (reached via `/grill-with-docs` and `/improve-codebase-architecture`) creates them lazily when terms or decisions actually get resolved.

## File structure

```
/
├── CLAUDE.md
├── GLOSSARY.md
├── adr/
│   └── 0001-<slug>.md
├── agents/        ← this folder
├── docs/          ← the live website and app; no agent docs here
├── supabase/
└── tools/
```

## The repo is public

`GLOSSARY.md` and ADRs are committed here, so anyone can read them. Security details, anything about individual members, and product plans that aren't public yet belong in the vault (the status board or the changelog), never in a glossary entry or an ADR.

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, surface it explicitly rather than silently overriding:

> _Contradicts ADR-0007, but worth reopening because…_
