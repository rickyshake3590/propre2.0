// The keyboard. Four keys do something with the slide on the big screen, and can be changed in Settings > Keys. They are
// kept on this Mac. A slide can also have a key of its own (right-click > More > Hot key), which is saved with the slide.
const Keys = (function () {
  const $ = id => document.getElementById(id);
  const STORE = 'propre_keys';
  const ACTIONS = [
    { id: 'next', label: 'Next slide', key: '→', run: () => step(1) },
    { id: 'prev', label: 'Previous slide', key: '←', run: () => step(-1) },
    { id: 'play', label: 'Start or pause the timer', key: 'Space', run: play },
    { id: 'restart', label: 'Restart the timer', key: '⌘R', run: restart }
  ];
  const NAMES = { ' ': 'Space', ArrowRight: '→', ArrowLeft: '←', ArrowUp: '↑', ArrowDown: '↓', PageUp: 'Page Up', PageDown: 'Page Down', Home: 'Home', End: 'End' };
  const CLICKER = { 'Page Down': 'next', 'Page Up': 'prev' };   // what a presentation clicker sends
  const TAKEN = 'QWMHCVXAZSO1,NTGED=+-0/'.split('').map(k => '⌘' + k);   // the menus, and copy and paste

  let mine = {};
  try { mine = JSON.parse(localStorage.getItem(STORE)) || {}; } catch (e) { /* the usual keys */ }
  const keyOf = a => (typeof mine[a.id] === 'string' ? mine[a.id] : a.key);

  // The name of the key that was pressed, or '' for one that cannot be used
  function nameOf(e) {
    if (e.ctrlKey || e.altKey) return '';
    let k = NAMES[e.key] || (/^F([1-9]|1[0-2])$/.test(e.key) ? e.key : '');
    if (!k && e.key.length === 1) k = /^[!-~]$/.test(e.key) ? e.key.toUpperCase() : (/^Key([A-Z])$/.exec(e.code) || [])[1] || '';
    return k && (e.metaKey ? '⌘' : '') + k;
  }

  // ---------- What the keys do ----------
  function step(by) {
    const shown = getShownTimer();
    const list = topTimers(shown ? Services.of(shown) : Services.current());
    const to = shown ? list[list.findIndex(t => t.id === shown.id) + by] : list[0];
    if (to) selectTimer(to.id);
  }
  const liveTimer = () => { const t = getShownTimer(); return t && !isStatic(t) ? t : null; };
  function play() { const t = liveTimer(); if (t) playPauseToggle(t.id); }

  // Back to the full time without a question. A running timer keeps running, as on the phone. Undo puts it back.
  function restart() {
    const t = liveTimer();
    if (!t) return;
    const r = runtime[t.id], was = { ...r, elapsedBase: getElapsed(t.id) }, at = performance.now();
    Object.assign(r, { elapsedBase: 0, startedAt: at, isPaused: false, startedClock: r.isRunning ? nowHHMM() : null });
    renderAll();
    Toast.show(`"${t.name}" is back at ${formatTime(isCountdown(t) ? t.duration_seconds : 0)}.`, { button: 'Undo', seconds: 10, run() {
      if (!timers.some(x => x.id === t.id)) return;
      const now = performance.now();
      Object.assign(runtime[t.id], was, { elapsedBase: was.elapsedBase + (was.isRunning ? (now - at) / 1000 : 0), startedAt: now });
      renderAll();
    } });
  }

  // ---------- Listening ----------
  // Nothing happens while somebody types, answers a question or has a menu open
  function busy() {
    const at = document.activeElement;
    return !!modalResolve || !!document.querySelector('dialog[open]') || !$('setup-guide').hidden || !$('output-panel').hidden
      || ctxMenu.style.display === 'block' || !!document.querySelector('.ctx-list:not([hidden])')
      || (!!at && at.matches('textarea, select, [contenteditable], input:not([type="range"], [type="checkbox"], [type="radio"], [type="button"])'));
  }
  // The keys that still work while the timer fills this Mac's own screen (js/cover.js)
  const forShow = e => { const n = nameOf(e); return !!n && (!!CLICKER[n] || ACTIONS.some(a => keyOf(a) === n) || timers.some(t => t.hot_key === n && Services.inView(t) && !hostOf(t))); };
  document.addEventListener('keydown', e => {
    if (e.defaultPrevented || busy()) return;
    const name = nameOf(e);
    if (!name) return;
    const at = document.activeElement;
    // Somebody who goes through the page with Tab uses Space and the arrows for the button or bar they are on
    if (at && at !== document.body && at.matches(':focus-visible') && (name === 'Space' || (/^[←→↑↓]$/.test(name) && at.matches('[type="range"], [role="tab"]')))) return;
    let action = ACTIONS.find(a => keyOf(a) === name);
    if (!action && CLICKER[name]) action = ACTIONS.find(a => a.id === CLICKER[name]);
    const slide = !action && timers.find(t => t.hot_key === name && Services.inView(t) && !hostOf(t));
    if (!action && !slide) return;
    e.preventDefault();
    if (e.repeat) return;   // held down
    if (action) action.run(); else selectTimer(slide.id);
  });

  // ---------- Choosing a key ----------
  const box = $('key-box');
  let asking = null;
  const say = text => { $('key-error').textContent = text; };
  function ask(what) {   // { title, now, check(name) => problem or '', save(name) }
    asking = what;
    $('key-title').textContent = what.title;
    $('key-now').textContent = what.now || '?';
    $('key-now').classList.toggle('is-none', !what.now);
    $('key-remove').hidden = !what.remove || !what.now;
    say('');
    box.showModal();
    box.focus();
  }
  const done = save => { const a = asking; box.close(); if (a) save(a); };
  box.addEventListener('close', () => { asking = null; });
  box.addEventListener('keydown', e => {
    e.stopPropagation();   // the key that is chosen must not do its job yet
    if (e.key === 'Tab' || e.key === 'Shift' || e.key === 'Meta') return;
    if ((e.key === 'Enter' || e.key === ' ') && e.target.closest('button')) return;
    e.preventDefault();
    if (e.repeat) return;
    if (e.key === 'Escape') return box.close();
    if ((e.key === 'Backspace' || e.key === 'Delete') && !$('key-remove').hidden) return done(a => a.save(''));
    const name = nameOf(e);
    const problem = !name || TAKEN.includes(name) ? `${name || 'That key'} cannot be used. Try another one.` : asking.check(name);
    if (problem) return say(problem);
    done(a => a.save(name));
  });
  $('key-cancel').addEventListener('click', () => box.close());
  $('key-remove').addEventListener('click', () => done(a => a.save('')));

  // Right-click > Hot key
  function forSlide(t) {
    ask({
      title: `Press a key for "${t.name}"`, now: t.hot_key, remove: true,
      check(name) {
        const action = ACTIONS.find(a => keyOf(a) === name);
        if (action) return `${name} is already used for: ${action.label.toLowerCase()}.`;
        if (!/^(.|F\d+)$/.test(name) || /[←→↑↓]/.test(name)) return 'Use a letter, a number or F1 to F12.';
        const other = timers.find(x => x.id !== t.id && x.hot_key === name && Services.of(x) === Services.of(t));
        return other ? `${name} is already used by "${other.name}".` : '';
      },
      save: name => { if (name !== (t.hot_key || '')) organise(t.id, { hot_key: name }); }
    });
  }

  // ---------- Settings > Keys ----------
  function draw() {
    $('key-list').replaceChildren(...ACTIONS.map(a => {
      const b = Object.assign(document.createElement('button'), { type: 'button', className: 'key-row' });
      b.append(Object.assign(document.createElement('span'), { textContent: a.label }), Object.assign(document.createElement('kbd'), { className: 'key-badge', textContent: keyOf(a) }));
      b.addEventListener('click', () => ask({
        title: `Press a key for: ${a.label.toLowerCase()}`, now: keyOf(a),
        check(name) {
          const other = ACTIONS.find(x => x !== a && keyOf(x) === name);
          if (other) return `${name} is already used for: ${other.label.toLowerCase()}.`;
          const slide = timers.find(t => t.hot_key === name);
          return slide ? `${name} is already used by the slide "${slide.name}".` : '';
        },
        save(name) { mine[a.id] = name; keep(); }
      }));
      return b;
    }));
    $('key-reset').disabled = ACTIONS.every(a => keyOf(a) === a.key);
  }
  function keep() { localStorage.setItem(STORE, JSON.stringify(mine)); draw(); }
  $('key-reset').addEventListener('click', () => {
    const slide = timers.find(t => ACTIONS.some(a => a.key === t.hot_key));   // never happens with the usual keys
    if (slide) return showAlert(`"${slide.name}" uses one of these keys. Change it first.`);
    mine = {};
    keep();
  });
  draw();

  const badge = t => (t.hot_key && !hostOf(t) ? `<kbd class="key-badge" title="Press ${escapeHtml(t.hot_key).replace(/"/g, '&quot;')} to show this slide">${escapeHtml(t.hot_key)}</kbd>` : '');
  return { badge, forSlide, busy, forShow, all: () => Object.fromEntries(ACTIONS.map(a => [a.id, keyOf(a)])), run: id => ACTIONS.find(a => a.id === id).run() };
})();
