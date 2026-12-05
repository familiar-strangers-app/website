-- Batch B (design review, 6 Dec 2026): dated notes with one pinned, and rights posts with song, artist and recording.
--
-- 1. Notes. A note about a person, business or event is a dated entry in `conversations`,
--    tied to what it's about through `conversation_links`. One of them can be pinned per
--    thing, as the main note, and stays at the top. The pin lives on the link, so the same
--    note can be pinned on one contact and not on another it mentions.
alter table public.conversation_links add column if not exists pinned_at timestamptz;
create unique index if not exists conversation_links_one_pinned
  on public.conversation_links (owner, kind, target) where pinned_at is not null;
grant select (pinned_at) on public.conversation_links to authenticated;

-- Pin or unpin. Pinning one unpins whatever was pinned for that thing before.
create or replace function public.note_pin(p_conversation uuid, p_kind text, p_target uuid, p_on boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not exists (select 1 from public.conversation_links
      where conversation_id = p_conversation and kind = p_kind and target = p_target and owner = uid) then
    raise exception 'not your note';
  end if;
  update public.conversation_links set pinned_at = null
   where owner = uid and kind = p_kind and target = p_target and pinned_at is not null
     and (p_on or conversation_id = p_conversation);
  if p_on then
    update public.conversation_links set pinned_at = now()
     where conversation_id = p_conversation and kind = p_kind and target = p_target and owner = uid;
  end if;
end $$;
revoke all on function public.note_pin(uuid, text, uuid, boolean) from public, anon;
grant execute on function public.note_pin(uuid, text, uuid, boolean) to authenticated;

-- The old single notes box (on a member contact, and on a non-member contact) becomes a
-- dated, pinned entry, dated the day it was last changed, so nothing is lost. The box is
-- then emptied so it can't be copied twice. (There were none on 6 Dec; this is for safety.)
do $fold$
declare r record; cid uuid;
begin
  for r in select owner, contact, note, updated_at from public.contact_notes where nullif(trim(note), '') is not null loop
    insert into public.conversations (owner, happened_on, body, created_at, updated_at)
    values (r.owner, coalesce(r.updated_at, now())::date, r.note, coalesce(r.updated_at, now()), coalesce(r.updated_at, now()))
    returning id into cid;
    update public.conversation_links set pinned_at = null where owner = r.owner and kind = 'member' and target = r.contact;
    insert into public.conversation_links (conversation_id, owner, kind, target, pinned_at) values (cid, r.owner, 'member', r.contact, now());
    update public.contact_notes set note = null where owner = r.owner and contact = r.contact;
  end loop;
  for r in select id, owner, notes, created_at from public.offline_contacts where nullif(trim(notes), '') is not null loop
    insert into public.conversations (owner, happened_on, body, created_at, updated_at)
    values (r.owner, coalesce(r.created_at, now())::date, r.notes, now(), now())
    returning id into cid;
    update public.conversation_links set pinned_at = null where owner = r.owner and kind = 'offline' and target = r.id;
    insert into public.conversation_links (conversation_id, owner, kind, target, pinned_at) values (cid, r.owner, 'offline', r.id, now());
    update public.offline_contacts set notes = null where id = r.id;
  end loop;
end $fold$;

-- 2. Rights posts keep three fields: song, artist and recording (the version or album, so
--    the master is clear). Writers, territory or use sent by an older screen go into the
--    post's text instead of being dropped.
create or replace function public.board_post_create(p_board uuid, p_kind text, p_title text, p_body text, p_fields jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare pid uuid; f jsonb; extra text; v_body text := coalesce(p_body, '');
begin
  if not exists (select 1 from public.board_members where board_id = p_board and profile_id = auth.uid()) then raise exception 'not a member of this board'; end if;
  select coalesce(jsonb_object_agg(k, left(trim(v), 200)) filter (where nullif(trim(v), '') is not null), '{}'::jsonb) into f
  from jsonb_each_text(coalesce(p_fields, '{}'::jsonb)) e(k, v)
  where (p_kind = 'rights' and k in ('song', 'artist', 'recording'))
     or (p_kind = 'brief' and k in ('deadline', 'budget'));
  if p_kind = 'rights' then
    select string_agg(initcap(k) || ': ' || left(trim(v), 200), E'\n' order by k) into extra
    from jsonb_each_text(coalesce(p_fields, '{}'::jsonb)) e(k, v)
    where k in ('writers', 'territory', 'use') and nullif(trim(v), '') is not null;
    if extra is not null then v_body := case when v_body = '' then extra else v_body || E'\n\n' || extra end; end if;
  end if;
  insert into public.board_posts (board_id, author, kind, title, body, fields) values (p_board, auth.uid(), p_kind, trim(p_title), v_body, f)
  returning id into pid;
  insert into public.board_bells (profile_id, post_id, scope, source) values (auth.uid(), pid, 'all', 'auto');
  perform private.board_record_mentions(v_body, p_board, pid, null);
  return pid;
end $function$;

-- Existing rights posts: fold writers, territory and use into the text, keep the rest.
update public.board_posts p set
  body = case when coalesce(p.body, '') = '' then x.extra else p.body || E'\n\n' || x.extra end,
  fields = p.fields - 'writers' - 'territory' - 'use'
from (select id, string_agg(initcap(k) || ': ' || v, E'\n' order by k) as extra
      from public.board_posts, jsonb_each_text(fields) e(k, v)
      where kind = 'rights' and k in ('writers', 'territory', 'use') and nullif(trim(v), '') is not null
      group by id) x
where p.id = x.id;
