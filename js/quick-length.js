// A small box at a slide to change its length, without opening Edit: right-click > Change length, or hold Command and click
// the slide twice. Nothing is put on the big screen. Enter or Set saves, Escape or a click beside it leaves it as it was.
const QuickLength = (function () {
  const $ = id => document.getElementById(id);
  const box = $('quick-length'), input = $('ql-time');
  let about = null;   // the id of the timer

  function close() { about = null; box.hidden = true; input.blur(); }

  function open(id) {
    const t = timers.find(x => x.id === id);
    if (!t || modalResolve) return;
    if (!isCountdown(t)) return Toast.show(`"${t.name}" has no length to change.`, { seconds: 3 });
    about = id;
    $('ql-name').textContent = t.name;
    $('ql-error').hidden = true;
    input.value = String(Math.floor(t.duration_seconds / 60)).padStart(2, '0') + ':' + String(t.duration_seconds % 60).padStart(2, '0');
    box.hidden = false;
    // On the slide itself, or on its row when it has no slide of its own (a small timer)
    const at = document.querySelector(`.preview-card[data-id="${id}"]`) || document.querySelector(`.control-row[data-id="${id}"]`);
    const r = at ? at.getBoundingClientRect() : { left: innerWidth / 2, top: innerHeight / 2, width: 0, height: 0 };
    box.style.left = Math.max(8, Math.min(r.left + (r.width - box.offsetWidth) / 2, innerWidth - box.offsetWidth - 8)) + 'px';
    box.style.top = Math.max(8, Math.min(r.top + (r.height - box.offsetHeight) / 2, innerHeight - box.offsetHeight - 8)) + 'px';
    input.focus();
    input.select();   // so typing gives the new length at once
  }

  async function save() {
    let t = timers.find(x => x.id === about);
    const seconds = parseDuration(input.value);
    if (!t) return close();
    if (!(seconds >= 1)) { $('ql-error').hidden = false; input.focus(); input.select(); return; }
    close();
    if (seconds === t.duration_seconds) return;
    const on = () => { const r = runtime[t.id]; return !!r && (r.isRunning || r.isPaused); };
    // The same question as in Edit
    const time = on() ? await askTime(t, { ...t, duration_seconds: seconds }) : 'again';
    t = timers.find(x => x.id === t.id);   // it can be gone by now
    if (!time || !t) return;
    try {
      Object.assign(t, await updateTimer(t.id, { duration_seconds: seconds }));
      const r = runtime[t.id];
      if (!on()) Object.assign(r, { isRunning: false, isPaused: false, elapsedBase: 0, startedClock: null });
      else if (time === 'again') jumpToLength(t, r);
    } catch (err) { await showAlert(err.message); }
    renderAll();
  }

  input.addEventListener('input', () => { input.value = withColon(input.value); $('ql-error').hidden = true; });
  box.addEventListener('submit', e => { e.preventDefault(); save(); });
  box.addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); } });
  document.addEventListener('mousedown', e => { if (about !== null && !box.contains(e.target)) close(); }, true);
  window.addEventListener('resize', close);
  document.addEventListener('scroll', e => { if (about !== null && !box.contains(e.target)) close(); }, true);

  return { open, close };
})();
