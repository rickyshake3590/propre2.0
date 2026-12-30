// "Updates" in the settings: says if there is a newer version, and installs it when asked (app/Update.swift does the work).
// Nothing is ever installed while the app is in use. Both switches are kept on this Mac.
const Updates = (function () {
  const bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  if (!bridge) return { quitNote: () => '' };   // only the Mac app has versions
  const $ = id => document.getElementById(id);
  const mac = (action, more) => bridge.postMessage({ action, ...more });
  const TELL = 'propre_update_tell', QUIT = 'propre_update_quit';
  const tell = () => localStorage.getItem(TELL) !== '0', whenQuit = () => localStorage.getItem(QUIT) === '1';
  let u = {}, found = false, ready = false, busy = false, told = '', tried = '';

  const say = text => { if ($('update-state').textContent !== text) $('update-state').textContent = text; };
  const running = () => timers.find(t => runtime[t.id] && runtime[t.id].isRunning);

  // What is new, from the release or from CHANGELOG.md. Only headings, points and bold; everything is put in as plain text.
  function news() {
    const box = $('update-notes'), text = String(u.notes || '').trim();
    $('update-news').hidden = !text;
    $('update-news').firstElementChild.textContent = `What's new in ${found ? u.latest : u.version}`;
    if (box.dataset.text === text) return;
    box.dataset.text = text;
    box.replaceChildren();
    let list = null;
    const fill = (el, line) => { line.split('**').forEach((part, i) => el.append(i % 2 ? Object.assign(document.createElement('b'), { textContent: part }) : part)); return el; };
    for (const line of text.split(/\r?\n/)) {
      const point = line.match(/^\s*[-*] (.+)/), head = line.match(/^#+ (.+)/);
      if (point) { list = list || box.appendChild(document.createElement('ul')); list.append(fill(document.createElement('li'), point[1])); continue; }
      list = null;
      if (line.trim()) box.append(fill(document.createElement(head ? 'h4' : 'p'), head ? head[1] : line));
    }
  }
  function draw() {
    news();
    $('update-get').hidden = !found;
    $('update-get').textContent = u.auto ? 'Update now' : 'Get the installer';
    const dot = found && tell();
    $('output-gear').classList.toggle('has-update', dot);
    const label = dot ? 'Settings (update ready)' : 'Settings';
    $('output-gear').title = label;
    $('output-gear').setAttribute('aria-label', label);
    $('set-tab-help').classList.toggle('has-news', dot);
    if (dot && $('output-panel').hidden) SettingsPanel.showPart('help');   // the gear's dot leads straight to it
  }
  const foundText = () => `Version ${u.latest} is ready. You have ${u.version}.` +
    (!u.auto ? ' ProPre2.0 cannot update itself in this folder, so use the installer.' : ready && whenQuit() ? ' It is installed when you quit.' : '');

  function show(asked) {
    $('update-section').hidden = false;
    if (u.state === 'available' || u.state === 'current') {
      found = u.state === 'available';
      ready = found && u.ready;
      say(found ? foundText() : `You have the newest version (${u.version}).`);
    } else if (asked || !found) {   // no internet is normal here
      say(`You have version ${u.version}.` + (!asked ? '' : u.state === 'unpublished' ? ' No version has been put on GitHub yet.' : ' GitHub could not be reached. Check the internet and try again.'));
    }
    draw();
  }

  async function check(asked) {
    if (busy) return;
    $('update-check').disabled = true;
    if (asked) say('Checking...');
    try { u = await mac('update'); tried = ''; show(asked); } catch (e) { if (asked) say('That did not work. Try again.'); }
    $('update-check').disabled = false;
  }

  async function updateNow() {
    if (busy) return;
    if (!u.auto) {
      try { await mac('update-get'); say('The installer opened in your web browser. When it is done, quit ProPre2.0, then open it.'); } catch (e) { say(String(e.message || e)); }
      return;
    }
    const wait = () => { const t = running(); if (t) say(`"${t.name}" is running. Update when it has stopped.`); return !!t; };
    if (wait()) return;
    const yes = await showDialog({ title: `Update to ${u.latest}?`, message: 'ProPre2.0 closes and opens again by itself. The big screen turns off until you show a slide again. Your slides stay.',
      buttons: [{ label: 'Cancel', className: 'btn-secondary', value: false }, { label: 'Update now', className: 'btn-primary', value: true }] });
    if (!yes || busy) return;
    busy = true;
    $('update-get').disabled = $('update-check').disabled = true;
    const counting = setInterval(async () => {
      const part = await mac('update-progress').catch(() => 0);
      if (busy) say(part > 0 && part < 1 ? `Downloading ${u.latest}: ${Math.floor(part * 100)}%` : `Getting ${u.latest} ready...`);
    }, 300);
    let problem = '';
    say(`Getting ${u.latest} ready...`);
    try { await mac('update-prepare', { now: true }); ready = true; } catch (e) { problem = String(e.message || e); }
    clearInterval(counting);
    busy = false;
    $('update-get').disabled = $('update-check').disabled = false;
    if (problem) return say(`${problem} You still have ${u.version}.`);
    // A phone can have started a timer in the meantime
    if (!wait()) {
      const go = await QuitCheck.ask(false, null);   // only asks about what is typed and not saved
      if (go && !wait()) { say('Closing...'); return mac('quit', { update: true }).catch(() => {}); }
      if (!go) say(foundText());
    }
    mac('update-drop').catch(() => {});
  }

  // Quietly, and never in the way of a running timer
  async function tick() {
    if (busy || !found || running() || Cover.on()) return;
    if (whenQuit() && u.auto && !ready && tried !== u.latest) {
      tried = u.latest;   // once for each check, so a bad connection is not used all day
      try { await mac('update-prepare'); ready = true; if (!busy) say(foundText()); } catch (e) { /* the log has it; the button says it */ }
    }
    if (tell() && told !== u.latest && !modalResolve && $('toast').hidden && $('output-panel').hidden && $('setup-guide').hidden) {
      told = u.latest;
      const later = whenQuit() && ready;
      Toast.show(later ? `Version ${u.latest} is installed when you quit.` : `Version ${u.latest} is ready.`, { button: 'See update', run: () => SettingsPanel.openAt('update-section'), seconds: 12, byKey: false });
    }
  }

  function switches() { mac('update-when-quitting', { on: whenQuit() }).catch(() => {}); }
  $('update-tell').checked = tell();
  $('update-quit').checked = whenQuit();
  $('update-tell').addEventListener('change', e => { localStorage.setItem(TELL, e.target.checked ? '1' : '0'); draw(); if (e.target.checked && !found) check(false); });
  $('update-quit').addEventListener('change', e => {
    localStorage.setItem(QUIT, e.target.checked ? '1' : '0');
    switches();
    tried = '';
    if (found) say(foundText()); else if (e.target.checked) check(false);
  });
  $('update-check').addEventListener('click', () => check(true));
  $('update-get').addEventListener('click', updateNow);

  switches();
  mac('update-result').then(r => {
    if (r) Toast.show(r.worked ? `Updated to version ${r.to}.` : `The update to ${r.to} did not work, so the old version is back. Your slides are fine.`, r.worked ? { seconds: 10, button: "What's new", byKey: false, run: () => { SettingsPanel.openAt('update-section'); $('update-news').open = true; } } : { seconds: 15 });
  }).catch(() => {});
  if (tell() || whenQuit()) check(false); else mac('status').then(() => { $('update-section').hidden = false; say('Press Check for updates to look for a new version.'); });
  setInterval(() => { if (tell() || whenQuit()) check(false); }, 24 * 60 * 60 * 1000);
  setInterval(tick, 3000);
  return { quitNote: () => (whenQuit() && ready ? ` Version ${u.latest} is installed when it closes.` : '') };
})();
