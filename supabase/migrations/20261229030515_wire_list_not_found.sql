-- An emailed wire we can't place is held (new look, ticket 124 part 1). Two ways:
--   its address names a list we can't find: no such code, a code switched off, another business's code, a sender with
--   no business, a list since deleted; or
--   none of our addresses is in its To line, so nothing says who it was meant for (Tim, 29 Dec 2026).
-- Held means: a draft, limited, followers off, no list picked, with wire_promos.list_missing_at saying when. Nobody gets
-- it until someone on the business's team picks who does. The tag it came with stays on wire_inbound.plus_tag.
-- Each function below is the live one with only what this needs changed; create or replace keeps its grants.
-- No row is updated.

-- When the wire was held. Set once, when the wire is made, and never cleared. The wire tables have no grants to members
-- (functions only), so the column needs none.
alter table public.wire_promos add column if not exists list_missing_at timestamptz;
comment on column public.wire_promos.list_missing_at is 'When this wire was made and held, because its email named a list we could not find or had none of our addresses in To. A record: never cleared.';

-- Is this one of our addresses, and what is its tag? Ours is send-it-to, with or without +<tag>, at familiarstrangers.org
-- or in.familiarstrangers.org, bare or as "Name <address>", whatever the case. tag is null with no plus, '' with nothing
-- after it. The one place that says so.
create or replace function private.wire_our_address(p_address text, out ours boolean, out tag text)
language plpgsql immutable security definer set search_path = '' as $$
declare m text[];
begin
  m := regexp_match(lower(p_address), '(?:^|<)\s*send-it-to(\+[^@<>]*)?@(?:in\.)?familiarstrangers\.org\s*>?\s*$');
  ours := m is not null;
  tag := substr(m[1], 2);
end $$;

-- Is it held now? Picking a list, or choosing open, ends it. Everything that asks, asks here.
create or replace function private.wire_held(p_promo uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.wire_promos p where p.id = p_promo and p.list_missing_at is not null and p.audience = 'limited'
    and not exists (select 1 from public.wire_promo_lists l where l.promo_id = p.id));
$$;

-- Why a draft, or one since taken down, is held: 'list' (a tag came and matched nothing), 'address' (none of our
-- addresses was in To), or null when it isn't held. App admin
-- offers no Publish while it says anything.
create or replace function private.wire_held_why(p_promo uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when w.id is not null and w.plus_tag is null then 'address' else 'list' end
  from public.wire_promos p left join public.wire_inbound w on w.id = p.inbound_id
  where p.id = p_promo and p.state in ('draft', 'taken_down') and private.wire_held(p.id);
$$;
revoke all on function private.wire_our_address(text), private.wire_held(uuid), private.wire_held_why(uuid) from public, anon, authenticated;

-- An email arrives. The tag comes from the first address of ours that has one, in the order given.
CREATE OR REPLACE FUNCTION public.wire_inbound_record(p_resend_id text, p_to text[], p_from text, p_subject text, p_message_id text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid; tag text;
begin
  if coalesce(p_resend_id, '') = '' then raise exception 'no id'; end if;
  select o.tag into tag from unnest(coalesce(p_to, '{}')) with ordinality a(t, n), lateral private.wire_our_address(a.t) o
  where o.tag is not null order by a.n limit 1;
  insert into public.wire_inbound (resend_id, to_addresses, plus_tag, from_address, subject, message_id)
  values (p_resend_id, coalesce(p_to, '{}'), left(tag, 80), lower(left(p_from, 320)), left(p_subject, 500), left(p_message_id, 500))
  on conflict (resend_id) do nothing
  returning id into v_id;
  return coalesce(v_id, (select id from public.wire_inbound where resend_id = p_resend_id));
end $function$;

-- The wire made from an email. A tag that matched no list address, or no address of ours in To, makes it a
-- held draft, whatever state was asked for.
CREATE OR REPLACE FUNCTION private.wire_make_promo(p_inbound uuid, p_state text, p_by uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare w public.wire_inbound; s public.wire_senders; a public.wire_audience_addresses; v_id uuid; v_dup uuid;
  v_missing boolean; v_state text := p_state;
begin
  select * into w from public.wire_inbound where id = p_inbound;
  select * into s from public.wire_senders where id = w.sender_id;
  select id into v_id from public.wire_promos where inbound_id = p_inbound;
  if v_id is not null then return v_id; end if;
  if w.plus_tag is not null and s.business_id is not null then
    select * into a from public.wire_audience_addresses where code = w.plus_tag and business_id = s.business_id and off_at is null;
  end if;
  v_missing := a.id is null and (w.plus_tag is not null
    or not exists (select 1 from unnest(w.to_addresses) t, lateral private.wire_our_address(t) o where o.ours));
  if v_missing then v_state := 'draft'; end if;
  select coalesce(p.dup_group_id, p.id) into v_dup from public.wire_promos p left join public.wire_inbound i on i.id = p.inbound_id
  where p.created_at > now() - interval '21 days'
    and ((w.text_hash is not null and p.text_hash = w.text_hash) or (w.message_id is not null and i.message_id = w.message_id))
  order by p.created_at limit 1;
  insert into public.wire_promos (business_id, sender_id, inbound_id, came_in_as, forwarded_by, state, title, summary, blocks, links, look, text_hash,
      audience, followers, audience_address_id, dup_group_id, published_at, published_by, list_missing_at)
  values (s.business_id, s.id, w.id, case when w.forward is not null then 'forward' else 'email' end, w.forwarded_by, v_state,
      left(coalesce(w.parsed->>'title', w.subject, ''), 200), left(w.parsed->>'summary', 300),
      coalesce(w.parsed->'blocks', '[]'::jsonb), coalesce(w.parsed->'links', '[]'::jsonb), w.parsed->'look', w.text_hash,
      case when v_missing or (a.id is not null and a.limited) then 'limited' else 'open' end, not v_missing, a.id, v_dup,
      case when v_state in ('published', 'unclaimed') then now() end, case when v_state in ('published', 'unclaimed') then p_by end,
      case when v_missing then now() end)
  returning id into v_id;
  if v_dup is null then update public.wire_promos set dup_group_id = v_id where id = v_id; end if;
  if a.id is not null then
    insert into public.wire_promo_lists (promo_id, list_id) values (v_id, a.list_id) on conflict do nothing;
    insert into public.wire_download_lists (promo_id, list_id) values (v_id, a.list_id) on conflict do nothing;
  end if;
  return v_id;
end $function$;

-- The email has been read. Its own To line can name an address of ours that the notice of it didn't, so a tag not found
-- then is looked for again here. The record of a remembered sender's wire says the state the wire really has.
CREATE OR REPLACE FUNCTION public.wire_inbound_parsed(p_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  w public.wire_inbound;
  v_from text := lower(trim(p->>'from_address'));
  v_real text; v_real_name text; v_member uuid; v_sender public.wire_senders; v_pen text; v_recent integer;
  v_fwd jsonb := nullif(p->'forward', 'null'::jsonb);
  v_check text := coalesce(p->'checks'->>'result', 'unknown');
  img text; k integer := 0; v_promo uuid; v_state text;
begin
  select * into w from public.wire_inbound where id = p_id for update;
  if w.id is null or w.status <> 'working' then return jsonb_build_object('skipped', true); end if;
  update public.wire_inbound set
    from_address = v_from, from_name = left(p->>'from_name', 200), subject = left(p->>'subject', 500), message_id = left(p->>'message_id', 500),
    to_addresses = coalesce((select array_agg(left(lower(x), 320)) from jsonb_array_elements_text(p->'to') x), to_addresses),
    plus_tag = coalesce(plus_tag, (select left(o.tag, 80) from jsonb_array_elements_text(p->'to') with ordinality a(t, n), lateral private.wire_our_address(a.t) o
      where o.tag is not null order by a.n limit 1)),
    raw_path = p->>'raw_path', raw_bytes = (p->>'raw_bytes')::integer, checks = p->'checks', check_result = v_check
  where id = p_id;
  if coalesce(p->>'ignored', '') <> '' then
    update public.wire_inbound set status = 'ignored', ignored_reason = left(p->>'ignored', 100), claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;
  select u.id into v_member from auth.users u where lower(u.email) = v_from limit 1;
  if v_member is null then select we.profile_id into v_member from public.work_emails we where lower(we.email) = v_from limit 1; end if;
  if v_fwd is not null and coalesce(v_fwd->>'from_address', '') like '%@%' then
    v_real := lower(v_fwd->>'from_address'); v_real_name := v_fwd->>'from_name';
  else
    v_fwd := null; v_real := v_from; v_real_name := p->>'from_name';
  end if;
  if coalesce(v_real, '') not like '%@%' then
    update public.wire_inbound set status = 'failed', error = 'no sender address', claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'failed');
  end if;
  insert into public.wire_senders as s (address, domain, display_name, sends, brought_in_by, brought_in_via, brought_in_at, profile_id)
  values (v_real, split_part(v_real, '@', 2), nullif(left(v_real_name, 200), ''), 0,
          case when v_fwd is not null then v_member end, case when v_fwd is not null then 'forward' else 'sent' end, now(),
          case when v_fwd is null then v_member end)
  on conflict (address) do update set last_seen_at = now(), display_name = coalesce(s.display_name, excluded.display_name)
  returning * into v_sender;
  if v_sender.status = 'blocked' then
    update public.wire_inbound set status = 'ignored', ignored_reason = 'blocked sender', sender_id = v_sender.id, claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;
  select count(*) into v_recent from public.wire_inbound where sender_id = v_sender.id and received_at > now() - interval '1 day' and status <> 'ignored';
  if v_recent >= 50 then
    update public.wire_inbound set status = 'ignored', ignored_reason = 'too many in a day', sender_id = v_sender.id, claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;
  update public.wire_senders set sends = sends + 1, last_seen_at = now() where id = v_sender.id;
  v_pen := case when v_fwd is not null then 'forward'
                when v_check <> 'pass' then 'failed_check'
                when v_sender.status = 'remembered' then null
                else 'unknown' end;
  update public.wire_inbound set
    status = 'parsed', claimed_at = null, error = null, sender_id = v_sender.id,
    forwarded_by = case when v_fwd is not null then v_member end, forward = v_fwd,
    parsed = p->'parsed', text_hash = left(p->>'text_hash', 128), pen = v_pen,
    pen_state = case when v_pen is null then 'approved' else 'waiting' end
  where id = p_id;
  for img in select x from jsonb_array_elements_text(coalesce(p->'images', '[]'::jsonb)) x loop
    insert into public.wire_images (inbound_id, position, source) values (p_id, k, left(img, 4000)) on conflict do nothing;
    k := k + 1;
    exit when k >= 30;
  end loop;
  if v_pen is null then
    v_state := case when (select auto_publish from public.wire_settings where id) then case when v_sender.business_id is not null then 'published' else 'unclaimed' end else 'draft' end;
    v_promo := private.wire_make_promo(p_id, v_state, null);
    select state into v_state from public.wire_promos where id = v_promo;
    perform private.wire_audit('auto_' || v_state, 'promo', v_promo, jsonb_build_object('inbound', p_id));
  end if;
  return jsonb_build_object('status', 'parsed', 'pen', v_pen, 'sender', v_sender.id, 'images', k, 'promo', v_promo);
end $function$;

-- An FS app owner's decision. The answer and the record say the state the wire really has.
CREATE OR REPLACE FUNCTION public.admin_wire_decide(p_id uuid, p_action text, p_business uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare w public.wire_inbound; s public.wire_senders; v_promo uuid; v_biz uuid; v_state text; uid uuid := (select auth.uid());
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_action not in ('approve_once', 'approve_remember', 'reject', 'reject_block') then raise exception 'bad action'; end if;
  select * into w from public.wire_inbound where id = p_id for update;
  if w.id is null or w.status <> 'parsed' then raise exception 'not in the holding pen'; end if;
  select * into s from public.wire_senders where id = w.sender_id for update;
  if p_action like 'approve%' then
    if w.pen_state <> 'waiting' then raise exception 'already decided'; end if;
    if w.pen = 'forward' and s.status not in ('approved_once', 'remembered') then raise exception 'forward waits for the sender'; end if;
    if w.pen = 'failed_check' and p_action = 'approve_remember' then raise exception 'a failed check can only be approved once'; end if;
    if p_business is not null then
      if not exists (select 1 from public.businesses where id = p_business) then raise exception 'no such business'; end if;
      update public.wire_senders set business_id = p_business where id = s.id;
      perform private.wire_audit('attach_business', 'sender', s.id, jsonb_build_object('business', p_business, 'was', s.business_id));
    end if;
    v_biz := coalesce(p_business, s.business_id);
    update public.wire_senders set
      status = case when p_action = 'approve_remember' then 'remembered' when status = 'unknown' then 'approved_once' else status end,
      decided_by = uid, decided_at = now(),
      approval_email_due_at = case when p_action = 'approve_remember' and approval_email_at is null and approval_email_due_at is null and w.pen <> 'forward' then now() else approval_email_due_at end
    where id = s.id;
    update public.wire_inbound set pen_state = 'approved', decided_by = uid, decided_at = now() where id = p_id;
    v_promo := private.wire_make_promo(p_id, case when v_biz is not null then 'published' else 'unclaimed' end, uid);
    select state into v_state from public.wire_promos where id = v_promo;
    perform private.wire_audit(p_action, 'inbound', p_id, jsonb_build_object('promo', v_promo, 'sender', s.id, 'state', v_state));
    return jsonb_build_object('promo', v_promo, 'state', v_state);
  end if;
  if w.pen_state <> 'waiting' then raise exception 'already decided'; end if;
  update public.wire_inbound set pen_state = 'rejected', decided_by = uid, decided_at = now() where id = p_id;
  if p_action = 'reject_block' then
    update public.wire_senders set status = 'blocked', decided_by = uid, decided_at = now() where id = s.id;
  end if;
  perform private.wire_audit(p_action, 'inbound', p_id, jsonb_build_object('sender', s.id));
  return jsonb_build_object('rejected', true);
end $function$;

-- An FS app owner puts a draft on the wire, or a taken-down one back. Never a held one: who gets it is the business's to pick.
CREATE OR REPLACE FUNCTION public.admin_wire_publish(p_promo uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.wire_promos;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select * into p from public.wire_promos where id = p_promo for update;
  if p.id is null or p.state not in ('draft', 'taken_down') then raise exception 'not a draft'; end if;
  if private.wire_held(p.id) then raise exception 'list not found'; end if;
  update public.wire_promos set state = case when business_id is not null then 'published' else 'unclaimed' end,
    published_at = coalesce(published_at, now()), published_by = coalesce(published_by, (select auth.uid())), taken_down_at = null, taken_down_by = null, taken_down_reason = null, updated_at = now()
  where id = p_promo;
  perform private.wire_audit('publish', 'promo', p_promo, null);
end $function$;

-- The editor's read, and App admin's read of an email: both say why the wire is held, if it is:
-- the editor's for a draft, App admin's for a taken-down one too.
CREATE OR REPLACE FUNCTION public.wire_promo_edit(p_promo uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'via_address', (select jsonb_build_object('list', g.name, 'limited', a.limited) from public.wire_audience_addresses a left join public.lists g on g.id = a.list_id where a.id = p.audience_address_id),
    'lists', coalesce((select jsonb_agg(list_id) from public.wire_promo_lists where promo_id = p.id), '[]'::jsonb),
    'download_lists', coalesce((select jsonb_agg(list_id) from public.wire_download_lists where promo_id = p.id), '[]'::jsonb),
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
        'lists', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'members', (select count(*) from public.list_members where list_id = g.id)) order by g.name)
                            from public.lists g where g.business_id = b.id), '[]'::jsonb))
      from public.businesses b where b.id = p.business_id),
    'tag_values', (select jsonb_object_agg(facet, vals) from (select facet, jsonb_agg(value order by position) vals from public.wire_tag_values group by facet) z),
    'held', case when p.state = 'draft' then private.wire_held_why(p.id) end,
    'needs', private.wire_needs(p.id));
end $function$;

CREATE OR REPLACE FUNCTION private.admin_wire_item_inner(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r jsonb;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select jsonb_build_object('id', w.id, 'received_at', w.received_at, 'subject', w.subject, 'from_address', w.from_address, 'from_name', w.from_name,
      'to', w.to_addresses, 'plus_tag', w.plus_tag, 'status', w.status, 'error', w.error, 'ignored_reason', w.ignored_reason, 'pen', w.pen, 'pen_state', w.pen_state,
      'checks', private.wire_pills(w.checks), 'parsed', w.parsed, 'forward', w.forward,
      'forwarded_by', case when w.forwarded_by is not null then jsonb_build_object('id', w.forwarded_by, 'name', private.person_name(w.forwarded_by)) end,
      'sender', case when s.id is not null then jsonb_build_object('id', s.id, 'address', s.address, 'name', s.display_name, 'status', s.status, 'sends', s.sends,
          'first_seen_at', s.first_seen_at, 'brought_in_via', s.brought_in_via,
          'business', (select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) from public.businesses b where b.id = s.business_id),
          'brought_in_by', case when s.brought_in_by is not null then jsonb_build_object('id', s.brought_in_by, 'name', private.person_name(s.brought_in_by)) end) end,
      'images', (select coalesce(jsonb_agg(jsonb_build_object('position', i.position, 'status', i.status, 'path', i.path, 'width', i.width, 'height', i.height, 'error', i.error) order by i.position), '[]'::jsonb)
                 from public.wire_images i where i.inbound_id = w.id),
      'duplicates', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'received_at', d.received_at, 'from_address', d.from_address, 'subject', d.subject) order by d.received_at desc), '[]'::jsonb)
                 from (select * from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
                         and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id)) limit 10) d),
      'promo', (select jsonb_build_object('id', p.id, 'state', p.state, 'audience', p.audience, 'published_at', p.published_at, 'taken_down_reason', p.taken_down_reason,
                  'held', private.wire_held_why(p.id))
                from public.wire_promos p where p.inbound_id = w.id),
      'can', jsonb_build_object(
        'approve', w.status = 'parsed' and w.pen_state = 'waiting' and (w.pen <> 'forward' or s.status in ('approved_once', 'remembered')),
        'remember', w.status = 'parsed' and w.pen_state = 'waiting' and w.pen = 'unknown',
        'reject', w.status = 'parsed' and w.pen_state = 'waiting'),
      'has_raw', w.raw_path is not null)
  into r
  from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
  where w.id = p_id;
  return r;
end $function$;

-- The approval email says "your promo is on the News wire", so it waits while a sender's wires are all held. A sender left
-- out here is left as they are: still due, no try counted, nothing let go. It goes once a wire of theirs is on.
create or replace function public.wire_approval_emails_due(lim integer default 20)
returns table (sender_id uuid, address text, name text, title text, token text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select s.id, s.address, coalesce(s.display_name, s.domain) as nm,
             (select p.title from public.wire_promos p where p.sender_id = s.id and p.state in ('published', 'unclaimed') order by p.published_at desc limit 1) as ttl,
             s.approval_email_held_at as held
           from public.wire_senders s
           where s.approval_email_due_at <= now() and s.approval_email_at is null and s.status = 'remembered'
             and private.email_due_ok('wire_approval', s.id::text)
             and (not exists (select 1 from public.wire_promos p where p.sender_id = s.id and p.list_missing_at is not null)
                  or exists (select 1 from public.wire_promos p where p.sender_id = s.id and p.state in ('published', 'unclaimed')))
           order by s.approval_email_due_at limit lim for update of s skip locked loop
    if not private.may_send(null, r.address, null, null, 'wire_approval', 'email') then
      update public.wire_senders set approval_email_held_at = coalesce(r.held, now()),
        approval_email_due_at = case when r.held < now() - interval '3 days' then null else now() + interval '10 minutes' end
      where id = r.id;
      perform private.email_let_go('wire_approval', r.id::text);
      continue;
    end if;
    tk := private.wire_token();
    update public.wire_senders set approval_email_held_at = null, claim_token_hash = case when business_id is null then private.wire_hash(tk) end,
      claim_token_expires_at = case when business_id is null then now() + interval '30 days' end,
      approval_email_due_at = now() + interval '10 minutes' where id = r.id;
    perform private.email_try('wire_approval', r.id::text);
    sender_id := r.id; address := r.address; name := r.nm; title := r.ttl; token := tk;
    return next;
  end loop;
end $$;
