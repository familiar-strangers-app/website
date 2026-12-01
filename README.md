# familiarstrangers.org

The Familiar Strangers website: a homepage, a join form that saves signups to
your own database, and a privacy page. Plain HTML and CSS, hosted free on
GitHub Pages.

```
docs/              the website (GitHub Pages serves this folder)
  index.html       homepage
  join.html        join form
  privacy.html     privacy page (fill in the [BRACKETS] first)
  config.js        your Supabase address and public key go here
  track.js         remembers where a visitor first came from
  go/example/      a sample short link for campaigns
  CNAME            tells GitHub Pages the domain
supabase/
  schema.sql       creates the signups table
```

## 1. Set up the database (Supabase, about 10 minutes)

1. Sign up at supabase.com and create a project. Pick the region closest to
   most members, and note it for the privacy page.
2. Open **SQL Editor > New query**, paste everything in `supabase/schema.sql`,
   and press **Run**.
3. Click **Connect** at the top of the project (or **Project Settings > API
   Keys**). Copy the **Project URL** and the **publishable** key (starts with
   `sb_publishable_`) into `docs/config.js`. Never use the secret key.

The public key can only add signups. Nobody can read the list from the
website. You see signups in Supabase under **Table Editor > signups**, and can
export them as CSV from there.

## 2. Put the site on GitHub Pages

1. Create a new repository on github.com, e.g. `familiarstrangers-site`.
2. Upload everything in this folder (drag and drop works on the repo page).
3. In the repo: **Settings > Pages**. Source: **Deploy from a branch**, branch
   `main`, folder `/docs`. Save.
4. After a minute the site is live at `<your-username>.github.io/familiarstrangers-site`.
   Test the join form there before touching the domain.

## 3. Point the domain (GoDaddy)

Do this only once the test site works. In GoDaddy's DNS settings for
familiarstrangers.org, replace the current records that point to Carrd with:

| Type  | Name | Value                     |
| ----- | ---- | ------------------------- |
| A     | @    | 185.199.108.153           |
| A     | @    | 185.199.109.153           |
| A     | @    | 185.199.110.153           |
| A     | @    | 185.199.111.153           |
| CNAME | www  | `<your-username>.github.io` |

Then in **Settings > Pages**, enter `familiarstrangers.org` as the custom
domain and tick **Enforce HTTPS** once it's offered. DNS can take a few hours.
Cancel Carrd after the new site is live.

## Tracking where people come from

- **Personal invite links:** `familiarstrangers.org/join.html?i=tim` fills in
  "Who invited you?" and saves the invite code with the signup. Give each
  person who invites others their own `?i=` code.
- **Campaign short links:** copy `docs/go/example/` to a new folder, e.g.
  `docs/go/bfm-panel/`, and change `SOURCE` inside it. Share
  `familiarstrangers.org/go/bfm-panel/`. Signups from it are saved with
  `first_source = bfm-panel`.
- **UTMs** on links you post elsewhere are saved too, as a backup.

Only the first visit counts as the source, so a later visit doesn't overwrite
how someone originally found you.

## Before going live

- Fill in `[REGION]` and `[YOUR EMAIL]` on the privacy page, and have it checked.
- Update the "Sign up" link anywhere that still points to the Google Form.
- Export the existing Google Form responses. They can be imported into the
  signups table later (Table Editor > Import data from CSV).
