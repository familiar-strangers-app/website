-- Account deletion works for every member, and only through the safe path (11 Dec 2026).
-- Found by the code review (report 02, findings 5 and 6). Deleting the sign-in user cascades to the profile, and
-- two of the profile's own foreign keys then stopped it:
--   * email_consents.profile_id was ON DELETE CASCADE, but the table's append-only trigger refuses every delete.
--     Every join-form sign-up has consent rows, so nearly every member was stuck.
--   * businesses.created_by was NOT NULL with ON DELETE SET NULL, so anyone who had created a business was stuck.
-- And a member could delete their own profile row straight from the table, skipping prepare_account_delete.
--
-- 1. Consent history outlives the account. It is the proof of what an address agreed to, so the rows stay, with the
--    email, and only the link to the profile is cleared. The trigger allows that one change, and only once the
--    profile is really gone; everything else about a row stays fixed.
-- 2. businesses.created_by may be empty. The business stays with its other admins; nobody else is written in as
--    its creator.
-- 3. Members can no longer delete from profiles. Deletion goes through the account-delete edge function only.
--
-- 4. The work-email trigger steps aside when the whole account is going. Before a work email is deleted it marks
--    that face's card as removed, so the link falls back to the personal card. During an account delete the profile
--    is already gone and the card is about to go too, so there is nothing to mark. For a member whose rows were
--    saved earlier this update was harmless, but for a member made and deleted in one transaction (every
--    rolled-back test) Postgres re-checks the card's link to the deleted profile and the delete fails (review 06,
--    finding 1). For a member who stays, removing a work email works exactly as before.
--
-- Not changed here: what else goes with a deleted member (connections, shares, hosted events; report 02,
-- finding 4). That waits for Tim's "former member" decision.

-- ---------- 1. consent rows keep the email and lose the link ----------
alter table public.email_consents
  drop constraint email_consents_profile_id_fkey,
  add constraint email_consents_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete set null;

create or replace function private.email_consents_append_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE'
     and (new.id, new.email, new.scope, new.granted, new.source, new.wording, new.created_at)
         is not distinct from (old.id, old.email, old.scope, old.granted, old.source, old.wording, old.created_at) then
    -- linking a sign-up's rows to the profile it became
    if old.profile_id is null and new.profile_id is not null then return new; end if;
    -- the account was deleted: the foreign key clears the link, the row stays
    if old.profile_id is not null and new.profile_id is null
       and not exists (select 1 from public.profiles p where p.id = old.profile_id) then return new; end if;
  end if;
  raise exception 'email_consents is append-only';
end $$;
revoke all on function private.email_consents_append_only() from public, anon, authenticated;

-- ---------- 2. a business can outlive the member who created it ----------
alter table public.businesses alter column created_by drop not null;

-- ---------- 3. no direct delete of a profile ----------
-- profiles has no table-wide grants besides this DELETE (checked in information_schema.role_table_grants).
drop policy if exists "delete own profile" on public.profiles;
revoke delete on public.profiles from authenticated, anon;

-- ---------- 4. the work-email trigger steps aside when the account is going ----------
create or replace function private.cards_for_work_email() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    insert into public.cards (profile_id, work_email_id, kind) values (NEW.profile_id, NEW.id, 'work') on conflict do nothing;
    return null;
  end if;
  if not exists (select 1 from public.profiles p where p.id = OLD.profile_id) then return OLD; end if;   -- the account is going: its cards go with it
  update public.cards set removed_at = now() where work_email_id = OLD.id;   -- before delete: mark it, the link falls back to personal
  return OLD;
end $$;
revoke all on function private.cards_for_work_email() from public, anon, authenticated;
