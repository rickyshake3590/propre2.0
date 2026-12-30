// The crossfade between slides, on the big screen (output.html) and in the live box of the dashboard.
// The new slide lies on top of the old one, with its own black background, and goes from see-through to solid. The old
// one stays solid under it, so the screen never goes through black, and what is the same on both slides does not dim.
const Fade = {
  seconds: 0.5,   // 0 is a cut. It comes from the server with every answer (server.pl, "Crossfade")

  set(value) { if (Number.isFinite(value)) this.seconds = Math.min(5, Math.max(0, value)); },

  // Lets el appear. done: when it is solid, so what is under it can go
  in(el, done) {
    if (!this.seconds) { done(); return null; }
    const a = el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: this.seconds * 1000, easing: 'ease-in-out' });
    a.onfinish = done;
    return a;
  },

  // How far a change of colour is that started this many seconds ago, from 0 to 1
  part(past) {
    const x = this.seconds ? Math.min(1, Math.max(0, past / this.seconds)) : 1;
    return x * x * (3 - 2 * x);
  }
};

// "Crossfade" in the settings
(function () {
  const bar = document.getElementById('fade-bar');
  if (!bar) return;   // the big screen has no settings
  const label = document.getElementById('fade-value');
  const note = document.getElementById('fade-note');
  let holding = false;
  let timer = 0;

  const text = s => (s ? `${s.toFixed(1)} s` : 'Off (cut)');
  function draw() {
    label.textContent = text(Number(bar.value));
    bar.style.setProperty('--p', Number(bar.value) / Number(bar.max));
    bar.setAttribute('aria-valuetext', label.textContent);
  }
  async function send() {
    clearTimeout(timer);
    try {
      const res = await fetch('/api/fade', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ seconds: Number(bar.value) }) });
      const answer = await res.json();
      if (!res.ok) throw new Error(answer.error);
      Fade.set(answer.fade);
      note.textContent = '';
    } catch (e) { note.textContent = e.message || 'That could not be saved. Try again.'; }
    holding = false;
  }
  bar.addEventListener('input', () => { holding = true; draw(); clearTimeout(timer); timer = setTimeout(send, 250); });
  bar.addEventListener('change', send);
  setInterval(() => { if (!holding && Number(bar.value) !== Fade.seconds) { bar.value = Fade.seconds; draw(); } }, 300);   // set on the other Mac
  draw();
  Store.mode().then(mode => { document.getElementById('fade-section').hidden = mode !== 'server'; });
})();
