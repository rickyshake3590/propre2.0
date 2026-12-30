// Close big screen: the projector shows the desktop of the Mac again, for another program, while ProPre2.0 and its timers go on.
// Not the same as Output off, which is only black. Only a person opens it again: a click on a slide never does, because the
// timer would jump on top of somebody's video. The window is made by output-app/main.swift.
window.BigScreen = (function () {
  const $ = id => document.getElementById(id);
  const menu = $('output-menu');
  let closed = false, connected = false, asked = 0;

  function paint() {
    const text = closed ? 'Open big screen' : 'Close big screen';
    [$('screen-close'), $('output-menu-close')].forEach(b => { putText(b, text); b.disabled = !closed && !connected; });
    $('screen-close').className = 'btn ' + (closed ? 'btn-primary' : 'btn-secondary');
    $('screen-close-state').textContent = closed ? 'Closed. The projector shows the desktop of this Mac.' : connected ? 'Shows the desktop there. Timers keep running.' : 'No big screen is connected.';
    renderOutputSwitch();
  }
  // Asked every second (js/screen-alert.js)
  function take(now, name) {
    connected = !!name;
    if (performance.now() - asked > 1200) closed = now;   // not an answer from before the button was pressed
    paint();
  }
  async function set(close) {
    asked = performance.now();
    const was = closed;
    closed = close;
    if (!close && outputOff) { outputOff = false; pushLive(); }   // opened to see the slide, not a black screen
    paint();
    try { await Store.setOutput('screen', { closed: close }); }
    catch (e) { asked = 0; closed = was; paint(); showAlert('That did not work. ' + e.message); }
  }
  const toggle = () => { if (closed || connected) set(!closed); };

  const hide = () => { menu.hidden = true; };
  $('output-switch').addEventListener('contextmenu', e => {
    e.preventDefault();
    hideCtxMenu();
    menu.hidden = false;
    const at = $('output-switch').getBoundingClientRect();
    menu.style.top = at.bottom + 6 + 'px';
    menu.style.left = Math.min(at.left, innerWidth - menu.offsetWidth - 8) + 'px';
  });
  $('output-menu-close').addEventListener('click', () => { hide(); toggle(); });
  document.addEventListener('pointerdown', e => { if (!menu.contains(e.target)) hide(); }, true);
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !menu.hidden) { e.preventDefault(); e.stopImmediatePropagation(); hide(); } }, true);
  window.addEventListener('blur', hide);
  $('screen-close').addEventListener('click', toggle);

  return { take, set, toggle, closed: () => closed, can: () => closed || connected };
})();
