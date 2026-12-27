# What a new project needs by hand

The migration files build the database: `supabase/migrations/`, run in the order of their dated names. These are the
steps no file can do, because they hold a secret, live outside the database, or depend on which project it is.
Names only here; the values are in Supabase (production's settings) and in Tim's password manager.

## Building a database from the files

1. Make the empty project or branch. (A branch costs money while it runs; that's Tim's call.)
2. Run every file in `supabase/migrations/` in order, as the database owner: `supabase db push` from a linked
   checkout, or each file in turn in the SQL editor. The first two are `baseline_signups` (the join-list table)
   and `baseline` (everything the database had before the files began). The baseline runs only on an empty
   database: on one that is already built it stops with an error and changes nothing, since running it there would
   put back older grants and functions that later files changed. Run it as one piece (the CLI, or the whole file
   pasted into the SQL editor), never statement by statement: only then does that check stop the whole file.
3. Set the vault secrets below, then deploy the edge functions and set their secrets.
4. Check the result: run `tools/baseline_compare/catalogue.sql` on the new database, save the output, and run
   `python3 tools/baseline_compare.py <that file> "<vault>/App/Code review/live-database"`. It should report only
   pg_net's schema if the platform put it in `extensions`.

`python3 tools/baseline_static_check.py` (part of `check.sh`) checks the same thing without a database (and that the baseline keeps its empty-database check): every name
production had is made by exactly one file, and every file but the baseline can run twice.

## Vault secrets (Database → Vault), by name

- `project_url`: this project's own address. Read by `private.call_edge()`, which every scheduled job uses to call
  an edge function. Set on each project separately, never in a migration.
- `cron_secret`: shared with the edge functions that scheduled jobs call; `public.cron_secret_ok()` checks it.
- `github_dispatch_token`: production only. A fine-grained GitHub token, Actions read and write on this repo only,
  used by `private.dispatch_workflow()` to start the live link check and the weekly usage check. Elsewhere it can
  be left out; `dispatch_workflow` does nothing outside production anyway.

## Edge functions

Deploy each folder in `supabase/functions/` (except `_shared`). Their secrets (Edge Functions → Secrets), by name:
`RESEND_API_KEY`, `RESEND_RECEIVE_KEY`, `RESEND_WEBHOOK_SECRET`, `RESEND_INBOUND_WEBHOOK_SECRET`,
`OPS_CHECK_SECRET`, `WIRE_FROM`. `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are provided
by Supabase. Resend's webhooks (sending events, and inbound mail for the News wire) need pointing at the new
project's `resend-webhook` and `wire-inbound` functions.
Outside production (any `SUPABASE_URL` but production's), `emails` and `reminders` send only to Resend's three test
addresses (`delivered@`, `bounced@`, `complained@resend.dev`) and to Tim's one mailbox, each with or without a
`+label`, whatever key is set; every other row is marked done with the id `skipped:not-production:<md5 of its
idempotency key>` and never sent (ticket 61, review-fixes 25). `welcome` asks the same rule: any other address gets no
invite and no sign-in mail, only `welcome_sent_at`, and the answer `kind: "not-sent-here"`; the admin screen
there still says the welcome email is on its way and shows it as sent, since it reads only `ok`. A `+label` is
letters, digits, dot, underscore and hyphen. The mailbox is in the code
only as a fingerprint (`OWNER_MAILBOX_MD5` in `_shared/mail/send.ts`, md5 of `name@domain` in lower case with no
`+label`); to change the mailbox, change that line. Staging's `RESEND_API_KEY` is its own key, for the sending domain
only, never production's.

From Tim's Mac, `python3 tools/deploy_functions.py <function> --staging|--production` deploys one function from the
commit's files (production only from a clean `main` equal to `origin/main`) and keeps its `verify_jwt` as the target
has it; `--dry-run`, `--diff <function>` and `--list` read only. It refuses a function not yet on the target, so a new
project's first deploy of each function is done by hand, with each `verify_jwt` as `--list --production` shows it
(on staging, 16 Dec 2026, it was on for `welcome` and `wire-admin` only). Its token is the Keychain item `fs-supabase-token` (the script's
docstring says how to store it).

## The API's pre-request gate

A migration sets `pgrst.db_pre_request` on the `authenticator` role to `public.api_request_gate` (ticket 27), so a
new database gets it from the files. Before dropping or renaming that function, reset the setting first, or every
API call fails for everyone, card and event links included:

```sql
alter role authenticator reset pgrst.db_pre_request;
notify pgrst, 'reload config';
```

Then drop or rename it. If there is a new name, set the setting to it and reload again:

```sql
alter role authenticator set pgrst.db_pre_request = 'public.<new name>';
notify pgrst, 'reload config';
```

`link_health()` reports a setting that names a missing function.

## Auth settings (Authentication)

- Custom SMTP through Resend, with the rate limit at 100 emails an hour. Staging's SMTP uses staging's own Resend
  key, not production's, and staging has new sign-ups switched off by hand, so
  Auth there mails only accounts that already exist and the invites `welcome` lets through.
- Four emails, each pasted whole into its template under Authentication → Email Templates, with its subject line
  (the first line of each file says the same; compare with production's Email Templates page first):
  - `supabase/email-invite.html` → "Invite user", subject `You’re in`.
  - `supabase/email-signin.html` → "Magic Link", subject `Your sign-in link`. Its link and its code share a single use.
  - `supabase/email-change.html` → "Change Email Address", subject `Confirm your new sign-in email`.
  - `supabase/email-confirm.html` → "Confirm signup", subject `Confirm your email address`. The words live on 27 Dec, in our look.
- Site URL and redirect URLs: the site's `/app/` address (and the staging or local address on a test project).
- Multi-factor: TOTP on. Admin screens need a TOTP sign-in within the last 12 hours (`private.is_admin()`).
- Anything else: copy it from production's Authentication pages.

## The admin account

After the owner's account has signed in once, add its row by hand in the SQL editor:
`insert into private.admins (user_id, kind) values ('<that account id>', 'super');`
No file does this, because the id differs on each project. On staging, the seed (`supabase/seed/staging.sql`) adds
its own admin.

The office account is the one profile with `backoffice = true`. A business whose only admin deletes their account is
handed to it (ticket 30); with none, or more than one, nothing is handed over and the business is left with no admin.

## Removing an event, a series or a business outright

Members can't delete an event, a series or a business (ticket 30): they cancel an event or a night, or end a series.
If the law ever required one to go, the database owner deletes it in the SQL editor, for example
`delete from public.events where id = '<id>';` (or `event_series`, or `businesses`). This wipes the guests' records
of it: their RSVPs, "met at", invites and guest invites go with it, and deleting a business takes its events, series,
team, follows, contacts, notes and lists too. Its handle is not freed: `private.business_handles` keeps it (its
`business_id` set to null), and `business_handle_kept` refuses it to any other business
(`20261213033327_business_handles_kept.sql`). On staging, `supabase/seed/staging_reset.sql` empties that table.

## Staging's scratch loader (ticket 54)

`tools/staging_send.py` stores built test blocks on staging from Tim's Mac, so their text doesn't pass through an
agent. Staging only; production keeps the md5-checked loads through `tools/sql_send.py` and Tim's yes.

1. The helper functions: the staging seed makes them. On a branch that already has its seed, send
   `supabase/seed/staging_helper.sql` once with execute_sql (it holds `revoke`, so it may ask for a confirmation at
   the Mac). It stops on production. Never put it in `supabase/migrations/`.
2. The key: staging's secret key (Project Settings → API Keys on the staging branch; it acts as `service_role`). Tim
   stores it in the Mac's Keychain with
   `security add-generic-password -s fs-staging-key -a familiar-strangers -w`
   which asks for the value without showing it. It is kept in the Mac's Keychain (`fs-staging-key`) and nowhere
   else: never in the repo, a brief, chat or a file. A new staging branch has a new key: store it again (add `-U`
   to replace the old one).

## Production's migration history

Production's history (Database → Migrations, or `list_migrations`) was written as changes were applied, so it
doesn't match the files one for one. Before using `supabase db push` against production:

1. Read production's list and check the dates in `tools/date_migrations.py` against it. The dates there came from
   staging (12 Dec 2026); production's differ from `wire_3_reading` on. Put production's in, then run
   `python3 tools/date_migrations.py` again (it renames with `git mv` and fixes every reference).
2. Mark the baseline as already applied, since production has everything in it (if this step is skipped, the push
   stops at the baseline with an error; nothing is changed):
   `supabase migration repair --status applied 20261201000001`
   (and `20261201000000` for `baseline_signups`, if production's history has it under another version).
3. The 36 entries with no file (`app_phase1_core` through `admin_backoffice_swap`, listed in the vault's
   `live-database/drift.md`) are what the baseline now holds. Mark each one reverted so the CLI stops looking for
   its file: `supabase migration repair --status reverted <version>`. Production's database is not changed by
   either repair; only the history table is.

From now on, no migration is applied without its file in the same pull request (Tim, 11 Dec 2026).
