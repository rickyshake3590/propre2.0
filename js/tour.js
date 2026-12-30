// The quick tour: points at the real buttons one by one. It starts after the setup guide on a new Mac, and from
// Settings > Updates & help or the Help menu at any time. Next never changes anything: only a real click on a slide or
// on play does, and that is what the first steps ask for.
const Tour = (function () {
  const hole = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'tour-hole', hidden: true }));
  const card = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'tour-card', hidden: true }));
  card.setAttribute('role', 'dialog');
  card.setAttribute('aria-labelledby', 'tour-title');
  card.innerHTML = `<div class="setup-step" id="tour-count"></div><h2 id="tour-title" tabindex="-1"></h2><p id="tour-text"></p>
    <div class="setup-foot"><button type="button" class="btn setup-skip" id="tour-skip">Skip tour</button><button type="button" class="btn btn-secondary" id="tour-back">Back</button><button type="button" class="btn btn-primary" id="tour-next">Next</button></div>`;
  const $ = id => document.getElementById(id);
  const first = (...all) => all.map(s => document.querySelector(s)).find(e => e && e.getClientRects().length);

  // press: what can really be clicked in this step. That goes on to the next one.
  const STEPS = [
    { at: () => first('#preview-list .preview-card'), title: 'Click a slide 👆', press: e => e,
      text: () => 'Go on, click it. Boom, it is on the big screen. No loading, no drama.' + (Cover.ready() ? ' (No big screen here, so this Mac becomes the screen. Press Esc to come back.)' : '') },
    { at: () => $('live-output-box'), title: 'The main character 🌟', text: () => 'Whatever is in here, everyone in the room sees it. The slide with the orange outline is the live one.' },
    { at: () => first(`.control-row[data-id="${selectedId}"]`, '#control-rows .control-row'), title: 'Let it cook 🔥', press: e => e.querySelector('.row-icons button'),   // not the bin beside it
      text: () => 'Press play to start the timer. Press it again to pause. The round arrow starts over. Speaker yapping? Drag the bar to give more time.' },
    { at: () => $('template-list'), title: 'Make your own ✨', before: () => { openSide(); showTab('create'); document.querySelector('.left-panel').scrollTop = 0; },
      text: () => 'Pick a template, change what you like, press Create. Made a typo? Happens. Fix it in the Edit tab.' },
    { at: () => $('output-switch'), title: 'The panic button 😱', text: () => 'The big screen goes black, but the timers keep running. Press it again and it is back like nothing happened.' },
    { at: () => $('output-gear'), title: 'Everything else ⚙️', text: () => 'Use your phone as a remote, pick a screen, get updates. Forgot everything? Replay this in Updates & help. No judgement.' }
  ];
  let steps = [], n = 0, on = false, timer = null, came = null, pushed = false;

  function place() {
    if (!on) return;
    const covered = Cover.on(), target = steps[n].at();   // looked up each time: slides are drawn again
    hole.hidden = card.hidden = covered || !target;
    if (hole.hidden) return;
    const r = target.getBoundingClientRect(), gap = 6;
    const top = Math.max(4, r.top - gap), left = Math.max(4, r.left - gap), right = Math.min(innerWidth - 4, r.right + gap), bottom = Math.min(innerHeight - 4, r.bottom + gap);
    Object.assign(hole.style, { left: left + 'px', top: top + 'px', width: right - left + 'px', height: bottom - top + 'px' });
    const w = card.offsetWidth, h = card.offsetHeight, fit = (v, size, all) => Math.max(12, Math.min(all - size - 12, v));
    let x, y;
    if (right + 16 + w < innerWidth) { x = right + 16; y = top; }
    else if (left - 16 - w > 0) { x = left - 16 - w; y = top; }
    else { x = left; y = bottom + 16 + h < innerHeight ? bottom + 16 : top - 16 - h; }
    card.style.left = fit(x, w, innerWidth) + 'px';
    card.style.top = fit(y, h, innerHeight) + 'px';
  }
  function go(to) {
    if (to >= steps.length) { stop(); return Toast.show('That\'s it. You are basically tech team now 🎉', { seconds: 5 }); }
    n = Math.max(0, to);
    const s = steps[n];
    if (s.before) s.before();
    const target = s.at();
    if (target) target.scrollIntoView({ block: 'nearest' });
    $('tour-count').textContent = `${n + 1} of ${steps.length}`;
    $('tour-title').textContent = s.title;
    $('tour-text').textContent = s.text();
    $('tour-back').hidden = n === 0;
    $('tour-skip').hidden = n === steps.length - 1;
    $('tour-next').textContent = n === steps.length - 1 ? 'Let\'s go' : 'Next';
    place();
    $('tour-next').focus({ preventScroll: true });
  }
  function start() {
    if (on) return;
    if (!$('output-panel').hidden) $('out-close').click();
    Toast.hide();
    came = document.activeElement;
    on = true;
    openSide();
    steps = STEPS.filter(s => s.at());   // a Mac without slides skips the steps about them
    timer = setInterval(place, 200);
    go(0);
  }
  function stop() {
    on = false;
    clearInterval(timer);
    hole.hidden = card.hidden = true;
    if (came && came.isConnected) came.focus({ preventScroll: true });
  }

  // Only the card and, when it is to be tried, the thing in the frame can be clicked. Questions from the app come first.
  const asking = () => $('app-modal').style.display === 'flex';
  const pressed = e => { const t = steps[n].press && steps[n].at(), b = t && steps[n].press(t); return !!b && b.contains(e.target); };
  const mayClick = e => card.contains(e.target) || pressed(e);
  const free = () => !on || Cover.on() || asking();
  for (const kind of ['pointerdown', 'mousedown', 'click', 'dblclick', 'contextmenu', 'dragstart']) {
    window.addEventListener(kind, e => {
      if (free()) return;
      if (!mayClick(e) || /contextmenu|dblclick|dragstart/.test(kind)) { e.preventDefault(); e.stopImmediatePropagation(); return; }
      if (kind === 'pointerdown') pushed = !card.contains(e.target);
    }, true);
  }
  // Slides are drawn again when they are clicked, so there is not always a click: letting go counts
  window.addEventListener('pointerup', () => {
    if (!on || !pushed) return;
    pushed = false;
    const was = n;
    setTimeout(() => { if (on && n === was) go(n + 1); }, 900);
  }, true);
  window.addEventListener('keydown', e => {
    if (free()) return;
    if (e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); return stop(); }
    if (e.key === 'Tab') {
      const all = [...card.querySelectorAll('button')].filter(b => !b.hidden), i = all.indexOf(document.activeElement);
      e.preventDefault();
      all[(i + (e.shiftKey ? -1 : 1) + all.length) % all.length].focus();
    }
    if (e.key === 'ArrowRight') go(Math.min(n + 1, steps.length - 1));
    if (e.key === 'ArrowLeft') go(n - 1);
    e.stopImmediatePropagation();   // keys for slides do nothing during the tour; Enter still presses the button in focus
  }, true);
  window.addEventListener('resize', place);
  $('tour-next').addEventListener('click', () => go(n + 1));
  $('tour-back').addEventListener('click', () => go(n - 1));
  $('tour-skip').addEventListener('click', stop);
  $('tour-open').addEventListener('click', start);
  return { start, on: () => on };
})();
