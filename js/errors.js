// Sends errors on this page to the log (Settings > Logs). Used by the dashboard and the output page.
(function () {
  const from = document.currentScript.dataset.from;
  if (!/^(127\.0\.0\.1|localhost)$/.test(location.hostname)) return;   // another computer may not write in this Mac's log
  let sent = 0;
  setInterval(() => { sent = 0; }, 60000);
  function send(level, text) {
    if (++sent > 30) return;   // a page that fails over and over must not make things worse
    fetch('/api/log', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ level, from, text: String(text).slice(0, 600) }) }).catch(() => {});
  }
  const place = (file, line) => (file ? ` (${String(file).split('/').pop() || 'page'}:${line})` : '');
  const words = e => (e && e.stack ? `${e.message || e} | ${e.stack.split('\n').slice(0, 4).join(' < ')}` : String((e && e.message) || e));
  window.addEventListener('error', e => { if (e.message) send('ERROR', e.error ? words(e.error) : e.message + place(e.filename, e.lineno)); });
  window.addEventListener('unhandledrejection', e => send('ERROR', 'Not handled: ' + words(e.reason)));
  const say = console.error;
  console.error = (...all) => { say.apply(console, all); send('ERROR', all.map(words).join(' ')); };
  window.LogLine = send;

  // The page should be able to run something several times a second. When it is late, it was frozen.
  let last = performance.now(), hidden = document.hidden;
  document.addEventListener('visibilitychange', () => { hidden = true; });
  setInterval(() => {
    const now = performance.now(), late = now - last - 250;
    if (late > 1000 && !hidden) send('WARN', `The ${from} page was frozen for ${(late / 1000).toFixed(1)} s`);
    last = now;
    hidden = document.hidden;
  }, 250);
})();
