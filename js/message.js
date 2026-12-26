// "Type a message": the small switch beside the Title box, in Create and in Edit. When it is on, the slide shows a
// message instead of a time, and the Title box becomes a box for one or more lines. Saved as a slide of type "text".
// fitMessage is also used by output.html, so a preview and the big screen break the lines in the same places.

// Makes a message as large as fits, in both directions. Sizes are in cqh, so they follow the size of the slide.
function fitMessage(el, inner, big) {
  const key = ['message', el.textContent, inner.clientWidth, inner.clientHeight, big, inner.children.length].join('|');
  if (el.dataset.fitFor === key || !inner.clientHeight) return;
  el.dataset.fitFor = key;
  const cs = getComputedStyle(inner);
  let room = inner.clientHeight - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom);
  for (const other of inner.children) {
    if (other === el) continue;
    const o = getComputedStyle(other);
    room -= other.offsetHeight + parseFloat(o.marginTop) + parseFloat(o.marginBottom);
  }
  let low = 2, high = big ? 36 : 18;
  for (let i = 0; i < 12; i++) {
    const size = (low + high) / 2;
    el.style.fontSize = size + 'cqh';
    if (el.offsetHeight <= room && el.scrollWidth <= el.clientWidth) low = size; else high = size;
  }
  el.style.fontSize = low + 'cqh';
}

const Message = (function () {
  const $ = id => document.getElementById(id);
  const before = { f: null, e: null };   // the timer's own settings, put back when the switch is turned off again
  let followed = false;
  const isOn = p => $(p + '-type').value === 'text';

  const html = p => `<div class="field" id="${p}-title-field">
      <div class="field-head"><label for="${p}-title" id="${p}-title-label">Title</label>
        <label class="switch is-mini" id="${p}-message-line"><span>Type a message</span><input type="checkbox" role="switch" id="${p}-message"></label></div>
      <input type="text" id="${p}-title" maxlength="40" placeholder="No title" autocomplete="off">
      <textarea id="${p}-text" rows="4" maxlength="300" placeholder="Type your message. Press Return for a new line." hidden></textarea>
    </div>`;

  // "Text" is in the Type menu only while the message is on, because the switch is how to choose it
  function setType(p, type) {
    const menu = $(p + '-type');
    if (type === 'text' && !menu.querySelector('[value="text"]')) menu.add(new Option('Message', 'text'));
    menu.value = type;
  }

  // Shows the boxes that go with what is chosen
  function sync(p) {
    const on = isOn(p);
    const title = $(p + '-title');
    if (!on) { const o = $(p + '-type').querySelector('[value="text"]'); if (o) o.remove(); }
    $(p + '-message').checked = on;
    $(p + '-title-label').textContent = on ? 'Message' : 'Title';
    $(p + '-title-label').htmlFor = on ? p + '-text' : p + '-title';
    title.hidden = on && !title.value;   // an older message slide can still have a title, so it can be removed here
    $(p + '-text').hidden = !on;
    $(p + '-text').required = on;
    $(p + '-type').closest('.pair').hidden = on;
    // The small timer inside a big one is always a timer
    const t = p === 'e' ? timers.find(x => x.id === editorId) : null;
    $(p + '-message-line').hidden = !!(t && hostOf(t));
    if (p === 'f') {
      $('f-name').required = !on;
      $('f-name').placeholder = on ? 'Same as the message' : '';
    }
  }

  // Called when a form is filled in from new
  function fill(p, type) {
    before[p] = null;
    if (type) setType(p, type);
  }

  function toggle(p, on) {
    const v = id => $(p + '-' + id);
    const type = v('type');
    const changed = () => type.dispatchEvent(new Event('change', { bubbles: true }));
    if (on) {
      const old = before[p];
      before[p] = {
        type: type.value, length: v('duration').value, title: v('title').value, text: v('text').value, clock: v('show-current-time').checked, colour: colourOf(p + '-colour', p + '-colour-picker'),
        layout: document.querySelector(`input[name="${p}-layout"]:checked`).value, inset: p === 'e' ? $('e-inset').value : ''
      };
      v('text').value = (old && old.typed) || v('text').value || v('title').value;   // what was typed as the title is kept
      Layout.set(p, 'big');
      v('show-current-time').checked = false;
      setType(p, 'text');
      changed();
      if (EDIT_FORCED_COLOUR[before[p].type]) setColourField(p + '-colour', p + '-colour-picker', 'white');
      v('title').value = '';
      sync(p);
      v('text').focus();
    } else {
      const old = before[p] || { type: 'countdown', length: '05:00', title: v('title').value, text: v('text').value, clock: v('show-current-time').checked, layout: 'big', inset: '' };
      const name = v('name').value;
      old.typed = v('text').value;
      setType(p, old.type);
      changed();
      if (old.colour) setColourField(p + '-colour', p + '-colour-picker', old.colour);
      v('name').value = name;   // Altar Call writes its own name and title
      Layout.set(p, old.layout);
      if (p === 'e') $('e-inset').value = old.inset;
      v('duration').value = old.length;
      v('title').value = old.title;
      v('text').value = old.text;
      v('show-current-time').checked = old.clock;
      before[p] = old;
      sync(p);
    }
    if (p === 'f') updateFormPreview(); else syncEditForm();
  }

  document.addEventListener('change', e => {
    if (e.target.id === 'f-message' || e.target.id === 'e-message') toggle(e.target.id[0], e.target.checked);
  });

  // A name that came from the message follows it when the message is edited
  document.addEventListener('focusin', e => { if (e.target.id === 'e-text') followed = $('e-name').value.trim() === nameFor(e.target.value); });
  document.addEventListener('input', e => { if (e.target.id === 'e-text' && followed) $('e-name').value = nameFor(e.target.value.trim()) || $('e-name').value; }, true);

  if ($('f-title-slot')) $('f-title-slot').outerHTML = html('f');
  // The name of a message slide when none is typed: its first line
  const nameFor = text => text.split('\n')[0].trim().slice(0, 40).trim();
  return { html, sync, fill, nameFor };
})();
