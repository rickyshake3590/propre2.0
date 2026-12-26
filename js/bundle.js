// Export and import of all timers as one file (a "bundle"), in the settings panel.
// A bundle is a text file ending in .proprev2. The checks on what is inside are in server.pl.
(function () {
  const $ = id => document.getElementById(id);

  function note(text, bad) {
    $('bundle-note').textContent = text;
    $('bundle-note').classList.toggle('is-bad', !!bad);
  }
  const count = n => `${n} timer${n === 1 ? '' : 's'}`;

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

  $('bundle-export').addEventListener('click', async () => {
    note('');
    if (!timers.length) return note('There are no timers to export.', true);
    const d = new Date();
    const day = [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-');
    const bundle = { app: 'ProPre2.0', bundle: 1, exported: d.toISOString(), timers };   // in the order shown
    try {
      const saved = await saveFile(`ProPre timers ${day}.proprev2`, JSON.stringify(bundle, null, 2));
      if (saved) note(`Exported ${count(timers.length)} to "${saved}".`);
    } catch (err) {
      note('The file could not be saved: ' + (err.message || err), true);
    }
  });

  $('bundle-import').addEventListener('click', () => {
    note('');
    if (document.body.classList.contains('on-standby')) return note('This Mac is on standby. Press the green button to go live first.', true);
    $('bundle-file').value = '';   // so the same file can be chosen twice
    $('bundle-file').click();
  });

  $('bundle-file').addEventListener('change', async () => {
    const file = $('bundle-file').files[0];
    if (!file) return;
    let list = null;
    try {
      if (file.size < 900000) list = JSON.parse(await file.text()).timers;
    } catch (e) {}
    if (!Array.isArray(list) || !list.length) return note(`"${file.name}" is not a ProPre2.0 timer bundle.`, true);

    const names = list.slice(0, 6).map(t => String((t && t.name) || '?')).join(', ') + (list.length > 6 ? ` and ${list.length - 6} more` : '');
    let choice = 'add';
    if (timers.length) {
      choice = await showDialog({
        title: `Import ${count(list.length)}?`,
        message: `${names}. Add them to your ${count(timers.length)}, or replace yours? Replacing takes the current timer off the big screen. Your timers are backed up first.`,
        buttons: [
          { label: 'Cancel', className: 'btn-secondary', value: false },
          { label: 'Replace mine', className: 'btn-danger', value: 'replace' },
          { label: 'Add to mine', className: 'btn-primary', value: 'add' }
        ]
      });
    }
    if (choice !== 'add' && choice !== 'replace') return;
    try {
      await Store.importTimers(list, choice === 'replace');
      if (choice === 'replace') {
        selectedId = null;
      }
      await fetchTimers();   // new timers come after the ones already here, in the order of the file
      Object.keys(runtime).forEach(id => { if (!timers.some(t => t.id === Number(id))) delete runtime[id]; });
      saveOrder();
      renderAll();
      note(`${choice === 'replace' ? 'Replaced your timers with' : 'Added'} ${count(list.length)} from "${file.name}".`);
    } catch (err) {
      note(err.message, true);
    }
  });
})();
