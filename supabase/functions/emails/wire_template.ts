// The News wire's two emails (W5a), English only for now (App/News wire sender terms.md, section 4).
// They go out from the wire's own sending subdomain (WIRE_FROM, e.g. "Familiar Strangers <wire@wire.familiarstrangers.org>"),
// apart from sign-in emails, and replies go to support. Pure functions: index.ts sends what these return.
import { SITE, POSTAL, safeName } from './template.ts';

export const WIRE_REPLY_TO = 'support@familiarstrangers.org';
const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
const FONT = 'font-family:Menlo,Consolas,monospace;font-size:15px;line-height:1.5;color:#111';
const BTN = 'display:inline-block;background:#f5a3c7;border:2px solid #111;color:#111;padding:10px 16px;text-decoration:none;font-weight:bold';
const HEAD = '<p style="margin:0 0 20px"><span style="display:inline-block;border:2px solid #111;padding:4px 10px;font-weight:bold;letter-spacing:2px;font-size:12px">FAMILIAR STRANGERS</span></p>';
const SMALL = 'color:#555;font-size:12px;line-height:1.5';
const TERMS = `${SITE}/app/#/help/sender-terms`;
const plain = (s: unknown, n = 120) => String(s ?? '').replace(/[\r\n]+/g, ' ').trim().slice(0, n);

const wrap = (paras: string[]) => `<div style="${FONT};max-width:560px">${HEAD}${paras.join('\n')}
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;

// Sent once, when Tim chooses "Approve and remember" in the holding pen. The link lets them claim, or say "This isn't us".
export type Approval = { sender_id: string; address: string; name: string | null; title: string | null; token: string };
export function approvalEmail(r: Approval, from: string) {
  const name = plain(r.name) || 'there', title = plain(r.title) || 'Your promo';
  const biz = plain(r.name) || 'your business';
  const link = `${SITE}/app/claim.html?s=${r.sender_id}&k=${r.token}`;
  const subject = 'Your promo is on the News wire';
  const lines = [
    `Hi ${name},`,
    `“${title}” is now on the Familiar Strangers News wire, where members will see it.`,
    `Claim ${biz} to see who’s into it, choose who gets your next promos, and keep download links for the groups you pick.`];
  const after = `What you send to send-it-to@familiarstrangers.org goes on the wire as set out in our sender terms. If you’d rather it didn’t, reply to this email and we’ll take it down.`;
  const html = wrap([
    ...lines.map(l => `<p style="margin:0 0 14px">${esc(l)}</p>`),
    `<p style="margin:0 0 18px"><a href="${esc(link)}" style="${BTN}">${esc('Claim ' + biz)}</a></p>`,
    `<p style="margin:0 0 14px">${esc(after).replace('sender terms', `<a href="${esc(TERMS)}" style="color:#111">sender terms</a>`)}</p>`,
    `<p style="margin:0 0 28px">Tim<br>Familiar Strangers</p>`]);
  const text = [...lines, '', `Claim ${biz}: ${link}`, '', after, `Sender terms: ${TERMS}`, '', 'Tim', 'Familiar Strangers', '', '--', POSTAL].join('\n');
  return { from, to: r.address, reply_to: WIRE_REPLY_TO, subject, html, text };
}

// A member asked to link a sending address to their business: the confirm link proves someone reads that inbox.
export type ClaimConfirm = { claim_id: string; address: string; business: string; claimant: string | null; token: string; locale: string | null };
export function claimEmail(r: ClaimConfirm, from: string) {
  const biz = plain(r.business, 80), who = safeName(r.claimant) || 'Someone';
  const link = `${SITE}/app/claim.html?t=${r.token}`;
  const subject = `Confirm ${biz} on the News wire`;
  const body = `${who} asked to link the promos sent from ${r.address} to ${biz} on Familiar Strangers. If that’s right, confirm it here. The link works once and lasts 7 days.`;
  const ignore = 'Not right, or not you? Ignore this email and nothing changes. Questions: just reply.';
  const html = wrap([
    `<p style="margin:0 0 12px;font-size:18px"><strong>${esc(subject)}</strong></p>`,
    `<p style="margin:0 0 18px">${esc(body)}</p>`,
    `<p style="margin:0 0 18px"><a href="${esc(link)}" style="${BTN}">Confirm it’s us</a></p>`,
    `<p style="${SMALL};margin:0 0 28px">${esc(ignore)}</p>`]);
  const text = [subject, '', body, '', `Confirm it’s us: ${link}`, '', ignore, '', '--', POSTAL].join('\n');
  return { from, to: r.address, reply_to: WIRE_REPLY_TO, subject, html, text };
}
