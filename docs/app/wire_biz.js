// News wire, batch W2: the business's own News wire settings, plain until the design chat's sender screens are
// built (W5). Shown on the business's edit page, admins of the business only. Each part saves on its own:
//  - types ("Sent as" picks from these on promos)
//  - "Send download links to the network" (Tim, 6 Dec): off means download links only reach the groups picked
//  - audience addresses: one address per group, for the matching mailing list; limited by default; switch one off
//    and it stops at once.
// Everything goes through the business_* functions, which check the member is an admin of this business.
import { sb, h } from './lib.js?v=20261206174621';
import { t } from './i18n.js?v=20261206174621';
import { track } from './activity.js?v=20261206174621';

export const BUSINESS_TYPES = ['label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist'];

export function businessWireSection(b, fail, flash) {
  const box = h('section', { class: 'card wirebiz', id: 'wire' }, h('h2', { i18n: 'wirebiz.heading' }), h('p', { class: 'hint', i18n: 'common.loading' }));
  const load = async () => {
    const { data: w, error } = await sb.rpc('business_wire_settings', { p_business: b.id });
    if (error || !w) { box.replaceChildren(h('h2', { i18n: 'wirebiz.heading' }), h('p', { class: 'typed', i18n: 'common.error' })); return; }

    const picked = new Set(w.types || []);
    const types = h('div', { class: 'wiretypes' }, BUSINESS_TYPES.map(ty => h('label', { class: 'ch' },
      h('input', { type: 'checkbox', value: ty, checked: picked.has(ty), onchange: e => { e.target.checked ? picked.add(ty) : picked.delete(ty); } }),
      h('span', { i18n: 'wirebiz.type_' + ty }))));
    const saveTypes = h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.save_types', onclick: async () => {
      const { error } = await sb.rpc('business_types_set', { p_business: b.id, p_types: [...picked] });
      if (error) return fail(error); track('biz_types'); flash(t('common.saved')); } });

    const dl = h('input', { type: 'checkbox', checked: !!w.downloads_to_network, onchange: async () => {
      const { error } = await sb.rpc('business_wire_set_downloads', { p_business: b.id, p_on: dl.checked });
      if (error) { dl.checked = !dl.checked; return fail(error); }
      track('biz_downloads'); flash(t('common.saved')); } });

    const groups = w.groups || [];
    const pick = h('select', {}, groups.map(g => h('option', { value: g.id, text: g.name })));
    const limited = h('input', { type: 'checkbox', checked: true });
    const add = h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.address_new', onclick: async () => {
      const { error } = await sb.rpc('business_audience_address_new', { p_business: b.id, p_group: pick.value, p_limited: limited.checked });
      if (error) return fail(error); track('biz_audience_address'); load(); } });
    const addr = a => h('li', { class: a.off ? 'off' : '' },
      h('div', {}, h('code', { class: 'wireaddr', text: a.address }),
        h('div', { class: 'hint', text: [t('wirebiz.goes_to', { group: a.group || '?' }), t(a.limited ? 'wirebiz.limited' : 'wirebiz.open'), a.off ? t('wirebiz.switched_off') : null].filter(Boolean).join(' · ') })),
      a.off ? null : h('span', { class: 'btns' },
        h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.copy', onclick: async () => { try { await navigator.clipboard.writeText(a.address); flash(t('card.copied')); } catch (e) { /* not allowed */ } } }),
        h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.switch_off', onclick: async () => {
          if (!confirm(t('wirebiz.switch_off_confirm'))) return;
          const { error } = await sb.rpc('business_audience_address_off', { p_id: a.id });
          if (error) return fail(error); track('biz_audience_address_off'); load(); } })));

    box.replaceChildren(h('h2', { i18n: 'wirebiz.heading' }),
      h('h3', { i18n: 'wirebiz.types' }), h('p', { class: 'hint', i18n: 'wirebiz.types_hint' }), types, h('p', {}, saveTypes),
      h('h3', { i18n: 'wirebiz.downloads' }),
      h('label', { class: 'ch' }, dl, h('span', { i18n: 'wirebiz.downloads_switch' })),
      h('p', { class: 'hint', i18n: 'wirebiz.downloads_hint' }),
      h('h3', { i18n: 'wirebiz.addresses' }), h('p', { class: 'hint', i18n: 'wirebiz.addresses_hint' }),
      (w.addresses || []).length ? h('ul', { class: 'plain wireaddrs' }, w.addresses.map(addr)) : null,
      groups.length
        ? h('div', { class: 'wireaddnew' }, h('label', { class: 'hint', i18n: 'wirebiz.for_group' }), pick, h('label', { class: 'ch' }, limited, h('span', { i18n: 'wirebiz.limited_label' })), add)
        : h('p', { class: 'hint' }, h('span', { i18n: 'wirebiz.no_groups' }), ' ', h('a', { href: '#/groups/' + b.id, i18n: 'wirebiz.make_group' })));
  };
  load();
  return box;
}
