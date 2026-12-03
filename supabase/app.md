# Members app: what's in the database

Applied to the "Familiar Strangers App" Supabase project as migrations
app_phase1_core, app_phase1_tighten, app_phase1_private_helpers, app_phase1_grants.

## Tables
- signups: the join list. `approved = true` lets that email make a profile.
- profiles: one per member. Handle, name, city, what you do, where you work,
  background answers (`about`), language, auto-accept setting. The card token
  (what the QR code carries) can't be read directly, only through my_card_token().
- profile_private: work email, ways to reach me (usernames only), what shows on
  your card. Only you and your accepted contacts can read it.
- connections: who's connected. A card scan connects both ways straight away;
  an in-app request waits unless the other person auto-accepts.
- contact_notes: your own private notes and "how we met" for each contact.
- events: posted by members. "members" or "public" visibility. `translations`
  holds other-language titles and descriptions, e.g. {"ja": {"title": "..."}}.
- rsvps: going / maybe / not going, each public or anonymous. Anonymous RSVPs
  are seen only by the host. Only the host can check people in.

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
- connect_by_card records met_at automatically when both people RSVP'd to an event happening now.
