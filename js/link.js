// The Link part of the settings panel, and the Link sign in the header. The rules are in server.pl.
(function () {
  const $ = id => document.getElementById(id);
  let last = '';
  let alertClosed = false;

  function show(link) {
    // Rebuilt only when something changed, so buttons are not redrawn under the mouse
    const signature = JSON.stringify(link);
    if (signature === last) return;
    last = signature;

    $('link-section').hidden = !link.available;   // only ProPre2.0.app can link
    const name = link.name || 'the other Mac';
    showSwitch(link, name);
    const good = link.connected && !link.differ;
    const known = link.last && link.last.same;
    const state = $('link-state');
    state.className = 'link-state' + (good ? ' is-good' : (link.on ? ' is-bad' : ''));
    if (!link.on) state.textContent = 'Two Macs show the same timers, and either one can control them. Both need a network cable to the same router.';
    else if (good && !link.live) state.textContent = `Linked to ${name} by cable. This Mac is on standby and follows it.`;
    else if (good) state.textContent = `Linked to ${name} by cable. Timers and clicks are shared.`;
    else if (link.connected) state.textContent = `Linked to ${name}, but the timers are different, so clicks are not shared yet.`;
    else if (!link.wired) state.textContent = link.problem;
    else if (link.other_off) state.textContent = `${name} is unlinked. Press Pair to link both Macs again.`;
    else if (link.gave_up) state.textContent = `Could not find ${name}, so searching has stopped. Check that ProPre2.0 is open there and both network cables are in. It has to use this code:`;
    else if (known) state.textContent = `Looking for ${name}. If it was not paired with this Mac before, join there with this code:`;
    else state.textContent = link.problem || 'Looking for the other Mac. Open ProPre2.0 there, click the gear, and join with this code:';

    $('link-off').hidden = link.on;
    $('link-on').hidden = !link.on;
    $('link-show').hidden = link.connected || link.other_off;
    // The Mac paired before: one click pairs both again. Also here when only the other Mac was unlinked.
    $('link-last').hidden = !link.last || (link.on && !(known && link.other_off));
    $('link-forget').hidden = link.on;
    $('link-new-label').hidden = !link.last;
    $('link-start').className = 'btn ' + (link.last ? 'btn-secondary' : 'btn-primary');
    if (link.last) {
      $('link-last-name').textContent = link.last.name || 'The other Mac';
      $('link-last-state').textContent = !link.wired ? 'Last paired · Plug in the network cable' : link.near ? 'Last paired · Ready' : 'Last paired · Not found yet';
      $('link-last-state').classList.toggle('is-near', !!link.near);
    }
    $('link-show').textContent = link.code.replace(/^(....)(....)$/, '$1-$2');
    const stopped = link.on && !link.connected && !link.other_off && link.wired && link.gave_up;
    $('link-fallback').hidden = !stopped;
    $('link-address').textContent = link.address ? `This Mac's own address is ${link.address}` : '';
    if (stopped && !$('link-ip').value && document.activeElement !== $('link-ip')) $('link-ip').value = link.host;
    // Flashes once each time searching stops, and stays until something is pressed
    if (!stopped) alertClosed = false;
    $('link-alert-text').textContent = link.host ? `Could not pair with ${name}, also not on ${link.host}.` : `Could not pair with ${name}. Searching has stopped.`;
    $('link-alert').hidden = !stopped || alertClosed;
    $('link-differ').hidden = !(link.connected && link.differ);
    $('link-counts').textContent = `This Mac has ${link.mine} timers, ${name} has ${link.theirs}. Which ones should both use? The replaced ones are backed up.`;
    $('link-fetch').textContent = 'Get theirs';
    $('link-send').textContent = 'Send mine';

    const chip = $('link-chip');
    chip.hidden = !link.on;
    chip.className = 'link-chip ' + (good ? 'is-good' : 'is-bad');
    chip.textContent = '● ' + (!link.connected ? (!link.wired ? 'Network cable not plugged in' : link.other_off ? `${name} is unlinked` : link.gave_up ? `Not paired with ${name}` : known ? `Looking for ${name}` : 'Other Mac not connected') : link.differ ? 'Timers differ'
      : !link.live ? (link.other_live ? `Following ${name}` : 'Both Macs on standby')
      : link.other_live ? 'Both Macs are live' : 'Controls both Macs');
  }

  // ---------- The LIVE / STANDBY box in the header ----------
  const bar = $('live-switch');
  let standby = false;

  function showSwitch(link, name) {
    bar.hidden = !link.on;
    standby = link.on && !link.live;
    bar.className = 'live-switch ' + (standby ? 'is-standby' : 'is-live');
    document.body.classList.toggle('on-standby', standby);
    document.body.classList.toggle('link-live', link.on && !standby);
    $('live-word').textContent = standby ? 'STANDBY' : 'LIVE';
    let text;
    if (!link.connected) {
      text = standby ? 'The other Mac is not connected. Press to go live and take over here.'
                     : 'The other Mac is not connected. Clicks change this Mac only.';
    } else if (standby) {
      text = link.other_live ? `Following ${name}. Nothing can be changed here. Press to go live.`
                             : 'Both Macs are on standby. Press to go live here.';
    } else {
      text = (link.differ ? 'Timers differ, so clicks are not shared yet.' : 'Clicks here change BOTH Macs.')
        + (link.other_live ? ` ${name} is live too.` : ` ${name} is on standby.`) + ' Press for standby.';
    }
    $('live-text').textContent = text;
    bar.title = text;
    $('link-send').disabled = standby;
    $('output-switch').disabled = standby;
  }

  bar.addEventListener('click', async () => {
    const goLive = standby;
    if (!goLive) Sync.setStandby(true);
    await act('live', { on: goLive });
    if (goLive) Sync.setStandby(false);
  });

  // On standby the timers can be looked at and scrolled, but not touched. The button shakes to say why.
  function block(e) {
    if (!standby || !e.target.closest || !e.target.closest('.app-layout, #ctx-menu')) return;
    if (e.target.closest('.left-tabs')) return;
    if (e.type === 'keydown' && e.key === 'Tab') return;
    e.preventDefault();
    e.stopImmediatePropagation();
    if (e.type === 'mousedown' || e.type === 'keydown') {
      bar.classList.remove('is-shaking');
      void bar.offsetWidth;
      bar.classList.add('is-shaking');
    }
  }
  ['mousedown', 'click', 'dblclick', 'contextmenu', 'keydown', 'beforeinput', 'dragstart', 'submit']
    .forEach(type => window.addEventListener(type, block, true));

  async function act(action, payload) {
    $('link-note').textContent = '';
    try {
      const link = await Store.link(action, payload);
      if (link) show(link);
    } catch (e) {
      $('link-note').textContent = e.message;
    }
  }

  window.addEventListener('propre-link', e => show(e.detail));
  $('link-retry').addEventListener('click', () => act('retry'));
  $('link-alert-retry').addEventListener('click', () => act('retry'));
  $('link-ip-form').addEventListener('submit', e => { e.preventDefault(); act('retry', { host: $('link-ip').value }); });
  $('link-alert-hide').addEventListener('click', () => { alertClosed = true; $('link-alert').hidden = true; });
  $('link-alert-ip').addEventListener('click', () => {
    if ($('output-panel').hidden) $('output-gear').click();
    $('link-section').scrollIntoView({ block: 'start' });
    $('link-ip').focus();
    $('link-ip').select();
  });
  $('link-again').addEventListener('click', () => act('again'));
  $('link-forget').addEventListener('click', () => act('forget'));
  $('link-start').addEventListener('click', () => act('start'));
  $('link-form').addEventListener('submit', e => { e.preventDefault(); act('join', { code: $('link-code').value }); });
  $('link-leave').addEventListener('click', () => { $('link-code').value = ''; act('leave'); });
  $('link-fetch').addEventListener('click', () => act('fetch'));
  $('link-send').addEventListener('click', () => act('send'));
})();
