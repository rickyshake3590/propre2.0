// What the dashboard remembers on this Mac is also kept by the app in a file (app/main.swift, dashboard.json), because a
// web page has separate storage for each port. The file is put back here before anything reads it.
(function () {
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  if (!app) return;
  const mine = () => Object.fromEntries(Object.keys(localStorage).filter(k => k.startsWith('propre_')).sort().map(k => [k, localStorage.getItem(k)]));
  if (window.keptSettings) {
    Object.keys(mine()).forEach(k => { if (!(k in window.keptSettings)) localStorage.removeItem(k); });
    Object.entries(window.keptSettings).forEach(([k, v]) => localStorage.setItem(k, v));
  }
  let kept = window.keptSettings ? JSON.stringify(mine()) : '';
  setInterval(() => {
    const values = mine(), now = JSON.stringify(values);
    if (now === kept) return;
    kept = now;
    app.postMessage({ action: 'settings-changed', values }).catch(() => { kept = ''; });
  }, 400);
})();
