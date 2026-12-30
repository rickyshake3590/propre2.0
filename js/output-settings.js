// The gear in the header: which screen the output is on, its resolution and frame rate, and checks for
// troubleshooting. A change is tried for 15 seconds and goes back by itself unless it is kept (see server.pl).
(function () {
  const $ = id => document.getElementById(id);
  const gear = $('output-gear');
  const panel = $('output-panel');
  const screenSel = $('out-screen');
  const sizeSel = $('out-size');
  const rateSel = $('out-rate');

  let data = null;      // the last answer from the server
  let editing = false;  // the choices differ from what is in use, so polling must not overwrite them
  let poller = null;
  let kept = false;     // the last trial was kept or undone by hand
  let hadTrial = false;

  const screens = () => (data && data.running && data.status && data.status.screens) || [];
  // "1920x1080@59.94i" -> size "1920x1080i", rate "59.94"
  function split(key) {
    const m = /^(\d+x\d+)@([\d.]+)(i?)$/.exec(key || '');
    return m ? { size: m[1] + m[3], rate: m[2] } : { size: '', rate: '' };
  }
  const join = (size, rate) => size.replace(/i?$/, '') + '@' + rate + (size.endsWith('i') ? 'i' : '');
  const sizeText = size => size.replace('x', ' × ').replace(/i$/, ' interlaced');
  const rateText = rate => (Number(rate) ? Number(rate) + ' fps' : 'Screen default');
  const modeText = key => { const m = split(key); return m.size ? `${sizeText(m.size)}, ${rateText(m.rate)}` : 'unknown'; };

  function fill(select, options, value) {
    select.replaceChildren(...options.map(([v, text]) => new Option(text, v)));
    select.value = value;
    if (select.selectedIndex < 0) select.selectedIndex = 0;
  }

  // Resolution and frame rate belong to a screen. On Automatic, that is the screen the output is on now.
  function targetScreen() {
    const id = screenSel.value || (data.settings.screen || !data.status ? '' : data.status.output);
    return screens().find(s => s.id === id) || null;
  }

  function fillSizes(size, rate) {
    const target = targetScreen();
    const sizes = target ? [...new Set(target.modes.map(k => split(k).size))] : [];
    fill(sizeSel, [['', 'Same as in macOS'], ...sizes.map(s => [s, sizeText(s)])], size);
    sizeSel.disabled = !target;
    fillRates(rate);
  }

  function fillRates(rate) {
    const target = targetScreen();
    const rates = target && sizeSel.value
      ? target.modes.map(split).filter(m => m.size === sizeSel.value).map(m => m.rate) : [];
    fill(rateSel, rates.length ? rates.map(r => [r, rateText(r)]) : [['', 'Same as in macOS']], rate);
    rateSel.disabled = !rates.length;
  }

  function fillFromSettings() {
    const use = data.settings;
    const options = screens().map(s =>
      [s.id, s.name + (s.builtin ? ' (this laptop)' : '') + (s.main ? ' (menu bar screen)' : '')]);
    if (use.screen && !options.some(o => o[0] === use.screen)) options.push([use.screen, 'Chosen screen (not connected)']);
    fill(screenSel, [['', 'Automatic'], ...options], use.screen);
    const target = targetScreen();
    const m = split(target && use.modes[target.id]);
    fillSizes(m.size, m.rate);
  }

  function setNote(text, bad) {
    $('out-note').textContent = text;
    $('out-note').classList.toggle('is-bad', !!bad);
  }

  function show(answer) {
    data = answer;
    const on = data.running;
    const trial = data.trial !== null;
    const now = on && screens().find(s => s.id === data.status.output);

    $('out-state').textContent = !on ? 'Not running' : data.closed ? 'Closed' : (now ? 'Full screen on ' + now.name + (data.cover ? ' and this Mac' : '') : data.cover ? 'Full screen on this Mac' : data.status.mirrored ? 'Not showing (macOS is mirroring this Mac on the big screen)' : 'Not showing (no other screen connected)');
    $('out-state').className = now || data.cover ? 'is-good' : 'is-bad';
    $('out-mode').textContent = now ? modeText(now.mode) : '–';
    $('out-fps').textContent = on ? data.status.fps + ' frames a second' : '–';

    if (hadTrial && !trial && !kept) {
      setNote('Not kept in time, so the old settings are back.', true);
      editing = false;
    } else if (!on) {
      setNote('The output window is not running. Choose Output > Restart Output Window in the menu bar, or stop ProPre2.0 and start it again. (Needs macOS 13 or newer.)', true);
    } else if (data.status.error) {
      setNote(data.status.error, true);
    }
    hadTrial = trial;

    $('out-confirm').hidden = !trial;
    if (trial) $('out-count').textContent = Math.ceil(data.trial);
    if (!editing) {
      // Rebuilding a list while it is open would close it
      const signature = JSON.stringify([data.settings, screens().map(s => [s.id, s.modes]), data.status && data.status.output, on]);
      if (panel.dataset.signature !== signature) { panel.dataset.signature = signature; fillFromSettings(); }
    }
    $('out-apply').disabled = !on || !editing || trial;
    $('out-names').disabled = !on;
    $('out-test').disabled = !on;
    $('out-test').textContent = data.test ? 'Hide test pattern' : 'Test pattern';
    screenSel.disabled = !on || trial;
    if (trial || !on) { sizeSel.disabled = true; rateSel.disabled = true; }
    else if (!editing) { sizeSel.disabled = !targetScreen(); rateSel.disabled = !rateSel.value; }
  }

  async function send(action, payload) {
    try {
      show(await Store.setOutput(action, payload));
      return true;
    } catch (e) {
      setNote(e.message, true);
      return false;
    }
  }

  async function poll() {
    try {
      const answer = await Store.getOutput();
      if (answer) show(answer);
    } catch (e) {
      setNote('The ProPre2.0 server is not answering.', true);
    }
  }

  function edited() {
    editing = true;
    setNote('');
    $('out-apply').disabled = false;
  }

  screenSel.addEventListener('change', () => {
    const target = targetScreen();
    // This Mac's own screen: the dashboard is on it, so that is Mirror, with a way back
    if (screenSel.value && target && target.main && (target.builtin || screens().length === 1)) {
      panel.dataset.signature = '';
      fillFromSettings();
      Cover.set(true);
      return;
    }
    const m = split(target && data.settings.modes[target.id]);
    fillSizes(m.size, m.rate);
    // The output covers the chosen screen straight away. The screen with the menu bar would be covered as well, with
    // these buttons under it, so that one is only tried and goes back by itself.
    kept = false;
    editing = false;
    panel.dataset.signature = '';
    const safe = !target || !target.main;
    setNote(safe ? '' : 'This screen also has the menu bar, so it goes back by itself unless you press Keep.');
    send('try', { screen: screenSel.value, modes: { ...data.settings.modes } }).then(done => { if (done && safe) { kept = true; send('keep'); } });
  });
  sizeSel.addEventListener('change', () => { fillRates(''); edited(); });
  rateSel.addEventListener('change', edited);

  $('out-apply').addEventListener('click', () => {
    const target = targetScreen();
    const modes = { ...data.settings.modes };
    if (target) {
      delete modes[target.id];
      if (sizeSel.value) modes[target.id] = join(sizeSel.value, rateSel.value);
    }
    kept = false;
    editing = false;
    panel.dataset.signature = '';
    setNote('');
    send('try', { screen: screenSel.value, modes });
  });
  $('out-keep').addEventListener('click', () => { kept = true; setNote('Saved. Used again next time.'); send('keep'); });
  $('out-undo').addEventListener('click', () => { kept = true; setNote(''); send('undo'); });
  $('out-names').addEventListener('click', () => send('identify'));
  $('out-test').addEventListener('click', () => send('test', { on: !data.test }));

  function toggle(open) {
    if (open === !panel.hidden) return;
    panel.hidden = !open;
    $('set-shade').hidden = !open;
    document.body.classList.toggle('in-settings', open);
    // Behind the window nothing can be pressed by accident
    document.querySelectorAll('header, .app-layout').forEach(el => { el.inert = open; });
    if (open) $(TABS.map(n => 'set-tab-' + n).find(id => $(id).getAttribute('aria-selected') === 'true')).focus({ focusVisible: false });
    gear.setAttribute('aria-expanded', String(open));
    clearInterval(poller);
    if (open) {
      editing = false;
      setNote('');
      panel.dataset.signature = '';
      poll();
      poller = setInterval(poll, 500);
    } else {
      if (data && data.test) send('test', { on: false });
      gear.focus();
    }
  }
  // The tabs. The last one used stays chosen until the app is closed.
  const TABS = ['screen', 'templates', 'keys', 'files', 'link', 'phone', 'help', 'logs'];
  function showPart(name) {
    TABS.forEach(n => {
      const tab = $('set-tab-' + n);
      tab.setAttribute('aria-selected', String(n === name));
      tab.tabIndex = n === name ? 0 : -1;
      $('set-' + n).hidden = n !== name;
    });
    document.querySelector('.set-body').scrollTop = 0;
  }
  TABS.forEach(n => {
    $('set-tab-' + n).addEventListener('click', () => showPart(n));
    $('set-tab-' + n).addEventListener('keydown', e => {
      const by = { ArrowDown: 1, ArrowUp: -1, ArrowRight: 1, ArrowLeft: -1 }[e.key];
      if (!by) return;
      e.preventDefault();
      const seen = TABS.filter(x => !$('set-tab-' + x).hidden);
      const next = seen[(seen.indexOf(n) + by + seen.length) % seen.length];
      showPart(next);
      $('set-tab-' + next).focus();
    });
  });
  // For the buttons elsewhere that lead to one part of the settings
  window.SettingsPanel = {
    showPart,
    close: () => toggle(false),
    openAt(section) {
      toggle(true);
      const pane = section && $(section).closest('.set-pane');
      if (!pane) return;
      showPart(pane.id.slice(4));
      $(section).scrollIntoView({ block: 'nearest' });
    }
  };

  gear.addEventListener('click', () => {
    if (panel.hidden && !$('out-confirm').hidden) showPart('screen');   // "Does the big screen look right?" is waiting
    toggle(panel.hidden);
  });
  $('out-close').addEventListener('click', () => toggle(false));
  $('set-shade').addEventListener('click', () => toggle(false));
  document.addEventListener('keydown', e => {
    if (e.key === 'Escape' && !panel.hidden && $('app-modal').style.display === 'none' && !document.querySelector('dialog[open]')) toggle(false);
  });

  // No gear without the server: a web page on its own cannot see the screens
  Store.mode().then(mode => { gear.hidden = mode !== 'server'; });
})();
