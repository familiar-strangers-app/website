// The first import of every file app.js loads later (admin.js, wire_admin.js; ticket 10). A tab left open across a
// release still runs the old app.js, but the server hands it the new file (Pages ignores ?v=), whose own imports carry
// the new tags. Run, those would be a second copy of lib.js and the rest, with a second Supabase client. So this runs
// first and stops the rest: if the app that asked was stamped for another release, it throws, nothing after it in that
// file's imports runs, and app.js reloads the page into the new release. tools/stamp.py keeps STAMP in step.
const STAMP = '20261212130917';
if (window.__fsStamp !== STAMP) throw Object.assign(new Error('A newer release of the app is out'), { fsStale: true });
