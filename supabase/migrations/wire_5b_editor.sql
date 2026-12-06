-- News wire, batch W5b: the block editor, the from-scratch builder, who gets it, downloads, sender settings (7 Dec 2026).
-- Plan: vault `App/News wire build plan.md`, section "W5b". Canvas artboards 13, 14 and 21–26. Builds on W1–W5a.
--
-- * A business's members (admins and team) open, edit and publish their own promos: imported drafts and ones built
--   from scratch in the app. Every save is checked here: block types, link addresses (http, https, mailto only),
--   pictures (the email's copied ones, or the business's own uploads in `media/b/<business>/`), groups (the
--   business's own), types and tags (from the fixed lists).
-- * Who gets it: Open (followers on or off, plus any of the business's groups, plus Everything) or Limited (only the
--   groups picked; followers off). Downloads for: any of the business's groups; for a limited promo, only groups that
--   get it. The screen starts open promos at nobody and limited ones at the promo's groups.
-- * Publishing waits on what it needs: a title, something in it, groups for a limited promo, an answer for every DISCO
--   link we couldn't check (only while "Send download links to the network" is off), and, the first time an open
--   promo would lose its download links, the "Send download links to the network?" question (admins answer it).
-- * DISCO answers are remembered per playlist; "yes" moves that link to the download slot in all of the business's
--   promos, "no" moves it back. The pipeline's own page check is recorded too, the first time a promo uses a link.
-- * Business types get one main type. The look is kept once per business and used by every promo.
-- * Audience addresses: switch Limited on or off, and make a new code (the old one stops at once).
-- * Members: limited promos leave the business page's list; "This promo isn't available" can name the sender of a
--   limited promo (wire_promo_unavailable), never its groups or contents. A builder promo's first picture is its cover.
-- New columns are on tables with no grants (functions only), so they need none.

-- ---------- tables ----------
alter table public.business_types add column if not exists main boolean not null default false;
create unique index if not exists business_types_one_main_idx on public.business_types (business_id) where main;

alter table public.wire_business_settings add column if not exists look jsonb;

alter table public.wire_promos add column if not exists sent_as text[] not null default '{}';
alter table public.wire_promos add column if not exists created_by uuid references public.profiles(id) on delete set null;
alter table public.wire_promos add column if not exists edited_at timestamptz;
alter table public.wire_promos add column if not exists edited_by uuid references public.profiles(id) on delete set null;
create index if not exists wire_promos_created_by_idx on public.wire_promos (created_by);
create index if not exists wire_promos_edited_by_idx on public.wire_promos (edited_by);

alter table public.wire_disco_playlists add column if not exists business_id uuid references public.businesses(id) on delete set null;
alter table public.wire_disco_playlists add column if not exists promo_id uuid references public.wire_promos(id) on delete set null;
alter table public.wire_disco_playlists add column if not exists label text;
create index if not exists wire_disco_playlists_business_idx on public.wire_disco_playlists (business_id);
create index if not exists wire_disco_playlists_promo_idx on public.wire_disco_playlists (promo_id);

alter table public.wire_audience_addresses add column if not exists replaces uuid references public.wire_audience_addresses(id) on delete set null;
create index if not exists wire_audience_addresses_replaces_idx on public.wire_audience_addresses (replaces);

-- ---------- helpers ----------
-- A link we'll keep: http(s) to a named host, or a plain mailto. Anything else is dropped.
create or replace function private.wire_safe_url(p text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p is null or length(p) > 2000 then null
    when p ~* '^https?://[0-9.]+([:/?#]|$)' then null
    when p ~* '^https?://[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+(:[0-9]{1,5})?([/?#][^[:space:]<>"]*)?$' then p
    when p ~* '^mailto:[^@[:space:]?<>"]+@[^@[:space:]?<>"]+$' then p
  end;
$$;

-- The remembered-answer key for a DISCO link: host and path, lower case, no query. Null for anything else.
create or replace function private.wire_disco_key(p text) returns text
language sql immutable set search_path = '' as $$
  select case when p ~* '^https?://([a-z0-9-]+\.)*disco\.ac(/|$)'
    then lower(regexp_replace(regexp_replace(p, '^https?://(www\.)?', '', 'i'), '[?#].*$', '')) end;
$$;

-- The DISCO keys a promo's tracks use (stream and download slots both).
create or replace function private.wire_disco_keys(p_blocks jsonb) returns table (key text, url text, label text)
language sql immutable set search_path = '' as $$
  select distinct on (private.wire_disco_key(v.u)) private.wire_disco_key(v.u), v.u, x->>'label'
  from jsonb_array_elements(case when jsonb_typeof(p_blocks) = 'array' then p_blocks else '[]'::jsonb end) x,
       lateral (values (x->>'stream'), (x->>'download')) v(u)
  where x->>'type' = 'track' and private.wire_disco_key(v.u) is not null
  order by private.wire_disco_key(v.u);
$$;

create or replace function private.wire_clean_runs(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare r jsonb; o jsonb := '[]'::jsonb; n int := 0;
begin
  if p is null or jsonb_typeof(p) <> 'array' then return o; end if;
  for r in select * from jsonb_array_elements(p) loop
    continue when jsonb_typeof(r) <> 'object' or coalesce(r->>'text', '') = '';
    n := n + 1;
    if n > 200 then raise exception 'bad block: too much text in one block'; end if;
    o := o || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('text', left(r->>'text', 5000), 'href', private.wire_safe_url(r->>'href'),
      'b', case when r->>'b' = 'true' then true end, 'i', case when r->>'i' = 'true' then true end)));
  end loop;
  return o;
end $$;

-- Rebuilds a promo's blocks from what's allowed, field by field; anything unknown is refused. p_images: how many
-- pictures the email had (blocks point at them by number); p_business: whose uploads a picture may use.
create or replace function private.wire_clean_blocks(p_blocks jsonb, p_business uuid, p_images int) returns jsonb
language plpgsql stable set search_path = '' as $$
declare b jsonb; o jsonb := '[]'::jsonb; ty text; nb jsonb; n int := 0; tracks int := 0; s text; d text; k int;
begin
  if p_blocks is null or jsonb_typeof(p_blocks) <> 'array' then raise exception 'bad block: not a list'; end if;
  for b in select * from jsonb_array_elements(p_blocks) loop
    n := n + 1;
    if n > 80 then raise exception 'bad block: too many blocks'; end if;
    if jsonb_typeof(b) <> 'object' then raise exception 'bad block'; end if;
    ty := b->>'type';
    if ty = 'heading' then
      nb := jsonb_build_object('type', 'heading', 'level', case when b->>'level' in ('1', '2', '3') then (b->>'level')::int else 2 end, 'runs', private.wire_clean_runs(b->'runs'));
      continue when jsonb_array_length(nb->'runs') = 0;
    elsif ty in ('text', 'quote') then
      nb := jsonb_build_object('type', ty, 'runs', private.wire_clean_runs(b->'runs'));
      continue when jsonb_array_length(nb->'runs') = 0;
      if ty = 'text' and b->>'list' = 'true' then nb := nb || '{"list": true}'::jsonb; end if;
    elsif ty = 'divider' then
      nb := '{"type": "divider"}'::jsonb;
    elsif ty = 'image' then
      if b ? 'path' then
        if p_business is null or coalesce(b->>'path', '') !~ ('^b/' || p_business::text || '/[0-9a-f-]{36}\.(webp|jpg|png)$') then raise exception 'bad block: picture'; end if;
        nb := jsonb_build_object('type', 'image', 'path', b->>'path');
      else
        k := case when coalesce(b->>'img', '') ~ '^[0-9]{1,3}$' then (b->>'img')::int end;
        if k is null or k >= coalesce(p_images, 0) then raise exception 'bad block: picture'; end if;
        nb := jsonb_build_object('type', 'image', 'img', k);
      end if;
      nb := nb || jsonb_build_object('alt', left(coalesce(b->>'alt', ''), 300));
      s := private.wire_safe_url(b->>'href');
      if s is not null then nb := nb || jsonb_build_object('href', s); end if;
    elsif ty = 'button' then
      s := private.wire_safe_url(b->>'href');
      if s is null then raise exception 'bad block: a button needs a link'; end if;
      nb := jsonb_build_object('type', 'button', 'label', left(coalesce(nullif(trim(b->>'label'), ''), s), 80), 'href', s);
    elsif ty = 'track' then
      s := private.wire_safe_url(b->>'stream'); d := private.wire_safe_url(b->>'download');
      if s like 'mailto:%' then s := null; end if;
      if d like 'mailto:%' then d := null; end if;
      if s is null and d is null then raise exception 'bad block: a track needs a link'; end if;
      tracks := tracks + 1;
      if tracks > 30 then raise exception 'bad block: too many tracks'; end if;
      nb := jsonb_build_object('type', 'track', 'label', left(coalesce(trim(b->>'label'), ''), 120),
        'provider', case when private.wire_disco_key(coalesce(s, d)) is not null then 'disco'
                         when b->>'provider' in ('spotify', 'soundcloud', 'bandcamp', 'youtube', 'vimeo', 'apple_music', 'tidal', 'deezer') then b->>'provider' end,
        'stream', s, 'download', d);
    elsif ty = 'video' then
      s := private.wire_safe_url(b->>'url');
      if s is null or s like 'mailto:%' or coalesce(b->>'provider', '') not in ('youtube', 'vimeo') then raise exception 'bad block: video'; end if;
      nb := jsonb_build_object('type', 'video', 'provider', b->>'provider', 'url', s);
      k := case when coalesce(b->>'img', '') ~ '^[0-9]{1,3}$' then (b->>'img')::int end;
      if k is not null and k < coalesce(p_images, 0) then nb := nb || jsonb_build_object('img', k); end if;
    else
      raise exception 'bad block: %', left(coalesce(ty, '?'), 20);
    end if;
    o := o || jsonb_build_array(nb);
  end loop;
  return o;
end $$;

create or replace function private.wire_clean_look(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case when p is null or jsonb_typeof(p) <> 'object' then null else jsonb_build_object(
    'colors', coalesce((select jsonb_agg('#' || lower(ltrim(c, '#'))) from (select c from jsonb_array_elements_text(case when jsonb_typeof(p->'colors') = 'array' then p->'colors' else '[]'::jsonb end) c
                        where c ~ '^#?[0-9A-Fa-f]{6}$' limit 2) z), '[]'::jsonb),
    'button_bg', case when p->>'button_bg' ~ '^#?[0-9A-Fa-f]{6}$' then '#' || lower(ltrim(p->>'button_bg', '#')) end,
    'button_text', case when p->>'button_text' ~ '^#?[0-9A-Fa-f]{6}$' then '#' || lower(ltrim(p->>'button_text', '#')) end,
    'font', case when p->>'font' ~ '^[A-Za-z0-9 ]{1,60}$' then p->>'font' end,
    'font_kind', case when p->>'font_kind' in ('sans', 'serif', 'mono', 'display') then p->>'font_kind' end,
    'button_shape', case when p->>'button_shape' in ('square', 'rounded', 'pill') then p->>'button_shape' end) end;
$$;

-- Applies the remembered DISCO answers to one promo: "yes" moves the link to the download slot (a playlist that
-- allows downloads is a download link), "no" moves it back. Links found in the email are sorted to match.
create or replace function private.wire_apply_disco(p_promo uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare bl jsonb; lk jsonb; o jsonb := '[]'::jsonb; ol jsonb := '[]'::jsonb; b jsonb; k text; ans text; changed boolean := false;
begin
  select blocks, links into bl, lk from public.wire_promos where id = p_promo;
  for b in select * from jsonb_array_elements(coalesce(bl, '[]'::jsonb)) loop
    if b->>'type' = 'track' then
      k := private.wire_disco_key(b->>'stream');
      ans := (select downloads from public.wire_disco_playlists where url_key = k);
      if k is not null and ans = 'yes' then
        b := b || jsonb_build_object('download', coalesce(nullif(b->'download', 'null'::jsonb), b->'stream'), 'stream', null); changed := true;
      else
        k := private.wire_disco_key(b->>'download');
        ans := (select downloads from public.wire_disco_playlists where url_key = k);
        if k is not null and ans = 'no' and b->>'stream' is null then
          b := b || jsonb_build_object('stream', b->'download', 'download', null); changed := true;
        end if;
      end if;
    end if;
    o := o || jsonb_build_array(b);
  end loop;
  for b in select * from jsonb_array_elements(coalesce(lk, '[]'::jsonb)) loop
    ans := (select downloads from public.wire_disco_playlists where url_key = private.wire_disco_key(b->>'url'));
    if ans = 'yes' and b->>'kind' <> 'download' then b := b || '{"kind": "download"}'::jsonb; changed := true;
    elsif ans = 'no' and b->>'kind' = 'download' and private.wire_disco_key(b->>'url') is not null then b := b || '{"kind": "stream"}'::jsonb; changed := true;
    end if;
    ol := ol || jsonb_build_array(b);
  end loop;
  if changed then update public.wire_promos set blocks = o, links = ol, updated_at = now() where id = p_promo; end if;
end $$;

-- A new promo records what the pipeline's DISCO page check found (first answer wins) and gets the remembered answers.
create or replace function private.wire_promo_disco_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare l jsonb; k text;
begin
  for l in select * from jsonb_array_elements(coalesce(new.links, '[]'::jsonb)) loop
    k := private.wire_disco_key(l->>'url');
    if k is not null and l->'disco'->>'downloads' in ('yes', 'no') then
      insert into public.wire_disco_playlists (url_key, downloads, how, business_id, promo_id, label)
      values (k, l->'disco'->>'downloads', 'page', new.business_id, new.id, left(new.title, 200)) on conflict (url_key) do nothing;
    end if;
  end loop;
  perform private.wire_apply_disco(new.id);
  return null;
end $$;
drop trigger if exists wire_promos_disco on public.wire_promos;
create trigger wire_promos_disco after insert on public.wire_promos for each row execute function private.wire_promo_disco_trg();

-- What a draft still needs before it can go on the wire. Empty means it's ready.
create or replace function private.wire_needs(p_promo uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; s public.wire_business_settings; o jsonb := '[]'::jsonb; has_dl boolean;
begin
  select * into p from public.wire_promos where id = p_promo;
  select * into s from public.wire_business_settings where business_id = p.business_id;
  if coalesce(trim(p.title), '') = '' then o := o || '[{"kind": "title"}]'::jsonb; end if;
  if not exists (select 1 from jsonb_array_elements(p.blocks) b where b->>'type' <> 'divider') then o := o || '[{"kind": "content"}]'::jsonb; end if;
  if p.audience = 'limited' and not exists (select 1 from public.wire_promo_groups where promo_id = p.id) then o := o || '[{"kind": "groups"}]'::jsonb; end if;
  if not coalesce(s.downloads_to_network, false) then
    o := o || coalesce((select jsonb_agg(jsonb_build_object('kind', 'disco', 'key', k.key, 'url', k.url, 'label', k.label) order by k.key)
                        from private.wire_disco_keys(p.blocks) k where not exists (select 1 from public.wire_disco_playlists d where d.url_key = k.key)), '[]'::jsonb);
    has_dl := exists (select 1 from jsonb_array_elements(p.blocks) b where b->>'type' = 'track' and b->>'download' is not null)
           or exists (select 1 from jsonb_array_elements(p.links) l where l->>'kind' = 'download' and position(l->>'url' in p.blocks::text) > 0);
    if p.audience = 'open' and has_dl and s.downloads_asked_at is null and not exists (select 1 from public.wire_download_groups where promo_id = p.id) then
      o := o || jsonb_build_array(jsonb_build_object('kind', 'downloads_question', 'can_answer', private.is_biz_admin(p.business_id)));
    end if;
  end if;
  return o;
end $$;

-- The promo, if the caller is a member of its business and it hasn't been taken down.
create or replace function private.wire_promo_mine(p_promo uuid) returns public.wire_promos
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos;
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.business_id is null or not private.wire_biz_member(p.business_id) then raise exception 'not one of your promos'; end if;
  if p.state = 'taken_down' then raise exception 'taken down'; end if;
  return p;
end $$;

-- ---------- for senders: the editor and the builder ----------
-- How many people a choice of audience reaches, for "About N issues". Followers count everyone who follows, muted or not.
create or replace function public.wire_audience_count(p_business uuid, p_followers boolean, p_groups uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.wire_biz_member(p_business) then raise exception 'not a member of that business'; end if;
  return (with g as (select id from public.groups where business_id = p_business and id = any(coalesce(p_groups, '{}'))),
    people as (select profile_id from public.business_follows where business_id = p_business and coalesce(p_followers, false)
               union select gm.profile_id from public.group_members gm join g on g.id = gm.group_id)
    select jsonb_build_object('followers', (select count(*) from public.business_follows where business_id = p_business),
      'groups', coalesce((select jsonb_object_agg(g.id, (select count(*) from public.group_members where group_id = g.id)) from g), '{}'::jsonb),
      'total', (select count(*) from people)));
end $$;

-- Everything the editor shows for one promo: its blocks with both link slots, audience, tags, look, what it needs.
create or replace function public.wire_promo_edit(p_promo uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; bs public.wire_business_settings;
begin
  p := private.wire_promo_mine(p_promo);
  select * into bs from public.wire_business_settings where business_id = p.business_id;
  return jsonb_build_object(
    'id', p.id, 'state', p.state, 'came_in_as', p.came_in_as, 'title', p.title, 'summary', p.summary, 'blocks', p.blocks,
    'audience', p.audience, 'followers', p.followers, 'sent_as', to_jsonb(p.sent_as), 'created_at', p.created_at, 'published_at', p.published_at,
    'look', coalesce(bs.look, p.look), 'look_from', case when bs.look is not null then 'business' when p.look is not null then 'email' end,
    'from', (select address from public.wire_senders where id = p.sender_id),
    'arrived_at', (select received_at from public.wire_inbound where id = p.inbound_id),
    'via_address', (select jsonb_build_object('group', g.name, 'limited', a.limited) from public.wire_audience_addresses a left join public.groups g on g.id = a.group_id where a.id = p.audience_address_id),
    'groups', coalesce((select jsonb_agg(group_id) from public.wire_promo_groups where promo_id = p.id), '[]'::jsonb),
    'download_groups', coalesce((select jsonb_agg(group_id) from public.wire_download_groups where promo_id = p.id), '[]'::jsonb),
    'tags', coalesce((select jsonb_agg(jsonb_build_object('facet', facet, 'value', value, 'suggested', suggested and confirmed_by is null)) from public.wire_promo_tags where promo_id = p.id), '[]'::jsonb),
    'images', coalesce((select jsonb_agg(jsonb_build_object('position', i.position, 'path', i.path, 'width', i.width, 'height', i.height) order by i.position)
                        from public.wire_images i where i.inbound_id = p.inbound_id and i.status = 'copied'), '[]'::jsonb),
    'image_count', coalesce((select max(position) + 1 from public.wire_images where inbound_id = p.inbound_id), 0),
    'left_out_pixels', (select count(*) from public.wire_images where inbound_id = p.inbound_id and status = 'pixel'),
    'disco', coalesce((select jsonb_agg(jsonb_build_object('key', k.key, 'url', k.url, 'label', k.label, 'downloads', d.downloads, 'how', d.how))
                       from private.wire_disco_keys(p.blocks) k left join public.wire_disco_playlists d on d.url_key = k.key), '[]'::jsonb),
    'business', (select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'is_admin', private.is_biz_admin(b.id),
        'types', coalesce((select jsonb_agg(type order by not main, type) from public.business_types where business_id = b.id), '[]'::jsonb),
        'main_type', (select type from public.business_types where business_id = b.id and main),
        'downloads_to_network', coalesce(bs.downloads_to_network, false), 'downloads_asked', bs.downloads_asked_at is not null,
        'followers', (select count(*) from public.business_follows where business_id = b.id),
        'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'members', (select count(*) from public.group_members where group_id = g.id)) order by g.name)
                            from public.groups g where g.business_id = b.id), '[]'::jsonb))
      from public.businesses b where b.id = p.business_id),
    'tag_values', (select jsonb_object_agg(facet, vals) from (select facet, jsonb_agg(value order by position) vals from public.wire_tag_values group by facet) z),
    'needs', private.wire_needs(p.id));
end $$;

-- A new promo built in the app: a draft with no blocks yet, open to followers. At most 20 a day per business.
create or replace function public.wire_promo_new(p_business uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); v uuid;
begin
  if not private.wire_biz_member(p_business) then raise exception 'not a member of that business'; end if;
  if (select count(*) from public.wire_promos where business_id = p_business and came_in_as = 'builder' and created_at > now() - interval '1 day') >= 20 then
    raise exception 'slow down';
  end if;
  insert into public.wire_promos (business_id, came_in_as, created_by, state, audience, followers)
  values (p_business, 'builder', uid, 'draft', 'open', true) returning id into v;
  perform private.wire_audit('create', 'promo', v, jsonb_build_object('business', p_business));
  return v;
end $$;

-- Saves what's given (any of title, summary, blocks, sent_as, tags, audience, followers, groups, download_groups).
-- Returns what the promo still needs. Edits to a published promo show at once and are audited.
create or replace function public.wire_promo_save(p_promo uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); w public.wire_promos; v_aud text; v_groups uuid[]; v_dl uuid[]; f text; t text;
begin
  w := private.wire_promo_mine(p_promo);
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'nothing to save'; end if;
  if p ? 'title' then update public.wire_promos set title = left(trim(coalesce(p->>'title', '')), 200) where id = w.id; end if;
  if p ? 'summary' then update public.wire_promos set summary = nullif(left(trim(coalesce(p->>'summary', '')), 300), '') where id = w.id; end if;
  if p ? 'blocks' then
    update public.wire_promos set blocks = private.wire_clean_blocks(p->'blocks', w.business_id,
      coalesce((select max(position) + 1 from public.wire_images where inbound_id = w.inbound_id), 0)) where id = w.id;
    perform private.wire_apply_disco(w.id);
  end if;
  if p ? 'sent_as' then
    if jsonb_typeof(p->'sent_as') <> 'array' or exists (select 1 from jsonb_array_elements_text(p->'sent_as') x
        where not exists (select 1 from public.business_types bt where bt.business_id = w.business_id and bt.type = x)) then
      raise exception 'sent as: not one of this business''s types';
    end if;
    update public.wire_promos set sent_as = (select coalesce(array_agg(distinct x), '{}') from jsonb_array_elements_text(p->'sent_as') x) where id = w.id;
  end if;
  if p ? 'tags' then
    if jsonb_typeof(p->'tags') <> 'object' then raise exception 'bad tags'; end if;
    for f in select jsonb_object_keys(p->'tags') loop
      if f not in ('kind', 'genre', 'territory') or jsonb_typeof(p->'tags'->f) <> 'array' then raise exception 'bad tags'; end if;
      delete from public.wire_promo_tags where promo_id = w.id and facet = f;
      for t in select distinct x from jsonb_array_elements_text(p->'tags'->f) x loop
        if not exists (select 1 from public.wire_tag_values where facet = f and value = t) then raise exception 'unknown tag'; end if;
        insert into public.wire_promo_tags (promo_id, facet, value, suggested, confirmed_by) values (w.id, f, t, false, uid);
      end loop;
    end loop;
  end if;

  -- who gets it
  v_aud := case when p ? 'audience' then p->>'audience' else w.audience end;
  if v_aud not in ('open', 'limited') then raise exception 'bad audience'; end if;
  if p ? 'groups' then
    if jsonb_typeof(p->'groups') <> 'array' then raise exception 'bad groups'; end if;
    select coalesce(array_agg(distinct x::uuid), '{}') into v_groups from jsonb_array_elements_text(p->'groups') x;
    if exists (select 1 from unnest(v_groups) g where not exists (select 1 from public.groups where id = g and business_id = w.business_id)) then raise exception 'not one of this business''s groups'; end if;
    delete from public.wire_promo_groups where promo_id = w.id and not (group_id = any(v_groups));
    insert into public.wire_promo_groups (promo_id, group_id) select w.id, g from unnest(v_groups) g on conflict do nothing;
  end if;
  if p ? 'download_groups' then
    if jsonb_typeof(p->'download_groups') <> 'array' then raise exception 'bad groups'; end if;
    select coalesce(array_agg(distinct x::uuid), '{}') into v_dl from jsonb_array_elements_text(p->'download_groups') x;
    if exists (select 1 from unnest(v_dl) g where not exists (select 1 from public.groups where id = g and business_id = w.business_id)) then raise exception 'not one of this business''s groups'; end if;
    delete from public.wire_download_groups where promo_id = w.id and not (group_id = any(v_dl));
    insert into public.wire_download_groups (promo_id, group_id) select w.id, g from unnest(v_dl) g on conflict do nothing;
  end if;
  update public.wire_promos set audience = v_aud,
    followers = case when v_aud = 'limited' then false when p ? 'followers' then coalesce((p->>'followers')::boolean, true) else followers end,
    edited_at = now(), edited_by = uid, updated_at = now()
  where id = w.id;
  -- a limited promo's downloads only go to groups that get it
  if v_aud = 'limited' then
    delete from public.wire_download_groups dg where dg.promo_id = w.id and not exists (select 1 from public.wire_promo_groups pg where pg.promo_id = w.id and pg.group_id = dg.group_id);
  end if;
  if w.state in ('published', 'unclaimed') then
    perform private.wire_audit('edit', 'promo', w.id, jsonb_build_object('fields', (select jsonb_agg(k) from jsonb_object_keys(p) k)));
  end if;
  return jsonb_build_object('needs', private.wire_needs(w.id));
end $$;

-- "Put it on the wire". Returns {published: true}, or {published: false, needs: [...]} for the screen to ask.
create or replace function public.wire_promo_publish(p_promo uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare w public.wire_promos; n jsonb;
begin
  w := private.wire_promo_mine(p_promo);
  if w.state = 'published' then return jsonb_build_object('published', true); end if;
  if w.state <> 'draft' then raise exception 'can''t publish this one'; end if;
  n := private.wire_needs(w.id);
  if jsonb_array_length(n) > 0 then return jsonb_build_object('published', false, 'needs', n); end if;
  update public.wire_promos set state = 'published', published_at = coalesce(published_at, now()), published_by = (select auth.uid()), updated_at = now() where id = w.id;
  perform private.wire_audit('publish', 'promo', w.id, jsonb_build_object('by', 'business'));
  return jsonb_build_object('published', true);
end $$;

-- The business takes a promo off the wire (or throws away a draft). Final: only Tim can bring one back.
create or replace function public.wire_promo_withdraw(p_promo uuid, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.wire_promos;
begin
  w := private.wire_promo_mine(p_promo);
  update public.wire_promos set state = 'taken_down', taken_down_at = now(), taken_down_by = (select auth.uid()),
    taken_down_reason = left(coalesce(nullif(trim(p_reason), ''), 'withdrawn by the business'), 300), updated_at = now()
  where id = w.id;
  perform private.wire_audit('take_down', 'promo', w.id, jsonb_build_object('by', 'business', 'was', w.state));
end $$;

-- The business's own promos by state (draft or published), newest first, with what each draft still needs.
create or replace function public.wire_my_promos(p_business uuid, p_state text default 'draft', p_limit int default 20, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.wire_biz_member(p_business) then raise exception 'not a member of that business'; end if;
  if p_state not in ('draft', 'published') then raise exception 'bad state'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'title', q.title, 'state', q.state, 'came_in_as', q.came_in_as, 'audience', q.audience,
      'created_at', q.created_at, 'published_at', q.published_at, 'needs', case when q.state = 'draft' then jsonb_array_length(private.wire_needs(q.id)) else 0 end)
      order by coalesce(q.published_at, q.created_at) desc)
    from (select * from public.wire_promos where business_id = p_business and state = p_state
          order by coalesce(published_at, created_at) desc limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) q), '[]'::jsonb);
end $$;

-- "Does this playlist allow downloads?" Any member of the business answers, for a playlist in one of its promos.
-- Remembered for the playlist, and applied to all of the business's promos that use it.
create or replace function public.wire_disco_answer(p_business uuid, p_key text, p_downloads boolean, p_promo uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare d public.wire_disco_playlists; q uuid; lbl text;
begin
  if not private.wire_biz_member(p_business) then raise exception 'not a member of that business'; end if;
  if p_downloads is null then raise exception 'yes or no'; end if;
  if not exists (select 1 from public.wire_promos x, private.wire_disco_keys(x.blocks) k where x.business_id = p_business and x.state <> 'taken_down' and k.key = p_key) then
    raise exception 'not one of your playlists';
  end if;
  select * into d from public.wire_disco_playlists where url_key = p_key;
  if d.business_id is not null and d.business_id <> p_business and d.how = 'sender' then raise exception 'another business answered for this playlist'; end if;
  select title into lbl from public.wire_promos where id = p_promo and business_id = p_business;
  insert into public.wire_disco_playlists (url_key, downloads, how, decided_by, decided_at, business_id, promo_id, label)
  values (p_key, case when p_downloads then 'yes' else 'no' end, 'sender', (select auth.uid()), now(), p_business,
          case when lbl is not null then p_promo end, left(lbl, 200))
  on conflict (url_key) do update set downloads = excluded.downloads, how = 'sender', decided_by = excluded.decided_by, decided_at = now(),
    business_id = excluded.business_id, promo_id = coalesce(public.wire_disco_playlists.promo_id, excluded.promo_id),
    label = coalesce(public.wire_disco_playlists.label, excluded.label);
  perform private.wire_audit('disco_answer', 'business', p_business, jsonb_build_object('key', p_key, 'downloads', p_downloads));
  for q in select distinct x.id from public.wire_promos x, private.wire_disco_keys(x.blocks) k where x.business_id = p_business and x.state <> 'taken_down' and k.key = p_key loop
    perform private.wire_apply_disco(q);
  end loop;
end $$;

-- ---------- business settings (artboard 25) ----------
-- Same keys as before (the live screen reads them), plus the main type, the look, DISCO answers and group sizes.
create or replace function public.business_wire_settings(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  return jsonb_build_object(
    'types', coalesce((select jsonb_agg(type order by type) from public.business_types where business_id = p_business), '[]'::jsonb),
    'main_type', (select type from public.business_types where business_id = p_business and main),
    'downloads_to_network', coalesce((select downloads_to_network from public.wire_business_settings where business_id = p_business), false),
    'look', (select look from public.wire_business_settings where business_id = p_business),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'members', (select count(*) from public.group_members where group_id = g.id)) order by g.name)
                        from public.groups g where g.business_id = p_business), '[]'::jsonb),
    'addresses', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'address', 'send-it-to+' || a.code || '@in.familiarstrangers.org',
        'group_id', a.group_id, 'group', g.name, 'limited', a.limited, 'off', a.off_at is not null, 'created_at', a.created_at, 'replaces', a.replaces)
        order by a.off_at nulls first, a.created_at desc)
      from public.wire_audience_addresses a left join public.groups g on g.id = a.group_id where a.business_id = p_business), '[]'::jsonb),
    'disco', coalesce((select jsonb_agg(jsonb_build_object('key', d.url_key, 'downloads', d.downloads, 'how', d.how, 'label', d.label, 'at', d.decided_at) order by d.decided_at desc)
      from public.wire_disco_playlists d
      where d.business_id = p_business
         or d.url_key in (select k.key from public.wire_promos x, private.wire_disco_keys(x.blocks) k where x.business_id = p_business and x.state <> 'taken_down')), '[]'::jsonb));
end $$;

-- Types, with one main type (artboard 25). p_main null keeps the current main type if it's still picked.
drop function if exists public.business_types_set(uuid, text[]);
create or replace function public.business_types_set(p_business uuid, p_types text[], p_main text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare m text;
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  if p_main is not null and not (p_main = any(coalesce(p_types, '{}'))) then raise exception 'the main type has to be one of the types'; end if;
  delete from public.business_types where business_id = p_business and not (type = any(coalesce(p_types, '{}')));
  insert into public.business_types (business_id, type) select p_business, t from unnest(coalesce(p_types, '{}')) t on conflict do nothing;
  m := coalesce(p_main, (select type from public.business_types where business_id = p_business and main));
  update public.business_types set main = false where business_id = p_business and main and type is distinct from m;
  update public.business_types set main = true where business_id = p_business and type = m and not main;
  -- "Sent as" on drafts can only use types the business still has
  update public.wire_promos set sent_as = array(select x from unnest(sent_as) x where x = any(coalesce(p_types, '{}')))
  where business_id = p_business and state = 'draft' and not (sent_as <@ coalesce(p_types, '{}'));
  perform private.wire_audit('types', 'business', p_business, jsonb_build_object('types', to_jsonb(p_types), 'main', m));
end $$;

-- The business's look, used by every promo it sends. Null goes back to the look read from each email.
create or replace function public.business_wire_set_look(p_business uuid, p_look jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare l jsonb := private.wire_clean_look(p_look);
begin
  if not private.wire_biz_member(p_business) then raise exception 'not a member of that business'; end if;
  insert into public.wire_business_settings (business_id, look, updated_by, updated_at) values (p_business, l, (select auth.uid()), now())
  on conflict (business_id) do update set look = excluded.look, updated_by = excluded.updated_by, updated_at = now();
  perform private.wire_audit('look', 'business', p_business, l);
  return l;
end $$;

create or replace function public.business_audience_address_set(p_id uuid, p_limited boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare b uuid;
begin
  select business_id into b from public.wire_audience_addresses where id = p_id;
  if b is null or not private.is_biz_admin(b) then raise exception 'not an admin of that business'; end if;
  if p_limited is null then raise exception 'on or off'; end if;
  update public.wire_audience_addresses set limited = p_limited where id = p_id and off_at is null;
  perform private.wire_audit('address_limited', 'business', b, jsonb_build_object('address', p_id, 'limited', p_limited));
end $$;

-- "Make a new code": the old address stops at once; the new one goes to the same group, limited the same way.
create or replace function public.business_audience_address_new_code(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a public.wire_audience_addresses; r jsonb;
begin
  select * into a from public.wire_audience_addresses where id = p_id;
  if a.id is null or not private.is_biz_admin(a.business_id) then raise exception 'not an admin of that business'; end if;
  if a.off_at is not null then raise exception 'that address is switched off'; end if;
  perform public.business_audience_address_off(p_id);
  r := public.business_audience_address_new(a.business_id, a.group_id, a.limited);
  update public.wire_audience_addresses set replaces = p_id where id = (r->>'id')::uuid;
  return r;
end $$;

-- ---------- for members ----------
-- The promo as this member may see it (W3), now with the business's look in place of the email's.
create or replace function private.wire_view(p_promo uuid, p_viewer uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; dl boolean; dls text[]; b jsonb; out_blocks jsonb := '[]'::jsonb; runs jsonb; r jsonb; nb jsonb;
begin
  select * into p from public.wire_promos where id = p_promo;
  dl := private.wire_downloads_ok(p_promo, p_viewer);
  select coalesce(array_agg(x->>'url'), '{}') into dls from jsonb_array_elements(p.links) x where x->>'kind' = 'download';
  select dls || coalesce(array_agg(x->>'download'), '{}') into dls from jsonb_array_elements(p.blocks) x where x->>'type' = 'track' and x->>'download' is not null;
  for b in select * from jsonb_array_elements(p.blocks) loop
    if not dl then
      if b->>'type' = 'track' then
        if b->>'stream' is null then continue; end if;
        b := b || '{"download": null}'::jsonb;
      elsif b->>'type' = 'button' and b->>'href' = any(dls) then continue;
      elsif b->>'type' = 'image' and b->>'href' = any(dls) then b := b - 'href';
      elsif b ? 'runs' then
        runs := '[]'::jsonb;
        for r in select * from jsonb_array_elements(b->'runs') loop
          runs := runs || jsonb_build_array(case when r->>'href' = any(dls) then r - 'href' else r end);
        end loop;
        b := jsonb_set(b, '{runs}', runs);
      end if;
    end if;
    out_blocks := out_blocks || jsonb_build_array(b);
  end loop;
  select jsonb_build_object(
    'id', p.id, 'title', p.title, 'summary', p.summary, 'blocks', out_blocks,
    'look', coalesce((select look from public.wire_business_settings where business_id = p.business_id), p.look),
    'audience', p.audience, 'published_at', p.published_at,
    'downloads', dl, 'can_share', p.audience = 'open',
    'business', (select jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'logo_path', bz.logo_path) from public.businesses bz where bz.id = p.business_id),
    'sender_name', case when p.business_id is null then (select coalesce(s.display_name, split_part(s.address, '@', 2)) from public.wire_senders s where s.id = p.sender_id) end,
    'images', (select coalesce(jsonb_agg(jsonb_build_object('position', i.position, 'path', i.path, 'width', i.width, 'height', i.height) order by i.position), '[]'::jsonb)
               from public.wire_images i where i.inbound_id = p.inbound_id and i.status = 'copied'),
    'also_from', (select coalesce(jsonb_agg(distinct coalesce(bz.name, s.display_name, split_part(s.address, '@', 2))), '[]'::jsonb)
                  from public.wire_promos q left join public.businesses bz on bz.id = q.business_id left join public.wire_senders s on s.id = q.sender_id
                  where q.dup_group_id = p.dup_group_id and q.id <> p.id and q.state in ('published', 'unclaimed')),
    'my_reaction', (select reaction from public.wire_reactions where promo_id = p.id and profile_id = p_viewer),
    'newcomer', p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed') and q.published_at <= p.published_at) <= 5)
  into nb;
  return nb;
end $$;

-- The card for lists (W3); a promo built in the app uses its first uploaded picture as the cover.
create or replace function private.wire_card(p_promo uuid, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'title', p.title, 'summary', p.summary, 'published_at', p.published_at, 'audience', p.audience,
    'business', (select jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'logo_path', bz.logo_path) from public.businesses bz where bz.id = p.business_id),
    'sender_name', case when p.business_id is null then (select coalesce(s.display_name, split_part(s.address, '@', 2)) from public.wire_senders s where s.id = p.sender_id) end,
    'cover', coalesce(
      (select jsonb_build_object('path', i.path, 'width', i.width, 'height', i.height) from public.wire_images i where i.inbound_id = p.inbound_id and i.status = 'copied' order by i.position limit 1),
      (select jsonb_build_object('media', x->>'path') from jsonb_array_elements(p.blocks) x where x->>'type' = 'image' and x ? 'path' limit 1)),
    'my_reaction', (select reaction from public.wire_reactions where promo_id = p.id and profile_id = p_viewer),
    'newcomer', p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed') and q.published_at <= p.published_at) <= 5)
  from public.wire_promos p where p.id = p_promo;
$$;

-- A business page's promos (W4): open promos only. Limited ones never show on the business page (Tim, 6 Dec).
create or replace function public.wire_business_promos(p_business uuid, p_before timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); out jsonb := '[]'::jsonb; r record; rt record; n int := 0;
begin
  if uid is null then raise exception 'not signed in'; end if;
  for r in select id from public.wire_promos where business_id = p_business and state = 'published' and audience = 'open' and (p_before is null or published_at < p_before)
           order by published_at desc limit 300 loop
    select * into rt from private.wire_route(r.id, uid);
    continue when rt.via is null;
    perform private.wire_reached(r.id, uid, rt.via, rt.via_ref, 'business');
    out := out || jsonb_build_array(private.wire_card(r.id, uid));
    n := n + 1;
    exit when n >= 30;
  end loop;
  return out;
end $$;

-- When wire_promo comes back empty: for a published limited promo the member isn't in the groups of, the sender's
-- name and handle ("This promo isn't available", artboard 26). Nothing for anything else, and never the groups.
create or replace function public.wire_promo_unavailable(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  select * into rt from private.wire_route(p_id, uid);
  if rt.via is not null then return null; end if;
  return (select jsonb_build_object('limited', true,
            'business', (select jsonb_build_object('name', bz.name, 'handle', bz.handle) from public.businesses bz where bz.id = p.business_id))
          from public.wire_promos p where p.id = p_id and p.state in ('published', 'unclaimed') and p.audience = 'limited');
end $$;

-- ---------- who can call what ----------
revoke all on function private.wire_safe_url(text), private.wire_disco_key(text), private.wire_disco_keys(jsonb), private.wire_clean_runs(jsonb),
  private.wire_clean_blocks(jsonb, uuid, int), private.wire_clean_look(jsonb), private.wire_apply_disco(uuid), private.wire_promo_disco_trg(),
  private.wire_needs(uuid), private.wire_promo_mine(uuid) from public, anon, authenticated;
revoke all on function public.wire_audience_count(uuid, boolean, uuid[]), public.wire_promo_edit(uuid), public.wire_promo_new(uuid), public.wire_promo_save(uuid, jsonb),
  public.wire_promo_publish(uuid), public.wire_promo_withdraw(uuid, text), public.wire_my_promos(uuid, text, int, int), public.wire_disco_answer(uuid, text, boolean, uuid),
  public.business_types_set(uuid, text[], text), public.business_wire_set_look(uuid, jsonb), public.business_audience_address_set(uuid, boolean),
  public.business_audience_address_new_code(uuid), public.wire_promo_unavailable(uuid) from public, anon, authenticated;
grant execute on function public.wire_audience_count(uuid, boolean, uuid[]), public.wire_promo_edit(uuid), public.wire_promo_new(uuid), public.wire_promo_save(uuid, jsonb),
  public.wire_promo_publish(uuid), public.wire_promo_withdraw(uuid, text), public.wire_my_promos(uuid, text, int, int), public.wire_disco_answer(uuid, text, boolean, uuid),
  public.business_types_set(uuid, text[], text), public.business_wire_set_look(uuid, jsonb), public.business_audience_address_set(uuid, boolean),
  public.business_audience_address_new_code(uuid), public.wire_promo_unavailable(uuid) to authenticated;
