// The bar under the header that says when the big screen is unplugged, here or on the linked Mac, and when it is back.
// macOS tells the output window which screens are connected; this only reads it. A cable further on, behind a
// converter such as a Blackmagic box, cannot be seen from the Mac.
(function () {
  const bar = document.getElementById('screen-alert');
  const text = document.getElementById('screen-alert-text');
  let mine = null;         // what was last seen: null (not known yet), '' (no big screen) or its name
  let lastName = '';       // the big screen that was here before
  let missing = 0;         // checks in a row without the output window, so a restart does not raise an alarm
  let other = null;
  let otherLost = '';
  let hidden = '';         // the message that was closed by hand
  let back = null;

  function show(kind, message) {
    if (kind !== 'is-back' && message === hidden) message = '';
    if (kind !== 'is-back' && back) { if (!message) return; clearTimeout(back); back = null; }
    if (text.textContent !== message) text.textContent = message;
    bar.className = 'screen-alert ' + kind;
    bar.hidden = !message;
  }
  function sayBack(message) {
    hidden = '';
    clearTimeout(back);
    show('is-back', message);
    back = setTimeout(() => { back = null; bar.hidden = true; }, 4000);
  }

  const now0 = d => { const s = d.running && d.status, on = s && (s.screens || []).find(x => x.id === s.output); return on ? on.name : ''; };
  function check(data) {
    QuitCheck.setUnsaved(data.unsaved);
    Cover.take(!!data.cover);
    BigScreen.take(!!data.closed, now0(data));
    const status = data.running && data.status;
    missing = status ? 0 : missing + 1;
    if (!status && missing < 5) return;
    const screens = (status && status.screens) || [];
    const now = screens.find(s => s.id === status.output);
    const chosen = data.settings.screen;
    const name = now ? now.name : '';
    if (name) {
      if (mine === '' && lastName) sayBack(`Big screen is back: ${name}.`);
      lastName = name;
    }
    mine = name;
    if (status) Cover.screens(name || lastName || (data.closed ? 'closed' : '') || (status.mirrored ? 'mirrored by macOS' : ''));
    if (!status) show('is-lost', 'The big screen output is not running. Choose Output > Restart Output Window in the menu bar.');
    else if (!name && !lastName && data.cover) show('', '');   // this Mac is the screen itself
    else if (!name && status.mirrored) show('is-lost', 'The big screen is only mirroring this Mac. In System Settings > Displays, change it to Extended display.');
    else if (!name && lastName) show('is-lost', `Big screen disconnected: ${lastName}. Check the HDMI cable. Timers keep running.`);
    else if (data.unsaved) show('is-lost', 'Changes to your slides are not being saved. The disk may be full: make some room, and they save by themselves.');
    else if (!name && Cover.ready()) show('is-none', 'No big screen. This Mac becomes the screen when you show a slide. Esc or X to exit.');
    else if (!name) show('is-none', 'No big screen connected. Plug in the HDMI cable, or choose Mirror in Settings to use this Mac.');
    else if (chosen && now.id !== chosen) show('is-lost', `The screen you chose is not connected. Showing on ${name} instead.`);
    else if (otherLost) show('is-lost', otherLost);
    else show('', '');
  }

  // The linked Mac says which screen it is on. Only a screen that was there and went away is worth an alarm.
  window.addEventListener('propre-link', e => {
    const link = e.detail;
    if (!link.connected) { other = null; otherLost = ''; return; }
    const who = link.name || 'The other Mac';
    if (link.other_screen) otherLost = '';
    else if (other) otherLost = `Big screen disconnected on ${who}: ${other}. Check the HDMI cable there.`;
    if (link.other_screen) other = link.other_screen;
  });

  document.getElementById('screen-alert-hide').addEventListener('click', () => { hidden = text.textContent; bar.hidden = true; });

  async function poll() {
    try { const data = await Store.getOutput(); if (data) check(data); } catch (e) { /* the server is not answering */ }
  }
  Store.mode().then(mode => { if (mode === 'server') { poll(); setInterval(poll, 1000); } });
})();
