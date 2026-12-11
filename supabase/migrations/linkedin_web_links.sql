-- Ticket 03: the LinkedIn link is only ever a web link. Database side.
--
-- What changes
--   * profiles.linkedin must be empty or start with http:// or https:// (any case). It's the address the card page,
--     the profile and the saved contact link to, so nothing else belongs there: no javascript:, data:, mailto: or a
--     bare "linkedin.com/in/x". The field also takes "a website or social link", so it isn't limited to linkedin.com.
--   * signups.linkedin gets the same rule (Tim, 12 Dec). The join form now puts https:// in front of what's typed
--     with no scheme ("linkedin.com/in/x" saves as "https://linkedin.com/in/x") and refuses any other scheme. The first
--     profile form is filled from the sign-up (my_signup), so a sign-up's link that passes here passes on profiles too.
--   * Old sign-ups with no scheme are fixed up first, the way the join form now does it: spaces trimmed, leading
--     slashes dropped, https:// put in front. A web link with spaces round it is trimmed. One left blank (only spaces) becomes empty (null).
--   * Each rule is added "not valid" (new and changed rows are checked, old ones left alone) and only made valid when
--     no row breaks it. Safe to run twice.
--   * A row that still breaks it after the fix-up (a non-web scheme such as mailto: or javascript:, or a bare link so
--     long that https:// would take it past 300 characters) is left as it is, and the rule stays "not valid". Postgres
--     checks a "not valid" rule on every change to a row, so any later change to that row (approving or declining the
--     sign-up, the thank-you email's bookkeeping) is refused until its link is fixed or cleared by hand. The notice
--     this file raises gives the count; it should be 0 (see the report for staging's count).
--
-- What doesn't change
--   * Nothing a screen calls changes shape. The profile form already refuses anything that isn't a full address, and
--     trims it; a non-web full address (mailto:, javascript:) is the only save this now refuses. The join form on the
--     website before this change saved what was typed as it was, so until the new join page is live, a join with a
--     bare link ("linkedin.com/in/x") is refused.
do $m$
declare left_over int;
begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_linkedin_web' and conrelid = 'public.profiles'::regclass) then
    alter table public.profiles add constraint profiles_linkedin_web check (linkedin is null or linkedin ~* '^https?://') not valid;
  end if;
  if not exists (select 1 from public.profiles where linkedin is not null and linkedin !~* '^https?://') then
    alter table public.profiles validate constraint profiles_linkedin_web;
  end if;

  -- Sign-ups: fix up the old bare links, then the same rule
  -- (each update only touches rows it leaves passing the rule, so a second run never trips over a left-over row)
  update public.signups set linkedin = null where linkedin is not null and btrim(linkedin) = '';
  update public.signups set linkedin = btrim(linkedin) where linkedin <> btrim(linkedin) and btrim(linkedin) ~* '^https?://';
  update public.signups set linkedin = 'https://' || regexp_replace(btrim(linkedin), '^/+', '')
  where linkedin is not null and btrim(linkedin) !~* '^[a-z][a-z0-9+.-]*:'
    and length('https://' || regexp_replace(btrim(linkedin), '^/+', '')) <= 300;
  if not exists (select 1 from pg_constraint where conname = 'signups_linkedin_web' and conrelid = 'public.signups'::regclass) then
    alter table public.signups add constraint signups_linkedin_web check (linkedin is null or linkedin ~* '^https?://') not valid;
  end if;
  select count(*) into left_over from public.signups where linkedin is not null and linkedin !~* '^https?://';
  if left_over = 0 then
    alter table public.signups validate constraint signups_linkedin_web;
  else
    raise notice 'signups_linkedin_web left not valid: % sign-up(s) with a non-web link to fix by hand', left_over;
  end if;
end $m$;
