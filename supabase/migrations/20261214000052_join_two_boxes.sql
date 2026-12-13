-- The join form has two tick boxes (review fixes, ticket 52), Tim, 13 Dec 2026.
--
-- Before this, the join form's one box said "keep these details to send me invites and news", so agreeing to the
-- terms meant agreeing to hear from us. Now:
--   * Box 1, required: the terms, the privacy policy and keeping the details. It is signups.consent and consent_text,
--     as before (consent must still be true).
--   * Box 2, optional, unticked to start: event invites, news and promotions. Its answer and its words go in two new
--     nullable columns, signups.hear_from and hear_from_text. Strangers (anon) may add them, like the form's other
--     columns; nobody reads them but the database's own functions.
--   * private.signups_consent (the trigger that turns a sign-up into email_consents rows, invites and news, kept by
--     address and linked to the profile when it's made) now writes box 2's answer in box 2's words: unticked, both
--     off; ticked, both on. A sign-up with no box 2 answer (an old copy of the page, whose one box named invites and
--     news) is as before: both on, in consent_text's words.
-- Nothing else changes. Everything still asks the one check (private.send_verdict): a member who left box 2 unticked
-- gets no invite or announcement emails until they turn them on in Settings; sign-in, the welcome and thank-you,
-- confirmation links, the News wire's approval and claim emails and event reminders (their own kind, on by default,
-- ticket 35) don't read invites or news, so they still go. No reminders row is written at sign-up.
-- Existing sign-ups (Tim, 13 Dec: "for all existing users tick both boxes"): every row with no box 2 answer gets
-- hear_from = true. hear_from_text stays empty: their consent_text (the old one-box wording, which named invites and
-- news) stays the record of what they saw. No email_consents row is written or changed, so a member who has since
-- turned invites or news off in Settings keeps that choice. The only UPDATE trigger on signups, former_signup_stays,
-- refuses only a change to approved, declined_at or email on a deleted member's row; this sets none of them, and no
-- email job reads hear_from. Safe to run twice; a second run also marks a later sign-up from an old cached page (no
-- box 2 answer) true, which is how signups_consent already treats it.

alter table public.signups add column if not exists hear_from boolean;
alter table public.signups add column if not exists hear_from_text text;
alter table public.signups drop constraint if exists signups_hear_from_text_len;
alter table public.signups add constraint signups_hear_from_text_len check (hear_from_text is null or length(hear_from_text) <= 2000);
grant insert (hear_from, hear_from_text) on public.signups to anon;

create or replace function private.signups_consent() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new.consent then
    insert into public.email_consents (email, scope, granted, source, wording, created_at)
    select lower(new.email), s, coalesce(new.hear_from, true), 'signup',
           case when new.hear_from is null then new.consent_text else new.hear_from_text end, new.created_at
    from unnest(array['invites', 'news']) s;
  end if;
  return new;
end $$;
-- create or replace keeps its grants: closed to everyone since groups_2b_consent_hear_from.

-- ---------- existing sign-ups: both boxes ticked ----------
update public.signups set hear_from = true where hear_from is null;
