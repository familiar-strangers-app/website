// News wire settings for a business (canvas "Magazine view concepts", artboard 25; W5b). On the business's edit
// page, admins of the business only. Each part saves on its own:
//  - what the business is: one main type plus any others ("Sent as" on a promo picks from these), and a nudge to
//    give really separate things their own business page
//  - "Send download links to the network" (Tim, 6 Dec): off means download links only reach the lists picked
//  - DISCO playlists: the answer we remember for each one (downloads or not), with Change
//  - audience addresses: one per list, for the matching mailing list. Copy, Limited on or off, Make a new code
//    (the old one stops at once), Turn off, and Add an address
//  - your look: colours, font and button shape, kept once and used by every promo
// Everything goes through the business_* and wire_* functions, which check the member's role in this business.
import { sb, h, hintFor, rpcList } from './lib.js?v=20261218185803';
import { t, formatDate } from './i18n.js?v=20261218185803';
import { track } from './activity.js?v=20261218185803';

export const BUSINESS_TYPES = ['label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist'];
const SHAPES = ['square', 'rounded', 'pill'];
const hex = v => /^#?[0-9a-f]{6}$/i.test(v || '') ? '#' + String(v).replace('#', '').toLowerCase() : null;

// One line that says what the look is: its colours as swatches, then the font and the button shape
export function lookSummary(look) {
  const l = look || {};
  const cols = (l.colors || []).map(hex).filter(Boolean);
  const words = [l.font || t('wirelook.font_default'), l.button_shape ? t('wirelook.shape_' + l.button_shape) : null].filter(Boolean).join(', ');
  return h('span', { class: 'wirelook' }, cols.map(c => h('span', { class: 'wireswatch', style: 'background:' + c, 'aria-hidden': 'true' })),
    h('span', { text: look ? words : t('wirelook.plain') }));
}

// Change the look. Not a <form>, so it can sit inside the promo editor's form. onSaved gets the cleaned look back.
export function lookEditor(businessId, look, onSaved, onCancel, fail) {
  const l = look || {};
  const colour = (key, value) => {
    const on = h('input', { type: 'checkbox', checked: !!hex(value) });
    const pick = h('input', { type: 'color', value: hex(value) || '#000000', 'aria-label': t(key), oninput: () => { on.checked = true; } });
    return { el: h('div', { class: 'ch wirecolour' }, on, h('span', { i18n: key }), pick), value: () => on.checked ? pick.value : null };
  };
  const c1 = colour('wirelook.colour_main', (l.colors || [])[0]), c2 = colour('wirelook.colour_second', (l.colors || [])[1]);
  const bb = colour('wirelook.button_bg', l.button_bg), bt = colour('wirelook.button_text', l.button_text);
  const font = h('input', { maxlength: 60, value: l.font || '', pattern: '[A-Za-z0-9 ]{1,60}', placeholder: 'Playfair Display' });
  const shape = h('div', { class: 'radios', role: 'radiogroup' }, SHAPES.map(s => h('label', { class: 'radiorow' },
    h('input', { type: 'radio', name: 'wireshape-' + businessId, value: s, checked: (l.button_shape || 'square') === s }), h('span', { i18n: 'wirelook.shape_' + s }))));
  const save = h('button', { type: 'button', class: 'btn small', i18n: 'common.save', onclick: async () => {
    const f = font.value.trim();
    if (f && !/^[A-Za-z0-9 ]{1,60}$/.test(f)) { font.focus(); return; }
    const p_look = { colors: [c1.value(), c2.value()].filter(Boolean), button_bg: bb.value(), button_text: bt.value(), font: f || null,
      button_shape: (shape.querySelector('input:checked') || {}).value || null };
    save.disabled = true;
    const { data, error } = await sb.rpc('business_wire_set_look', { p_business: businessId, p_look });
    save.disabled = false;
    if (error) return fail && fail(error);
    track('wire_look'); onSaved(data);
  } });
  return h('div', { class: 'wirelookedit' }, c1.el, c2.el, bb.el, bt.el,
    (l => h('label', { class: 'f' }, l, font, hintFor(font, 'wirelook.font_hint', l)))(h('span', { i18n: 'wirelook.font' })),
    h('p', { class: 'label', i18n: 'wirelook.shape' }), shape,
    h('div', { class: 'btns' }, save, onCancel ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.cancel', onclick: onCancel }) : null));
}

export function businessWireSection(b, fail, flash) {
  const box = h('section', { class: 'card wirebiz', id: 'wire' }, h('h2', { i18n: 'wirebiz.heading' }), h('p', { class: 'hint', i18n: 'common.loading' }));
  const load = async () => {
    const { data: w, error } = await sb.rpc('business_wire_settings', { p_business: b.id });
    if (error || !w) { box.replaceChildren(h('h2', { i18n: 'wirebiz.heading' }), h('p', { class: 'typed', i18n: 'common.error' })); return; }

    // What the business is: a main type, and others
    const picked = new Set(w.types || []);
    const main = h('select', { id: 'wiremain' }, h('option', { value: '', i18n: 'wirebiz.main_none' }),
      BUSINESS_TYPES.map(ty => h('option', { value: ty, i18n: 'wirebiz.type_' + ty, selected: ty === w.main_type ? true : null })));
    if (w.main_type) main.value = w.main_type;
    const others = h('div', { class: 'wiretypes' });
    const drawOthers = () => others.replaceChildren(BUSINESS_TYPES.filter(ty => ty !== main.value).map(ty => h('label', { class: 'ch' },
      h('input', { type: 'checkbox', value: ty, checked: picked.has(ty), onchange: e => { e.target.checked ? picked.add(ty) : picked.delete(ty); } }),
      h('span', { i18n: 'wirebiz.type_' + ty }))));
    main.addEventListener('change', drawOthers); drawOthers();
    const saveTypes = h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.save_types', onclick: async () => {
      const m = main.value || null;
      const types = [...new Set([...picked, ...(m ? [m] : [])])].filter(ty => BUSINESS_TYPES.includes(ty));
      const { error } = await sb.rpc('business_types_set', { p_business: b.id, p_types: types, p_main: m });
      if (error) return fail(error); track('biz_types'); flash(t('common.saved')); } });

    const dl = h('input', { type: 'checkbox', role: 'switch', checked: !!w.downloads_to_network, onchange: async () => {
      const { error } = await sb.rpc('business_wire_set_downloads', { p_business: b.id, p_on: dl.checked });
      if (error) { dl.checked = !dl.checked; return fail(error); }
      track('biz_downloads'); flash(t('common.saved')); } });

    // DISCO playlists and the answer we keep for each
    const howOf = d => d.how === 'sender' ? t('wirebiz.disco_you', { date: d.at ? formatDate(d.at) : '' }) : d.how === 'page' ? t('wirebiz.disco_page') : t('wirebiz.disco_admin');
    const disco = d => h('li', {},
      h('div', {}, h('strong', { text: d.label || d.key }),
        h('div', { class: 'hint', text: t(d.downloads === 'yes' ? 'wirebiz.disco_yes' : 'wirebiz.disco_no') + ' · ' + howOf(d) })),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.change', onclick: async () => {
        if (!confirm(t(d.downloads === 'yes' ? 'wirebiz.disco_to_no' : 'wirebiz.disco_to_yes', { name: d.label || d.key }))) return;
        const { error } = await sb.rpc('wire_disco_answer', { p_business: b.id, p_key: d.key, p_downloads: d.downloads !== 'yes', p_promo: null });
        if (error) return fail(error); track('wire_disco_answer', 'settings'); flash(t('common.saved')); load(); } }));

    // Audience addresses
    const lists = w.lists || w.groups || [];   // 04: remove `|| w.groups`
    const pick = h('select', {}, lists.map(g => h('option', { value: g.id, text: g.name })));
    const limited = h('input', { type: 'checkbox', checked: true });
    const add = h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.address_new', onclick: async () => {
      const { error } = await rpcList('business_audience_address_new', { p_business: b.id, p_list: pick.value, p_limited: limited.checked });
      if (error) return fail(error); track('biz_audience_address'); load(); } });
    const copy = a => h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.copy', onclick: async () => {
      try { await navigator.clipboard.writeText(a.address); flash(t('card.copied')); } catch (e) { window.prompt(t('wire.copy_this'), a.address); } } });
    const live = (w.addresses || []).filter(a => !a.off), dead = (w.addresses || []).filter(a => a.off);
    const listOf = a => a.list ?? a.group;   // the address's list's name; 04: remove `?? a.group`
    const addr = a => {
      const lim = h('input', { type: 'checkbox', role: 'switch', checked: !!a.limited, onchange: async () => {
        const { error } = await sb.rpc('business_audience_address_set', { p_id: a.id, p_limited: lim.checked });
        if (error) { lim.checked = !lim.checked; return fail(error); }
        track('biz_audience_address_limited', lim.checked ? 'on' : 'off'); flash(t('common.saved')); } });
      return h('li', { class: 'wireaddrcard' },
        h('div', { class: 'headrow' }, h('strong', { text: t('wirebiz.list_is', { group: listOf(a) || '?' }) }),
          h('button', { type: 'button', class: 'link', i18n: 'wirebiz.switch_off', onclick: async () => {
            if (!confirm(t('wirebiz.switch_off_confirm'))) return;
            const { error } = await sb.rpc('business_audience_address_off', { p_id: a.id });
            if (error) return fail(error); track('biz_audience_address_off'); load(); } })),
        h('div', { class: 'wireaddrline' }, h('code', { class: 'wireaddr', text: a.address }), copy(a)),
        h('label', { class: 'switchrow' }, h('span', { class: 'swlabel' }, h('span', { i18n: 'wirebiz.limited_label' }), h('span', { class: 'hint', i18n: 'wirebiz.limited_hint' })),
          lim, h('span', { class: 'sw', 'aria-hidden': 'true' })),
        h('p', {}, h('button', { type: 'button', class: 'link', i18n: 'wirebiz.new_code', onclick: async () => {
          if (!confirm(t('wirebiz.new_code_confirm'))) return;
          const { error } = await sb.rpc('business_audience_address_new_code', { p_id: a.id });
          if (error) return fail(error); track('biz_audience_address_code'); flash(t('wirebiz.new_code_done')); load(); } })));
    };

    // Your look
    const lookBox = h('div');
    const drawLook = look => lookBox.replaceChildren(h('div', { class: 'headrow' }, lookSummary(look),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'wirebiz.change', onclick: () =>
        lookBox.replaceChildren(lookEditor(b.id, look, l => { flash(t('common.saved')); drawLook(l); }, () => drawLook(look), fail)) })));
    drawLook(w.look);

    box.replaceChildren(h('h2', { i18n: 'wirebiz.heading' }), h('p', { class: 'hint', text: t('wirebiz.for', { name: b.name }) }),
      h('h3', { text: t('wirebiz.what_is', { name: b.name }) }),
      h('label', { class: 'f', for: 'wiremain' }, h('span', { i18n: 'wirebiz.main_type' }), main),
      h('p', { class: 'label', i18n: 'wirebiz.also' }), others,
      h('p', { class: 'hint', i18n: 'wirebiz.types_hint' }), h('p', {}, saveTypes),
      h('p', { class: 'wirenudge' }, h('span', { i18n: 'wirebiz.separate' }), ' ', h('a', { href: '#/contacts/businesses', i18n: 'wirebiz.make_page' })),
      h('h3', { i18n: 'wirebiz.downloads' }),
      h('label', { class: 'switchrow' }, h('span', { class: 'swlabel', i18n: 'wirebiz.downloads_switch' }), dl, h('span', { class: 'sw', 'aria-hidden': 'true' })),
      h('p', { class: 'hint', i18n: 'wirebiz.downloads_hint' }),
      h('h3', { i18n: 'wirebiz.disco' }),
      (w.disco || []).length ? h('ul', { class: 'plain wireaddrs wiredisco' }, w.disco.map(disco)) : h('p', { class: 'hint', i18n: 'wirebiz.disco_none' }),
      h('h3', { i18n: 'wirebiz.addresses' }), h('p', { class: 'hint', i18n: 'wirebiz.addresses_hint' }),
      live.length ? h('ul', { class: 'plain wireaddrcards' }, live.map(addr)) : null,
      lists.length
        ? h('div', { class: 'wireaddnew' }, h('label', { class: 'hint', i18n: 'wirebiz.for_list' }), pick, h('label', { class: 'ch' }, limited, h('span', { i18n: 'wirebiz.limited_label' })), add)
        : h('p', { class: 'hint' }, h('span', { i18n: 'wirebiz.no_lists' }), ' ', h('a', { href: '#/contacts/lists/of/' + b.id, i18n: 'wirebiz.make_list' })),
      dead.length ? h('details', { class: 'wireoff' }, h('summary', { text: t('wirebiz.switched_off_n', { count: dead.length }) }),
        h('ul', { class: 'plain wireaddrs' }, dead.map(a => h('li', { class: 'off' }, h('code', { class: 'wireaddr', text: a.address }),
          h('span', { class: 'hint', text: t('wirebiz.list_is', { group: listOf(a) || '?' }) }))))) : null,
      h('h3', { i18n: 'wirebiz.look' }), h('p', { class: 'hint', i18n: 'wirebiz.look_hint' }), lookBox);
  };
  load();
  return box;
}
