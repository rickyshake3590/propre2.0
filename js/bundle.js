// Export and import of slides as one file (a "bundle"), in the settings panel and the File menu.
// A bundle is a text file ending in .proprev2. The checks on what is inside are in server.pl.
(function () {
  const $ = id => document.getElementById(id);

  function note(text, bad) {
    $('bundle-note').textContent = text;
    $('bundle-note').classList.toggle('is-bad', !!bad);
  }
  const count = n => `${n} slide${n === 1 ? '' : 's'}`;

  // The lines in the box where slides are ticked (js/bundle-picker.js). A small timer goes with its slide.
  const lengthOf = t => (t.type === 'text' ? 'Message' : t.type === 'blank' ? 'Blank' : t.type === 'countup' ? 'Count up' : formatTime(Number(t.duration_seconds) || 0));
  const rows = (tops, list) => tops.map(t => ({ id: t.id, name: String(t.name || '?'), look: highlightClass(t), detail: lengthOf(t) + (t.inset_id != null && list.some(x => x.id === t.inset_id) ? ' + small' : '') }));
  function withSmall(ids, list) {
    const take = new Set(ids);
    for (const id of take) { const t = list.find(x => x.id === id); if (t && t.inset_id != null) take.add(t.inset_id); }   // a Set goes on with what is added
    return list.filter(t => take.has(t.id));
  }
  // A ticked slide that goes on to one that is not ticked loses that
  function leftOut(ids, list) {
    const t = list.find(x => ids.includes(x.id) && x.then_id != null && !ids.includes(x.then_id) && list.some(y => y.id === x.then_id));
    return t ? `"${t.name}" goes to "${list.find(y => y.id === t.then_id).name}" at 0:00, and that slide is not ticked. Tick it too, or that link is left out.` : '';
  }

  // The app shows its own Save window. A browser puts the file in Downloads.
  async function saveFile(name, text) {
    const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.saveFile;
    if (app) return app.postMessage({ name, text });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([text], { type: 'application/octet-stream' }));
    a.download = name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 10000);
    return name;
  }

  // tell: says how it went, under the buttons or (from the menu bar and the Finder) in a box
  async function exportSlides(tell) {
    if (!timers.length) return tell('There are no slides to export.', true);
    const small = new Set(timers.filter(t => !isStatic(t) && t.inset_id != null).map(t => t.inset_id));
    const all = Services.all();
    const tabs = all.length ? all : [{ id: 0, name: 'Slides' }];
    const mine = s => timers.filter(t => !small.has(t.id) && (!all.length || Services.of(t) === s.id));
    const pick = await BundlePicker.open({
      title: 'Export', ok: 'Export', tabs: tabs.map(s => ({ id: s.id, name: s.name, slides: rows(mine(s), timers) })),
      note: ids => ({ text: leftOut(ids, timers) || 'Saves the ticked slides in one file, with their tabs and groups.' })
    });
    if (!pick) return;
    const chosen = all.filter(s => pick.tabs.includes(s.id));
    const list = withSmall(pick.ids, timers);
    const d = new Date();
    const day = [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-');
    const bundle = { app: 'ProPre2.0', bundle: 1, exported: d.toISOString(), services: chosen.map(({ id, name, colour, groups }) => ({ id, name, colour, groups })), timers: list };   // in the order shown
    try {
      const saved = await saveFile(`ProPre ${chosen.length === 1 && all.length > 1 ? chosen[0].name.replace(/[^\p{L}\p{N} _-]+/gu, ' ').trim() || 'timers' : 'timers'} ${day}.proprev2`, JSON.stringify(bundle, null, 2));
      if (saved) tell(`Exported ${count(pick.ids.length)} to "${saved}".`);
    } catch (err) {
      tell('The file could not be saved: ' + (err.message || err), true);
    }
  }
  $('bundle-export').addEventListener('click', () => { note(''); exportSlides(note); });


  $('bundle-import').addEventListener('click', () => {
    note('');
    $('bundle-file').value = '';   // so the same file can be chosen twice
    $('bundle-file').click();
  });

  $('bundle-file').addEventListener('change', async () => {
    const file = $('bundle-file').files[0];
    if (file) importText(file.name, file.size < 900000 ? await file.text() : '', note);
  });

  // Always asks first, so opening a file by accident changes nothing
  async function importText(name, text, tell) {
    let list = null, services;
    try { ({ timers: list, services } = JSON.parse(text)); } catch (e) {}
    if (!Array.isArray(list) || !list.length) return tell(`"${name}" is not a ProPre2.0 timer bundle.`, true);

    if (!list.every(t => t && typeof t === 'object' && Number.isInteger(t.id))) return tell(`"${name}" is not a ProPre2.0 timer bundle.`, true);
    const inside = new Set(list.filter(t => t.inset_id != null).map(t => t.inset_id));
    const tops = list.filter(t => !inside.has(t.id));
    const known = (Array.isArray(services) ? services : []).filter(s => s && Number.isInteger(s.id));
    const tabs = known.length ? known : [{ id: 0, name: 'Slides in this file' }];
    const mine = s => tops.filter(t => (known.some(x => x.id === t.service_id) ? t.service_id : tabs[0].id) === s.id);
    const here = Services.all();
    const isHere = s => here.some(x => x.name.toLowerCase() === String(s.name).toLowerCase());
    const pick = await BundlePicker.open({
      title: `Import from "${name}"`, ok: 'Import', tabs: tabs.map(s => ({ id: s.id, name: String(s.name || '?'), slides: rows(mine(s), list) })),
      into: [...(known.length ? [['', 'The same tabs as in the file']] : []), ...here.map(s => [String(s.id), `"${s.name}"`]), ['new', 'A new tab'], ...(timers.length ? [['replace', 'Replace everything on this Mac']] : [])],
      start: known.length ? '' : String(Services.current()),
      note(ids, into, picked) {
        if (into === 'replace') return { danger: true, ok: 'Replace', text: `Your ${count(timers.length)} in every tab go away, and the big screen is emptied. A backup is made first.` };
        const lost = leftOut(ids, list);
        if (lost) return { text: lost };
        if (into === 'new') return { text: 'They go in a new tab. You can type its name afterwards.' };
        if (into !== '') return { text: 'They are added after the slides that are already there.' };
        const chosen = tabs.filter(s => picked.includes(s.id));
        const old = chosen.filter(isHere).map(s => `"${s.name}"`), fresh = chosen.filter(s => !isHere(s)).map(s => `"${s.name}"`);
        return { text: [old.length ? `Added to ${old.join(', ')}, which you already have.` : '', fresh.length ? `New: ${fresh.join(', ')}.` : ''].filter(Boolean).join(' ') };
      }
    });
    if (!pick) return;
    const replace = pick.into === 'replace';
    const chosen = withSmall(pick.ids, list);
    try {
      const answer = await Store.importTimers(chosen, replace, known.length ? known.filter(s => pick.tabs.includes(s.id)) : undefined, Services.current(), replace || pick.into === '' ? undefined : pick.into);
      Services.set(answer.services);
      if (replace) selectedId = null;
      await fetchTimers();   // new timers come after the ones already here, in the order of the file
      Object.keys(runtime).forEach(id => { if (!timers.some(t => t.id === Number(id))) delete runtime[id]; });
      saveOrder();
      renderAll();
      Services.choose(answer.service_id);   // the tab they went in
      if (pick.into === 'new') { note(''); if (!$('output-panel').hidden) $('out-close').click();   // the name is typed on the dashboard
        return Services.startRename(answer.service_id); }
      await tell(`${replace ? 'Replaced your slides with' : 'Added'} ${count(pick.ids.length)} from "${name}".`);
    } catch (err) {
      tell(err.message, true);
    }
  }

  // For the Mac app (app/main.swift): files opened in the Finder, and the File menu. One at a time.
  const box = (text, bad) => showDialog({ title: bad ? 'That did not work' : 'Done', message: text, buttons: [{ label: 'OK', className: 'btn-primary', value: true }] });
  let queue = Promise.resolve();
  const next = job => { queue = queue.then(job).catch(e => console.error(e)); };
  window.TimerFiles = {
    open(name, text) {
      next(async () => {
        timers = timers.length ? timers : await Store.listTimers();   // the app has only just opened
        await importText(name, text, box);
      });
    },
    export() { next(() => exportSlides(box)); }
  };
})();
