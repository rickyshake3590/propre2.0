// Shares the running timers with the server, so every dashboard shows the same thing: another window on this Mac,
// or the other Mac when Link is on. Uses the state in index.html (timers, runtime, selectedId, ...).
// A change made here is sent straight away; changes made elsewhere are picked up several times a second.
const Sync = (function () {
  let key = '';              // the server's version of what is on screen here
  let timersVersion = '';
  let sent = null;           // what the server already has from here (see fingerprint)
  let busy = false;
  let started = false;
  let serverMode = false;
  let applying = false;      // while taking changes from elsewhere

  let standby = false;       // this Mac only follows the other one (see the LIVE / STANDBY button)

  const live = () => {
    const shown = getShownTimer();
    return {
      timer: shown,
      elapsed: shown ? getElapsed(shown.id) : 0,
      isRunning: shown ? !!runtime[shown.id].isRunning : false,
      inset: shown ? liveChain(shown) : null,
      off: outputOff
    };
  };

  function session() {
    const run = {};
    timers.forEach(t => {
      const r = runtime[t.id];
      if (r && (r.isRunning || r.isPaused || r.elapsedBase > 0)) {
        run[t.id] = { e: getElapsed(t.id), r: !!r.isRunning, p: !!r.isPaused, c: r.startedClock || null };
      }
    });
    return { order: timers.map(t => t.id), selected: selectedId, cleared: liveCleared, off: outputOff, run };
  }

  // Changes when somebody does something, but not just because time passes
  function fingerprint() {
    const strip = n => n && { timer: n.timer, inset: strip(n.inset) };
    return JSON.stringify([
      timers.map(t => { const r = runtime[t.id] || {}; return [t.id, !!r.isRunning, !!r.isPaused, r.elapsedBase || 0, r.isRunning ? r.startedAt : 0]; }),
      selectedId, liveCleared, outputOff, strip(live())
    ]);
  }

  function apply(answer) {
    applying = true;
    try {
      if (answer.timers) {
        // Kept as the same objects, because an edit that is being saved may be holding one
        const old = new Map(timers.map(t => [t.id, t]));
        timers = answer.timers.map(t => Object.assign(old.get(t.id) || {}, t));
        applySavedOrder();
        timers.forEach(t => {
          if (!runtime[t.id]) runtime[t.id] = { isRunning: false, isPaused: false, elapsedBase: 0, startedAt: 0 };
        });
        const ids = new Set(timers.map(t => t.id));
        Object.keys(runtime).forEach(id => { if (!ids.has(Number(id))) delete runtime[id]; });
        if (selectedId !== null && !ids.has(selectedId)) selectedId = null;
      }
      if (answer.session) {
        const s = answer.session;
        const now = performance.now();
        timers.forEach(t => {
          const r = runtime[t.id];
          const run = s.run[t.id] || { e: 0, r: 0, p: 0, c: null };
          r.isRunning = !!run.r;
          r.isPaused = !!run.p;
          r.elapsedBase = run.e;
          r.startedAt = now;
          r.startedClock = run.c;
        });
        selectedId = timers.some(t => t.id === s.selected) ? s.selected : null;
        liveCleared = !!s.cleared;
        outputOff = !!s.off;
        localStorage.setItem(ORDER_KEY, JSON.stringify(s.order));
        applySavedOrder();
      }
      renderAll();
    } finally {
      applying = false;
    }
  }

  const typingInEditor = () => document.getElementById('timer-editor').contains(document.activeElement);

  async function step() {
    if (busy || !started) return;
    busy = true;
    try {
      let again = true;
      while (again) {
        again = false;
        const mark = fingerprint();
        // On standby the only change here is a countdown reaching 0, which the other Mac sees for itself
        if (standby && sent !== null) sent = mark;
        const changed = sent !== null && mark !== sent;
        let answer;
        if (changed || key === '') {
          answer = await Store.setLive({ ...live(), session: session(), session_key: key, timers_version: timersVersion, changed });
          if (answer.taken) { key = answer.session_key; sent = mark; }
        } else {
          answer = await Store.sync({ session_key: key, timers_version: timersVersion });
        }
        if (answer.link) standby = !answer.link.live;
        if (answer.link) window.dispatchEvent(new CustomEvent('propre-link', { detail: answer.link }));
        const clicked = fingerprint() !== mark;    // something was pressed here while waiting for the answer
        if (answer.taken) { again = clicked; continue; }
        if (clicked && answer.session_key === key && !answer.timers) { again = true; continue; }
        if (answer.session || answer.timers) {
          const newTimers = answer.timers;
          // Only the timer list is new: a click made meanwhile stays, and is sent next
          if (newTimers && !answer.session) {
            const keep = clicked;
            apply(answer);
            if (!keep) sent = fingerprint();
          } else {
            apply(answer);
            sent = fingerprint();
          }
          timersVersion = answer.timers_version;
        }
        if (answer.session_key !== undefined) key = answer.session_key;
      }
    } catch (e) {
      // The server is not answering: carry on here, and try again shortly
    } finally {
      busy = false;
    }
  }

  return {
    // Called after everything that changes what is running or showing
    push() {
      if (applying) return;
      if (serverMode) step();
      else if (started) Store.setLive(live()).catch(() => {});
    },
    // Called when the button is pressed, so the change applies before the next answer from the server
    setStandby(on) { standby = on; if (on) sent = fingerprint(); },
    typingElsewhere: () => applying && typingInEditor(),
    async start() {
      serverMode = (await Store.mode()) === 'server';
      started = true;
      if (serverMode) {
        await step();
        setInterval(step, 150);
      } else {
        Sync.push();
        setInterval(Sync.push, 1000);
      }
    }
  };
})();
