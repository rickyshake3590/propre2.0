// Settings > Logs, for developers: how the app is doing, crash reports, and a window with the log as it is written.
// The log itself is kept by app/DevLog.swift, so this part is only there in the Mac app.
(function () {
  const $ = id => document.getElementById(id);
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  $('set-tab-logs').hidden = !app;
  if (!app) return;
  const ask = (what, more) => app.postMessage({ action: 'log', what, ...more });
  const note = (text, bad) => { $('log-note').textContent = text; $('log-note').classList.toggle('is-bad', !!bad); };
  const long = s => (s < 60 ? `${Math.floor(s)} s` : s < 3600 ? `${Math.floor(s / 60)} min` : `${Math.floor(s / 3600)} h ${Math.floor(s / 60) % 60} min`);
  let facts = [];

  // ---------- The settings tab ----------
  async function refresh() {
    if ($('output-panel').hidden || $('set-logs').hidden || document.hidden) return;
    try {
      const [info, s] = await Promise.all([ask('info'), fetch('/api/stats', { cache: 'no-store' }).then(r => r.json()).catch(() => null)]);
      facts = [
        ['Version', info.version], ['Open for', long(info.open)],
        ['Answers', s ? `${s.rate} a second, ${s.average} ms each` : 'Does not answer'],
        ['Slowest', s ? `${s.slowest} ms` : '–'], ['Refused', s ? String(s.bad) : '–'],
        ...info.use.map(u => [u.name, `${u.memory} MB, ${u.cpu}% CPU`]),
        ['Big screen', s && s.screen ? `${s.fps ?? 0} frames/s` : 'Not connected'],
        ['Link', s ? s.link : '–'], ['Phones', s ? String(s.phones) : '–']];
      const html = facts.map(([a, b]) => `<dt>${escapeHtml(a)}</dt><dd>${escapeHtml(b)}</dd>`).join('');
      if ($('log-facts').innerHTML !== html) $('log-facts').innerHTML = html;
      const list = info.crashes.map(c => `<button type="button" class="crash" data-file="${escapeHtml(c.file).replace(/"/g, '&quot;')}"><b>${escapeHtml(c.part)}: ${escapeHtml(c.reason)}</b><small>${escapeHtml(c.when)}${c.version ? ' · version ' + escapeHtml(c.version) : ''}${c.other ? ' · another copy' : ''}</small></button>`).join('');
      const key = JSON.stringify(info.crashes);
      if ($('crash-list').dataset.key !== key) { $('crash-list').dataset.key = key; $('crash-list').innerHTML = list || '<div class="link-state">None. That is good.</div>'; }
    } catch (e) { note(e.message || String(e), true); }
  }
  setInterval(refresh, 1000);
  $('set-tab-logs').addEventListener('click', refresh);

  $('crash-list').addEventListener('click', async e => {
    const b = e.target.closest('.crash');
    if (!b) return;
    try { openText('Crash report', await ask('crash', { file: b.dataset.file })); } catch (err) { note(err.message || String(err), true); }
  });
  $('log-folder').addEventListener('click', () => ask('folder'));
  $('log-save').addEventListener('click', async () => {
    note('');
    try {
      const text = await ask('report', { extra: facts.map(f => f.join(': ')).join('\n') });
      const d = new Date(), two = n => String(n).padStart(2, '0');
      const name = await window.webkit.messageHandlers.saveFile.postMessage({ name: `ProPre2.0 report ${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}.${two(d.getMinutes())}.txt`, text });
      if (name) note(`Saved "${name}".`);
    } catch (e) { note('The report could not be saved: ' + (e.message || e), true); }
  });

  // ---------- The big window ----------
  const box = $('log-box'), view = $('log-lines');
  const MOST = 4000;       // lines kept in the window; the file has them all
  let next = null, timer = 0, fresh = 0;

  const level = line => (/^\S+ \S+ {2}(INFO|WARN|ERROR)/.exec(line) || [, 'INFO'])[1];
  function keep(row) {
    const word = $('log-find').value.trim().toLowerCase();
    row.hidden = ($('log-bad').getAttribute('aria-pressed') === 'true' && row.dataset.level === 'INFO') || (!!word && !row.textContent.toLowerCase().includes(word));
  }
  function add(text) {
    const down = view.scrollHeight - view.scrollTop - view.clientHeight < 40;   // follows, unless somebody scrolled up to read
    const part = document.createDocumentFragment();
    text.split('\n').filter(Boolean).slice(-MOST).forEach(line => {
      const row = document.createElement('div');
      row.textContent = line;
      row.dataset.level = level(line);
      keep(row);
      part.append(row);
    });
    view.append(part);
    while (view.childElementCount > MOST) view.firstChild.remove();
    if (down) view.scrollTop = view.scrollHeight;
    const many = (l, word) => { const n = view.querySelectorAll(`[data-level="${l}"]`).length; return `${n} ${word}${n === 1 ? '' : 's'}`; };
    $('log-count').textContent = `${many('ERROR', 'error')}, ${many('WARN', 'warning')}`;
  }
  async function follow(run) {
    try {
      const got = await ask('read', next === null ? {} : { after: next });
      if (run !== fresh) return;
      if (got.restart && next !== null) view.replaceChildren();
      next = got.next;
      if (got.text) add(got.text);
    } catch (e) { /* asked again below */ }
    if (run === fresh) timer = setTimeout(() => follow(run), 500);
  }
  function show(title, live) {
    clearTimeout(timer);
    fresh++;
    next = null;
    view.replaceChildren();
    $('log-title').textContent = title;
    $('log-tools').hidden = !live;
    $('log-count').textContent = '';
    if (!box.open) box.showModal();
  }
  function openText(title, text) { show(title, false); const p = document.createElement('div'); p.textContent = text; view.append(p); view.scrollTop = 0; }
  $('log-open').addEventListener('click', () => { show('Log', true); follow(fresh); });
  box.addEventListener('close', () => { fresh++; clearTimeout(timer); view.replaceChildren(); });
  $('log-close').addEventListener('click', () => box.close());
  const filter = () => { [...view.children].forEach(keep); view.scrollTop = view.scrollHeight; };
  [['log-all', false], ['log-bad', true]].forEach(([id, bad]) => $(id).addEventListener('click', () => {
    $('log-all').setAttribute('aria-pressed', String(!bad));
    $('log-bad').setAttribute('aria-pressed', String(bad));
    filter();
  }));
  $('log-find').addEventListener('input', filter);
  $('log-copy').addEventListener('click', async () => {
    const text = [...view.children].filter(r => !r.hidden).map(r => r.textContent).join('\n');
    try { await navigator.clipboard.writeText(text); } catch (e) {
      const all = document.createRange(); all.selectNodeContents(view); getSelection().removeAllRanges(); getSelection().addRange(all);
      document.execCommand('copy'); getSelection().removeAllRanges();
    }
    $('log-copy').textContent = 'Copied';
    setTimeout(() => { $('log-copy').textContent = 'Copy'; }, 1500);
  });
})();
