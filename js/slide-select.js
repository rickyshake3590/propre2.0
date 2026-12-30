// The boxes where a slide is chosen (At 0:00, Slide to edit). macOS draws the list of a <select> without
// colours, so these open a list of our own: each name in the highlight colour of its slide. The <select> stays and holds the value.
(function () {
  const list = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'slide-select', className: 'ctx-list', hidden: true }));
  list.setAttribute('role', 'listbox');
  const IDS = ['f-at-zero', 'e-at-zero', 'edit-pick'];
  let swallow = false;   // the click that belongs to a press that closed the list
  let from = null, at = -1, typed = '', typedAt = 0;   // the box it belongs to, and the line that is marked

  const lines = () => [...list.children];
  function mark(i) {
    const all = lines();
    at = Math.max(0, Math.min(all.length - 1, i));
    all.forEach((el, n) => { el.classList.toggle('is-marked', n === at); });
    all[at].scrollIntoView({ block: 'nearest' });
  }
  function open(select) {
    close();
    from = select;
    list.innerHTML = [...select.options].map(o => `<div class="ctx-item" role="option" aria-selected="${o.selected}"><span class="ctx-tick">${o.selected ? '✓' : ''}</span><span class="ctx-text ${o.className}">${escapeHtml(o.textContent)}</span></div>`).join('');
    list.hidden = false;
    const r = select.getBoundingClientRect();
    list.style.minWidth = r.width + 'px';
    const below = window.innerHeight - r.bottom - 8, h = list.offsetHeight;
    list.style.left = Math.max(4, Math.min(r.left, window.innerWidth - list.offsetWidth - 4)) + 'px';
    list.style.top = Math.max(4, h <= below || below >= r.top ? Math.min(r.bottom + 4, window.innerHeight - h - 4) : r.top - h - 4) + 'px';
    select.setAttribute('aria-expanded', 'true');
    mark(select.selectedIndex);
  }
  function close() {
    if (!from) return;
    from.removeAttribute('aria-expanded');
    from = null;
    list.hidden = true;
  }
  function choose(i) {
    const select = from;
    close();
    if (!select || i < 0 || i === select.selectedIndex) return;
    select.selectedIndex = i;
    ['input', 'change'].forEach(n => select.dispatchEvent(new Event(n, { bubbles: true })));
  }
  const boxOf = e => (e.target.matches && e.target.matches('select') && IDS.includes(e.target.id) && !e.target.disabled ? e.target : null);

  document.addEventListener('click', e => {
    if (swallow && e.detail) { e.preventDefault(); e.stopImmediatePropagation(); }
    swallow = false;
  }, true);
  document.addEventListener('mousedown', e => {
    swallow = false;
    if (list.contains(e.target)) { e.preventDefault(); return; }
    const select = e.button === 0 ? boxOf(e) : null;
    if (!select) {
      if (!from) return;
      // This click only closes the list: a slide under it must not go on the big screen
      close();
      e.preventDefault();
      e.stopImmediatePropagation();
      swallow = true;
      return;
    }
    e.preventDefault();   // not the list of macOS
    const again = from === select;
    select.focus();
    if (again) close(); else open(select);
  }, true);
  list.addEventListener('click', e => { const line = e.target.closest('.ctx-item'); if (line) choose(lines().indexOf(line)); });
  list.addEventListener('mousemove', e => { const line = e.target.closest('.ctx-item'); if (line && lines().indexOf(line) !== at) mark(lines().indexOf(line)); });

  document.addEventListener('keydown', e => {
    const select = boxOf(e);
    if (!from) {
      if (!select || e.metaKey || e.ctrlKey || ![' ', 'Enter', 'ArrowDown', 'ArrowUp'].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      return open(select);
    }
    if (e.metaKey || e.ctrlKey) return;
    if (e.key === 'Tab') return close();
    e.preventDefault();
    e.stopPropagation();
    const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
    if (e.key === 'Escape') close();
    else if (step) mark(at + step);
    else if (e.key === 'Home') mark(0);
    else if (e.key === 'End') mark(Infinity);
    else if (e.key === 'Enter' || (e.key === ' ' && e.timeStamp - typedAt > 700)) choose(at);
    else if (e.key.length === 1) {   // typing goes to the name that starts with it
      typed = (e.timeStamp - typedAt > 700 ? '' : typed) + e.key.toLowerCase();
      typedAt = e.timeStamp;
      const i = lines().findIndex(el => el.textContent.replace(/^✓?(Go to |– )?/, '').toLowerCase().startsWith(typed));
      if (i >= 0) mark(i);
    }
  }, true);
  window.addEventListener('blur', close);
  window.addEventListener('resize', close);
  document.addEventListener('scroll', e => { if (from && e.target !== list) close(); }, true);
})();
