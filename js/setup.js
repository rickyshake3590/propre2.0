// The setup guide: shown by itself on a new Mac, and from the gear or the Help menu at any time.
// Each step says what it is for, shows whether it is done, and updates by itself. The Mac side is in app/Setup.swift.
(function () {
  const $ = id => document.getElementById(id);
  const bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  const mac = (action, more) => bridge.postMessage({ action, ...more });
  const guide = $('setup-guide');
  let fresh = false;     // a new Mac: nothing here belongs to the user yet
  let steps = [];
  let at = 0;
  let poller = null;
  let drawn = '';

  // state: ok, wait or bad. html may only hold text written here or escaped.
  const status = (state, html) => `<div class="setup-status is-${state}" role="status"><span aria-hidden="true">${{ ok: '✓', wait: '…', bad: '!' }[state]}</span><div>${html}</div></div>`;
  const button = (act, text, main) => `<button type="button" class="btn ${main ? 'btn-primary' : 'btn-secondary'}" data-act="${act}">${text}</button>`;
  const count = n => `${n} timer${n === 1 ? '' : 's'}`;

  const STEPS = {
    install: {
      title: 'Put ProPre2.0 in Applications',
      why: 'It is then easy to find, and it keeps working after you eject the installer or empty Downloads.',
      draw: async m => (m.installed ? status('ok', 'ProPre2.0 is in your Applications folder.')
        : status('bad', 'ProPre2.0 is not in your Applications folder yet.') + `<div class="setup-row">${button('move', 'Move it for me', true)}</div><p>ProPre2.0 closes, moves and opens again by itself.</p>`)
    },
    screen: {
      title: 'Connect the big screen',
      why: 'The timer fills this screen by itself. Your dashboard stays on the main one.',
      draw: async () => {
        const o = await Store.getOutput();
        const list = (o.running && o.status && o.status.screens) || [];
        const on = list.find(s => s.id === o.status.output);
        if (!o.running) return status('wait', 'Starting the output window. This takes a few seconds.');
        if (on) {
          return status('ok', `The timer is on <b>${escapeHtml(on.name)}</b>.`) +
            `<div class="setup-row">${button('test', 'Show a test pattern')}${button('gear', 'Use another screen')}</div>`;
        }
        return status('bad', 'No second screen found. Connect it and turn it on. This page updates by itself.') +
          `<p>Is it connected, but showing the same picture as this Mac? Choose <b>Extended display</b> instead of mirroring in Displays.</p>
           <div class="setup-row">${button('displays', 'Open Displays settings')}</div><p>No second screen? This Mac can show the timer itself: later, choose <b>Mirror</b> in Settings.</p>`;
      }
    },
    network: {
      title: 'Using two Macs?',
      why: 'ProPre2.0 can keep two Macs in step over your network. macOS needs your permission for that. With one Mac, press Next.',
      draw: async m => {
        if (m.network === 'allowed') {
          return status('ok', 'ProPre2.0 may use your local network.') +
            `<p>To link them, open <b>Link settings</b> and make a code. Type that code on the other Mac.</p><div class="setup-row">${button('link', 'Open Link settings')}</div>`;
        }
        if (m.network === 'asking') {
          return status('wait', 'macOS is asking now. Click <b>Allow</b> in its window.') +
            `<p>No window? Permission may have been refused before.</p><div class="setup-row">${button('privacy', 'Open Local Network settings')}${button('again', 'Check again')}</div>`;
        }
        if (m.network === 'denied') {
          return status('bad', 'ProPre2.0 may not use the local network yet.') +
            `<p>Is macOS asking now? Click <b>Allow</b>. If not:</p><p>1. Open the settings below.<br>2. Switch on <b>ProPre2.0</b>.<br>3. Come back and press Check again.</p>
             <div class="setup-row">${button('privacy', 'Open Local Network settings', true)}${button('again', 'Check again')}</div>`;
        }
        return `<p>When you press the button, macOS may ask two things. Click <b>Allow</b> both times:</p>
          <ul><li><b>Find devices on your local network</b>, to find your other Mac.</li><li><b>Accept incoming connections</b>, so the other Mac can reach this one.</li></ul>
          <div class="setup-row">${button('network', 'Ask for permission', true)}</div>`;
      }
    },
    timers: {
      title: 'Choose your timers',
      why: 'You can change, add and delete timers at any time.',
      draw: async () => {
        const said = $('bundle-note').textContent;
        return status('ok', timers.length ? `You have ${count(timers.length)}.` : 'You have no timers. Make your first one in the Create tab.') +
          (said ? `<p>${escapeHtml(said)}</p>` : '') +
          `<p>Moving from another Mac? There, choose <b>File</b>, then <b>Export Slides</b>. Then import that file here.</p>
           <div class="setup-row">${button('import', 'Import a slide file')}${fresh && timers.length ? button('empty', 'Start with no slides') : ''}</div>`;
      }
    },
    done: {
      title: 'You\'re in 🎉',
      why: '',
      draw: async () => '<p>Quick tour? A few tiny steps, zero boring lecture. You get to press things.</p>'
    }
  };

  async function draw() {
    const id = steps[at];
    let html;
    try {
      html = await STEPS[id].draw(await mac('status'));
    } catch (e) {
      html = status('wait', 'Waiting for ProPre2.0 to answer.');
    }
    if (guide.hidden || steps[at] !== id) return;
    const now = id + html;
    if (now === drawn) return;     // so a button is not redrawn under the mouse
    drawn = now;
    $('setup-body').innerHTML = html;
  }

  // The Tab key stays inside the guide while it is open
  function behind(off) {
    for (const el of document.body.children) if (el !== guide && el.id !== 'app-modal') el.inert = off;
  }

  function go(to) {
    at = Math.max(0, Math.min(steps.length - 1, to));
    const step = STEPS[steps[at]];
    drawn = '';
    $('setup-step').textContent = `Step ${at + 1} of ${steps.length}`;
    $('setup-title').textContent = step.title;
    $('setup-why').textContent = step.why;
    $('setup-body').innerHTML = '';
    $('setup-back').hidden = at === 0;
    $('setup-skip').textContent = at === steps.length - 1 ? 'Skip the tour' : 'Skip setup';
    $('setup-next').textContent = at === steps.length - 1 ? 'Show me around' : 'Next';
    $('setup-title').focus();
    draw();
  }

  async function open() {
    if (!bridge || !guide.hidden) return;
    const m = await mac('status');
    fresh = m.fresh;
    steps = [...(m.installed ? [] : ['install']), 'screen', 'network', 'timers', 'done'];
    guide.hidden = false;
    behind(true);
    go(0);
    poller = setInterval(draw, 700);
  }

  function close(done, tour) {
    clearInterval(poller);
    guide.hidden = true;
    behind(false);
    if (done) mac('done').catch(() => {});
    if (tour) Tour.start();
  }

  function openGear(section) {
    close(true);
    if (fresh) {   // the tour comes when the settings are closed
      const wait = setInterval(() => { if ($('output-panel').hidden) { clearInterval(wait); Tour.start(); } }, 400);
    }
    SettingsPanel.openAt(section);
  }

  const ACTS = {
    move: () => mac('move'),
    displays: () => mac('settings', { page: 'displays' }),
    privacy: () => mac('settings', { page: 'network' }),
    network: () => mac('network'),
    again: () => mac('again'),
    test: () => Store.setOutput('test', { on: true }),
    gear: () => openGear('out-screen'),
    link: () => openGear('link-section'),
    import: () => $('bundle-import').click(),
    empty: async () => {
      if (!(await askConfirm('This removes the example slides.', { title: 'Start with no slides?', confirmLabel: 'Remove them', danger: true }))) return;
      for (const t of [...timers]) await deleteTimer(t.id);
      await fetchTimers();
    }
  };

  guide.addEventListener('click', async e => {
    const b = e.target.closest('[data-act]');
    if (!b) return;
    b.disabled = true;
    try {
      await ACTS[b.dataset.act]();
      drawn = '';
      await draw();
    } catch (err) {
      await showAlert(String((err && err.message) || err));
    }
    b.disabled = false;
  });
  $('setup-next').addEventListener('click', () => (at === steps.length - 1 ? close(true, true) : go(at + 1)));
  $('setup-back').addEventListener('click', () => go(at - 1));
  $('setup-skip').addEventListener('click', () => close(true, fresh && at < steps.length - 1));   // a new Mac still gets the tour, which has its own Skip
  $('setup-open').addEventListener('click', () => { $('out-close').click(); open(); });

  window.Setup = { open };
  if (!bridge) return;
  $('setup-section').hidden = false;
  mac('status').then(m => { if (m.fresh) open(); }).catch(() => {});
})();
