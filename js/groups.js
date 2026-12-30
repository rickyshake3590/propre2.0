// "+ Group" above Timer Previews: a name and a list of slides to tick, so several slides go into one group at once.
// The same box opens from a group's Edit button. Nothing here changes the big screen.
const Groups = (function () {
  const $ = id => document.getElementById(id);
  const box = $('group-box');
  let editing = '';     // the group that is being changed; empty for a new one

  const note = text => { $('group-note').textContent = text; };
  const count = () => {
    const n = box.querySelectorAll('.group-pick:checked').length;
    $('group-count').textContent = n ? `${n} ticked` : '';
  };

  function open(name, ticked = []) {
    editing = name || '';
    $('group-title').textContent = editing ? 'Edit group' : 'New group';
    $('group-name').value = editing;
    $('group-save').textContent = editing ? 'Save' : 'Make group';
    $('group-remove').hidden = !editing;
    $('group-list').innerHTML = topTimers().map(t => {
      const g = groupOf(t);
      const on = editing ? g === editing : ticked.includes(t.id);
      return `<label class="group-line ${highlightClass(t)}"><input type="checkbox" class="group-pick" value="${t.id}" ${on ? 'checked' : ''}><span>${escapeHtml(t.name)}</span>${g && g !== editing ? `<small>in ${escapeHtml(g)}</small>` : ''}</label>`;
    }).join('');
    $('group-swatches').innerHTML = swatchesHTML(Services.groupColour(editing), TAB_COLOURS, 'No colour');
    note('');
    count();
    box.showModal();
    $('group-name').focus();
  }

  // Puts each slide in its group, one after another, and draws once at the end
  async function move(changes, name) {
    const buttons = box.querySelectorAll('.modal-actions .btn');
    buttons.forEach(b => { b.disabled = true; });
    try {
      for (const [id, group] of changes) {
        const t = timers.find(x => x.id === id);
        if (t && groupOf(t) !== group) Object.assign(t, await updateTimer(id, { group_name: group }));
      }
      const colour = $('group-swatches').querySelector('[aria-pressed="true"]').dataset.highlight;
      if (editing !== name || Services.groupColour(name) !== colour) await Services.colourGroup(name, name ? colour : '', editing);
      box.close();
    } catch (e) {
      note(e.message);
    } finally {
      buttons.forEach(b => { b.disabled = false; });
      renderAll();
    }
  }

  $('group-form').addEventListener('submit', e => {
    e.preventDefault();
    const name = $('group-name').value.trim();
    const picks = [...box.querySelectorAll('.group-pick')];
    if (!name) { note('Give the group a name.'); $('group-name').focus(); return; }
    if (!picks.some(p => p.checked)) return note('Tick at least one slide.');
    move(picks.flatMap(p => {
      const id = Number(p.value);
      if (p.checked) return [[id, name]];
      const t = timers.find(x => x.id === id);
      return editing && t && groupOf(t) === editing ? [[id, '']] : [];
    }), name);
  });
  $('group-remove').addEventListener('click', () => move(timers.filter(t => Services.inView(t) && groupOf(t) === editing).map(t => [t.id, '']), ''));
  $('group-swatches').addEventListener('click', e => {
    const b = e.target.closest('.swatch');
    if (b) $('group-swatches').querySelectorAll('.swatch').forEach(x => x.setAttribute('aria-pressed', String(x === b)));
  });
  $('group-cancel').addEventListener('click', () => box.close());
  $('group-list').addEventListener('change', () => { note(''); count(); });
  $('group-new').addEventListener('click', () => open());
  $('preview-list').addEventListener('click', e => {
    const b = e.target.closest('.group-edit');
    if (b) open(b.closest('.group-box').dataset.group);
  });

  return { open };
})();
