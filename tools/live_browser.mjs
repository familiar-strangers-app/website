// Opens the live pages in a real browser and makes sure they run, not just download.
import { chromium } from 'playwright';
const SITE = process.env.SITE || 'https://familiarstrangers.org';
const b = await chromium.launch(); const problems = [];
const pg = await b.newPage(); pg.on('pageerror', e => problems.push('page error: ' + e.message));
await pg.goto(SITE + '/app/card.html?h=nobody&k=00000000-0000-4000-8000-000000000000');
try { await pg.waitForSelector('main .card', { timeout: 20000 }); } catch (e) { problems.push('card page did not show anything'); }
// an old in-app event link opened signed out goes to the public event page (this id doesn't exist, so it says the event was removed)
await pg.goto(SITE + '/app/#/event/00000000-0000-4000-8000-000000000000');
try { await pg.waitForURL(/\/app\/event\.html\?id=/, { timeout: 20000 }); await pg.waitForSelector('main .card', { timeout: 20000 }); }
catch (e) { problems.push('signed-out event link did not reach the public event page'); }
// a short (non-event) in-app link signed out still reaches sign-in and is remembered for afterwards
await pg.goto(SITE + '/app/#/events');
try { await pg.waitForSelector('input[type=email]', { timeout: 20000 }); } catch (e) { problems.push('signed-out app link did not reach the sign-in screen'); }
const ret = await pg.evaluate(() => localStorage.getItem('fs_return'));
if (!ret || !ret.includes('#/events')) problems.push('signed-out app link was not remembered for after sign-in');
await b.close();
if (problems.length) { console.error('PROBLEMS:\n- ' + problems.join('\n- ')); process.exit(1); }
console.log('browser: card page, public event page and signed-out links work');
