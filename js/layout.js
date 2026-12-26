// "What shows": Big timer, Small only, or Big + small. Used by the Create form (f) and the Edit form (e).
// Size and position are standard: big is large in the middle, small is in the bottom right corner.
// Nothing extra is saved. Small only is a timer of size XS or S, and Big + small is a timer with another one inside it,
// so timers made before this choice existed are shown correctly too.
const Layout = (function () {
  const $ = id => document.getElementById(id);
  const SMALL_SIZES = ['extra-small', 'small'];
  const isSmall = size => SMALL_SIZES.includes(size);
  const START = { big: { size: 'large', position: 'middle-center' }, small: { size: 'extra-small', position: 'bottom-right' } };
  const NOTE = {
    big: 'One big timer on this slide.',
    small: 'Only a small timer. There is no big timer on this slide.',
    both: 'The clock goes on the left and the small timer on the right.'
  };
  const now = { f: 'big', e: 'big' };
  const kept = { f: {}, e: {} };    // size and position of the choice that was left, for when it is chosen again
  const SMALL_COLOUR = { countdown: 'yellow', countup: 'red' };
  let keptInset = '';
  const keptClock = {};
  let keptLook = null;    // how the small one was placed before Big + small was chosen in Edit

  // The choice as words for a saved timer
  function of(t) {
    if (isBlank(t)) return '';
    if (insetOf(t)) return 'both';
    return isSmall(t.size) ? 'small' : 'big';
  }
  const tag = t => ({ small: '<span class="layout-tag">Small only</span>', both: '<span class="layout-tag is-both">Big + small</span>' }[of(t)] || '');

  function html(p) {
    const one = (value, text) => `<label class="layout-pick"><input type="radio" name="${p}-layout" value="${value}" ${value === 'big' ? 'checked' : ''}><span class="layout-pic is-${value}" aria-hidden="true"></span>${text}</label>`;
    return `<fieldset class="layout" id="${p}-layout"><legend>What shows</legend><div class="layout-row">${one('big', 'Big timer')}${one('small', 'Small only')}${one('both', 'Big + small')}</div></fieldset>
      <p class="layout-note" id="${p}-layout-note"></p>`;
  }

  const radio = (p, value) => document.querySelector(`input[name="${p}-layout"][value="${value}"]`);

  // Makes the form match the values in it
  function sync(p) {
    if (!radio(p, 'big')) return;
    const isText = $(p + '-type').value === 'text';
    if (now[p] !== 'both' || isText) now[p] = isSmall($(p + '-size').value) ? 'small' : 'big';
    const mode = now[p];
    radio(p, mode).checked = true;
    radio(p, 'both').disabled = isText;
    const t = p === 'e' ? timers.find(x => x.id === editorId) : null;
    const host = t && hostOf(t);
    // A timer inside another one is always the small one
    $(p + '-layout').hidden = !!host || isText;   // a message sets its own size
    $(p + '-layout-note').innerHTML = host
      ? `This is the small timer inside <b>${escapeHtml(host.name)}</b>. <button type="button" class="link-btn" data-edit-host="${host.id}">Edit ${escapeHtml(host.name)}</button>`
      : isText ? '' : NOTE[mode];
    if (p === 'f') {
      $('f-small-section').hidden = mode !== 'both';
    } else {
      const inset = $('e-inset');
      $('e-inset-fields').hidden = mode !== 'both';
      inset.required = mode === 'both';
      const isNew = inset.value.startsWith('new-');
      $('e-new-small').hidden = !isNew;
      $('e-new-length-field').hidden = $('e-new-over-line').hidden = inset.value === 'new-countup';
    }
  }

  function choose(p, mode) {
    const from = now[p] === 'small' ? 'small' : 'big';
    const to = mode === 'small' ? 'small' : 'big';
    if (from !== to) {
      kept[p][from] = { size: $(p + '-size').value, position: $(p + '-position').value };
      const next = kept[p][to] || START[to];
      $(p + '-size').value = next.size;
      $(p + '-position').value = next.position;
    }
    const was = now[p];
    now[p] = mode;
    // Big + small starts with the clock on. It can be switched off, and goes back when another choice is made.
    const clock = $(p + '-show-current-time');
    if (mode === 'both' && was !== 'both') { keptClock[p] = clock.checked; clock.checked = true; }
    else if (was === 'both' && mode !== 'both' && p in keptClock) { clock.checked = keptClock[p]; }
    if (p === 'f') {
      $('f-double').checked = mode === 'both';
      $('f-double').dispatchEvent(new Event('change'));
    } else if (was === 'both' && mode !== 'both') {
      keptInset = $('e-inset').value;
      $('e-inset').value = '';
      if (keptLook) [$('e-inset-position').value, $('e-inset-size').value] = keptLook;
    } else if (was !== 'both' && mode === 'both') {
      $('e-inset').value = keptInset || 'new-countdown';
      keptLook = [$('e-inset-position').value, $('e-inset-size').value];
      [$('e-inset-position').value, $('e-inset-size').value] = ['bottom-right', 'medium'];
      if ($('e-inset').selectedIndex < 0) $('e-inset').value = '';
    }
    syncPickers();
  }

  // Before the form's own listeners, so the preview already sees the new values
  document.addEventListener('change', e => {
    const m = /^([fe])-layout$/.exec(e.target.name || '');
    if (m) choose(m[1], e.target.value);
  }, true);

  document.addEventListener('click', e => {
    const b = e.target.closest('[data-edit-host]');
    if (!b) return;
    $('edit-pick').value = b.dataset.editHost;
    $('edit-pick').dispatchEvent(new Event('change', { bubbles: true }));
  });

  const smallName = big => `${big} small`.slice(-40);

  // The small timer that Save will make, when Edit is asked for a new one
  function newSmall(bigName) {
    const type = $('e-inset').value.replace('new-', '');
    return {
      id: 'new', name: smallName(bigName), title: '', type, duration_seconds: type === 'countup' ? 0 : parseDuration($('e-new-length').value) || 0,
      position: 'bottom-right', size: 'extra-small', colour: SMALL_COLOUR[type], show_title: false, show_current_time: false,
      count_over: type === 'countdown' && $('e-new-over').checked
    };
  }

  return {
    SMALL_COLOUR, smallName, newSmall, of, tag, html, sync, set: choose,
    // A form was filled in again: with a saved timer, or empty
    fill(p, t) {
      kept[p] = {};
      delete keptClock[p];
      if (p === 'e') { keptInset = ''; keptLook = null; }
      now[p] = t && t.inset_id != null ? 'both' : 'big';
    },
    // From the right-click menu
    toggle: t => organise(t.id, of(t) === 'small' ? START.big : START.small)
  };
})();
