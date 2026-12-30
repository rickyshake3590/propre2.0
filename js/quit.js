// Before the app closes: asks about changes that are not saved and about a timer that is still running (app/main.swift
// calls QuitCheck). What is typed is also kept on this Mac all the time, so a crash or sleep does not lose it.
const QuitCheck = (function () {
  const $ = id => document.getElementById(id);
  const KEY = 'propre_draft';
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
  let unsaved = false;      // the slides could not be written to the disk
  let told = null, kept = localStorage.getItem(KEY) || '', ready = false, asking = false;
  let firstOrder = null;    // the order of the slides when the app was opened

  const running = () => timers.find(t => runtime[t.id] && runtime[t.id].isRunning);
  const newSlide = () => ($('f-type').value === 'text' ? $('f-text') : $('f-name')).value.trim();
  const needed = () => unsaved || unsavedEdits().length > 0 || !!newSlide() || !!running();

  // ---------- What is typed, for after a crash ----------
  const boxes = form => [...form.querySelectorAll('input, select, textarea')];
  const idOf = el => el.id || `${el.name}=${el.value}`;
  const read = form => Object.fromEntries(boxes(form).map(el => [idOf(el), /^(checkbox|radio)$/.test(el.type) ? el.checked : el.value]));
  function write(form, values) {
    boxes(form).forEach(el => {
      const v = values[idOf(el)];
      if (v === undefined) return;
      if (/^(checkbox|radio)$/.test(el.type)) el.checked = v; else el.value = v;
    });
  }
  function keep() {
    const edit = unsavedEdits().length ? timers.find(t => t.id === editorId) : null;
    const highlight = edit && document.querySelector('#e-highlight [aria-pressed="true"]');
    const draft = edit || newSlide() ? JSON.stringify({
      edit: edit && { uid: edit.uid, values: read($('edit-form')), highlight: highlight ? highlight.dataset.highlight : '' },
      create: newSlide() ? read($('create-form')) : null
    }) : '';
    if (draft === kept) return;
    kept = draft;
    if (draft) localStorage.setItem(KEY, draft); else localStorage.removeItem(KEY);
  }
  // Puts back what was typed. Answers with the name of the slide, or ''.
  function restore() {
    let d = null, name = '';
    try { d = JSON.parse(localStorage.getItem(KEY)); } catch (e) { /* nothing was kept */ }
    const again = (p, form, values) => {   // twice: setting the kind of slide changes other boxes
      if (values[p + '-type'] === 'text') Message.fill(p, 'text');
      const mode = values[p + '-small-on'] ? 'both' : ['big', 'small'].find(m => values[`${p}-layout=${m}`]);
      if (mode) Layout.set(p, mode);
      write(form, values);
      if (p === 'f') { updateDurationField(); updateSmallSection(); } else updateEditDurationField();
      write(form, values);
      Message.sync(p);
      Layout.sync(p);
    };
    if (d && d.create) {
      again('f', $('create-form'), d.create);
      updateFormPreview();
      name = newSlide();
      showTab('create');
    }
    const t = d && d.edit && timers.find(x => x.uid === d.edit.uid);
    if (t) {
      editTarget = t.id;
      followed = selectedId;
      renderEditor(true);
      again('e', $('edit-form'), d.edit.values);
      document.querySelectorAll('#e-highlight .swatch').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.highlight === d.edit.highlight)));
      syncEditForm();
      renderDraft();
      name = t.name;
      showTab('edit');
    }
    ready = true;
    firstOrder = timers.map(t => t.id);
    return name;
  }

  setInterval(() => {
    if (ready) keep();
    if (app && needed() !== told) { told = needed(); app.postMessage({ action: 'quit-check', on: told }).catch(() => {}); }
  }, 300);

  // ---------- The questions ----------
  const ask = (title, message, yes, no, danger) => showDialog({ title, message, buttons: [
    { label: 'Cancel', className: 'btn-secondary', value: false },
    ...(no ? [{ label: no, className: 'btn-secondary', value: 'no' }] : []),
    { label: yes, className: danger ? 'btn-danger' : 'btn-primary', value: 'yes' }
  ] });

  // Answers false, or { back } when the app may close: the order to put the slides back in, or null to keep them as they are
  async function questions(byHand, since) {
    const runs = running();
    const also = runs ? ` "${runs.name}" is still running: quitting also turns off the big screen.` : '';
    let asked = false;
    if (unsaved) {
      const a = await showDialog({ title: 'Your last changes are not saved', message: 'The disk may be full. Export a copy first, for example to a USB stick.' + also, buttons: [
        { label: 'Cancel', className: 'btn-secondary', value: false }, { label: 'Quit anyway', className: 'btn-danger', value: 'yes' }, { label: 'Export a copy…', className: 'btn-primary', value: 'export' }] });
      if (a === 'export') { TimerFiles.export(); return false; }
      if (a !== 'yes') return false;
      asked = true;
    }
    if (unsavedEdits().length) {
      const t = timers.find(x => x.id === editorId);
      const a = await ask('Save before you quit?', `You have unsaved changes to "${t.name}".${asked ? '' : also}`, 'Save and quit', "Don't save");
      if (!a) return false;
      if (a === 'yes') {
        openSide();
        showTab('edit');
        await saveEdit(Object.assign(new Event('submit'), { keepTime: true }));
        if (unsavedEdits().length) return false;   // something is wrong with it, and the form says what
      }
      asked = true;
    }
    if (newSlide()) {
      const a = await ask('Create it before you quit?', `"${newSlide()}" is filled in on the Create tab, but it is not created yet.${asked ? '' : also}`, 'Create and quit', "Don't create");
      if (!a) return false;
      if (a === 'yes') {
        openSide();
        showTab('create');
        if (!(await createFromForm())) return false;
      }
      asked = true;
    }
    // The slides save themselves, so "Don't save" means: back to how they were when the app was opened, or at the last ⌘S
    const changed = since && firstOrder && (since.changed || String(firstOrder) !== String(timers.map(t => t.id)));
    let back = null;
    if (!asked && byHand && changed) {
      const a = await ask('Save before you quit?', `You changed your slides since you ${since.saved ? 'last saved' : 'opened ProPre2.0'} at ${since.at}. "Don't save" puts them back to how they were then.${also || ' Quitting turns off the big screen.'}`, 'Save and quit', "Don't save");
      if (!a) return false;
      if (a === 'no') {
        if (!(await ask('Put your slides back?', `Everything you added, changed or deleted since ${since.at} goes away.`, "Don't save and quit", '', true))) return false;
        back = firstOrder;
      }
    } else if (!asked && runs) {
      if (!(await ask(`"${runs.name}" is still running`, 'Quitting turns off the big screen.', 'Quit', '', true))) return false;
    } else if (!asked && byHand) {
      if (!(await ask('Quit ProPre2.0?', 'All your slides are saved. Quitting turns off the big screen.' + Updates.quitNote(), 'Quit', '', true))) return false;
    }
    localStorage.removeItem(KEY);   // answered, so it does not come back next time
    ready = false;
    return { back };
  }

  return {
    restore,
    setUnsaved(on) { unsaved = !!on; },
    failed: () => unsaved,
    typed: newSlide,                                            // a new slide that is filled in, but not created
    saved() { if (firstOrder) firstOrder = timers.map(t => t.id); },   // ⌘S: "Don't save" goes back to now
    // Called by the app. It answers at once, and closes the app later with "quit".
    async start(byHand, since) {
      if (asking) return;
      if (modalResolve) closeDialog(modalCancelValue);
      document.querySelectorAll('dialog[open]').forEach(d => d.close());
      asking = true;
      try {
        const go = await questions(byHand, since);
        if (go && app) await app.postMessage({ action: 'quit', ...(go.back ? { back: go.back } : {}) });
      } finally { asking = false; }
    },
    ask: questions
  };
})();
