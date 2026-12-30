// Extend or Mirror (Settings > Big screen). Mirror also fills this Mac's own screen with the timer, on top of the dashboard:
// for a laptop that is a screen itself. The window is made by output-app/Cover.swift. Escape, or the X in its corner, ends it.
const Cover = (function () {
  const $ = id => document.getElementById(id);
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  const cards = [...document.querySelectorAll('#out-modes [data-mode]')];
  let on = false, asked = 0;
  // Without another screen it is Mirror by itself: this Mac fills up when the first slide is shown. Once it was left, or
  // Extend was chosen, it only comes back by hand. A cable that comes out later never covers the dashboard.
  let auto = true, ready = false, byItself = false, none = 0;

  function take(now) {
    if (performance.now() - asked < 1200 || now === on) return;   // an answer from before the button was pressed
    mark(now);
  }
  const paint = () => cards.forEach(b => b.setAttribute('aria-pressed', String((b.dataset.mode === 'mirror') === (on || ready))));
  function mark(now) {
    const was = on;
    on = now;
    if (on || was) auto = ready = false;
    paint();
    if (app && was !== on) app.postMessage({ action: 'cover', on }).catch(() => {});
    if (was && !on) Toast.show('Full screen is off on this Mac.', { button: 'Mirror again', seconds: 10, byKey: false, run: () => set(true) });
  }
  // name: the big screen that is connected, or ''. Asked every second.
  function screens(name) {
    none = name ? 0 : none + 1;
    if (name) {
      auto = ready = false;
      if (on && byItself) { byItself = false; set(false); }   // there is a big screen now, so this Mac is the dashboard again
    } else if (auto && none >= 3) ready = true;
    paint();
    begin();
  }
  function begin() {
    if (!ready || on || !getShownTimer() || modalResolve || Keys.busy()) return;   // not while somebody types or answers something
    set(true);
    byItself = true;
  }
  window.addEventListener('propre-shown', () => setTimeout(begin, 0));

  async function set(now) {
    asked = performance.now();
    byItself = false;
    if (now) {   // nothing may be left open under it, and the keys go to the slides
      SettingsPanel.close();
      hideCtxMenu();
      if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur();
      Toast.hide();
    }
    mark(now);
    try {
      const answer = await Store.setOutput('cover', { on: now });
      if (now && answer && !answer.running) throw new Error('Choose Output > Restart Output Window in the menu bar.');
    } catch (e) {
      asked = 0;
      if (now) { mark(false); Store.setOutput('cover', { on: false }).catch(() => {}); showAlert('Mirror could not start. ' + e.message); }
    }
  }
  cards.forEach(b => b.addEventListener('click', () => { const now = b.dataset.mode === 'mirror'; if (!now) { auto = ready = false; paint(); } if (now !== on) set(now); }));

  // Under the full screen only the keys for the slides and the timer work. Nobody can see what the other ones do.
  document.addEventListener('keydown', e => {
    if (!on) return;
    if (e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); set(false); return; }
    if (e.metaKey && /^[qh]$/i.test(e.key)) { set(false); return; }   // quitting asks something, so that has to be seen
    if (!Keys.forShow(e)) { e.preventDefault(); e.stopImmediatePropagation(); }
  }, true);

  return { take, set, screens, ready: () => ready, on: () => on, off() { if (on) set(false); } };
})();
