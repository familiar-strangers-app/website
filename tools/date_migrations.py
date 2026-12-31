"""Gives every file in supabase/migrations/ a dated name, <version>_<name>.sql, so the order is plain and matches
the database's migration history. Safe to run again: a file that already has its date is left alone.

  python3 tools/date_migrations.py                 rename with git mv and fix every reference
  python3 tools/date_migrations.py --check         change nothing; exit 1 if a file has no date yet
  python3 tools/date_migrations.py --new name=20261212093000 [--new ...]
                                                   date a new file that isn't in VERSIONS below

References are fixed in tools/, supabase/, .github/, CLAUDE.md and on comment lines in docs/app/: "<name>.sql" becomes "<version>_<name>.sql".
Rolled-back tests keep their short names (tools/rollback_tests/<name>_checks.sql); build.py finds the migration
by its short name either way.

Where the versions come from: the Supabase migration history (list_migrations), read on the staging branch on
12 Dec 2026. Staging was replayed from production's history, so the order is production's; the review (live-database
drift.md) found the version numbers match production's up to security_baseline_1 and differ from wire_3_reading on.
When someone reads production's own list, put its versions here and run this again (git mv renames once more).
The baseline (database-only objects, made from production's saved definitions) takes the second slot, right after
baseline_signups, the table made by hand on 1 Dec.
"""
import os, re, subprocess, sys

VERSIONS = {
    'baseline_signups': '20261201000000',
    'baseline': '20261201000001',
    'fulltext_search': '20261203232637',
    'paged_lists': '20261204000935',
    'card_codes_and_shares': '20261204010653',
    'account_settings': '20261204011453',
    'link_health_hidden': '20261204014547',
    'pass_on_common_business': '20261204014614',
    'activity_log': '20261204020039',
    'feedback_inbox': '20261204024738',
    'help_center': '20261204030151',
    'admin_stats': '20261204063945',
    'event_look_public_page': '20261204070529',
    'groups': '20261204202450',
    'groups_2a_grants_message_source': '20261204214417',
    'groups_2b_consent_hear_from': '20261204215243',
    'roles_boards': '20261205013528',
    'roles_boards_2': '20261205020518',
    'batch_b_notes_rights': '20261205192110',
    'batch_c_search': '20261205204800',
    'batch_c_business': '20261205204934',
    'invite_emails': '20261205220830',
    'wire_1_inbound': '20261206012238',
    'wire_2_promos': '20261206021304',
    'security_baseline_1a_service_role_grant': '20261206031158',
    'security_baseline_1': '20261206031904',
    'project_url_setting': '20261206034944',
    'wire_3_reading': '20261206043122',
    'wire_4_following': '20261206060357',
    'wire_4b_follow_upsert_grant': '20261206062338',
    'wire_5a_senders': '20261206082536',
    'wire_5a2_claim_link': '20261206090222',
    'wire_5a3_claim_signed_out': '20261206093833',
    'wire_5a4_signup_source': '20261206202809',
    'wire_5b_editor': '20261206204253',
    'join_form_short': '20261206204641',
    'signup_thanks_email': '20261206211832',
    'wire_5c_cover_tastemakers': '20261207005203',
    'welcome_service_grants': '20261207015310',
    'admin_lockdown_1': '20261207023022',
    'wire_weekly_switch': '20261207032415',
    'admin_tables_7b': '20261207043843',
    'my_contacts_table': '20261207062001',
    'groups_all_kinds': '20261207071640',
    'approvals_7c': '20261207084201',
    'people_filters_last_invited': '20261208194035',
    'business_contacts_notes': '20261209021134',
    'directory_no_spam': '20261209153442',
}

# Files from after the 11 Dec snapshot, with production's own versions (read after each was applied there). Kept apart
# from VERSIONS on purpose: baseline_static_check.py treats every name in VERSIONS as a file from before the snapshot.
LATER = {
    'linkedin_web_links': '20261211233339',
    'contact_delete_guest_guard': '20261211233350',
    'members_only_reads': '20261211233427',
    'team_invites': '20261211233538',
    'join_form_flood_brake': '20261212060554',
    'event_rights': '20261212060607',
    'may_send_check': '20261212060651',
    'former_member': '20261212222308',
    'deletion_works': '20261212222409',
    'contacts_no_longer_on_app': '20261212222421',
    'no_api_delete_events_businesses': '20261212222433',
    'business_handles_kept': '20261213033327',
    'reminders_through_check': '20261213033336',
    'work_email_confirm': '20261213033346',
    'join_two_boxes': '20261213071358',
    'who_can_find_you': '20261213110403',
    'first_link_kept': '20261213110425',
    'first_days_write_grants': '20261213213802',
    'details_with_connections': '20261213213819',
    'connections_no_direct_writes': '20261214023337',
    'emails_retried_jobs_kept': '20261214195534',
    'tries_forget_cover_in_app': '20261215082822',
    'series_keeps_reminded_nights': '20261215203401',
    'in_app_notices_ask_check': '20261215232231',
    'cover_queue_functions_dropped': '20261216103318',
    'lists_names_added': '20261218055719',
    'lists_old_names_gone': '20261218210000',
    'every_door_kept': '20261219015720',
    'three_fk_indexes': '20261219111539',
    'admin_stats_help_once': '20261219111546',
    'guest_link_member': '20261224034358',
    'cities_store': '20261226092822',
    'cities_main': '20261226191221',
    'plans_store': '20261227215254',
    'profile_story': '20261228014745',
    'my_issue_for_everyone': '20261228070102',
    'wire_list_not_found': '20261229030515',
    'admin_stats_file': '20261229034314',
    'old_answers_closed': '20261229074927',
    'birthday_switch': '20261229072220',
    'team_reads': '20261229080642',
    'connection_endings': '20261229204007',
    'scan_asks': '20261230023052',
    'person_blocks': '20261230061209',
    'person_blocks_notices': '20261230061224',
    'person_reports': '20261230112759',
    'hold_emails': '20261230213716',
    'scan_old_call_asks': '20261230034819',
    'admin_log_store': '20261230040507',
    'admin_own_ability': '20261230001458',
    'own_pictures_removed': '20261230020354',
    'work_email_typed_name': '20261229182508',
    'birth_year': '20261229181725',
    'sandbox_mark': '20261229104643',
    'card_way_switches': '20261229101249',
    'daily_counts': '20261229184822',
    'account_holds': '20261230225317',
    'hold_tells': '20261230225324',
    'hold_answers': '20261230225344',
    'account_closing': '20261230233501',
    'kept_holds': '20261231002643',
    'hold_last_answers': '20261231023504',
    'event_translations_with_description': '20261231023500',
    'find_three_choices': '20261231030746',
    'sounds': '20261231040257',
    'roles_store': '20261231064424',
    'other_cities': '20261231093459',
    'cities_read_columns': '20261231103158',
    'search_wires': '20261231210143',
    'inbox_store': '20261231211721',
    'contacts_filter': '20261231221523',
    'person_page': '20261231221552',
    'own_contacts_search': '20261231221629',
    'exact_email_search': '20270101060000',
}

MIG = 'supabase/migrations'
DATED = re.compile(r'^(\d{14})_(.+)\.sql$')
REF_DIRS = ['tools', 'supabase', '.github', 'docs/app']
REF_FILES = ['CLAUDE.md']
TEXT_EXT = ('.py', '.js', '.mjs', '.sh', '.sql', '.md', '.yml', '.yaml', '.txt', '.json', '.html')


def short_name(fn):
    m = DATED.match(fn)
    return m.group(2) if m else fn[:-4]


def ordered(names=None):
    """Short names in run order: dated files by date, then any undated ones by VERSIONS, then the rest by name."""
    files = sorted(f for f in os.listdir(MIG) if f.endswith('.sql')) if names is None else names
    def key(fn):
        m = DATED.match(fn)
        if m:
            return (m.group(1), m.group(2))
        return (VERSIONS.get(fn[:-4], '99999999999999'), fn[:-4])
    return [short_name(f) for f in sorted(files, key=key)]


def plan(extra):
    versions = dict(VERSIONS, **LATER, **extra)
    moves, missing = [], []
    for fn in sorted(os.listdir(MIG)):
        if not fn.endswith('.sql'):
            continue
        name = short_name(fn)
        if name not in versions:
            if not DATED.match(fn):
                missing.append(name)
            continue
        want = f'{versions[name]}_{name}.sql'
        if fn != want:
            moves.append((fn, want))
    return moves, missing


def fix_references(moves):
    files = list(REF_FILES)
    for d in REF_DIRS:
        for root, _, names in os.walk(d):
            if root.startswith(MIG):
                continue
            files += [os.path.join(root, n) for n in names if n.endswith(TEXT_EXT)]
    changed = []
    for path in files:
        if not os.path.exists(path):
            continue
        text = open(path, encoding='utf-8').read()
        def fix(t):
            for old, want in moves:
                # "<name>.sql" not already part of a longer name (so a dated name, or <name>_checks.sql, is left alone)
                t = re.sub(r'(?<![\w.-])' + re.escape(old) + r'(?![\w])', want, t)
            return t
        if path.startswith('docs' + os.sep):   # the live app: comment lines only, never code
            new = ''.join(fix(l) if l.lstrip().startswith(('//', '*', '/*', '<!--', '#')) else l
                          for l in text.splitlines(keepends=True))
        else:
            new = fix(text)
        if new != text:
            open(path, 'w', encoding='utf-8').write(new)
            changed.append(path)
    return changed


def main(argv):
    extra = {}
    args = list(argv)
    unknown = [a for i, a in enumerate(args) if a.startswith('-') and a not in ('--check', '--new')]
    if unknown or (args and args[-1] == '--new'):
        print(__doc__)
        sys.exit(f'unknown option {unknown[0]}' if unknown else '--new needs <name>=<YYYYMMDDHHMMSS>')
    while '--new' in args:
        i = args.index('--new')
        name, _, version = args[i + 1].partition('=')
        if not re.fullmatch(r'\d{14}', version):
            sys.exit(f'--new {args[i + 1]}: the version must be 14 digits (YYYYMMDDHHMMSS)')
        extra[name.removesuffix('.sql')] = version
        del args[i:i + 2]
    moves, missing = plan(extra)
    if missing:
        print('These files have no date yet. Give each one with --new <name>=<YYYYMMDDHHMMSS> (later than '
              + max(VERSIONS.values()) + ', in the order they must run):')
        for m in missing:
            print('  ' + m)
        sys.exit(1)
    if '--check' in args:
        for old, want in moves:
            print(f'would rename {old} -> {want}')
        sys.exit(1 if moves else 0)
    for old, want in moves:
        subprocess.run(['git', 'mv', os.path.join(MIG, old), os.path.join(MIG, want)], check=True)
    changed = fix_references(moves)
    print(f'{len(moves)} files renamed; references fixed in {len(changed)} files')
    for p in changed:
        print('  ' + p)


if __name__ == '__main__':
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    main(sys.argv[1:])
