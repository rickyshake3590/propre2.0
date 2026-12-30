// The box for Export and Import: which tabs and slides, and for Import also the tab they go in.
const BundlePicker = (function () {
  const $ = id => document.getElementById(id);
  const box = $('bundle-picker');
  let done = null, noteFor = () => '', okFor = null;

  const slides = () => [...box.querySelectorAll('.bp-slide')];
  const ticked = () => slides().filter(b => b.checked).map(b => Number(b.value));

  function refresh() {
    const all = slides(), on = ticked();
    const mark = (el, n, of) => { el.checked = of > 0 && n === of; el.indeterminate = n > 0 && n < of; };
    mark($('bp-all'), on.length, all.length);
    box.querySelectorAll('.bp-tab').forEach(tab => {
      const mine = [...tab.querySelectorAll('.bp-slide')];
      const n = mine.filter(b => b.checked).length;
      if (mine.length) mark(tab.querySelector('.bp-whole'), n, mine.length);
    });
    $('bp-count').textContent = `${on.length} of ${all.length}`;
    const { text, danger, ok } = noteFor(on, $('bp-into').value, tabs());
    $('bp-note').textContent = text;
    $('bp-note').classList.toggle('is-bad', !!danger);
    $('bp-ok').textContent = ok || okFor;
    $('bp-ok').className = 'btn ' + (danger ? 'btn-danger' : 'btn-primary');
    $('bp-ok').disabled = !on.length;
  }
  // The tabs to take: those with a ticked slide, and empty ones when everything is ticked
  function tabs() {
    const all = slides().every(b => b.checked);
    return [...box.querySelectorAll('.bp-tab')].filter(tab => all || tab.querySelector('.bp-slide:checked')).map(tab => Number(tab.dataset.id));
  }
  function finish(answer) {
    const tell = done;
    done = null;
    if (box.open) box.close();
    if (tell) tell(answer);
  }

  // tabs: [{ id, name, slides: [{ id, name, detail }] }]. into: [[value, words]] or nothing. note(ids, into, tabs) => { text, danger, ok }
  // Answers { ids, into, tabs }, or null when it is cancelled
  function open({ title, ok, tabs: list, into, start, note }) {
    finish(null);
    noteFor = note;
    okFor = ok;
    $('bp-title').textContent = title;
    $('bp-list').innerHTML = list.map(s => `<div class="bp-tab" data-id="${s.id}"><label class="group-line bp-head"><input type="checkbox" class="bp-whole"${s.slides.length ? '' : ' disabled'}><span>${escapeHtml(s.name)}</span><small>${s.slides.length || 'empty'}</small></label>`
      + s.slides.map(t => `<label class="group-line ${t.look || ''}"><input type="checkbox" class="bp-slide" value="${t.id}" checked><span>${escapeHtml(t.name)}</span><small>${escapeHtml(t.detail)}</small></label>`).join('') + '</div>').join('');
    $('bp-into-field').hidden = !into;
    $('bp-into').innerHTML = (into || []).map(([v, words]) => `<option value="${v}">${escapeHtml(words)}</option>`).join('');
    if (into) $('bp-into').value = start;
    refresh();
    box.showModal();
    $('bp-list').scrollTop = 0;
    return new Promise(resolve => { done = resolve; });
  }

  box.addEventListener('change', e => {
    if (e.target.id === 'bp-all') slides().forEach(b => { b.checked = e.target.checked; });
    if (e.target.matches('.bp-whole')) e.target.closest('.bp-tab').querySelectorAll('.bp-slide').forEach(b => { b.checked = e.target.checked; });
    refresh();
  });
  box.addEventListener('close', () => finish(null));   // Escape
  $('bp-cancel').addEventListener('click', () => finish(null));
  $('bp-form').addEventListener('submit', e => { e.preventDefault(); finish({ ids: ticked(), into: $('bp-into').value, tabs: tabs() }); });
  return { open };
})();
