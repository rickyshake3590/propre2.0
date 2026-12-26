// The templates at the top of the Create tab. Choosing one fills in the form, so it can still be changed before + Create.
// To add one, copy a line. layout is big, small or both (see js/layout.js), and length is MM:SS.
(function () {
  const TEMPLATES = [
    { name: 'Sermon', type: 'countdown', length: '40:00', layout: 'big', clock: true },
    { name: 'BF Annc', type: 'countdown', length: '05:00', layout: 'big', clock: true },
    { name: '3MOF', type: 'countdown', length: '03:00', layout: 'small' },
    { name: 'ALTAR CALL', type: 'altar-call', length: '20:00', layout: 'big', clock: true, title: 'ALTAR CALL' },
    { name: 'Count up', type: 'countup', layout: 'big', clock: true },
    { name: 'Message', type: 'text', layout: 'big' },
    { name: 'Sermon + countdown', type: 'countdown', length: '40:00', layout: 'both', clock: true, small: { type: 'countdown', length: '05:00' } },
    { name: 'Sermon + count up', type: 'countdown', length: '40:00', layout: 'both', clock: true, small: { type: 'countup' } }
  ];
  const $ = id => document.getElementById(id);
  const list = $('template-list');
  const detail = t => (t.length ? formatTime(parseDuration(t.length)) : t.type === 'text' ? 'Text' : 'From 0:00') + (t.layout === 'small' ? ', small' : '') +
    (t.small ? `, clock, <i class="is-${t.small.type}">${smallTime(t.small.length || '0:00')}</i>` : '');

  list.innerHTML = TEMPLATES.map((t, i) =>
    `<button type="button" class="template ${t.small ? 'is-wide' : ''}" data-template="${i}" aria-pressed="false"><b>${escapeHtml(t.name)}</b><span>${detail(t)}</span></button>`).join('');

  function use(t) {
    resetCreateForm();
    if (t.type === 'text') { $('f-message').click(); return; }   // the switch beside the Title box, which also puts the cursor in it
    const type = $('f-type');
    type.value = t.type;
    type.dispatchEvent(new Event('change', { bubbles: true }));   // sets the colour that goes with the type
    $('f-name').value = t.name;
    $('f-title').value = t.title || '';
    $('f-duration').value = t.length || '';
    Layout.set('f', t.layout);
    if (t.small) {
      $('s-type').value = t.small.type;
      $('s-type').dispatchEvent(new Event('change'));
      $('s-duration').value = t.small.length || '';
    }
    $('f-show-current-time').checked = !!t.clock;
    updateFormPreview();
  }

  const mark = chosen => list.querySelectorAll('.template').forEach(b => b.setAttribute('aria-pressed', String(b === chosen)));
  list.addEventListener('click', e => {
    const b = e.target.closest('.template');
    if (!b) return;
    use(TEMPLATES[b.dataset.template]);
    mark(b);
  });
  $('create-form').addEventListener('reset', () => mark(null));
})();
