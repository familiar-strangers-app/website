# Backend health pass

Not a per-batch check. Run it when a roadmap step ends, and before the first small groups of people. It reads only: nothing is applied, changed or deleted. What it finds is private, so findings go in the vault (`App/Code review/health-<date>.md`), never in this repo. Each finding becomes a ticket, or a line saying why not.

One session runs it, on production, and says so as it starts.

1. **Supabase's advisors,** security and performance (the Supabase connector's advisors call, once for each). List every finding with its level. A new finding since the last pass is named as new.
2. **The slowest queries.** From `pg_stat_statements`: the twenty with the most total time and the twenty with the highest mean time, with calls and rows. For any the app makes on a page members open often, read its plan with `explain` (never `explain analyze` on a write).
3. **Size.** Rows and bytes for each table and index; indexes never used; tables with no primary key. Compare with the last pass and name what grew fastest.
4. **The design, read by a fresh agent** against `supabase/app.md`: the same fact stored in two places; a function that reads a whole table to answer for one member; a security-definer function outside `public`, or a helper outside `private`; a policy that calls a function once for each row.
5. **The edge functions:** errors and slowest runs from the logs of the last seven days.
6. **With 10,000 members.** For the five screens members open most, say which query behind each grows with the number of members, and by how much.

The pass ends with one page: what is fine, what became a ticket, what was left and why, and the numbers to compare next time.
