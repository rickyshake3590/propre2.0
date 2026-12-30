// The templates at the top of the Create tab, and the part of the settings where they are added, changed and removed.
// Choosing one fills in the form, so it can still be changed before + Create. Kept on this Mac (js/kept.js), not in the slides.
// { name, type, length: MM:SS, layout: big, small or both (js/layout.js), clock, title, over, click (starts when clicked; without it, the usual for its type), colour, text, small: { type, length } }
(function () {
  const KEY = 'propre_templates';
  const USUAL = [
    { name: 'Sermon', type: 'countdown', length: '40:00', layout: 'big', clock: true },
    { name: '3MOF', type: 'countdown', length: '03:00', layout: 'small' },
    { name: 'ALTAR CALL', type: 'altar-call', length: '20:00', layout: 'big', clock: true, title: 'ALTAR CALL' },
    { name: 'Count up', type: 'countup', layout: 'big', clock: true },
    { name: 'Message', type: 'text', layout: 'big' },
    { name: 'Sermon + countdown', type: 'countdown', length: '40:00', layout: 'both', clock: true, small: { type: 'countdown', length: '05:00' } },
    { name: 'Sermon + count up', type: 'countdown', length: '40:00', layout: 'both', clock: true, small: { type: 'countup' } }
  ];
  const $ = id => document.getElementById(id);
  const list = $('template-list');
  const right = t => t && typeof t === 'object' && typeof t.name === 'string' && t.name && ['countdown', 'countup', 'altar-call', 'text'].includes(t.type);
  let mine = null;    // null: the usual ones
  try { const kept = JSON.parse(localStorage.getItem(KEY)); if (Array.isArray(kept)) mine = kept.filter(right); } catch (e) { /* the usual ones */ }
  const all = () => mine || USUAL;
  function keep(next) {
    mine = next;
    if (mine) localStorage.setItem(KEY, JSON.stringify(mine)); else localStorage.removeItem(KEY);
    draw();
  }

  const timed = type => type === 'countdown' || type === 'altar-call';
  const isLength = v => parseDuration(v || '') > 0;
  const detail = t => (timed(t.type) ? formatTime(parseDuration(t.length || '') || 0) : t.type === 'text' ? 'Text' : 'From 0:00') + (t.type !== 'text' && t.layout === 'small' ? ', small' : '')
    + (t.type !== 'text' && t.layout === 'both' && t.small ? `${t.clock ? ', clock' : ''}, <i class="is-${t.small.type === 'countup' ? 'countup' : 'countdown'}">${escapeHtml(smallTime(t.small.length || '0:00'))}</i>` : '');

  // Lines of up to three buttons. One with two times on it needs more room, and each line is filled to the end.
  function widths(ts) {
    const out = [];
    let line = [], used = 0;
    const end = () => { line.forEach(() => out.push(['', 'is-full', 'is-half', ''][line.length])); line = []; used = 0; };
    ts.forEach(t => { const w = t.layout === 'both' && t.type !== 'text' ? 3 : 2; if (used + w > 6) end(); line.push(t); used += w; });
    end();
    return out;
  }

  function draw() {
    const ts = all(), wide = widths(ts);
    list.innerHTML = ts.map((t, i) =>
      `<button type="button" class="template ${wide[i]} ${t.layout === 'both' ? 'is-both' : ''}" data-template="${i}" aria-pressed="false"><b>${escapeHtml(t.name)}</b><span>${detail(t)}</span></button>`).join('');
    list.hidden = !ts.length;
    $('tm-list').innerHTML = ts.map((t, i) => `<div class="tm-row" data-i="${i}"><span class="tm-words"><b>${escapeHtml(t.name)}</b><small>${detail(t)}</small></span>
      <button type="button" data-do="up" aria-label="Move up" title="Move up" ${i ? '' : 'disabled'}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 15l6-6 6 6"/></svg></button>
      <button type="button" data-do="down" aria-label="Move down" title="Move down" ${i < ts.length - 1 ? '' : 'disabled'}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9l6 6 6-6"/></svg></button>
      <button type="button" data-do="edit">Edit</button>
      <button type="button" class="tm-bin" data-do="remove" aria-label="Remove" title="Remove">${ICONS.trash || '&times;'}</button></div>`).join('');
    $('tm-reset').hidden = !mine;
  }

  // ---------- Choosing one in Create ----------
  function use(t) {
    resetCreateForm();
    if (t.type === 'text') {
      $('f-message').click();   // the switch beside the Title box, which also puts the cursor in it
      if (t.text) {
        $('f-text').value = t.text;
        $('f-name').value = t.name;
        $('f-text').dispatchEvent(new Event('input', { bubbles: true }));
      }
    } else {
      const type = $('f-type');
      type.value = t.type;
      type.dispatchEvent(new Event('change', { bubbles: true }));   // sets the colour that goes with the type
      $('f-name').value = t.name;
      $('f-title').value = t.title || '';
      $('f-duration').value = t.length || '';
      Layout.set('f', t.layout || 'big');
      if (t.layout === 'both' && t.small) {
        $('s-type').value = t.small.type;
        $('s-type').dispatchEvent(new Event('change'));
        $('s-duration').value = t.small.length || '';
      }
      $('f-show-current-time').checked = !!t.clock;
      if ('click' in t) $('f-click-start').checked = !!t.click;
      if (t.over && timed(t.type)) $('f-at-zero').value = 'over';
    }
    if (t.colour) { setColourField('f-colour', 'f-colour-picker', t.colour); syncPickers(); }
    updateFormPreview();
  }

  const mark = chosen => list.querySelectorAll('.template').forEach(b => b.setAttribute('aria-pressed', String(b === chosen)));
  list.addEventListener('click', e => {
    const b = e.target.closest('.template');
    if (!b) return;
    use(all()[b.dataset.template]);
    mark(b);
  });
  $('create-form').addEventListener('reset', () => mark(null));
  $('template-edit').addEventListener('click', () => { show(null); SettingsPanel.openAt('tm-view'); });

  // ---------- The settings ----------
  let at = -1;   // the one in the form, -1 for a new one
  function show(t) {
    $('tm-view').hidden = !!t;
    $('tm-form').hidden = !t;
    $('set-templates').querySelector('.set-name').textContent = !t ? 'Templates' : at < 0 ? 'New template' : 'Change template';
    if (!t) return;
    $('tm-name').value = t.name || '';
    $('tm-type').value = t.type || 'countdown';
    $('tm-length').value = t.length || '';
    $('tm-text').value = t.text || '';
    $('tm-title').value = t.title || '';
    $('tm-layout').value = t.layout || 'big';
    $('tm-small-type').value = (t.small && t.small.type) || 'countdown';
    $('tm-small-length').value = (t.small && t.small.length) || '05:00';
    $('tm-clock').checked = !!t.clock;
    $('tm-over').checked = !!t.over;
    $('tm-click').checked = 'click' in t ? !!t.click : clickDefault($('tm-type').value);
    setColourField('tm-colour', 'tm-colour-picker', t.colour || 'white');
    syncPickers();
    $('tm-note').textContent = '';
    fit();
    document.querySelector('.set-body').scrollTop = 0;
    $('tm-name').focus();
  }
  // Only the boxes that mean something for this type
  function fit() {
    const type = $('tm-type').value, text = type === 'text';
    $('tm-length-line').hidden = !timed(type);
    $('tm-over-line').hidden = !timed(type);
    $('tm-text-line').hidden = !text;
    $('tm-timer').hidden = text;
    $('tm-title-line').style.visibility = $('tm-layout').value === 'small' ? 'hidden' : '';   // only a big timer has a title
    $('tm-small-line').hidden = $('tm-layout').value !== 'both';
    $('tm-small-length-line').hidden = $('tm-small-type').value !== 'countdown';
  }
  $('tm-type').addEventListener('change', () => { $('tm-click').checked = clickDefault($('tm-type').value); });
  ['tm-type', 'tm-layout', 'tm-small-type'].forEach(id => $(id).addEventListener('change', fit));

  $('tm-form').addEventListener('input', () => { $('tm-note').textContent = ''; });

  $('tm-add').addEventListener('click', () => { at = -1; show({ clock: true }); });
  $('tm-cancel').addEventListener('click', () => show(null));
  $('tm-form').addEventListener('submit', e => {
    e.preventDefault();
    const say = (id, text) => { $('tm-note').textContent = text; $(id).focus(); };
    const type = $('tm-type').value, layout = type === 'text' ? 'big' : $('tm-layout').value, v = id => $(id).value.trim();
    if (!v('tm-name')) return say('tm-name', 'Give it a name.');
    if (timed(type) && !isLength(v('tm-length'))) return say('tm-length', 'Type the length as MM:SS, like 05:00.');
    const small = $('tm-small-type').value;
    if (layout === 'both' && small === 'countdown' && !isLength(v('tm-small-length'))) return say('tm-small-length', 'Type the length of the small timer as MM:SS, like 05:00.');
    const colour = colourOf('tm-colour', 'tm-colour-picker'), was = at < 0 ? null : all()[at];
    const t = { name: v('tm-name'), type, layout };
    if (type === 'text') { if (v('tm-text')) t.text = v('tm-text'); } else {
      if (timed(type)) t.length = v('tm-length');
      if (v('tm-title') && v('tm-layout') !== 'small') t.title = v('tm-title');
      if ($('tm-clock').checked) t.clock = true;
      if (timed(type) && $('tm-over').checked) t.over = true;
      if ($('tm-click').checked !== clickDefault(type)) t.click = $('tm-click').checked;
      if (layout === 'both') t.small = small === 'countdown' ? { type: small, length: v('tm-small-length') } : { type: small };
    }
    if (colour !== 'white' || (was && was.colour)) t.colour = colour;
    const next = [...all()];
    if (at < 0) next.push(t); else next[at] = t;
    keep(next);
    show(null);
  });
  $('tm-list').addEventListener('click', e => {
    const b = e.target.closest('button');
    if (!b) return;
    const i = Number(b.closest('.tm-row').dataset.i), next = [...all()], before = mine;
    if (b.dataset.do === 'edit') { at = i; return show(next[i]); }
    if (b.dataset.do === 'remove') {
      const [gone] = next.splice(i, 1);
      keep(next);
      return Toast.show(`Template "${gone.name}" removed.`, { button: 'Undo', run: () => keep(before), seconds: 10 });
    }
    const to = i + (b.dataset.do === 'up' ? -1 : 1);
    [next[i], next[to]] = [next[to], next[i]];
    keep(next);
    const again = $('tm-list').children[to].querySelector(`[data-do="${b.dataset.do}"]`);
    (again.disabled ? $('tm-list').children[to].querySelector('[data-do="edit"]') : again).focus();
  });
  $('tm-reset').addEventListener('click', () => {
    const before = mine;
    keep(null);
    Toast.show('The usual templates are back.', { button: 'Undo', run: () => keep(before), seconds: 10 });
  });
  draw();
})();
