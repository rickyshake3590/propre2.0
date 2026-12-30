// The edge between Create/Edit and the slides can be dragged, to make that side wider or narrower. This Mac remembers it.
// A double-click on the edge gives the usual size back. The slides always keep enough room for two beside each other.
(function () {
  const KEY = 'propre_side_width', STEP = 20;
  const layout = document.querySelector('.app-layout'), edge = document.getElementById('side-edge');
  let want = Number(localStorage.getItem(KEY)) || 0;   // 0: the usual size

  function limits() {
    const right = document.querySelector('.right-panel').offsetWidth, small = innerWidth <= 1100;
    const min = small ? 250 : 315;
    return { min, max: Math.max(min, Math.min(680, innerWidth - right - 340)) };
  }
  // A smaller window can make it narrower for a while: what was chosen comes back with the room for it
  function fit() {
    const { min, max } = limits();
    if (want) layout.style.setProperty('--side', Math.round(Math.max(min, Math.min(max, want))) + 'px');
    else layout.style.removeProperty('--side');
    edge.setAttribute('aria-valuemin', min);
    edge.setAttribute('aria-valuemax', Math.round(max));
    edge.setAttribute('aria-valuenow', width());
    document.querySelectorAll('.scene').forEach(fitScene);
  }
  const width = () => Math.round(document.querySelector('.left-panel').getBoundingClientRect().width);
  function set(size) {
    const { min, max } = limits();
    want = size && Math.max(min, Math.min(max, size));
    fit();
  }
  const keep = () => { if (want) localStorage.setItem(KEY, String(Math.round(want))); else localStorage.removeItem(KEY); };

  let drag = null, frame = 0;   // drag: { x, was }
  edge.addEventListener('pointerdown', e => {
    if (e.button !== 0) return;
    e.preventDefault();         // no text is selected
    edge.setPointerCapture(e.pointerId);
    drag = { x: e.clientX, was: width(), at: e.clientX };
    document.body.classList.add('sizing-side');
  });
  edge.addEventListener('pointermove', e => {
    if (!drag) return;
    drag.at = e.clientX;
    if (!frame) frame = requestAnimationFrame(() => { frame = 0; if (drag && drag.at !== drag.x) set(drag.was + drag.at - drag.x); });
  });
  const end = () => {
    if (!drag) return;
    if (drag.at !== drag.x) { set(drag.was + drag.at - drag.x); keep(); }
    drag = null;
    document.body.classList.remove('sizing-side');
  };
  ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(n => edge.addEventListener(n, end));
  edge.addEventListener('dblclick', () => { set(0); keep(); });
  edge.addEventListener('keydown', e => {
    const by = { ArrowLeft: -STEP, ArrowRight: STEP }[e.key];
    if (!by || e.metaKey) return;
    e.preventDefault();         // the arrows change slides everywhere else
    set(width() + by);
    keep();
  });
  window.addEventListener('resize', fit);
  fit();
})();
