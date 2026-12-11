-- The shape of a database as lines of text: kind <tab> name <tab> detail, one row per object. Read only: catalogue
-- views, plus cron.job and storage.buckets. No member rows, no secrets (job commands and function bodies hold none;
-- function bodies appear only as an md5).
--
-- Run it on a database built from the migration files, and (if wanted) on production, then compare:
--   psql "<connection>" -At -f tools/baseline_compare/catalogue.sql > fresh.tsv
--   python3 tools/baseline_compare.py fresh.tsv "<vault>/App/Code review/live-database"
-- Through execute_sql the result comes back as JSON rows of {"line": ...}; save it to a file and pass that instead.
--
-- Kinds and what "detail" holds (the same form tools/baseline_compare.py reads from the saved definitions):
--   table       RLS on|off                       view       definition, spaces folded
--   column      type | NN or blank (+ identity) | default
--   constraint  pg_get_constraintdef             index      [U ]access method and columns, from pg_get_indexdef
--   policy      command | roles | using | with check
--   trigger     pg_get_triggerdef after the name job        schedule | command
--   function    security | volatility | search_path | who of anon, authenticated, PUBLIC may run it
--   body        md5 of the function's source with all spaces removed
--   grant       "<table> <role> <privilege>" -> * (table-wide) or the columns not already covered table-wide
--   extension   schema                           bucket     public | size limit | allowed types
--   default     "<owner> <schema> <type>" -> the default ACL
with
rel as (
  select c.oid, n.nspname, c.relname, c.relkind, c.relrowsecurity, c.relacl
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'private') and c.relkind in ('r', 'p', 'v')
),
fn as (
  select p.oid, n.nspname, p.proname, p.prosecdef, p.provolatile, p.proconfig, p.prosrc
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and p.prokind = 'f'
    and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
),
lines(kind, name, detail) as (
  select case when relkind = 'v' then 'view' else 'table' end, nspname || '.' || relname,
         case when relkind = 'v' then regexp_replace(pg_get_viewdef(oid, true), '\s+', ' ', 'g')
              when relrowsecurity then 'RLS on' else 'RLS off' end
  from rel
  union all
  select 'column', r.nspname || '.' || r.relname || '.' || a.attname,
         format_type(a.atttypid, a.atttypmod) || ' | ' || case when a.attnotnull then 'NN' else '' end || ' | ' ||
         case when a.attidentity <> '' then 'identity ' || a.attidentity::text
              else coalesce(pg_get_expr(ad.adbin, ad.adrelid), '') end
  from rel r join pg_attribute a on a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped
  left join pg_attrdef ad on ad.adrelid = a.attrelid and ad.adnum = a.attnum
  where r.relkind <> 'v'
  union all
  select 'constraint', r.nspname || '.' || r.relname || '.' || k.conname, pg_get_constraintdef(k.oid)
  from rel r join pg_constraint k on k.conrelid = r.oid
  where k.contype in ('p', 'u', 'f', 'c', 'x')
  union all
  select 'index', r.nspname || '.' || i.relname,
         case when x.indisunique then 'U ' else '' end || substring(pg_get_indexdef(x.indexrelid) from ' USING (.*)$')
  from rel r join pg_index x on x.indrelid = r.oid join pg_class i on i.oid = x.indexrelid
  where not exists (select 1 from pg_constraint k where k.conindid = x.indexrelid and k.conrelid = r.oid)
  union all
  select 'policy', p.schemaname || '.' || p.tablename || '.' || p.policyname,
         p.cmd || ' | ' || array_to_string(p.roles, ', ') || ' | ' || coalesce(regexp_replace(p.qual, '\s+', ' ', 'g'), '')
         || ' | ' || coalesce(regexp_replace(p.with_check, '\s+', ' ', 'g'), '')
  from pg_policies p where p.schemaname in ('public', 'private', 'storage')
  union all
  select 'trigger', r.nspname || '.' || r.relname || '.' || t.tgname,
         regexp_replace(pg_get_triggerdef(t.oid), '^CREATE (CONSTRAINT )?TRIGGER \S+ ', '')
  from rel r join pg_trigger t on t.tgrelid = r.oid where not t.tgisinternal
  union all
  select 'function', f.nspname || '.' || f.proname,
         case when f.prosecdef then 'definer' else 'invoker' end || ' | ' || f.provolatile::text || ' | ' ||
         coalesce((select c from unnest(f.proconfig) c where c like 'search_path=%'), '') || ' | ' ||
         coalesce(nullif(concat_ws(', ',
           case when has_function_privilege('anon', f.oid, 'EXECUTE') then 'anon' end,
           case when has_function_privilege('authenticated', f.oid, 'EXECUTE') then 'authenticated' end,
           case when has_function_privilege('public', f.oid, 'EXECUTE') then 'PUBLIC' end), ''), 'none of these')
  from fn f
  union all
  select 'body', f.nspname || '.' || f.proname, md5(regexp_replace(f.prosrc, '\s+', '', 'g'))
  from fn f
  union all
  select 'grant', g.table_schema || '.' || g.table_name || ' ' || g.grantee || ' ' || g.privilege_type, '*'
  from information_schema.role_table_grants g
  where g.table_schema in ('public', 'private') and g.grantee in ('anon', 'authenticated')
  union all
  select 'grant', c.table_schema || '.' || c.table_name || ' ' || c.grantee || ' ' || c.privilege_type,
         string_agg(c.column_name, ', ' order by c.column_name)
  from information_schema.column_privileges c
  where c.table_schema in ('public', 'private') and c.grantee in ('anon', 'authenticated')
    and not exists (select 1 from information_schema.role_table_grants g
                    where g.table_schema = c.table_schema and g.table_name = c.table_name
                      and g.grantee = c.grantee and g.privilege_type = c.privilege_type)
  group by 1, 2
  union all
  select 'extension', e.extname, n.nspname from pg_extension e join pg_namespace n on n.oid = e.extnamespace
  union all
  select 'job', j.jobname, j.schedule || ' | ' || j.command from cron.job j
  union all
  select 'bucket', b.id, case when b.public then 'public' else 'private' end || ' | ' ||
         coalesce(b.file_size_limit::text, '') || ' | ' || coalesce(array_to_string(b.allowed_mime_types, ', '), '')
  from storage.buckets b
  union all
  select 'default', pg_get_userbyid(d.defaclrole) || ' ' || coalesce(n.nspname, '') || ' ' || d.defaclobjtype::text,
         d.defaclacl::text
  from pg_default_acl d left join pg_namespace n on n.oid = d.defaclnamespace
  where pg_get_userbyid(d.defaclrole) = 'postgres'
)
select kind || E'\t' || name || E'\t' || coalesce(detail, '') as line from lines order by kind, name;
