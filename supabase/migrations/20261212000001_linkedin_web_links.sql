-- Ticket 03: the LinkedIn link is only ever a web link. Database side.
--
-- What changes
--   * profiles.linkedin must be empty or start with http:// or https:// (any case). It's the address the card page,
--     the profile and the saved contact link to, so nothing else belongs there: no javascript:, data:, mailto: or a
--     bare "linkedin.com/in/x". The field also takes "a website or social link", so it isn't limited to linkedin.com.
--   * signups.linkedin gets the same rule (Tim, 12 Dec). The join form now puts https:// in front of what's typed
--     with no scheme ("linkedin.com/in/x" saves as "https://linkedin.com/in/x"; "x.com:8080/a" counts as no scheme)
--     and refuses any other scheme. The first profile form is filled from the sign-up (my_signup), so a sign-up's
--     link that passes here passes on profiles too.
--   * Old sign-ups with no scheme are fixed up first, the way the join form now does it: spaces trimmed, leading
--     slashes dropped, https:// put in front. A web link with spaces round it is trimmed. One left blank (only spaces)
--     becomes empty (null). Profiles aren't rewritten: the profile form already refused anything but a full address.
--
-- A row the fix-up can't repair (a non-web scheme such as mailto: or javascript:, or a bare link so long that https://
-- would take it past 300 characters)
--   * is left exactly as it is, and that table gets no rule for now. A "not valid" rule wouldn't do: Postgres checks it
--     on every change to a row, so the row couldn't be approved, declined, welcomed or saved until fixed. Instead the
--     file raises a notice with the count; once those rows are fixed or cleared by hand, running the file again adds
--     the rule. Each rule, once added, is checked against every row (validated). Safe to run twice.
--
-- What doesn't change
--   * Nothing a screen calls changes shape. The profile form already refuses anything that isn't a full address, and
--     trims it; a non-web full address (mailto:, javascript:) is the only save this now refuses. The join form on the
--     website before this change saved what was typed as it was, so until the new join page is live, a join with a
--     bare link ("linkedin.com/in/x") is refused.
do $m$
declare left_over int;
begin
  -- Profiles
  if not exists (select 1 from pg_constraint where conname = 'profiles_linkedin_web' and conrelid = 'public.profiles'::regclass) then
    select count(*) into left_over from public.profiles where linkedin is not null and linkedin !~* '^https?://';
    if left_over = 0 then
      alter table public.profiles add constraint profiles_linkedin_web check (linkedin is null or linkedin ~* '^https?://');
    else
      raise notice 'profiles_linkedin_web not added: % profile(s) with a non-web link to fix by hand first', left_over;
    end if;
  end if;

  -- Sign-ups: fix up the old bare links (a "host:port" start such as x.com:8080/ counts as bare), then the same rule.
  -- Each update only touches rows it leaves passing the rule, so a second run never trips over a left-over row.
  update public.signups set linkedin = null where linkedin is not null and btrim(linkedin) = '';
  update public.signups set linkedin = btrim(linkedin) where linkedin <> btrim(linkedin) and btrim(linkedin) ~* '^https?://';
  update public.signups set linkedin = 'https://' || regexp_replace(btrim(linkedin), '^/+', '')
  where linkedin is not null
    and (btrim(linkedin) !~* '^[a-z][a-z0-9+.-]*:' or btrim(linkedin) ~* '^[a-z0-9.-]+:[0-9]+($|[/?#])')
    and btrim(linkedin) !~* '^https?://'
    and length('https://' || regexp_replace(btrim(linkedin), '^/+', '')) <= 300;
  if not exists (select 1 from pg_constraint where conname = 'signups_linkedin_web' and conrelid = 'public.signups'::regclass) then
    select count(*) into left_over from public.signups where linkedin is not null and linkedin !~* '^https?://';
    if left_over = 0 then
      alter table public.signups add constraint signups_linkedin_web check (linkedin is null or linkedin ~* '^https?://');
    else
      raise notice 'signups_linkedin_web not added: % sign-up(s) with a non-web link to fix by hand first', left_over;
    end if;
  end if;
end $m$;
