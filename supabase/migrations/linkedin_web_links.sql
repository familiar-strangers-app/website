-- Ticket 03: the LinkedIn link is only ever a web link. Database side.
--
-- What changes
--   * profiles.linkedin must be empty or start with http:// or https:// (any case). It's the address the card page,
--     the profile and the saved contact link to, so nothing else belongs there: no javascript:, data:, mailto: or a
--     bare "linkedin.com/in/x". The field also takes "a website or social link", so it isn't limited to linkedin.com.
--   * Rows already there that break the rule aren't rewritten: the rule is added "not valid" (new and changed rows are
--     checked, old ones left alone) and only made valid when no such row exists. Safe to run twice.
--
-- What doesn't change
--   * signups.linkedin. The join form doesn't add https:// to what's typed, so "linkedin.com/in/x" saves there today;
--     the same rule on signups would turn that join away. Left for a decision (see the ticket).
--   * Nothing a screen calls changes shape. The profile form already refuses anything that isn't a full address, and
--     trims it; a non-web full address (mailto:, javascript:) is the only save this now refuses.
do $m$
begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_linkedin_web' and conrelid = 'public.profiles'::regclass) then
    alter table public.profiles add constraint profiles_linkedin_web check (linkedin is null or linkedin ~* '^https?://') not valid;
  end if;
  if not exists (select 1 from public.profiles where linkedin is not null and linkedin !~* '^https?://') then
    alter table public.profiles validate constraint profiles_linkedin_web;
  end if;
end $m$;
