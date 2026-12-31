// The service tabs above Timer Previews. Each service has its own slides and groups, and the tabs only choose which ones
// are listed here: they never change the big screen. The rules are in server.pl (service_action).
const Services = (function () {
  const $ = id => document.getElementById(id);
  const KEY = 'propre_service';
  const attr = s => escapeHtml(s).replace(/"/g, '&quot;');
  let list = [];                                    // from the server; empty without one, and then there are no tabs
  let wanted = Number(localStorage.getItem(KEY));   // the open tab. Each Mac and each phone has its own.
  let renaming = null;
  let menuId = null;
  let drawn = '';

  const first = () => (list.length ? list[0].id : null);
  const current = () => (list.some(s => s.id === wanted) ? wanted : first());
  const of = t => (list.some(s => s.id === t.service_id) ? t.service_id : first());
  const inView = t => of(t) === current();
  const find = id => list.find(s => s.id === id);
  const nameOf = id => (find(id) || { name: '' }).name;
  // A slide's name, with its service when that is not the one of the timer it is listed for
  const label = (t, beside) => t.name + (of(t) !== (beside ? of(beside) : current()) ? ` (${nameOf(of(t))})` : '');

  function choose(id) {
    if (id === current()) return;
    wanted = id;
    localStorage.setItem(KEY, id);
    renderAll();
    $('preview-list').scrollTop = 0;
    $('control-rows').scrollTop = 0;
    revealLive();
  }

  function render() {
    $('service-bar').hidden = !list.length;
    if (renaming !== null && !find(renaming)) renaming = null;
    // Built again only when the tabs change, so a double-click or a name being typed is never interrupted
    const key = JSON.stringify([list.map(s => [s.id, s.name]), renaming]);
    if (key !== drawn) {
      drawn = key;
      $('service-list').innerHTML = list.map(s => `<div class="service" role="presentation" data-id="${s.id}">${s.id === renaming
        ? `<input class="service-name" type="text" maxlength="30" value="${attr(s.name)}" aria-label="Name of the service" autocomplete="off" spellcheck="false">`
        : `<button type="button" class="service-tab" role="tab" title="Double-click to rename"><i class="run-dot"></i><span>${escapeHtml(s.name)}</span><small></small></button><button type="button" class="service-more" title="Colour, rename, duplicate, move or delete" aria-label="Options for ${attr(s.name)}"><svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><circle cx="3" cy="8" r="1.4"/><circle cx="8" cy="8" r="1.4"/><circle cx="13" cy="8" r="1.4"/></svg></button>`}</div>`).join('');
      const input = $('service-list').querySelector('.service-name');
      if (input) { input.focus(); input.select(); }
    }
    const shown = getShownTimer();
    $('service-list').querySelectorAll('.service').forEach(el => {
      const id = Number(el.dataset.id);
      const mine = timers.filter(t => of(t) === id);
      el.className = `service ${colourClass(find(id).colour)}`;
      el.classList.toggle('is-open', id === current());
      el.classList.toggle('has-live', !!shown && of(shown) === id);
      el.classList.toggle('is-running', mine.some(t => runtime[t.id] && runtime[t.id].isRunning));
      const tab = el.querySelector('.service-tab');
      if (!tab) return;
      tab.setAttribute('aria-selected', String(id === current()));
      tab.tabIndex = id === current() ? 0 : -1;
      const n = String(mine.filter(t => !hostOf(t)).length);
      if (tab.querySelector('small').textContent !== n) tab.querySelector('small').textContent = n;
    });
  }

  async function act(action, id, more) {
    try {
      const answer = await Store.services({ action, id, ...more });
      Sync.take(answer);
      return answer;
    } catch (e) {
      await showAlert(e.message);
      return null;
    }
  }

  function startRename(id) { renaming = id; render(); }
  async function endRename(input, save) {
    if (renaming === null || !input.isConnected) return;
    const id = renaming, name = input.value.trim();
    renaming = null;
    const same = !save || !name || name === nameOf(id);
    render();
    if (!same && !(await act('rename', id, { name }))) startRename(id);
  }

  async function remove(id) {
    const shown = getShownTimer();
    if (shown && of(shown) === id) return showAlert(`"${shown.name}" is on the big screen. Show a slide from another service first.`);
    const mine = timers.filter(t => of(t) === id);
    const n = mine.filter(t => !hostOf(t)).length;
    const runs = mine.some(t => runtime[t.id] && runtime[t.id].isRunning) ? ' A timer in it is still running.' : '';
    if (await askConfirm(`Delete "${nameOf(id)}"${n ? ` and its ${n} slide${n === 1 ? '' : 's'}` : ''}?${runs} You can take it back with ⌘Z.`, { title: 'Delete service', confirmLabel: 'Delete', danger: true })) act('delete', id);
  }

  // ---------- The menu of a tab ----------
  const menu = $('service-menu');
  function closeMenu() { menu.hidden = true; menuId = null; }
  function openMenu(id, x, y) {
    menuId = id;
    const i = list.findIndex(s => s.id === id);
    const line = (act, text, danger) => `<div class="ctx-item ${danger ? 'ctx-danger' : ''}" data-act="${act}">${text}</div>`;
    menu.innerHTML = `<div class="swatches">${swatchesHTML(find(id).colour, TAB_COLOURS, 'No colour')}</div><div class="ctx-line"></div>` + (Clip.waiting() ? line('paste', escapeHtml(`Paste ${Clip.waiting()} here`)) : '') + line('rename', 'Rename') + line('duplicate', 'Duplicate with its slides')
      + (i > 0 ? line('left', 'Move left') : '') + (i < list.length - 1 ? line('right', 'Move right') : '')
      + (list.length > 1 ? '<div class="ctx-line"></div>' + line('delete', 'Delete', true) : '');
    menu.hidden = false;
    menu.style.left = Math.max(4, Math.min(x, innerWidth - menu.offsetWidth - 4)) + 'px';
    menu.style.top = Math.max(4, Math.min(y, innerHeight - menu.offsetHeight - 4)) + 'px';
  }
  menu.addEventListener('click', async e => {
    const swatch = e.target.closest('.swatch');
    if (swatch) { const id = menuId; closeMenu(); act('colour', id, { colour: swatch.dataset.highlight }); return; }
    const item = e.target.closest('[data-act]');
    if (!item) return;
    const id = menuId, what = item.dataset.act;
    closeMenu();
    if (what === 'rename') return startRename(id);
    if (what === 'paste') { choose(id); return Clip.paste(); }
    if (what === 'delete') return remove(id);
    const answer = await act(what, id);
    if (answer && what === 'duplicate') { choose(answer.id); startRename(answer.id); }
  });
  document.addEventListener('mousedown', e => { if (!menu.contains(e.target) && !e.target.closest('.service-more')) closeMenu(); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape') closeMenu(); });
  ['resize', 'blur'].forEach(n => window.addEventListener(n, closeMenu));

  // ---------- The tabs ----------
  const bar = $('service-list');
  const idAt = e => { const el = e.target.closest('.service'); return el ? Number(el.dataset.id) : null; };
  bar.addEventListener('click', e => {
    if (e.target.closest('.service-more')) {
      const id = idAt(e), at = e.target.closest('.service').getBoundingClientRect();
      if (menuId === id) return closeMenu();
      return openMenu(id, at.left, at.bottom + 4);
    }
    if (e.target.closest('.service-tab')) choose(idAt(e));
  });
  bar.addEventListener('dblclick', e => { if (e.target.closest('.service-tab')) startRename(idAt(e)); });
  bar.addEventListener('contextmenu', e => {
    if (idAt(e) === null || e.target.closest('input')) return;
    e.preventDefault();
    openMenu(idAt(e), e.clientX, e.clientY);
  });
  bar.addEventListener('keydown', e => {
    const input = e.target.closest('.service-name');
    if (input) {
      if (e.key === 'Enter') { e.preventDefault(); endRename(input, true); }
      if (e.key === 'Escape') { e.preventDefault(); endRename(input, false); }
      return;
    }
    const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
    if (!step || !e.target.closest('.service-tab') || !e.target.matches(':focus-visible')) return;   // after a mouse click the arrows change slides
    e.preventDefault();
    const next = list[list.findIndex(s => s.id === current()) + step];
    if (next) { choose(next.id); bar.querySelector(`.service[data-id="${next.id}"] .service-tab`).focus(); }
  });
  bar.addEventListener('focusout', e => { if (e.target.matches('.service-name')) endRename(e.target, true); });
  $('service-new').addEventListener('click', async () => {
    const answer = await act('add');
    if (answer) { choose(answer.id); startRename(answer.id); }
  });

  // The border colour of a group in the open service. was: its name before it was changed
  const groupColour = name => ((find(current()) || {}).groups || {})[name] || '';
  const colourGroup = (group, colour, was) => act('group', current(), { group, colour, was });

  return {
    groupColour, colourGroup,
    set(services) { list = services; },
    all: () => list.map(s => ({ ...s, n: timers.filter(t => of(t) === s.id && !hostOf(t)).length })),
    current, of, inView, nameOf, label, choose, render, startRename
  };
})();
