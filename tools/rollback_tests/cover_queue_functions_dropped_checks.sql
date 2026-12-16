-- Checks for 20261216103318_cover_queue_functions_dropped.sql (review fixes, ticket 60 step 2): the News wire's cover
-- reminder queue (wire_cover_reminders_due, wire_cover_reminder_sent, wire_cover_reminder_retry) is gone, and nothing
-- that stays named them. What the tick does in the app is proved by tries_forget_cover_in_app_checks.sql; here only
-- that it still runs with the three gone.
-- Covered: the three signatures and any function of those names in any schema are gone; no function body in public or
-- private names them; the tick runs (a week ten weeks ahead, weekly on, rolled back); job_health answers;
-- private.email_ref still knows cover_reminder (old ledger rows); the migration a second time changes nothing.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: cur date; f date; j jsonb; n int; x text;

  -- 1. the three signatures, and no function of those names anywhere
  begin
    if to_regprocedure('public.wire_cover_reminders_due(integer)') is null
       and to_regprocedure('public.wire_cover_reminder_sent(date,text,uuid,text)') is null
       and to_regprocedure('public.wire_cover_reminder_retry(date,text,uuid)') is null
    then ok := ok + 1; else problems := problems || 'a cover queue signature is still there'::text; end if;
    select count(*) into n from pg_proc where proname in ('wire_cover_reminders_due', 'wire_cover_reminder_sent', 'wire_cover_reminder_retry');
    if n = 0 then ok := ok + 1; else problems := problems || ('functions of the cover queue''s names left: ' || n)::text; end if;
  exception when others then problems := problems || ('gone: ' || sqlerrm); end;

  -- 2. no function body in public or private names any of them
  begin
    select count(*) into n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where s.nspname in ('public', 'private') and p.prosrc ~ 'wire_cover_reminder(s_due|_sent|_retry)';
    if n = 0 then ok := ok + 1; else problems := problems || ('function bodies still naming the cover queue: ' || n)::text; end if;
  exception when others then problems := problems || ('bodies: ' || sqlerrm); end;

  -- 3. the tick still runs with them gone: ten weeks ahead, weekly on, Saturday 10:05 (rolled back)
  begin
    cur := private.wire_cover_week(now()); f := cur + 70;
    update public.wire_settings set weekly_on = true, weekly_from = cur - 7 where id;
    j := private.wire_cover_tick(private.wire_akl(f - 2) + interval '10 hours 5 minutes');
    if j ? 'reminded' and j ? 'week' then ok := ok + 1; else problems := problems || ('the tick answered oddly: ' || coalesce(j::text, 'null'))::text; end if;
  exception when others then problems := problems || ('tick: ' || sqlerrm); end;

  -- 4. job_health answers
  begin
    j := public.job_health();
    if j ? 'ok' and j ? 'problems' then ok := ok + 1; else problems := problems || 'job_health gave no ok or problems'::text; end if;
  exception when others then problems := problems || ('job_health: ' || sqlerrm); end;

  -- 5. cover_reminder stays a kind of the ledger (rows from before live up to 30 days)
  begin
    x := private.email_ref('cover_reminder', jsonb_build_object('p_week', '2099-01-05'::date, 'p_kind', 'saturday', 'p_profile', '00000000-0000-4000-8000-000000000000'::uuid));
    if x = '2099-01-05:saturday:00000000-0000-4000-8000-000000000000' and private.email_kind_fn('cover_reminder') = 'emails'
    then ok := ok + 1; else problems := problems || 'email_ref no longer knows cover_reminder'::text; end if;
  exception when others then problems := problems || ('email_ref: ' || sqlerrm); end;

  -- 6. the migration a second time: nothing to drop, no error, still gone
  begin
-- migration again
    if to_regprocedure('public.wire_cover_reminders_due(integer)') is null then ok := ok + 1;
    else problems := problems || 'the second run brought the queue back'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;
