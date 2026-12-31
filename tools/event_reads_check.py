"""Checks, without a database, that everything in the database that reads events asks who may see a hidden one
(hidden events 07): a function or view in public or private, or a policy, that names an events table must ask
private.can_see_event or private.can_see_series, or be on the list below (LISTED) with the reason it needn't.

  python3 tools/event_reads_check.py                  check supabase/migrations/
  python3 tools/event_reads_check.py <folder>         check the .sql files in another folder (a scratch copy)
  python3 tools/event_reads_check.py --show <name>    print the text the check reads for one function

When it fails on something new: make it ask private.can_see_event(<event id>) or private.can_see_series(<series id>)
for the caller, or, if it needn't, add it to LISTED with one plain line saying why (this repo is public, so the line says
what the function does and nothing about how to misuse it).

Replays every file in run order and keeps the last form of each: create, drop, rename and set schema of functions and
views (inside DO blocks too), and policies as policy_uid_check.py does. Comments never count, as a read or as asking.
An entry in LISTED covers one object: a function with its argument types ('function public.x(uuid,text)', as the message
prints it), a view with its schema, a policy with its table. The same name with other arguments needs its own.
LISTED can't go stale: a name that is gone, no longer names an events table, or now asks the helper fails until it is
taken off.

What it can't check, so a review still reads these:
  - A function a file patches in place (pg_get_functiondef, replace, execute) has no full text in any file. It is read as
    its last full text plus the patches' own strings; a patch can make it need an entry, and asking the helper in a
    patch doesn't count, nor would a patch that takes the asking out be seen. They are printed under "patched in place:".
  - 20261218210000_lists_old_names_gone.sql renames functions with a loop. That one loop is known here (RENAME_LOOP);
    another one like it would not be.
  - That the helper is asked is all it sees: not that it is asked about the right event, or before every read in a body
    that has several. An entry in LISTED isn't looked at again when a later file changes that function.
  - A function that reads events only through another function, or through SQL it builds from pieces.
  - What edge functions read with the service key, triggers' own tables, and anything changed by hand on a database.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, sql_endstate, policy_uid_check

# The events tables and the columns that point at them, then the two places that hold an event's text with no check of
# their own: the event page's shared answer and the search text.
NAMES = re.compile(r'\b(events|rsvps|event_invites|guest_invites|event_organizers|event_series|series_regulars|reminders_sent|'
                   r'event_handovers|event_id|series_id|event_page_json|search_text)\b', re.I)
ASKS = re.compile(r'\bprivate\s*\.\s*can_see_(event|series)\s*\(', re.I)
HELPER = {('private.can_see_event', 'uuid'), ('private.can_see_series', 'uuid')}   # these two only, not another of the same name
RENAME_LOOP = 'lists_old_names_gone'   # its loop makes every function with "group" in its name again under "list"

LISTED = {
    'function private.activity_rollup()': 'totals of activity by month; "events" is a count column, no event is read',
    'function private.business_contact_links(uuid)': "behind functions that answer only the business's own team, who read all its events",
    'function private.can_manage_event(uuid)': "a yes or no about the caller's own rights",
    'function private.can_write_media(text)': "a yes or no about the caller's own rights to upload",
    'function private.count_days(timestamp with time zone)': "a job's totals of what members did; \"events\" is a count column of activity_monthly, no event is read",
    'function private.daily_things(date,date)': "for that job alone: who did something and when; what it hands on names an event's maker and business, never the event",
    'function public.admin_jobs()': "admins': the jobs' last answers and the emails that didn't send, by kind; names no event",
    'function public.job_health()': "the live check's: counts of jobs and emails that failed; names no event",
    'function private.message_make(text,uuid,uuid,text,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,jsonb,text,boolean,timestamp with time zone,text,bigint,uuid,uuid,uuid)': "writes a message; 'events' is a filter type, and no event is read: it keeps the id it is given",
    'function private.email_kind_fn(text)': "the email job's: which function sends a kind of email, no table read",
    'function private.email_ref(text,jsonb)': "the email job's: an email's own key made from the ids it was given",
    'function private.email_mark(text,jsonb,boolean,text,text)': "a job's, never a member's: writes only",
    'function private.email_turn_off(uuid,jsonb,text)': "writes the member's own email choices; event_invites is a column of business_follows, no event is read",
    'function private.email_turn_on(uuid,jsonb,text)': "writes the member's own email choices; event_invites is a column of business_follows, no event is read",
    'function private.event_organizer_holds(uuid,uuid,uuid)': 'a yes or no the helper itself is built on',
    'function private.event_page_json(uuid)': "the event page's answer; its two callers decide who gets it (public_event asks the helper, guest_invite_view needs the guest's own link)",
    'function private.events_hidden_night_detached()': 'a trigger on events: refuses or passes the row, returns nothing',
    'function private.fill_all_series()': "a job's, never a member's: writes only",
    'function private.fill_series(uuid)': "makes a series' nights: writes only",
    'function private.first_link_write()': 'a trigger: writes only',
    'function private.ask_accepted()': 'a trigger: notes that two people who asked and accepted met at the event kept with the ask, writes only',
    'function private.ask_accepted_event()': "a trigger: puts the event kept with an ask on the connection it became, both people's own event",
    'function private.ask_open(uuid)': "copies a waiting ask's event_id to its record, reads no event",
    'function private.connection_ended()': "a trigger: copies the ended connection's event_id, reads no event",
    'function private.connection_request_log()': "a trigger: copies an ask's event_id to its record, reads no event",
    'function private.event_on_now(uuid,uuid)': 'an event both people are at, so both are readers; for ask_by_card, which returns no event',
    'function private.help_did(text)': 'a fixed list of words; no table is read',
    'function private.holiday_notes_due()': "a job's count of events that aren't hidden; nobody is signed in",
    'function private.guest_invite_own(uuid,uuid)': 'a yes or no: was this invite sent to an address of that member; no event is read',
    'function private.invite_check_known(uuid,uuid[],uuid[])': "a verdict per person, on guests of the caller's own events or, for the team, the business's",
    'function private.list_pool(uuid)': "people the caller may put on a list, from their own events or, for the team, the business's; no event is named",
    'function private.block_before_account_goes(uuid)': "part of deleting an account: clears notes on invites and answers nothing",
    'function private.make_former_member(uuid)': 'deletes an account: writes only',
    'function private.met_by_scan(uuid,uuid,uuid)': 'notes for both that they met at an event both were at: writes only',
    'function private.may_remove_organizer(uuid,uuid)': "a yes or no about the caller's own rights",
    'function private.profiles_joined()': 'a trigger: writes only',
    'function private.reminders_claim(integer)': 'the reminder job: people going, maybe, or a regular of the series, all readers',
    'function private.rsvp_not_cancelled()': 'a trigger on rsvps: refuses or passes the row',
    'function private.search_text_sync()': 'a trigger: writes the search text; what reads it asks',
    'function private.sender_muted(uuid,text,uuid,text,boolean)': 'a yes or no for the send check; event_invites is a column of business_follows, no event is read',
    'function private.series_changed()': 'a trigger on event_series: writes only',
    'function private.signup_door_add(uuid,text,integer,jsonb,timestamp with time zone,uuid,uuid)': 'records how a sign-up came in: writes only',
    'function private.signup_doors_connect()': 'a trigger: writes only',
    'function private.signups_source()': 'a trigger: records how a sign-up came in, writes only',
    'function private.sv_businesses(uuid,text[],jsonb,text)': "searches businesses' text only, never an event's",
    'function private.team_place_end(uuid,uuid,text)': "ends a team place: deletes the person's own places on the business's hidden series, answers whether there was a place to end",
    'function public.admin_stats_file(date,date,text)': "public.admin_stats' own answer, which asks the helper, handed on without the event ids; events is a key of it, no table is read",
    'function public.admin_event_open(uuid)': "the office account's logged open: one hidden event, for that account only, each written in the admin log",
    'function public.admin_hidden_events()': "the office account's nameless list: dates and businesses, for that account only",
    'function public.ask_by_card(text,uuid,uuid,text)': 'an event both people are at, so both are readers; returns only the state of the ask',
    'function public.asks_for_me(uuid)': 'names an event only through private.event_words, which asks can_see_event',
    'function public.business_contacts_table(uuid,text,jsonb,text,text,integer,integer)': "only for the business's own team, who read all its events",
    'function public.business_note_add(uuid,uuid,text,date)': "only for the business's own team, who read all its events",
    'function public.card_state(text,uuid,uuid,text)': 'names an event only through private.event_words, which asks can_see_event',
    'function public.check_in(uuid,uuid)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.directory_table(text,jsonb,text,text,integer,integer)': "searches members' text only, never an event's",
    'function public.email_stop(uuid)': "the member's own email choices; event_invites is a column of business_follows, no event is read",
    'function public.event_hand_on(uuid,uuid)': "only for the business's admins; answers a status",
    'function public.event_insights(uuid)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.event_invite_people(uuid)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.event_invite_stats(uuid)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.event_visibility_counts(uuid)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.events_together(uuid)': 'only events the caller went to',
    'function public.find_member(text)': "searches businesses' text only, never an event's",
    'function public.guest_invite_emails_due(integer)': 'the invite email job: writes to the invited guest',
    'function public.guest_invite_view(uuid)': "the guest's own link: the event they were invited to",
    'function public.guest_rsvp(uuid,text)': "the guest's own link: their own answer",
    'function public.invite_clicked(uuid)': "the invited person's own link",
    'function public.invite_emails_due(integer)': 'the invite email job: writes to the invited member',
    'function public.invite_opened_in_app(uuid)': "the caller's own invite",
    'function public.invite_people_to_event(uuid,uuid,uuid[],text)': 'only for those who run the event: asks can_manage_event, which is narrower',
    'function public.invites_seen()': "the caller's own invites",
    'function public.link_health()': 'the link check: makes its own test events and undoes them, answers counts and its own problem lines',
    'function public.mark_reminder_sent(uuid,uuid)': "a job's, never a member's: writes only",
    'function public.my_business_links()': "counts and the last date of the caller's own RSVPs; no event is named",
    'function public.my_delete_check()': "counts the caller's own events",
    'function public.my_email_prefs()': 'whether the caller has an RSVP with a business; no event is named',
    'function public.my_invites()': "the caller's own invites",
    'function public.my_lists(uuid)': 'the last time a list was used; no event is named',
    'function public.my_signup()': 'the caller\'s own sign-up; "events" is a word in it, no event is read',
    'function public.prepare_account_delete(uuid)': 'deletes an account: writes only',
    'function public.public_business(text)': 'only events that are public',
    'function public.record_email_event(text,text,text,jsonb)': "the email service's answers: writes only",
    'function public.reminder_emails_due(integer)': 'the reminder job: people going, maybe, or a regular of the series, all readers',
    'function public.series_end(uuid)': "only for the business's admins; answers a status",
    'policy public.event_invites.event_invites_read': "the caller's own invites, or those who run the event (can_manage_event)",
    'policy public.event_organizers.organizers add organizers': 'those who run the event (can_manage_event)',
    'policy public.event_organizers.organizers remove organizers': 'a delete: the organizer themselves or those who may take them off',
    'policy public.event_series.business admins edit series': "the business's admins",
    'policy public.event_series.business admins start series': "the business's admins",
    'policy public.events.anyone reads public events': 'only events that are public',
    'policy public.events.business admins post events': "the business's admins",
    'policy public.events.organizers edit event': 'those who run the event (can_manage_event)',
    'policy public.rsvps.cancel own rsvp': "the caller's own row",
    'policy public.series_regulars.see own regular status': "the caller's own row",
    'policy public.series_regulars.stop being a regular': "the caller's own row",
}

QNAME, IDENT = sqlscan.QNAME, sqlscan.IDENT
TYPES = {'int': 'integer', 'int4': 'integer', 'int8': 'bigint', 'bool': 'boolean', 'timestamptz': 'timestamp with time zone',
         'varchar': 'character varying', 'float8': 'double precision'}
TWO_WORDS = ('timestamp', 'time', 'double', 'character', 'bit')


def no_comments(s):
    """s with its comments blanked, strings and quoted names kept."""
    return re.sub(r"'(?:[^']|'')*'|\"[^\"]*\"|--[^\n]*|/\*[\s\S]*?\*/", lambda m: m.group(0) if m.group(0)[0] in '\'"' else ' ', s)


def arg_types(args):
    """The argument types that tell two functions of one name apart, from an argument list with or without names."""
    out = []
    for a in sqlscan.top_level_split(args):
        a = re.split(r'\s+default\s|:?=', re.sub(r'\s+', ' ', a.strip()), maxsplit=1, flags=re.I)[0].strip().lower()
        words = a.split(' ')
        if words[0] == 'out':
            continue
        if words[0] in ('in', 'inout', 'variadic') and len(words) > 1:
            words = words[1:]
        if len(words) > 1 and words[0] not in TWO_WORDS:
            words = words[1:]
        t = re.sub(r'^(public|pg_catalog)\.', '', ' '.join(words))
        out.append(TYPES.get(t, t))
    return ','.join(out)


def strings(text):
    return ' '.join(m.replace("''", "'") for m in re.findall(r"'((?:[^']|'')*)'", text))


def replay(files):
    """(funcs, views, patched). funcs: {(name, types): (text, file)}; patched: {(name, types): [(strings, file)]}."""
    funcs, views, patched = {}, {}, {}

    def move(old, new):
        for d in (funcs, patched):
            if old in d:
                d[new] = d.pop(old)

    def one(s, fn):
        flat = sql_endstate.flat(sqlscan.strip_bodies(s))
        m = re.match(rf'create (?:or replace )?(?:function|procedure) ({QNAME})\s*\(', flat, re.I)
        if m:
            key = (sqlscan.qualify(m.group(1)), arg_types(sqlscan.paren_body(flat, m.end() - 1)))
            _, body = sql_endstate.first_body(s)
            funcs[key] = (no_comments(s if body is None else body), fn)
            patched.pop(key, None)
            return
        m = re.match(rf'create (?:or replace )?(?:materialized )?view (?:if not exists )?({QNAME})', flat, re.I)
        if m:
            views[sqlscan.qualify(m.group(1))] = (no_comments(s), fn)
            return
        m = re.match(rf'drop (?:materialized )?view (?:if exists )?({QNAME})', flat, re.I)
        if m:
            views.pop(sqlscan.qualify(m.group(1)), None)
            return
        m = re.match(rf'alter (?:materialized view|view|table) (?:if exists )?({QNAME}) (rename to|set schema) ({IDENT})$', flat, re.I)
        if m and sqlscan.qualify(m.group(1)) in views:
            old, to = sqlscan.qualify(m.group(1)), sqlscan.unquote(m.group(3))
            schema, base = old.split('.')
            views[f'{schema}.{to}' if m.group(2).lower() == 'rename to' else f'{to}.{base}'] = views.pop(old)
            return
        m = re.match(r'drop function (?:if exists )?(.*?)(?: cascade| restrict)?$', flat, re.I)
        if m:
            for p in sqlscan.top_level_split(m.group(1)):
                n = re.match(QNAME, p)
                if n:
                    name, types = sqlscan.qualify(n.group(0)), arg_types(sqlscan.paren_body(p, 0)) if '(' in p else None
                    for key in [k for k in funcs if k[0] == name and types in (None, k[1])]:
                        funcs.pop(key); patched.pop(key, None)
            return
        m = re.match(rf'alter function ({QNAME})\s*(\(.*?\))? (rename to|set schema) ({IDENT})$', flat, re.I)
        if m:
            old, to = sqlscan.qualify(m.group(1)), sqlscan.unquote(m.group(4))
            types = arg_types(m.group(2)[1:-1]) if m.group(2) else None
            schema, base = old.split('.')
            new = f'{schema}.{to}' if m.group(3).lower() == 'rename to' else f'{to}.{base}'
            for key in [k for k in funcs if k[0] == old and types in (None, k[1])]:
                move(key, (new, key[1]))

    for fn, text in files:
        for _, stmt in sqlscan.split_statements(text):
            if not re.match(r'do\b', stmt, re.I):
                one(stmt, fn)
                continue
            body = no_comments(sql_endstate.first_body(stmt)[1] or '')
            if 'pg_get_functiondef' in body:
                for key in patch_targets(body):
                    if key in funcs and (strings(body), fn) not in patched.get(key, []):
                        patched.setdefault(key, []).append((strings(body), fn))
                if RENAME_LOOP in fn:
                    for key in [k for k in funcs if 'group' in k[0]]:
                        move(key, (key[0].replace('group', 'list'), key[1]))
            for _, inner, _ in sql_endstate.statements(stmt):
                one(inner, fn)
    return funcs, views, patched


def what_of(key):
    """A function's name in LISTED and in the messages: with its argument types, so an entry covers that one only."""
    return f'function {key[0]}({key[1]})'


def patch_targets(body):
    """The functions a DO block patches, as (name, types): those it gives to pg_get_functiondef. When it gives it a
    variable, every signature the block names in a string of its own (not one inside a longer string)."""
    sig = rf"'({QNAME})\s*\(([^()']*)\)'"
    calls = re.findall(r'pg_get_functiondef\s*\(\s*(.)', body)
    found = re.finditer((r'pg_get_functiondef\s*\(\s*' if all(c == "'" for c in calls) else r"(?<!')") + sig + r"(?!')", body)
    return list(dict.fromkeys((sqlscan.qualify(m.group(1)), arg_types(m.group(2))) for m in found))


def reads(files):
    """{what: (names an events table, asks the helper, where)} for every function, view and policy that names one."""
    funcs, views, patched = replay(files)
    out = {}
    for key, (text, fn) in funcs.items():
        if key[0].split('.')[0] not in ('public', 'private') or key in HELPER:
            continue
        extra = ' '.join(s for s, _ in patched.get(key, []))
        if NAMES.search(text + ' ' + extra):
            out[what_of(key)] = (bool(ASKS.search(text)), (patched[key][-1][1] + ', in place') if key in patched else fn)
    for name, (text, fn) in views.items():
        if NAMES.search(text):
            out['view ' + name] = (bool(ASKS.search(text)), fn)
    for key, cl in policy_uid_check.replay(files)[0].items():
        table = key.split('.')[1]
        text = ' '.join(c[0] for c in cl.values())
        if NAMES.search(table + ' ' + text):
            fn = max((c[1] for c in cl.values()), default='?')
            out['policy ' + key] = (bool(ASKS.search(text)), fn)
    return out, patched


def problems(files, listed):
    found, _ = reads(files)
    out = []
    for what, (asks, fn) in sorted(found.items()):
        if not asks and what not in listed:
            out.append(f'{what} reads events and never asks who may see a hidden one ({fn}): ask private.can_see_event or '
                       'private.can_see_series, or add it to LISTED in tools/event_reads_check.py with the reason it needn\'t')
    for what in sorted(listed):
        if what not in found:
            out.append(f'LISTED has {what}, which is gone or no longer names an events table: take it off the list')
        elif found[what][0]:
            out.append(f'LISTED has {what}, which now asks the helper: take it off the list')
    return out


def f(name, body, args=''):
    return f'create or replace function {name}({args}) returns int language sql as $$ {body} $$;'


# (name, [(file, text)], listed, how many problems)
CASES = [
    ('a function that reads events and asks nothing fails', [('1_a.sql', f('public.x', 'select 1 from public.events'))], {}, 1),
    ('one that asks the helper passes', [('1_a.sql', f('public.x', 'select 1 from public.events e where private.can_see_event(e.id)'))], {}, 0),
    ('asking about a series passes', [('1_a.sql', f('public.x', 'select 1 from public.event_series s where private.can_see_series(s.id)'))], {}, 0),
    ('one on the list passes', [('1_a.sql', f('public.x', 'select 1 from public.rsvps'))], {'function public.x()': 'counts only'}, 0),
    ('the helper only in a comment fails', [('1_a.sql', f('public.x', '-- private.can_see_event(id)\n select 1 from public.events'))], {}, 1),
    ('an events table only in a comment passes', [('1_a.sql', f('public.x', 'select 1 /* public.events */'))], {}, 0),
    ('a later file that forgets the helper fails',
     [('1_a.sql', f('public.x', 'select 1 from public.events e where private.can_see_event(e.id)')), ('2_b.sql', f('public.x', 'select 1 from public.events'))], {}, 1),
    ('the same name with other arguments is another function',
     [('1_a.sql', f('public.x', 'select 1 from public.events')), ('2_b.sql', f('public.x', 'select 1', 'a uuid'))], {}, 1),
    ('the same arguments under other names and defaults replace it',
     [('1_a.sql', f('public.x', 'select 1 from public.events', 'a int, b timestamptz default now()')),
      ('2_b.sql', f('public.x', 'select 1', 'c integer, d timestamp with time zone'))], {}, 0),
    ('a dropped function passes', [('1_a.sql', f('public.x', 'select 1 from public.events')), ('2_b.sql', 'drop function if exists public.x();')], {}, 0),
    ('a renamed one is found under its new name', [('1_a.sql', f('public.x', 'select 1 from public.events')),
      ('2_b.sql', 'do $$ begin if true then alter function public.x() rename to y; end if; end $$;')], {'function public.y()': 'counts only'}, 0),
    ('a function made inside a DO block is read', [('1_a.sql', 'do $d$ begin ' + f('public.x', 'select 1 from public.events') + ' end $d$;')], {}, 1),
    ('a patch that adds an events read fails', [('1_a.sql', f('public.x', 'select 1')),
      ('2_b.sql', "do $d$ declare d text := pg_get_functiondef('public.x()'::regprocedure); begin execute replace(d, '1', '1 from public.events'); end $d$;")], {}, 1),
    ('a view that asks nothing fails', [('1_a.sql', 'create or replace view public.v as select * from public.events;')], {}, 1),
    ('a policy on an events table that asks nothing fails',
     [('1_a.sql', 'create policy "read" on public.events for select to authenticated using (true);')], {}, 1),
    ('a policy that asks passes', [('1_a.sql', 'create policy "read" on public.rsvps for select using (private.can_see_event(event_id));')], {}, 0),
    ('a policy elsewhere that names event_id fails', [('1_a.sql', 'create policy "read" on public.t for select using (event_id is not null);')], {}, 1),
    ('a listed name that is gone fails', [('1_a.sql', f('public.x', 'select 1'))], {'function public.z()': 'counts only'}, 1),
    ('a listed name that asks now fails', [('1_a.sql', f('public.x', 'select 1 from public.events e where private.can_see_event(e.id)'))],
     {'function public.x()': 'counts only'}, 1),
    ('a listed name with other arguments is not on the list',
     [('1_a.sql', f('public.find_member', 'select 1 from private.search_text', 'q text')),
      ('2_b.sql', f('public.find_member', 'select title from public.events', 'q text, p_event uuid'))], {'function public.find_member(text)': 'members only'}, 1),
    ('a listed name without its arguments covers nothing', [('1_a.sql', f('public.x', 'select 1 from public.events'))], {'function public.x': 'counts only'}, 2),
    ('a listed name in another schema is not on the list',
     [('1_a.sql', f('private.x', 'select 1 from public.events') + f('public.x', 'select 1 from public.events'))], {'function private.x()': 'counts only'}, 1),
    ('the helper\'s name with other arguments is read like any function',
     [('1_a.sql', f('private.can_see_event', 'select 1 from public.events', 'p text'))], {}, 1),
    ('a listed view under a new name fails, and its old entry too',
     [('1_a.sql', 'create view public.v as select * from public.events;'), ('2_b.sql', 'alter view public.v rename to w;')], {'view public.v': 'counts only'}, 2),
    ('a listed policy\'s name on another table is not on the list',
     [('1_a.sql', 'create policy "read" on public.rsvps for select using (true); create policy "read" on public.events for select using (true);')],
     {'policy public.rsvps.read': 'own rows'}, 1),
    ('a function another one\'s patch only names is not patched', [('1_a.sql', f('public.x', 'select 1 from public.events') + f('public.y', 'select 1')),
      ('2_b.sql', "do $d$ declare d text := pg_get_functiondef('public.x()'::regprocedure); begin "
                  "execute replace(d, '1', 'has_function_privilege(''public.y()'') from public.events'); end $d$;")], {'function public.x()': 'counts only'}, 0),
    ('a patch that names its function in a list is seen', [('1_a.sql', f('public.x', 'select 1')),
      ('2_b.sql', "do $d$ declare r record; begin for r in select * from (values ('public.x()')) v(fn) loop "
                  "execute replace(pg_get_functiondef(r.fn::regprocedure), '1', '1 from public.events'); end loop; end $d$;")], {}, 1),
]


def run_cases():
    errs = []
    for name, files, listed, want in CASES:
        got = problems(files, listed)
        if len(got) != want:
            errs.append(f'case "{name}": expected {want} problems, got {got}')
    return errs


def main(argv):
    if argv[:1] == ['--show']:
        funcs, _, patched = replay(sql_endstate.migration_files())
        for key, (text, fn) in funcs.items():
            if key[0] == argv[1]:
                print(f'== {key[0]}({key[1]}) {fn}\n{text}')
                for s, pfn in patched.get(key, []):
                    print(f'== patched in place by {pfn}, its strings:\n{s}')
        return 0
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    files = sql_endstate.migration_files(argv[0] if argv else sql_endstate.MIG)
    found, patched = reads(files)
    out = problems(files, LISTED)
    for key in sorted(patched):
        if what_of(key) in found:
            print(f'patched in place: {key[0]}({key[1]}) ({", ".join(fn for _, fn in patched[key])})')
    asking = sum(1 for a, _ in found.values() if a)
    print(f'{len(files)} files read, {len(found)} functions, views and policies name an events table: {asking} ask the helper, {len(LISTED)} listed')
    for e in errs + out:
        print('  ' + e)
    if errs or out:
        print(f'errors: [{len(errs)} cases wrong, {len(out)} event reads, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
