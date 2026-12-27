// The join form (docs/join.html): checks and sends the form, then the character counters. Moved here from the
// page's two inline scripts as they were (review-fixes 37), since the page's policy runs no inline script.
  (function () {
    var form = document.getElementById('join-form');
    var errorBox = document.getElementById('error');
    var button = document.getElementById('submit');
    var touch = window.FS_FIRST_TOUCH || {};

    // Who invited them, from a personal invite link (?i=tim) only. Nothing is sent otherwise.
    var invitedBy = touch.invite ? 'Invited by @' + String(touch.invite).replace(/^@/, '').slice(0, 60) : null;

    // True while showError puts the cursor in a box: the city list stays shut then, or it would cover the words.
    var quietFocus = false;

    // What's wrong goes under its box, and the boxes it's about are outlined in red and point to the words. With no box
    // (the send failed) the words go just above the button. A copy of the page from before the new look has no .fld.
    function showError(msg, boxes) {
      var first = boxes && boxes[0];
      if (first) {
        var fld = first.closest('.fld');
        if (fld) fld.appendChild(errorBox); else first.closest('label').insertAdjacentElement('afterend', errorBox);
        boxes.forEach(function (el) { el.setAttribute('aria-invalid', 'true'); el.setAttribute('aria-describedby', 'error'); });
      } else button.insertAdjacentElement('beforebegin', errorBox);
      errorBox.textContent = msg;
      errorBox.hidden = false;
      if (first) { quietFocus = true; first.focus(); quietFocus = false; }
      errorBox.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }

    function clearError() {
      errorBox.hidden = true;
      errorBox.textContent = '';
      form.querySelectorAll('[aria-invalid]').forEach(function (el) { el.removeAttribute('aria-invalid'); el.removeAttribute('aria-describedby'); });
    }

    function showThanks(title, body) {
      if (title) document.getElementById('thanks-title').textContent = title;
      if (body) document.getElementById('thanks-body').textContent = body;
      document.getElementById('panel').hidden = true;
      document.getElementById('thanks').hidden = false;
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    function val(name) { return (form[name].value || '').trim(); }

    // The city. city() gives the stored name of the main city in the box, exactly as the page's list spells it, since
    // the database links a sign-up to a city by that name only. '' when the box holds no main city.
    var cityInput = form.city_choice;
    var city = cityInput.tagName === 'SELECT' ? oldCityPicker() : cityPicker();

    // A copy of the page from before new-look 65b, still in a phone's cache: a select, with a free-text box for
    // "Somewhere else". It works as it did.
    function oldCityPicker() {
      var otherField = document.getElementById('city-other-field');
      cityInput.addEventListener('change', function () {
        otherField.hidden = cityInput.value !== 'other';
        if (!otherField.hidden) form.city_other.focus();
      });
      return function () { return cityInput.value === 'other' ? val('city_other') : cityInput.value; };
    }

    // Lower case, no accents, no outer spaces: how typed words and cities are compared.
    function fold(s) { return s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim(); }

    // A country's name in the browser's own language, or '' when the browser can't say.
    function countryNamer() {
      try {
        var langs = Array.prototype.slice.call(navigator.languages || []).concat('en');
        var names = new Intl.DisplayNames(langs, { type: 'region', fallback: 'none' });
        return function (code) { try { return names.of(code) || ''; } catch (e) { return ''; } };
      } catch (e) { return function () { return ''; }; }
    }

    // The typing box with the main cities listed under it. What's in the box is all there is to know: picking a line
    // writes it there, and city() reads it back.
    function cityPicker() {
      var list = document.getElementById('city-list');
      var country = countryNamer();
      var active = null; // the line the arrow keys are on
      var cities = Array.prototype.map.call(list.children, function (line, i) {
        var name = line.textContent.trim(), code = line.getAttribute('data-cc'), of = country(code);
        // Singapore and Hong Kong are their own country, in any language
        var alone = !of || code === 'SG' || code === 'HK' || fold(of).indexOf(fold(name)) !== -1;
        line.id = 'city-' + i;
        line.textContent = alone ? name : name + ', ' + of;
        line.setAttribute('aria-selected', 'false');
        return { name: name, line: line, nameKey: fold(name), lineKey: fold(line.textContent) };
      });

      function highlight(line) {
        if (active) active.setAttribute('aria-selected', 'false');
        active = line;
        if (!line) { cityInput.removeAttribute('aria-activedescendant'); return; }
        line.setAttribute('aria-selected', 'true');
        cityInput.setAttribute('aria-activedescendant', line.id);
        line.scrollIntoView({ block: 'nearest' });
      }
      function close() {
        highlight(null);
        list.hidden = true;
        cityInput.setAttribute('aria-expanded', 'false');
      }
      // Shows the lines holding what's typed, all of them for an empty box; no list at all when none does
      function open() {
        var typed = fold(cityInput.value), any = false;
        cities.forEach(function (c) {
          var fits = c.lineKey.indexOf(typed) !== -1;
          c.line.hidden = !fits;
          any = any || fits;
        });
        highlight(null);
        list.hidden = !any;
        list.scrollTop = 0;
        cityInput.setAttribute('aria-expanded', String(any));
      }
      function pick(line) { cityInput.value = line.textContent; close(); }
      function current() {
        var typed = fold(cityInput.value);
        var hit = cities.filter(function (c) { return c.nameKey === typed || c.lineKey === typed; })[0];
        return hit ? hit.name : '';
      }

      cityInput.addEventListener('focus', function () { if (!quietFocus && !current()) open(); });
      cityInput.addEventListener('click', function () { if (list.hidden) open(); });
      cityInput.addEventListener('input', open);
      cityInput.addEventListener('blur', close);
      cityInput.addEventListener('keydown', function (e) {
        if (e.isComposing) return; // Enter and the arrows belong to the keyboard's own word list (Japanese)
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          e.preventDefault();
          if (list.hidden) open();
          var lines = cities.filter(function (c) { return !c.line.hidden; }).map(function (c) { return c.line; });
          if (list.hidden || !lines.length) return;
          var step = e.key === 'ArrowDown' ? 1 : -1, at = active ? lines.indexOf(active) + step : (step === 1 ? 0 : -1);
          highlight(lines[(at + lines.length) % lines.length]);
        } else if (e.key === 'Enter') {
          if (active) { e.preventDefault(); pick(active); } else close();
        } else if (e.key === 'Escape') close();
      });
      list.addEventListener('mousedown', function (e) { e.preventDefault(); }); // the cursor stays in the box
      list.addEventListener('click', function (e) { var line = e.target.closest('li'); if (line) pick(line); });
      return current;
    }

    // The LinkedIn box takes any web link. Typed with no scheme ("linkedin.com/in/x", or "x.com:8080/a" with a port)
    // it gets https:// in front; http:// and https:// stay as typed; any other scheme (javascript:, mailto:, data:)
    // gives false. Empty gives ''. The database holds sign-ups to the same rule (signups_linkedin_web).
    function webLink(v) {
      if (!v) return '';
      if (/^https?:\/\//i.test(v)) return v;
      if (/^[a-z][a-z0-9+.\-]*:/i.test(v) && !/^[a-z0-9.\-]+:\d+($|[\/?#])/i.test(v)) return false;
      return 'https://' + v.replace(/^\/+/, '');
    }
    function radio(name) { var el = form.querySelector('input[name="' + name + '"]:checked'); return el ? el.value : null; }

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      clearError();

      if (val('website')) { showThanks(); return; } // bot: pretend it worked

      var cityBox = cityInput.value === 'other' && form.city_other ? form.city_other : cityInput;
      var noCity = !val(cityBox.name);
      var empty = ['first_name', 'last_name', 'email'].filter(function (name) { return !val(name); }).map(function (name) { return form[name]; });
      if (empty.length) { showError('Please fill in the fields marked with *.', noCity ? empty.concat(cityBox) : empty); return; }
      if (noCity) { showError('Please choose the city you’re based in or closest to.', [cityBox]); return; }
      if (!city()) { showError('That’s not one of our main cities yet. Pick the closest one.', [cityBox]); return; }
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(val('email'))) { showError('That email address doesn’t look right.', [form.email]); return; }
      var linkedin = webLink(val('linkedin'));
      if (linkedin === false) { showError('Use a web address for your LinkedIn, starting with https://', [form.linkedin]); return; }
      if (linkedin.length > 300) { showError('That link is too long. Please keep it to 300 characters, https:// included.', [form.linkedin]); return; }

      if (!form.consent.checked) { showError('Please tick the first box to agree to the terms.', [form.consent]); return; }

      var topics = Array.prototype.map.call(form.querySelectorAll('input[name="topics"]:checked'), function (el) { return el.value; });

      // consent is box 1 (required); hear_from is box 2 (optional; unticked means no invites or news emails to start with)
      var row = {
        first_name: val('first_name'),
        last_name: val('last_name'),
        email: val('email').toLowerCase(),
        city: city(),
        linkedin: linkedin || null,
        host_interest: radio('host_interest'),
        share_interest: radio('share_interest'),
        topics: topics,
        consent: true,
        consent_text: document.getElementById('consent-text').textContent.trim(),
        hear_from: form.hear_from.checked,
        hear_from_text: document.getElementById('hear-from-text').textContent.trim(),
        invited_by: invitedBy,
        heard_about: invitedBy,
        invite_code: touch.invite || null,
        src_card_code: touch.card || null,
        src_tag: touch.tag || null,
        src_event: touch.event || null,
        src_wire_sender: touch.wire_sender || null,
        src_wire_promo: touch.wire_promo || null,
        first_source: touch.source || null,
        first_landing: touch.landing || null,
        referrer: touch.referrer || null,
        utm: touch.utm || {},
        language: (navigator.language || '').slice(0, 20) || null
      };
      // came from an email invite to someone not on the app: the database works out who invited them
      if (touch.guest_invite) row.src_invite = touch.guest_invite;
      // every door they came through, earliest first (track.js): the database credits each one
      var doors = Array.isArray(window.FS_DOORS) ? window.FS_DOORS.slice(0, 20) : [];
      if (doors.length) row.src_doors = doors;

      var cfg = window.FS_CONFIG || {};
      if (!cfg.SUPABASE_URL || cfg.SUPABASE_URL.indexOf('YOUR-PROJECT') !== -1) {
        showError('The form isn’t connected yet. Add your Supabase details to config.js.');
        return;
      }

      button.disabled = true;
      button.textContent = 'Sending…';

      var headers = {
        'apikey': cfg.SUPABASE_ANON_KEY,
        'Content-Type': 'application/json',
        'Prefer': 'return=minimal'
      };
      // Older "anon" keys (starting eyJ) also go in Authorization.
      // Newer publishable keys (sb_publishable_...) go in apikey only.
      if (/^eyJ/.test(cfg.SUPABASE_ANON_KEY || '')) headers['Authorization'] = 'Bearer ' + cfg.SUPABASE_ANON_KEY;

      var base = cfg.SUPABASE_URL.replace(/\/+$/, '');
      // The form is answered: the doors have gone with it, so the browser starts afresh (ticket 45)
      function forgetDoors() {
        try { localStorage.removeItem('fs_doors'); localStorage.removeItem('fs_first_touch'); } catch (e) {}
      }
      // Already on the list: the doors are kept against the first sign-up (signup_repeat_doors, which answers the
      // same whatever the email). Three tries; if none works the list stays for next time. The person sees the same
      // words either way.
      function sendRepeat(tries) {
        return fetch(base + '/rest/v1/rpc/signup_repeat_doors', {
          method: 'POST', headers: headers, body: JSON.stringify({ p_email: row.email, p_doors: doors })
        }).then(function (r) { if (!r.ok) throw new Error('repeat ' + r.status); forgetDoors(); })
          .catch(function () {
            if (tries <= 1) return;
            return new Promise(function (ok) { setTimeout(ok, 800 * (4 - tries)); }).then(function () { return sendRepeat(tries - 1); });
          });
      }

      fetch(base + '/rest/v1/signups', {
        method: 'POST',
        headers: headers,
        body: JSON.stringify(row)
      }).then(function (res) {
        if (res.ok) { forgetDoors(); showThanks(); return; }
        return res.json().catch(function () { return {}; }).then(function (body) {
          var msg = String((body && (body.message || body.details)) || '');
          if (res.status === 409 && msg.indexOf('signups_email_unique') !== -1) {
            showThanks('You’re already on the list.', 'That email is already signed up, so there’s nothing more to do. See you at the next event.');
            if (doors.length) return sendRepeat(3);
            forgetDoors();
          } else if (res.status === 429 || (body && body.code === 'PT429')) {
            // the database takes only so many sign-ups a minute (join_form_flood_brake)
            showError('Lots of people are joining right now. Please try again in a minute.');
          } else {
            showError('Something went wrong sending the form. Please try again in a minute.');
          }
        });
      }).catch(function () {
        showError('We couldn’t reach the server. Check your connection and try again.');
      }).then(function () {
        button.disabled = false;
        button.textContent = 'Join the list';
      });
    });
  })();

// Character counters: text boxes always, one-line fields once 70% full
document.querySelectorAll('#join-form input[maxlength], #join-form textarea[maxlength]').forEach(function (el) {
  if (['email', 'url', 'number'].indexOf(el.type) !== -1) return;
  var max = Number(el.getAttribute('maxlength')), out = document.createElement('span');
  out.className = 'count'; out.setAttribute('aria-live', 'polite');
  el.insertAdjacentElement('afterend', out);
  function update() {
    var n = Array.from(el.value).length;
    out.textContent = n + ' / ' + max;
    out.hidden = el.tagName !== 'TEXTAREA' && n < max * 0.7;
    out.classList.toggle('full', n >= max);
  }
  el.addEventListener('input', update); update();
});
