// Moving a timer to another time from Timer Controls: drag its bar, or press Jump and type the time.
// The saved length is not changed. While the bar is dragged only the row shows the new time; the big screen
// jumps when it is let go. Uses the state in index.html (timers, runtime, selectedId, ...).
const Scrub = (function () {
  let dragging = null;    // the id of the timer whose bar is held
  let missed = false;     // the rows had to be redrawn while a bar was held
  let jumpId = null;      // the timer whose Jump box is open
  let jumpValue = '';

  const find = id => timers.find(t => t.id === id);
  // Long timers move in bigger steps, so a drag lands on a round time. Jump is there for an exact one.
  const stepOf = t => (t.duration_seconds > 1800 ? 30 : t.duration_seconds > 600 ? 15 : t.duration_seconds > 120 ? 5 : 1);
  const share = (t, elapsed) => Math.max(0, Math.min(1, elapsed / t.duration_seconds));

  function target(t, bar) {
    const left = t.duration_seconds - Number(bar.value);
    const step = dragging === t.id ? stepOf(t) : 1;
    return Math.max(0, Math.min(t.duration_seconds, t.duration_seconds - Math.round(left / step) * step));
  }

  function seek(id, elapsed) {
    const t = find(id);
    const r = runtime[id];
    if (!t || !r) return;
    const before = getShownTimer();
    r.elapsedBase = elapsed;
    r.startedAt = performance.now();
    // A timer that is not running waits at the new time until play is pressed
    if (!r.isRunning) r.isPaused = elapsed > 0 && !(isCountdown(t) && elapsed >= t.duration_seconds);
    // Moving a timer never changes which one is on the big screen
    if (getShownTimer() !== before) {
      if (before) selectedId = before.id; else liveCleared = true;
    }
    renderAll();
  }

  function html(t) {
    if (isStatic(t)) return '';
    const name = escapeHtml(t.name).replace(/"/g, '&quot;');
    if (jumpId === t.id) {
      return `<div class="scrub is-open"><label for="jump-input">Jump to</label>
        <input id="jump-input" type="text" inputmode="numeric" maxlength="8" placeholder="MM:SS" autocomplete="off" spellcheck="false">
        <button type="button" class="scrub-jump" data-go="${t.id}">Go</button><span class="scrub-note" role="alert"></span></div>`;
    }
    const elapsed = getElapsed(t.id);
    const bar = isCountdown(t)
      ? `<input type="range" class="scrub-bar" data-id="${t.id}" min="0" max="${t.duration_seconds}" step="any" value="${elapsed}"
          style="--p:${share(t, elapsed)}" title="Drag to move the timer" aria-label="Move ${name}" aria-valuetext="${formatTime(getDisplayValue(t))}">` // Counting up has no end, so there is no bar
      : `<span class="scrub-space"></span>`;
    return `<div class="scrub">${bar}<button type="button" class="scrub-jump" data-jump="${t.id}" title="Type a time to jump to" aria-label="Jump ${name} to a time">Jump</button></div>`;
  }

  // Every frame, for a running timer
  function update(row, t) {
    const bar = row.querySelector('.scrub-bar');
    if (!bar || dragging === t.id) return;
    const elapsed = getElapsed(t.id);
    bar.value = elapsed;   // not in whole seconds, so the circle stays at the end of the bar on short timers too
    bar.style.setProperty('--p', share(t, elapsed));
  }

  function openJump(id) {
    editingId = null;
    jumpId = id;
    jumpValue = '';
    renderControlRows();
  }

  function closeJump() {
    jumpId = null;
    renderControlRows();
  }

  function go() {
    const t = find(jumpId);
    if (!t) return closeJump();
    const typed = parseEditDuration(jumpValue);
    const note = document.querySelector('.scrub-note');
    if (!Number.isFinite(typed)) { note.textContent = 'Type a time, like 2:30.'; return; }
    if (isCountdown(t) && typed > t.duration_seconds) {
      note.textContent = `The most is ${formatTime(t.duration_seconds)}. For longer, click the big time.`;
      return;
    }
    jumpId = null;
    seek(t.id, isCountdown(t) ? t.duration_seconds - typed : typed);
  }

  // Redrawing the rows replaces the Jump box, so what was typed goes back in
  function restore() {
    const input = document.getElementById('jump-input');
    if (!input) return;
    input.value = jumpValue;
    input.focus({ preventScroll: true });
  }

  const rows = document.getElementById('control-rows');

  rows.addEventListener('pointerdown', e => {
    if (e.target.matches('.scrub-bar')) dragging = Number(e.target.dataset.id);
    if (e.target.closest('[data-go]')) e.preventDefault();    // keeps the cursor in the box
  });
  rows.addEventListener('mousedown', e => { if (e.target.closest('[data-go]')) e.preventDefault(); });

  rows.addEventListener('input', e => {
    if (e.target.id === 'jump-input') {
      jumpValue = e.target.value = withColon(e.target.value);
      document.querySelector('.scrub-note').textContent = '';
    } else if (e.target.matches('.scrub-bar')) {
      const t = find(Number(e.target.dataset.id));
      if (!t) return;
      const to = target(t, e.target);
      const text = formatTime(t.duration_seconds - to);
      e.target.style.setProperty('--p', share(t, Number(e.target.value)));   // the bar stays with the circle; the button says the exact time
      e.target.setAttribute('aria-valuetext', text);
      const label = e.target.parentElement.querySelector('.scrub-jump');
      label.textContent = '→ ' + text;
      label.classList.add('is-target');
    }
  });

  rows.addEventListener('change', e => {
    if (!e.target.matches('.scrub-bar')) return;
    const t = find(Number(e.target.dataset.id));
    const byKey = dragging === null;
    const to = t && target(t, e.target);
    dragging = null;
    missed = false;
    if (!t) return renderControlRows();
    seek(t.id, to);
    if (byKey) {     // so the arrow keys can be pressed again
      const bar = rows.querySelector(`.scrub-bar[data-id="${t.id}"]`);
      if (bar) bar.focus({ preventScroll: true });
    }
  });

  // Let go without moving it. "change" comes after this, so it goes first.
  ['pointerup', 'pointercancel', 'blur'].forEach(type => window.addEventListener(type, () => setTimeout(() => {
    if (dragging === null) return;
    dragging = null;
    missed = false;
    renderControlRows();
  }, 0)));

  rows.addEventListener('click', e => {
    const jump = e.target.closest('[data-jump]');
    if (jump) openJump(Number(jump.dataset.jump));
    else if (e.target.closest('[data-go]')) go();
  });
  rows.addEventListener('keydown', e => {
    if (e.target.matches('.scrub-bar')) {      // the arrow keys move one second
      const by = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key];
      if (!by || e.metaKey || e.ctrlKey || e.altKey) return;
      e.preventDefault();
      e.target.value = Math.floor(getElapsed(Number(e.target.dataset.id))) + by;
      e.target.dispatchEvent(new Event('change', { bubbles: true }));
      return;
    }
    if (e.target.id !== 'jump-input') return;
    if (e.key === 'Enter') { e.preventDefault(); go(); }
    else if (e.key === 'Escape') { e.preventDefault(); closeJump(); }
  });
  rows.addEventListener('focusout', e => {
    if (e.target.id === 'jump-input' && !rerendering && document.hasFocus()) closeJump();
  });

  return {
    html, update, restore,
    // The rows are not redrawn while a bar is held, because that would drop it
    hold: () => dragging !== null && (missed = true)
  };
})();
