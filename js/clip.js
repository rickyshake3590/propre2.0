// Slides that are picked, copied, cut, pasted and deleted. Cmd-click, Shift-click or a box drawn around them picks slides
// without showing them. Cut slides stay where they are until they are pasted. The rules for the copies are in server.pl (slide_action).
const Clip = (function () {
  const $ = id => document.getElementById(id);
  let picked = new Set();
  let last = null;          // where a Shift-click starts from
  let clip = null;          // { cut, ids, list, name }: the slides as they were when they were copied
  const count = n => `${n} slide${n === 1 ? '' : 's'}`;
  const named = list => (list.length === 1 ? `"${list[0].name}"` : count(list.length));
  const find = id => timers.find(t => t.id === id);

  // The slides that a menu or key is about: all picked ones, or only the one that was clicked, or the live one
  function chosen(id) {
    const top = topTimers();
    if (id == null ? picked.size : picked.has(id)) return top.filter(t => picked.has(t.id));
    if (id != null) return [find(id)].filter(Boolean);
    return top.filter(isLive);
  }

  function redraw() {
    const n = picked.size, cut = !n && clip && clip.cut;
    const words = n ? `${n} picked` : cut ? `${clip.name} cut` : '';
    if ($('pick-count').dataset.words !== words) {   // only when it changes, so a click on a button is never lost
      $('pick-count').dataset.words = words;
      $('pick-count').hidden = !words;
      $('pick-words').textContent = words;
      $('pick-copy').hidden = $('pick-cut').hidden = !n;
      $('pick-clear').textContent = n ? 'Clear' : 'Cancel';
    }
    document.querySelectorAll('#preview-list .preview-card, #control-rows .control-row').forEach(el => {
      const id = Number(el.dataset.id);
      el.classList.toggle('is-picked', picked.has(id));
      el.classList.toggle('is-cut', !!clip && clip.cut && clip.ids.includes(id));
      if (!el.classList.contains('preview-card')) return;
      const tick = el.querySelector('.pick-tick');
      if (picked.has(id) && !tick) {
        const b = Object.assign(document.createElement('button'), { type: 'button', className: 'pick-tick', textContent: '✓', title: 'Unpick' });
        b.setAttribute('aria-label', 'Unpick this slide');
        el.prepend(b);
      } else if (!picked.has(id) && tick) tick.remove();
    });
  }
  // After the lists were drawn again
  function refresh() {
    const here = new Set(topTimers().map(t => t.id));
    picked = new Set([...picked].filter(id => here.has(id)));   // another tab, or deleted
    redraw();
  }
  function pick(id, range) {
    const top = topTimers().map(t => t.id);
    if (range && top.includes(last)) {
      const [a, b] = [top.indexOf(last), top.indexOf(id)].sort((x, y) => x - y);
      top.slice(a, b + 1).forEach(x => picked.add(x));
    } else if (picked.has(id)) picked.delete(id); else picked.add(id);
    last = id;
    redraw();
  }
  function clear() { if (picked.size) { picked.clear(); redraw(); } }

  function copy(id, cut) {
    const slides = chosen(id);
    if (!slides.length) return Toast.show('Pick slides first: drag a box around them, or hold ⌘ and click them.');
    clip = { cut: !!cut, ids: slides.map(t => t.id), name: named(slides), list: slides.flatMap(t => [t, ...insetChain(t)]).map(t => ({ ...t })) };
    if (cut) picked.clear();
    redraw();
    Toast.show(`${clip.name} ${cut ? 'cut' : 'copied'}. Open a tab, then press ⌘V.`);
  }

  // after: the slide they go behind, or nothing for the end of the open tab
  async function paste(after) {
    if (!clip) return Toast.show('Nothing is copied yet.');
    const { cut, ids, list, name } = clip;
    const tab = Services.current();
    let answer;
    try {
      answer = await Store.changeSlides(cut ? 'move' : 'paste', cut ? { ids, service_id: tab } : { timers: list, service_id: tab });
    } catch (e) { await showAlert(e.message); return; }
    if (cut) clip = null;
    Sync.take(answer);
    const moved = new Set(answer.ids);
    if (!moved.has(after)) {
      const top = topTimers().filter(t => !moved.has(t.id));
      const at = after == null ? -1 : top.findIndex(t => t.id === after);
      top.splice(at < 0 ? top.length : at + 1, 0, ...answer.ids.map(find).filter(Boolean));
      reorderTop([...top, ...timers.filter(t => !Services.inView(t) && !hostOf(t))]);
      saveOrder();
    }
    picked = new Set(answer.ids);
    revealNext = answer.ids[0];
    renderAll();
    const there = Services.all().length > 1 ? ` ${cut ? 'to' : 'in'} "${Services.nameOf(tab)}"` : '';
    Toast.show(`${name} ${cut ? 'moved' : 'pasted'}${there}.`);
  }

  // Copies right behind the last of these slides. What was copied with ⌘C stays as it is.
  async function duplicate(ids) {
    const list = topTimers().filter(t => ids.includes(t.id));
    if (!list.length) return;
    const all = list.flatMap(t => [t, ...insetChain(t)]).map(t => ({ ...t }));
    let answer;
    try { answer = await Store.changeSlides('paste', { timers: all, service_id: Services.of(list[0]) }); } catch (e) { await showAlert(e.message); return; }
    Sync.take(answer);
    const made = new Set(answer.ids), top = topTimers().filter(t => !made.has(t.id));
    top.splice(top.findIndex(t => t.id === list[list.length - 1].id) + 1, 0, ...answer.ids.map(find).filter(Boolean));
    reorderTop([...top, ...timers.filter(t => !Services.inView(t) && !hostOf(t))]);
    saveOrder();
    if (picked.size) picked = new Set(answer.ids);
    revealNext = answer.ids[0];
    renderAll();
    Toast.show(`${named(list)} duplicated.`, { seconds: 3 });
  }

  // Deletes at once, with Undo for 10 seconds. It only asks when something is on the big screen or running.
  async function remove(ids) {
    const chosen = ids.map(find).filter(Boolean);
    if (!chosen.length) return;
    // A small timer goes together with the slide it is in: by itself it would be left behind as a slide nobody made
    const gone = [...new Set(chosen.flatMap(t => [t, ...insetChain(t)]))];
    const live = gone.find(isLive), runs = chosen.find(t => [t, ...insetChain(t)].some(x => runtime[x.id].isRunning));
    if ((live || runs) && !(await askConfirm(live ? `"${live.name}" is on the big screen now.` : `"${runs.name}" is still running.`, { title: `Delete ${chosen.length === 1 ? 'this slide' : count(chosen.length)}?`, confirmLabel: 'Delete', danger: true }))) return;
    Undo.settle();
    let answer;
    try { answer = await Store.changeSlides('delete', { ids: gone.map(t => t.id) }); } catch (e) { await showAlert(e.message); return; }
    Sync.take(answer);
    renderAll();
    Undo.settle();
    Toast.show(`Deleted ${named(chosen)}.`, { button: 'Undo', seconds: 10, run: Undo.undo });
  }

  // ---------- Clicks and keys ----------
  // Nothing picked any more, and slides that were cut stay where they are
  function drop() { picked.clear(); if (clip && clip.cut) clip = null; redraw(); }
  $('pick-copy').addEventListener('click', () => copy(null));
  $('pick-cut').addEventListener('click', () => copy(null, true));
  $('pick-clear').addEventListener('click', drop);

  // The tick takes only that slide out again. It is not a click on the slide, so nothing is shown.
  $('preview-list').addEventListener('click', e => {
    const tick = e.target.closest('.pick-tick');
    if (!tick) return;
    e.stopPropagation();
    picked.delete(Number(tick.closest('.preview-card').dataset.id));
    redraw();
  });

  // The rows of Timer Controls: the same as on the previews
  $('control-rows').addEventListener('click', e => {
    const row = (e.metaKey || e.shiftKey) && e.target.closest('.row-info') && e.target.closest('.control-row:not(.sub-row)');
    if (!row) return;
    e.stopPropagation();
    e.preventDefault();
    pick(Number(row.dataset.id), e.shiftKey);
  }, true);

  // Press on an empty spot between the slides and drag: a box, and every slide it touches is picked. With Cmd or Shift
  // it can also start on a slide, and adds to what is picked. Without them, dragging a slide moves it as always.
  const area = document.querySelector('.middle-panel'), list = $('preview-list');
  const frame = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'pick-frame', hidden: true }));
  let press = null;   // { x, y, top: how far the list was scrolled, had: what was picked before, on: the box is being drawn }
  area.addEventListener('mousedown', e => {
    if (e.button !== 0 || e.ctrlKey || e.target.closest('button, input, .service-bar')) return;
    const add = e.metaKey || e.shiftKey;
    if (e.target.closest('.preview-card') && !add) return;
    if (e.target.closest('.group-head') && !add) return;                  // the title moves the group
    if (e.offsetX > e.target.clientWidth && e.target === list) return;   // the scroll bar
    e.preventDefault();   // no moving of the slide, and no text
    if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur();
    press = { x: e.clientX, y: e.clientY, top: list.scrollTop, had: add ? new Set(picked) : new Set(), on: false, at: e };
  });
  list.addEventListener('click', e => { if (e.target.closest('.group-head') && !e.target.closest('button') && !e.metaKey && !e.shiftKey) clear(); });
  function draw() {
    const { x, had, at } = press, y = press.y - (list.scrollTop - press.top);
    const box = { left: Math.min(x, at.clientX), right: Math.max(x, at.clientX), top: Math.min(y, at.clientY), bottom: Math.max(y, at.clientY) };
    const view = area.getBoundingClientRect(), lines = list.getBoundingClientRect();
    const top = Math.max(box.top, lines.top), left = Math.max(box.left, view.left), right = Math.min(box.right, view.right), bottom = Math.min(box.bottom, view.bottom);
    Object.assign(frame.style, { left: left + 'px', top: top + 'px', width: Math.max(0, right - left) + 'px', height: Math.max(0, bottom - top) + 'px' });
    picked = new Set(had);
    list.querySelectorAll('.preview-card').forEach(el => {
      const r = el.getBoundingClientRect();
      if (r.left < box.right && r.right > box.left && r.top < box.bottom && r.bottom > box.top) picked.add(Number(el.dataset.id));
    });
    redraw();
  }
  document.addEventListener('mousemove', e => {
    if (!press) return;
    if (!(e.buttons & 1)) return end();
    press.at = e;
    if (!press.on && Math.hypot(e.clientX - press.x, e.clientY - press.y) < 5) return;
    if (!press.on) { press.on = true; pressedCard = null; frame.hidden = false; requestAnimationFrame(follow); }
    draw();
  });
  // Near the top or bottom of the list it scrolls along
  function follow() {
    if (!press || !press.on) return;
    const r = list.getBoundingClientRect(), y = press.at.clientY;
    const by = y > r.bottom - 30 ? Math.min(14, (y - r.bottom + 30) / 3) : y < r.top + 30 ? Math.max(-14, (y - r.top - 30) / 3) : 0;
    const was = list.scrollTop;
    if (by) list.scrollTop += by;
    if (list.scrollTop !== was) draw();
    requestAnimationFrame(follow);
  }
  function end() {
    if (press && !press.on && !press.at.target.closest('.preview-card')) clear();   // only a click on an empty spot
    press = null;
    frame.hidden = true;
  }
  document.addEventListener('mouseup', end);
  window.addEventListener('blur', end);

  // The button of the message comes first: it is about the last thing that was done
  const undo = () => { if (!Toast.key()) Undo.undo(); };
  const KEYS = { c: () => copy(null), x: () => copy(null, true), v: () => paste(), a: () => { topTimers().forEach(t => picked.add(t.id)); redraw(); } };
  document.addEventListener('keydown', e => {
    if (e.defaultPrevented) return;
    if (e.key === 'Escape' && !Keys.busy() && (picked.size || (clip && clip.cut))) { drop(); return; }
    const k = e.key.toLowerCase();
    if (!e.metaKey || e.ctrlKey || e.altKey || (e.shiftKey && k !== 'z')) return;
    if (!KEYS[k] && k !== 'z') return;
    if (Keys.busy() || String(getSelection())) return;   // copying text as usual
    e.preventDefault();
    if (k === 'z') { if (e.shiftKey) Undo.redo(); else undo(); return; }
    if (!e.repeat) KEYS[k]();
  });

  // A right click between the slides, or on a tab
  const menu = $('paste-menu');
  const closeMenu = () => { menu.hidden = true; };
  document.querySelector('.middle-panel').addEventListener('contextmenu', e => {
    if (e.target.closest('.preview-card, .service, input')) return;
    e.preventDefault();
    const line = (what, text, key) => `<div class="ctx-item" data-do="${what}"><span class="ctx-text">${text}</span><span class="ctx-now">${key}</span></div>`;
    menu.innerHTML = (clip ? line('paste', `Paste ${escapeHtml(clip.name)}`, '⌘V') : '') + line('new', 'New slide', '⌘N') + (topTimers().length ? line('group', 'New group', '⌘G') + line('all', 'Select all', '⌘A') : '');
    menu.hidden = false;
    menu.style.left = Math.max(4, Math.min(e.clientX, innerWidth - menu.offsetWidth - 4)) + 'px';
    menu.style.top = Math.max(4, Math.min(e.clientY, innerHeight - menu.offsetHeight - 4)) + 'px';
  });
  menu.addEventListener('click', e => {
    const item = e.target.closest('[data-do]');
    if (!item) return;
    closeMenu();
    ({ paste: () => paste(), all: KEYS.a, new: () => Commands.run('new'), group: () => Commands.run('group') })[item.dataset.do]();
  });
  document.addEventListener('mousedown', e => { if (!menu.contains(e.target)) closeMenu(); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape') closeMenu(); });
  ['resize', 'blur'].forEach(n => window.addEventListener(n, closeMenu));

  return {
    pick, clear, copy, paste, duplicate, remove, picked: () => picked.size, refresh, chosen,
    waiting: () => (clip ? clip.name : ''),
    // For Edit > Undo, Redo, Cut, Copy and Paste in the menu bar (app/main.swift): false when it is about text
    menu(what) {
      if (Keys.busy() || String(getSelection())) return false;
      ({ copy: KEYS.c, cut: KEYS.x, paste: KEYS.v, selectAll: KEYS.a, undo, redo: Undo.redo })[what]();
      return true;
    }
  };
})();
