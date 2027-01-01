// The Link part of the settings panel, and the Link sign in the header. The rules are in server.pl.
(function () {
  const $ = id => document.getElementById(id);
  let last = '';
  let alertClosed = false;
  let now = null;          // the last state
  let fresh = false;       // paired a moment ago
  const note = (text, bad) => { $('link-note').textContent = text; $('link-note').classList.toggle('is-bad', !!bad); };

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
    if (!link.on) state.textContent = 'Two Macs show the same slides, and either one can control them. Both need a network cable to the same router.';
    else if (good && !link.live) state.textContent = `Paired with ${name} by cable, but this Mac is unlinked now: it works on its own, and nothing is shared until you press UNLINKED at the top.`;
    else if (good) state.textContent = `Linked to ${name} by cable. Both have the same tabs and slides, and clicks are shared.`;
    else if (link.connected && !link.live) state.textContent = `Paired with ${name}, but this Mac is unlinked now: it works on its own. The slides are not the same on both Macs.`;
    else if (link.connected) state.textContent = `Linked to ${name}. The slides are not the same on both Macs. ${name} only follows clicks on slides that it has too.`;
    else if (!link.wired) state.textContent = link.problem;
    else if (link.other_off) state.textContent = `${name} was unpaired. Press Pair to link both Macs again.`;
    else if (link.gave_up) state.textContent = `Could not find ${name}, so searching has stopped. Check that ProPre2.0 is open there and both network cables are in. It has to use this code:`;
    else if (known) state.textContent = `Looking for ${name}. If it was not paired with this Mac before, join there with this code:`;
    else state.textContent = link.problem || 'Looking for the other Mac. Open ProPre2.0 there, click the gear, then Link to a Mac, and join with this code:';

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
    $('link-counts').textContent = (link.news === 'mine' ? 'This Mac has changes that the other one does not have.' : link.news === 'theirs' ? `${name} has changes that this Mac does not have.` : 'Both Macs have slides of their own.')
      + (link.live && link.news === 'mine' && localStorage.getItem('propre_keep_synced') === '1' ? ' They are sent by themselves.' : ' Nothing is copied until you press a button here, and then you choose the tabs.');
    $('link-fetch').textContent = 'Get theirs…';
    $('link-send').textContent = 'Send mine…';
    const mineFirst = link.news === 'mine';   // with changes on both Macs, neither button stands out
    $('link-fetch').className = 'btn ' + (link.news === 'theirs' ? 'btn-primary' : 'btn-secondary');
    $('link-send').className = 'btn ' + (mineFirst ? 'btn-primary' : 'btn-secondary');
    // Just paired: this Mac asks about the slides and links, so nobody has to know that a second press is needed
    if (now && !now.on && link.on && !link.live) fresh = true;
    if (!link.on || link.live) fresh = false;
    now = link;
    if (fresh && link.connected && !modalResolve) { fresh = false; setTimeout(goLive, 0); }

    watchChanges();

    const chip = $('link-chip');
    const canSync = link.connected && link.differ;
    // Only what the big box beside it does not say already
    const words = canSync ? 'Unsynced' : !link.connected ? (!link.wired ? 'No cable' : link.other_off ? 'Unpaired' : link.gave_up ? 'Not found' : 'Searching…')
      : link.live && !link.other_live ? 'Other Mac unlinked' : 'Synced';
    const same = words === 'Synced';
    chip.hidden = !link.on;
    chip.className = 'link-chip ' + (canSync ? 'can-sync' : same ? 'is-synced' : 'is-bad');
    chip.title = canSync ? `The slides are not the same on ${name}. Press to sync them.` : !link.connected ? `Not connected to ${name}. Press for help.` : same ? `Both Macs have the same slides.` : `${name} is unlinked, so it does not follow this Mac.`;
    if (canSync || same) chip.innerHTML = (same ? TICK : ICON) + `<span>${words}</span>`;
    else chip.textContent = '● ' + words;
  }
  const ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 11a8 8 0 0 0-14.3-4L3.5 9.2M3.5 4v5.2h5.2M4 13a8 8 0 0 0 14.3 4l2.2-2.2M20.5 20v-5.2h-5.2"/></svg>';

  const TICK = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';

  // ---------- The LINKED / UNLINKED box in the header ----------
  // Unlinked ("standby" here and in server.pl): this Mac works on its own while something is fixed
  const bar = $('live-switch');
  let standby = false;

  function showSwitch(link, name) {
    bar.hidden = !link.on;
    standby = link.on && !link.live;
    const lost = !standby && !link.connected;   // it would like to, but the other Mac is not there
    bar.className = 'live-switch ' + (standby ? 'is-standby' : lost ? 'is-lost' : 'is-live');
    document.body.classList.toggle('on-standby', standby);
    document.body.classList.toggle('link-live', link.on && !standby && !lost);
    $('live-word').textContent = standby ? 'UNLINKED' : lost ? 'NO LINK' : 'LINKED';
    let text;
    if (!link.connected) {
      text = standby ? 'Unlinked. The other Mac is not connected. Press to link again.'
                     : 'The other Mac is not connected. Clicks change this Mac only.';
    } else if (standby) {
      text = `Unlinked: this Mac works on its own, and nothing here reaches ${name}. Press to link again.`;
    } else if (!link.other_live) {
      text = `${name} is unlinked. Clicks change this Mac only. Press to unlink here too.`;
    } else {
      text = (link.differ ? `Slides differ. ${name} only follows slides it has too.` : 'Clicks here change BOTH Macs.') + ' Press to unlink this Mac.';
    }
    $('live-text').textContent = text;
    bar.title = text;
  }

  bar.addEventListener('click', () => (standby ? goLive() : goStandby()));

  // At once and without a question: something is wrong on this Mac, and the other one has to go on undisturbed
  async function goStandby() {
    const name = now.name || 'The other Mac', alone = now.connected && now.other_live;
    reminded = false;
    if (!await act('live', { on: false })) return;
    Toast.show(alone ? `Unlinked. ${name} goes on by itself, and nothing you do here reaches it.` : 'Unlinked. This Mac works on its own.', { seconds: 6 });
  }

  // Back in step with the other Mac. When the slides are not the same, that comes first.
  const AUTO = 'propre_auto_sync', auto = $('link-auto');
  const showAuto = () => {
    auto.checked = localStorage.getItem(AUTO) === '1';
    $('link-auto-note').textContent = auto.checked ? 'The Mac with the newer slides updates the other one by itself. If both were changed, it still asks.' : 'Off: when the slides are not the same, it asks what to do.';
  };
  auto.addEventListener('change', () => { localStorage.setItem(AUTO, auto.checked ? '1' : '0'); showAuto(); });
  showAuto();
  let going = false;
  async function goLive() {
    if (going) return;
    going = true;
    try {
      const name = now.name || 'the other Mac', news = now.news;
      let synced = '';
      if (now.connected && now.differ) {
        const one = news === 'mine' || news === 'theirs';   // only one Mac was changed, so nothing can get lost
        const how = one && localStorage.getItem(AUTO) === '1' ? news : await ask(name, news);
        if (!how) return;
        if (how !== 'skip') {
          const send = how === 'mine';
          if (one && !await copyAll(send)) return;
          if (!one && !await sync(send)) {
            if ($('link-note').classList.contains('is-bad')) await showAlert(`${$('link-note').textContent} This Mac is still unlinked.`);
            return;
          }
          synced = send ? `Your slides are on ${name} too. ` : `This Mac has the slides of ${name}. `;
        }
      }
      const other = now.connected && now.other_live;
      if (await act('live', { on: true })) Toast.show(synced + (other ? `Linked again with ${name}.` : 'Linked. The other Mac is not sharing now.'), { seconds: 6 });
    } finally { going = false; }
  }
  function ask(name, news) {
    const button = (label, value, main) => ({ label, value, className: main ? 'btn-primary' : 'btn-secondary' });
    return showDialog({
      title: 'Sync the slides first?',
      message: news === 'mine' ? `${name} does not have your changes yet.`
        : news === 'theirs' ? `This Mac does not have the changes from ${name} yet.`
        : `This Mac and ${name} both have changes. Which slides do you want to keep? The others are backed up.`,
      buttons: [button('Cancel', ''), button('Skip sync', 'skip'),
        ...(news === 'mine' ? [button('Send mine and link', 'mine', true)]
          : news === 'theirs' ? [button('Get theirs and link', 'theirs', true)]
          : [button('Get theirs…', 'theirs'), button('Send mine…', 'mine')])]
    });
  }
  // Answers with true when the slides have arrived
  async function copyAll(send) {
    if (await act(send ? 'send' : 'fetch', {}) && (!send || await arrived())) return true;
    await showAlert(`${$('link-note').textContent || 'The slides could not be synced.'} This Mac is still unlinked.`);
    return false;
  }
  async function arrived() {
    for (let i = 0; i < 80 && now.push === 'sending'; i++) await new Promise(done => setTimeout(done, 100));
    if (now.push === 'done') return true;
    note(now.push === 'sending' ? 'The other Mac did not answer.' : now.push, true);
    return false;
  }

  // The first slide shown while unlinked: somebody could think that both Macs change
  let reminded = false;
  window.addEventListener('propre-shown', () => {
    if (!standby || reminded) return;
    reminded = true;
    Toast.show('Unlinked: this shows on this Mac only.', { button: 'Link', run: goLive, seconds: 8, byKey: false });
  });

  // ---------- Changed here while linked ----------
  // Easy to forget: the other Mac only gets a change with Sync. So it is said right after the change, and once more with the
  // next slide that is shown. With the switch on, it is sent by itself. Only when nothing was changed on the other Mac:
  // then nothing can get lost. With changes on both, a person always chooses.
  const KEEP = 'propre_keep_synced', keep = $('link-keep');
  const showKeep = () => {
    keep.checked = localStorage.getItem(KEEP) === '1';
    $('link-keep-note').textContent = keep.checked ? 'A change on this Mac goes to the other one by itself. If both were changed, it waits for you.' : 'Off: after a change, it reminds you to sync.';
  };
  const mineIsNewer = () => !!now && now.connected && now.live && now.other_live && now.differ && now.news === 'mine' && now.push !== 'sending';
  let told = false, toldAgain = false, failed = false, sending = false, waiting = 0;
  function watchChanges() {
    if (!now.differ) told = toldAgain = failed = false;
    if (!mineIsNewer() || sending || failed || (told && !keep.checked)) { clearTimeout(waiting); waiting = 0; return; }
    if (!waiting) waiting = setTimeout(changed, 1500);   // a few quick changes are one
  }
  function changed() {
    waiting = 0;
    if (!mineIsNewer() || sending || failed) return;
    // Not over a question, and not over a message that still has an Undo button
    if (modalResolve || document.querySelector('dialog[open]') || document.querySelector('#toast:not([hidden]) button')) { waiting = setTimeout(changed, 1000); return; }
    if (keep.checked) return syncNow(true);
    if (told) return;
    told = true;
    remind(`${now.name || 'The other Mac'} does not have your change yet.`);
  }
  const remind = text => Toast.show(text, { button: 'Sync now', run: () => syncNow(false), seconds: 12, byKey: false });
  async function syncNow(quiet) {
    const name = now.name || 'the other Mac';
    if (sending) return;
    if (!mineIsNewer()) { if (now.connected && now.differ) $('link-chip').click(); return; }   // changed there meanwhile: the usual question
    sending = true;
    const there = await act('send', {}) && await arrived();
    sending = false;
    if (there) { if (!quiet) Toast.show(`Synced with ${name}.`, { seconds: 3 }); } else {
      failed = true;   // not again and again. The next time both are the same, it starts over
      Toast.show(`Not synced: ${$('link-note').textContent || 'the other Mac did not answer.'} Press Unsynced to try again.`, { seconds: 8 });
    }
    if (there) watchChanges();   // something that was changed while it was sent
  }
  keep.addEventListener('change', () => { localStorage.setItem(KEEP, keep.checked ? '1' : '0'); failed = false; showKeep(); if (now) watchChanges(); });
  showKeep();
  window.addEventListener('propre-shown', () => {
    if (!told || toldAgain || keep.checked || !mineIsNewer() || document.querySelector('#toast:not([hidden]) button')) return;
    toldAgain = true;
    remind(`${now.name || 'The other Mac'} still has the old slides.`);
  });

  async function act(action, payload) {
    note('');
    try {
      const link = await Store.link(action, payload);
      if (link) show(link);
      return true;
    } catch (e) {
      note(e.message, true);
      return false;
    }
  }

  window.addEventListener('propre-link', e => show(e.detail));
  $('link-retry').addEventListener('click', () => act('retry'));
  $('link-alert-retry').addEventListener('click', () => act('retry'));
  $('link-ip-form').addEventListener('submit', e => { e.preventDefault(); act('retry', { host: $('link-ip').value }); });
  $('link-alert-hide').addEventListener('click', () => { alertClosed = true; $('link-alert').hidden = true; });
  $('link-alert-ip').addEventListener('click', () => {
    SettingsPanel.openAt('link-section');
    $('link-ip').focus();
    $('link-ip').select();
  });
  $('link-again').addEventListener('click', () => act('again'));
  $('link-forget').addEventListener('click', () => act('forget'));
  $('link-start').addEventListener('click', () => act('start'));
  $('link-form').addEventListener('submit', e => { e.preventDefault(); act('join', { code: $('link-code').value }); });
  $('link-leave').addEventListener('click', () => { $('link-code').value = ''; act('leave'); });
  // Sync in the header: which way, and then which tabs. It does not link.
  $('link-chip').addEventListener('click', async () => {
    if ($('link-chip').classList.contains('is-synced')) return Toast.show('Both Macs have the same slides.', { seconds: 3 });
    if (!(now.connected && now.differ)) return SettingsPanel.openAt('link-section');
    const name = now.name || 'the other Mac', news = now.news;
    const button = (label, value) => ({ label, value, className: news === value ? 'btn-primary' : 'btn-secondary' });
    const how = await showDialog({
      title: 'Sync slides',
      message: news === 'mine' ? `This Mac has the newer slides.` : news === 'theirs' ? `${name} has the newer slides.` : 'Both Macs have changes. Which slides do you want to keep?',
      buttons: [{ label: 'Cancel', value: '', className: 'btn-secondary' }, button('Get theirs…', 'theirs'), button('Send mine…', 'mine')]
    });
    if (!how) return;
    if (await sync(how === 'mine')) Toast.show(how === 'mine' ? `Sent to ${name}.` : `Got the slides from ${name}.`, { seconds: 4 });
    else if ($('link-note').classList.contains('is-bad')) showAlert($('link-note').textContent);
  });

  // Sync: copies nothing before the tabs are chosen here
  async function sync(send) {
    const name = now.name || 'the other Mac';
    const mine = Services.all(), theirs = now.tabs;
    const from = send ? mine : theirs, to = (send ? theirs : mine) || [];
    const has = (list, tab) => list.some(x => x.name.toLowerCase() === tab.name.toLowerCase());
    const lost = to.filter(t => from && t.n && !has(from, t)).map(t => t.name);
    const where = send ? name : 'this Mac';
    const pick = await TabPicker.open({
      title: send ? `Send to ${name}` : `Get from ${name}`,
      ok: send ? 'Send' : 'Get',
      tabs: theirs && from.map(t => ({ ...t, note: has(to, t) ? `replaces the one on ${where}` : 'new' })),
      allNote: `Makes ${where} the same as ${send ? 'this Mac' : name}.` + (lost.length ? ` ${lost.join(', ')} will be removed from ${where}.` : '') + ` The slides on ${where} are backed up first.`,
      someNote: `A tab with the same name is replaced. Every other tab on ${where} stays as it is.`
    });
    if (pick === null) return false;
    if (!await act(send ? 'send' : 'fetch', pick === 'all' ? {} : { tabs: pick })) return false;
    if (!send) return true;
    note('Sending…');
    const there = await arrived();
    if (there) note(`Sent to ${name}.`);
    return there;
  }
  $('link-fetch').addEventListener('click', () => sync(false));
  $('link-send').addEventListener('click', () => sync(true));
})();
