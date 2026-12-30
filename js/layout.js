// "What shows": Big timer or Small only, and the switch that puts a small timer on a big one. Used by the Create form (f) and the Edit form (e).
// Size and position are standard: big is large in the middle, small is in the bottom right corner.
// Nothing extra is saved. Small only is a timer of size XS or S, and Big + small is a timer with another one inside it,
// so timers made before this choice existed are shown correctly too.
const Layout = (function () {
  const $ = id => document.getElementById(id);
  const SMALL_SIZES = ['extra-small', 'small'];
  const isSmall = size => SMALL_SIZES.includes(size);
  const START = { big: { size: 'large', position: 'middle-center' }, small: { size: 'extra-small', position: 'bottom-right' } };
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
    return `<fieldset class="layout" id="${p}-layout"><legend>What shows</legend><div class="layout-row">${one('big', 'Big timer')}${one('small', 'Small only')}</div></fieldset>
      <p class="layout-note" id="${p}-layout-note"></p>`;
  }

  const radio = (p, value) => document.querySelector(`input[name="${p}-layout"][value="${value}"]`);

  // Makes the form match the values in it
  function sync(p) {
    if (!radio(p, 'big')) return;
    const isText = $(p + '-type').value === 'text';
    if (now[p] !== 'both' || isText) now[p] = isSmall($(p + '-size').value) ? 'small' : 'big';
    const mode = now[p];
    radio(p, mode === 'small' ? 'small' : 'big').checked = true;
    $(p + '-title-field').classList.toggle('no-title', mode === 'small' && !isText);   // only a big timer has a title
    $(p + '-layout').hidden = isText;   // a message sets its own size
    $(p + '-layout-note').textContent = !isText && mode === 'small' ? 'Only a small timer in the corner.' : '';
    // The small timer goes on and off with its own switch. A big timer can have one; a small one or a message cannot.
    $(p === 'f' ? 'f-small-section' : 'e-inset-fields').hidden = isText || mode === 'small';
    $(p + '-small-on').checked = mode === 'both';
    if (p === 'e') {
      $('e-small-body').hidden = mode !== 'both';
      $('e-small-length-field').hidden = $('e-small-over-line').hidden = kind() !== 'countdown';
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
      $('e-inset').value = keptInset || 'new';
      keptLook = [$('e-inset-position').value, $('e-inset-size').value];
      [$('e-inset-position').value, $('e-inset-size').value] = ['bottom-right', 'medium'];
    }
    syncPickers();
  }

  // Before the form's own listeners, so the preview already sees the new values
  document.addEventListener('change', e => {
    const m = /^([fe])-layout$/.exec(e.target.name || '');
    if (m) choose(m[1], e.target.value);
    const on = /^([fe])-small-on$/.exec(e.target.id || '');
    if (on) choose(on[1], e.target.checked ? 'both' : 'big');
  }, true);

  const smallName = big => `${big} small`.slice(-40);

  // ---------- The small timer in Edit ----------
  // It belongs to its slide and is changed together with it
  const kind = () => document.querySelector('input[name="e-kind"]:checked').value;
  const fields = s => ({ type: s.type === 'countup' ? 'countup' : 'countdown', duration_seconds: s.duration_seconds, count_over: s.count_over ? 1 : 0, colour: String(s.colour).toLowerCase() });
  let smallBase = null;    // the small timer as it was when the form was filled in; null for a new one

  function fillSmall(s) {
    const v = s ? fields(s) : { type: 'countdown', duration_seconds: 300, count_over: 0, colour: SMALL_COLOUR.countdown };
    smallBase = s ? { id: s.id, ...v } : null;
    document.querySelector(`input[name="e-kind"][value="${v.type}"]`).checked = true;
    $('e-small-length').value = v.type === 'countdown' ? formatTime(v.duration_seconds) : '05:00';
    $('e-small-over').checked = !!v.count_over;
    setColourField('e-small-colour', 'e-small-colour-picker', v.colour);
  }
  function readSmall() {
    const type = kind(), down = type === 'countdown', same = smallBase && smallBase.type === type;
    return {
      type, duration_seconds: down ? parseDuration($('e-small-length').value) : same ? smallBase.duration_seconds : 0,
      count_over: down ? ($('e-small-over').checked ? 1 : 0) : same ? smallBase.count_over : 0,
      colour: colourOf('e-small-colour', 'e-small-colour-picker').toLowerCase()
    };
  }
  // The settings of the small timer that differ from what is saved
  function smallChanges() {
    if (!smallBase || !$('e-small-length')) return [];
    const now = readSmall();
    return Object.keys(now).filter(k => now[k] !== smallBase[k]);
  }
  function smallDraft() {
    const now = readSmall(), draft = { ...timers.find(x => x.id === smallBase.id) };
    smallChanges().forEach(k => { draft[k] = now[k]; });
    return draft;
  }
  // Changed somewhere else, for example its length in Timer Controls: the form follows while nothing is typed here
  function followSmall() {
    const s = smallBase && timers.find(x => x.id === smallBase.id);
    if (!s || !$('e-small-length') || smallChanges().length || JSON.stringify(smallBase) === JSON.stringify({ id: s.id, ...fields(s) })) return;
    fillSmall(s);
    syncPickers();
  }
  function kindChosen() {
    setColourField('e-small-colour', 'e-small-colour-picker', SMALL_COLOUR[kind()]);   // the usual one; it can be changed after
    syncPickers();
  }
  // The small timer that Save will make, when the slide has none yet
  function newSmall(bigName) {
    const now = readSmall();
    return {
      id: 'new', name: smallName(bigName), title: '', ...now, duration_seconds: now.duration_seconds || 0, count_over: !!now.count_over,
      position: 'bottom-right', size: 'extra-small', show_title: false, show_current_time: false
    };
  }

  const titleIn = p => (now[p] === 'small' && $(p + '-type').value !== 'text' ? '' : $(p + '-title').value.trim());

  return {
    titleIn, mode: p => now[p], SMALL_COLOUR, smallName, newSmall, smallChanges, smallDraft, followSmall, kindChosen, of, tag, html, sync, set: choose,
    // A form was filled in again: with a saved timer, or empty
    fill(p, t) {
      kept[p] = {};
      delete keptClock[p];
      if (p === 'e') { keptInset = ''; keptLook = null; fillSmall(t && insetOf(t)); }
      now[p] = t && t.inset_id != null ? 'both' : 'big';
    }
  };
})();
