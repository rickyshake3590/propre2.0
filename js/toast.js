// The short message at the bottom of the dashboard, sometimes with one button (Undo). Only one shows at a time.
const Toast = (function () {
  const el = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'toast', hidden: true }));
  el.setAttribute('role', 'status');
  let timer = 0, action = null, keyToo = true;

  function hide() { clearTimeout(timer); el.hidden = true; action = null; }
  function show(text, { button, run, seconds = 5, byKey = true } = {}) {
    clearTimeout(timer);
    action = run || null;
    keyToo = byKey;   // Cmd+Z presses the button too
    el.replaceChildren(Object.assign(document.createElement('span'), { textContent: text }));
    if (button) {
      const b = Object.assign(document.createElement('button'), { type: 'button', textContent: button });
      b.addEventListener('click', act);
      const bar = document.createElement('i');   // how long the button stays
      bar.style.animationDuration = seconds + 's';
      el.append(b, bar);
    }
    el.hidden = false;
    timer = setTimeout(hide, seconds * 1000);
  }
  // Presses its button. False when there is none.
  function act() {
    if (!action) return false;
    const run = action;
    hide();
    run();
    return true;
  }
  return { show, hide, act, key: () => keyToo && act(), drop() { if (action) hide(); } };
})();
