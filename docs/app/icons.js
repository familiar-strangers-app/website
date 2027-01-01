// What the icons mean (new-look 111 part 4): the page at #/help/icons, opened from Help's first heading. Every icon on it is
// drawn by whatever draws it elsewhere in the app, from the one set (ICONS), so it can't drift from the app.
//
// A row is here only while its icon is in the app and its name and line are true. SOON holds back one whose words are
// ready: take the word off its row and it shows. A new row needs its name and line, icons.<key> and icons.<key>_sub, in the
// three language files.
import { h, icon, star } from './lib.js?v=20270101160852';
import { t, sentenceGap } from './i18n.js?v=20270101160852';
import { badge } from './scan.js?v=20270101160852';
import { avatar } from './media.js?v=20270101160852';

const SOON = true;
const pic = name => () => icon(name, 20);
// speaker(on): the menu's speaker, from app.js. Two columns on a computer, one on a phone
const columns = speaker => [
  [['people', [
    ['connected', () => badge('link', 15)],
    ['on_app', () => badge('onapp', 15)],
    ['not_on_app', () => h('span', { class: 'mark-not_on_app' }, avatar({ name: 'A B' })), SOON],   // nobody can be invited to the app from your contacts yet
    ['follow', () => star(false, 20)],
    ['new', () => h('span', { class: 'navdot' })]]],
  ['menu', [
    ['menu', pic('menu')],
    ['profile', pic('profile')],
    ['inbox', pic('inbox'), SOON],   // the menu still says Updates (new-look 106 part 2)
    ['contacts', pic('contacts')],
    ['businesses', pic('building')],
    ['events', pic('events')],
    ['boards', pic('boards')],
    ['help', pic('help')],
    ['settings', pic('settings')],
    ['sound_on', () => speaker(true)],
    ['sound_off', () => speaker(false)]]]],
  [['press', [
    ['sax', () => h('span', { class: 'withsax' }, icon('sax', 20))],
    ['add', pic('plus')],
    ['edit', pic('pen')],
    ['share', pic('share')],
    ['filter', pic('filter')],
    ['more', pic('more')],
    ['save', pic('save')],
    ['listen', pic('play')],
    ['close', pic('x')]]],
  ['signs', [
    ['place', pic('place')],
    ['tick', pic('check')],
    ['pinned', pic('pin')],
    ['info', pic('info')],
    ['right', pic('next')],
    ['down', pic('down')]]]]];

const row = ([key, draw]) => h('li', { 'data-icon': key }, h('span', { class: 'iconpic', 'aria-hidden': 'true' }, draw()),
  h('span', {}, h('strong', { i18n: 'icons.' + key }), sentenceGap(), h('span', { i18n: 'icons.' + key + '_sub' })));
export const iconsCard = speaker => h('section', { class: 'card' },
  h('h1', { i18n: 'icons.heading' }), h('p', { class: 'hint', i18n: 'icons.sub' }),
  h('div', { class: 'iconcols' }, columns(speaker).map(col => h('div', {}, col.map(([part, rows]) => [
    h('h2', { i18n: 'icons.g_' + part }), h('ul', { class: 'plain' }, rows.filter(r => !r[2]).map(row))])))));

// Its row on Help, in the shape of an article, so it lists under Start here and Help's own search finds it by its name
export const iconsRow = () => ({ slug: 'icons', section: 'start', title: t('icons.heading'), text: t('icons.sub') });
