// The box that asks "all tabs, or only some?", for Sync between two Macs and for Export.
// Answers with 'all', a list of service ids, or null when it is cancelled.
const TabPicker = (function () {
  const $ = id => document.getElementById(id);
  const box = $('tab-picker');
  let done = null;

  const some = () => $('pick-some').checked;
  const ticked = () => [...box.querySelectorAll('.pick-tab:checked')].map(b => Number(b.value));
  function refresh() {
    $('pick-list').hidden = !some();
    $('pick-all-note').hidden = some();
    $('pick-some-note').hidden = !some();
    $('pick-ok').disabled = some() && !ticked().length;
  }
  function finish(answer) {
    const tell = done;
    done = null;
    if (box.open) box.close();
    if (tell) tell(answer);
  }

  // tabs: [{ id, name, n, note }], or null when there is nothing to choose from
  function open({ title, ok, tabs, allNote, someNote }) {
    finish(null);
    $('pick-title').textContent = title;
    $('pick-ok').textContent = ok;
    $('pick-all').checked = true;
    $('pick-some').disabled = !tabs;
    $('pick-some').closest('label').hidden = !tabs;
    $('pick-all-note').textContent = allNote;
    $('pick-some-note').textContent = someNote;
    $('pick-list').innerHTML = (tabs || []).map(t => `<label class="group-line"><input type="checkbox" class="pick-tab" value="${t.id}"><span>${escapeHtml(t.name)}</span><small>${t.n} slide${t.n === 1 ? '' : 's'}${t.note ? ' · ' + escapeHtml(t.note) : ''}</small></label>`).join('');
    refresh();
    box.showModal();
    return new Promise(resolve => { done = resolve; });
  }

  box.addEventListener('change', refresh);
  box.addEventListener('close', () => finish(null));   // Escape
  $('pick-cancel').addEventListener('click', () => finish(null));
  $('pick-form').addEventListener('submit', e => { e.preventDefault(); finish(some() ? ticked() : 'all'); });
  return { open };
})();
