// Everything that can be done from the menu bar (app/main.swift) and with ⌘ keys, in one list, so that a menu, a key and a
// button always do the same. The menu bar also asks here what to call its items and which of them can be used now.
const Commands = (function () {
  const $ = id => document.getElementById(id);
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  const slides = () => Clip.chosen(null);           // the picked ones, or the one on the big screen
  const live = () => { const t = getShownTimer(); return t && !isStatic(t) ? t : null; };

  // A question or the setup guide is open: that has to be answered first
  const blocked = () => !!modalResolve || !!document.querySelector('dialog[open]') || !$('setup-guide').hidden;
  const typing = () => { const at = document.activeElement; return !!at && at.matches('textarea, [contenteditable], input:not([type="range"], [type="checkbox"], [type="radio"], [type="button"])'); };
  const resize = by => { const bar = $('slide-size'); bar.value = Number(bar.value) + by; bar.dispatchEvent(new Event('input')); };

  // ---------- Save ----------
  // Slides save themselves. This also saves what is still being typed, and it is what "Don't save" goes back to when quitting.
  async function save() {
    const at = document.activeElement;
    if (at && at.matches('.name-input, .service-name, .row-time-input')) {   // a name or a length that is being changed in its place
      at.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
      await new Promise(done => setTimeout(done, 250));
      if (blocked() || document.querySelector('.row-time-input.invalid')) return;
    }
    if (!$('output-panel').hidden && !$('tm-form').hidden && $('tm-form').offsetParent) return $('tm-form').requestSubmit();
    let what = '';
    if (unsavedEdits().length) {
      const t = timers.find(x => x.id === editorId);
      openSide();
      showTab('edit');
      await saveEdit(new Event('submit'));
      if (unsavedEdits().length) return;   // something is wrong with it, or the question was cancelled: the form says what
      what = `"${t.name}" is saved.`;
    }
    if (QuitCheck.failed()) {
      return Toast.show('Not saved: the disk may be full.', { button: 'Export a copy', seconds: 10, byKey: false, run: () => TimerFiles.export() });
    }
    Undo.settle();
    if (app) await app.postMessage({ action: 'saved' }).catch(() => {});
    QuitCheck.saved();
    const typed = QuitCheck.typed();
    if (typed) return Toast.show(`Saved. "${typed}" is not created yet.`, { button: 'Create it', seconds: 8, byKey: false, run: () => { openSide(); showTab('create'); createFromForm(); } });
    Toast.show(what || 'All slides are saved.', { seconds: 3 });
  }

  // ---------- The list ----------
  // key: with ⌘. text: also while somebody types. can: whether there is anything to do it with.
  const LIST = {
    save: { key: 's', text: true, run: save },
    new: { key: 'n', text: true, run() { openSide(); showTab('create'); const b = $('f-type').value === 'text' && $('f-text').offsetParent ? $('f-text') : $('f-name'); b.focus(); b.select(); } },
    tab: { key: 't', run: () => $('service-new').click() },
    group: { key: 'g', can: () => topTimers().length > 0, run: () => Groups.open('', slides().length && Clip.picked() ? slides().map(t => t.id) : []) },
    export: { can: () => timers.length > 0, run: () => TimerFiles.export() },
    edit: { key: 'e', can: () => slides().length === 1 && !isBlank(slides()[0]), run() { editSlide(slides()[0].id); } },
    duplicate: { key: 'd', can: () => slides().length > 0, run: () => Clip.duplicate(slides().map(t => t.id)) },
    delete: { can: () => slides().length > 0, run: () => Clip.remove(slides().map(t => t.id)) },
    next: { can: () => topTimers().length > 0, run: () => Keys.run('next') },
    prev: { can: () => topTimers().length > 0, run: () => Keys.run('prev') },
    play: { can: () => !!live(), run: () => Keys.run('play') },
    restart: { can: () => !!live(), run: () => Keys.run('restart') },
    output: { run: () => $('output-switch').click() },
    screen: { can: () => BigScreen.can(), run: () => BigScreen.toggle() },
    days: { run: () => Days.open() },
    mirror: { key: 'm', shift: true, run: () => Cover.set(!Cover.on()) },
    link: { can: () => !$('live-switch').hidden, run: () => $('live-switch').click() },
    sync: { can: () => $('link-chip').classList.contains('can-sync'), run: () => $('link-chip').click() },
    linkSettings: { run: () => SettingsPanel.openAt('link-section') },
    side: { run: () => $('side-btn').click() },
    bigger: { key: '=', run: () => resize(30) },
    smaller: { key: '-', run: () => resize(-30) },
    usual: { key: '0', run: () => $('slide-size').dispatchEvent(new Event('dblclick')) },
    keys: { key: '/', run: () => SettingsPanel.openAt('key-section') }
  };
  const PANEL = ['save', 'linkSettings', 'keys', 'output', 'screen', 'days', 'link', 'bigger', 'smaller', 'usual'];   // the settings may stay open

  // byKey: a key was pressed, and not a menu chosen with the mouse
  function run(id, byKey) {
    const c = LIST[id];
    if (!c || blocked() || (byKey && !c.text && typing())) return false;
    if (c.can && !c.can()) {
      if (id === 'edit' && slides().length === 1) Toast.show('A blank slide has nothing to edit.', { seconds: 3 });
      else if (/^(edit|duplicate|delete)$/.test(id)) Toast.show(slides().length ? 'Pick one slide to edit.' : 'Click a slide first.', { seconds: 3 });
      return false;
    }
    hideCtxMenu();
    if (!$('output-panel').hidden && !PANEL.includes(id)) SettingsPanel.close();
    c.run();
    return true;
  }

  document.addEventListener('keydown', e => {
    if (e.defaultPrevented) return;
    const key = e.key.toLowerCase();
    if (e.ctrlKey || e.altKey) return;
    if (!e.metaKey) {   // Delete takes away what is picked, or asks about the slide on the big screen
      if ((key === 'backspace' || key === 'delete') && !e.shiftKey && !e.repeat && !Keys.busy()) { e.preventDefault(); run('delete', true); }
      return;
    }
    const id = Object.keys(LIST).find(k => LIST[k].key && (LIST[k].key === key || (LIST[k].key === '=' && key === '+')));
    if (!id || !!LIST[id].shift !== e.shiftKey && !(e.shiftKey && LIST[id].key === '=') || (e.shiftKey && !LIST[id].shift && key !== '+' && key !== '=')) return;
    if (!LIST[id].text && typing()) return;
    e.preventDefault();   // the menu bar gets a key only when nothing here takes it
    if (!e.repeat || id === 'bigger' || id === 'smaller') run(id, true);
  });
  // A button or switch that was clicked with the mouse lets go of the keyboard, so Space starts the timer and never presses
  // that button again. With Tab they are used as always.
  document.addEventListener('click', e => {
    const at = document.activeElement;
    if (e.detail && at && at.matches('button, input[type="checkbox"], input[type="radio"]') && !at.closest('dialog, #app-modal, #output-panel, #setup-guide')) at.blur();
  });
  // Escape leaves the box somebody types in, so that the arrow keys and Space work on the slides again
  document.addEventListener('keydown', e => {
    const at = document.activeElement;
    if (e.key === 'Escape' && !e.defaultPrevented && at && at.closest('#create-form, #edit-form') && !blocked()) { e.preventDefault(); at.blur(); }
  });

  // ---------- For the menu bar ----------
  function state() {
    const list = slides(), t = live(), many = list.length > 1 ? ` ${list.length} Slides` : ' Slide';
    const off = blocked();
    return {
      can: Object.fromEntries(Object.entries(LIST).map(([id, c]) => [id, !off && (!c.can || !!c.can())])),
      titles: {
        play: t && runtime[t.id].isRunning ? 'Pause Timer' : t && runtime[t.id].isPaused ? 'Resume Timer' : 'Start Timer',
        mirror: Cover.on() ? 'Exit Full Screen on This Mac' : 'Mirror on This Mac',
        output: BigScreen.closed() ? 'Open Big Screen' : outputOff ? 'Turn Output On' : 'Turn Output Off',
        screen: BigScreen.closed() ? 'Open Big Screen' : 'Close Big Screen',
        link: document.body.classList.contains('on-standby') ? 'Link This Mac' : 'Unlink This Mac',
        side: document.body.classList.contains('no-side') ? 'Show Create and Edit' : 'Hide Create and Edit',
        duplicate: 'Duplicate' + many, delete: 'Delete' + many
      },
      keys: { ...Keys.all(), delete: '⌫' }
    };
  }
  let told = '';
  if (app) setInterval(() => {
    const s = state(), text = JSON.stringify(s);
    if (text === told) return;
    told = text;
    app.postMessage({ action: 'menu', state: s }).catch(() => { told = ''; });
  }, 250);

  return { run, state };
})();
