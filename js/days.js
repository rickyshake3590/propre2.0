// Settings > Slides & backups: the slides as they were on an earlier day. server.pl keeps a copy of the last 14 days on which
// something changed, and one from before each big change. Going back can be undone with Cmd+Z.
(function () {
  const $ = id => document.getElementById(id);
  const WHY = { delete: 'Before a service was deleted', import: 'Before an import', link: 'Before a sync with the other Mac', restore: 'Before going back to another day' };
  const count = (n, one) => `${n} ${one}${n === 1 ? '' : 's'}`;
  const note = (text, bad) => { $('days-note').textContent = text; $('days-note').classList.toggle('is-bad', !!bad); };
  const at = b => new Date(b.when.replace(' ', 'T'));
  function dayOf(b) {
    const d = at(b), days = Math.round((new Date().setHours(12, 0, 0, 0) - new Date(d).setHours(12, 0, 0, 0)) / 864e5);
    return days === 0 ? 'Today' : days === 1 ? 'Yesterday' : d.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' });
  }
  const clock = b => at(b).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });

  async function load() {
    let list;
    try { list = await Store.backups(); } catch (e) { return note('The earlier days could not be read. ' + e.message, true); }
    $('days-list').replaceChildren(...list.map(b => {
      const row = document.createElement('div'), words = document.createElement('span'), title = document.createElement('b'), small = document.createElement('small');
      row.className = 'day-row';
      title.textContent = dayOf(b);
      small.textContent = `${b.why ? WHY[b.why] + ', ' : 'Last change at '}${clock(b)} · ${count(b.slides, 'slide')} in ${count(b.services, 'service')}`;
      words.append(title, small);
      const go = Object.assign(document.createElement('button'), { type: 'button', className: 'btn btn-secondary', textContent: b.same ? 'Same as now' : 'Go back', disabled: b.same });
      if (!b.same) go.setAttribute('aria-label', `Go back to ${dayOf(b)}, ${clock(b)}`);
      go.addEventListener('click', () => back(b));
      row.append(words, go);
      return row;
    }));
    if (!list.length) $('days-list').textContent = 'Nothing yet. The first copy is made when you change a slide.';
  }

  async function back(b) {
    note('');
    try {
      const old = await Store.readBackup(b.id);
      const there = new Set(old.timers.map(t => t.id)), small = new Set(old.timers.map(t => t.inset_id));
      const names = old.timers.filter(t => !small.has(t.id)).map(t => t.name);
      const live = getShownTimer(), runs = timers.find(t => !there.has(t.id) && runtime[t.id].isRunning);
      const lost = live && !there.has(live.id) ? `"${live.name}" is on the big screen now, and goes away. ` : runs ? `"${runs.name}" is still running, and goes away. ` : '';
      const text = `${lost}Your ${count(timers.length, 'slide')} in every service are replaced by these: ${names.slice(0, 8).join(', ')}${names.length > 8 ? ` and ${names.length - 8} more` : ''}. You can take it back with ⌘Z.`;
      if (!(await askConfirm(text, { title: `Go back to ${dayOf(b)}, ${clock(b)}?`, confirmLabel: 'Go back', danger: !!lost }))) return;
      Undo.settle();
      Sync.take(await Store.changeSlides('undo', { timers: old.timers, services: old.services, keep: true }));
      const place = new Map((old.order || []).map((id, i) => [id, i]));
      timers.sort((x, y) => (place.get(x.id) ?? 1e9) - (place.get(y.id) ?? 1e9));
      saveOrder();
      renderAll();
      Sync.push();
      note(`Your slides are as they were: ${dayOf(b)}, ${clock(b)}.`);
      load();
    } catch (e) { note(e.message, true); }
  }

  Store.mode().then(mode => {
    if (mode !== 'server') return;
    $('days-section').hidden = false;
    $('set-tab-files').addEventListener('click', () => { note(''); load(); });
    $('output-gear').addEventListener('click', load);
  });
  window.Days = { open() { SettingsPanel.openAt('days-section'); note(''); load(); } };
})();
