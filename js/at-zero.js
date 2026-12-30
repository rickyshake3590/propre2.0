// "At 0:00": what a countdown does when it ends. It stays at 0:00, counts up in red, or goes to another slide, which
// then starts by itself. The change of slide is made in server.pl (move_on), and only for the timer on the big screen.
const AtZero = (function () {
  let linking = false;   // needs the server
  const $ = id => document.getElementById(id);

  // The slide that comes after this timer, or null
  function target(t) {
    if (!linking || !t || !isCountdown(t) || t.then_id == null) return null;
    const next = timers.find(x => x.id === t.then_id);
    return next && next.id !== t.id && !hostOf(next) ? next : null;
  }

  // The slides of its own service that a timer can go to. A small timer has none: only the slide on the big screen goes on to another one.
  const choices = t => (linking && !(t && hostOf(t)) ? timers.filter(x => !(t && x.id === t.id) && !hostOf(x)
    && (Services.of(x) === (t ? Services.of(t) : Services.current()) || (t && x.id === t.then_id))) : []);

  function fill(prefix, value) {
    const select = $(prefix + '-at-zero');
    if (!select) return;
    const from = prefix === 'e' ? timers.find(x => x.id === editorId) : null;
    const slides = choices(from);
    const html = '<option value="">Stay at 0:00</option><option value="over">Count up in red</option>'
      + slides.map(x => `<option value="${x.id}" class="${nameClass(x)}">Go to ${escapeHtml(Services.label(x, from))}</option>`).join('');
    if (select.dataset.html !== html) { select.dataset.html = html; select.innerHTML = html; }
    select.value = value;
    if (select.selectedIndex < 0) select.value = '';   // that slide is gone
  }

  function read(prefix) {
    const v = $(prefix + '-at-zero').value;
    return { count_over: v === 'over', then_id: v === '' || v === 'over' ? null : Number(v) };
  }

  const valueFor = t => { const next = target(t); return next ? String(next.id) : t.count_over ? 'over' : ''; };

  // The list of slides follows the timers, and keeps what was chosen
  function refresh() { ['f', 'e'].forEach(p => { if ($(p + '-at-zero')) fill(p, $(p + '-at-zero').value); }); }

  // This timer is on the big screen and goes on to another slide, so the server ends it
  function movesOn(t) { const shown = getShownTimer(); return !!shown && shown.id === t.id && !!target(t); }

  async function start() {
    refresh();
    linking = await Store.mode() === 'server';
    renderAll();
  }

  return { start, target, choices, fill, read, valueFor, refresh, movesOn };
})();
