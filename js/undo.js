// Cmd+Z takes back the last change to the slides and tabs, step by step, and Shift+Cmd+Z does it again. It looks at what the
// slides are, not at which button was pressed, so every way of changing them can be undone. Starting, pausing and showing
// a slide are not changes. The steps are kept while ProPre2.0 is open.
const Undo = (function () {
  const MOST = 60;
  let last = null;          // the slides as they are now
  let seen = '';            // a change is a step once it has stayed the same for a moment: one Save can be several small ones
  let back = [], forward = [];
  let busy = false;

  const plain = ({ updated_at, ...t }) => t;
  const slidesOf = s => JSON.stringify([s.timers.map(plain).sort((a, b) => a.id - b.id), s.services]);
  const services = () => Services.all().map(({ n, ...s }) => s);
  const keyNow = () => JSON.stringify([timers.map(plain), services()]);
  const shot = key => { const s = note({ key, timers: JSON.parse(JSON.stringify(timers)), services: JSON.parse(JSON.stringify(services())) }); s.first = s.shown; return s; };
  // What was running and showing, for when a deleted slide comes back
  function note(s) {
    const shown = getShownTimer();
    s.at = performance.now();
    s.shown = shown ? shown.id : null;
    s.run = Object.fromEntries(timers.map(t => [t.id, { ...runtime[t.id], elapsedBase: getElapsed(t.id) }]));
    return s;
  }

  function look() {
    if (busy) return;
    const key = keyNow();
    if (!last || !last.services.length) last = shot(key);   // the tabs come a moment after the slides
    else if (key === last.key) { seen = ''; note(last); }
    else if (key !== seen) seen = key;
    else record(key);
  }
  function record(key) {
    back.push(last);
    if (back.length > MOST) back.shift();
    forward = [];
    last = shot(key);
    seen = '';
    Toast.drop();   // its button would undo something older
  }
  // Right before and after a button that changes slides, so nothing is a moment behind
  function settle() {
    if (busy || !last) return;
    if (!last.services.length) return look();
    const key = keyNow();
    if (key === last.key) note(last); else record(key);
  }

  // The change between two moments in words
  function words(older, newer) {
    const tops = s => { const inside = new Set(s.timers.map(t => t.inset_id)); return new Map(s.timers.filter(t => !inside.has(t.id)).map(t => [t.id, t])); };
    const look = (s, t) => JSON.stringify([plain(t), s.timers.filter(x => x.id === t.inset_id).map(plain)]);
    const a = tops(older), b = tops(newer);
    const say = list => (list.length === 1 ? `"${list[0].name}"` : `${list.length} slides`);
    const gone = [...a.values()].filter(t => !b.has(t.id)), added = [...b.values()].filter(t => !a.has(t.id));
    const changed = [...b.values()].filter(t => a.has(t.id) && look(older, a.get(t.id)) !== look(newer, t));
    if (JSON.stringify(older.services) !== JSON.stringify(newer.services)) return 'change to the tabs';
    if (gone.length && !added.length) return `deleting ${say(gone)}`;
    if (added.length && !gone.length) return `adding ${say(added)}`;
    if (gone.length || added.length) return 'change to the slides';
    return changed.length ? `change to ${say(changed)}` : 'moving slides';
  }

  async function step(from, to, undoing) {
    if (busy || !last) return;
    settle();
    const goal = from.pop();
    if (!goal) return Toast.show(undoing ? 'Nothing to undo.' : 'Nothing to redo.', { seconds: 2 });
    const now = last, there = new Set(goal.timers.map(t => t.id)), had = new Set(now.timers.map(t => t.id));
    const first = now.first;   // what came on the big screen by itself when the live slide was taken away
    const shown = getShownTimer(), live = shown && !there.has(shown.id) ? shown : null;
    const runs = timers.find(t => !there.has(t.id) && runtime[t.id].isRunning);
    busy = true;
    try {
      if ((live || runs) && !(await askConfirm(live ? `This takes away "${live.name}", which is on the big screen now.` : `This takes away "${runs.name}", which is still running.`,
        { title: undoing ? 'Undo?' : 'Redo?', confirmLabel: undoing ? 'Undo' : 'Redo', danger: true }))) { from.push(goal); return; }
      if (slidesOf(goal) !== slidesOf(now)) Sync.take(await Store.changeSlides('undo', { timers: goal.timers, services: goal.services }));
    } catch (e) {
      from.push(goal);
      await showAlert(e.message);
      return;
    } finally {
      busy = false;
    }
    const place = new Map(goal.timers.map((t, i) => [t.id, i])), t0 = performance.now();
    timers.sort((a, b) => (place.get(a.id) ?? 1e9) - (place.get(b.id) ?? 1e9));
    saveOrder();
    for (const t of timers) {   // a slide that comes back goes on as if it had never been away
      const r = goal.run[t.id];
      if (!had.has(t.id) && r) Object.assign(runtime[t.id], r, { elapsedBase: r.elapsedBase + (r.isRunning ? (t0 - goal.at) / 1000 : 0), startedAt: t0 });
    }
    const on = getShownTimer();
    if (goal.shown !== null && !had.has(goal.shown) && there.has(goal.shown) && (!on || on.id === first)) { selectedId = goal.shown; liveCleared = false; }
    renderAll();
    to.push(now);
    last = shot(keyNow());
    seen = '';
    const what = undoing ? words(goal, now) : words(now, goal);
    Toast.show(`${undoing ? 'Undone' : 'Redone'}: ${what}.`, { button: undoing ? 'Redo' : 'Undo', seconds: 6, byKey: false, run: undoing ? redo : undo });
  }
  const undo = () => step(back, forward, true), redo = () => step(forward, back, false);

  return { start() { last = shot(keyNow()); setInterval(look, 300); }, settle, undo, redo };
})();
