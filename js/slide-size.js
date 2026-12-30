// The slider above the slides: how big they are, so how many fit beside each other. This Mac remembers it.
// The columns follow from the size and the room there is, so a bigger window shows more slides by itself.
(function () {
  const KEY = 'propre_slide_size', USUAL = 170;
  const bar = document.getElementById('slide-size'), list = document.getElementById('preview-list');
  function set(size) {
    bar.value = size;
    bar.style.setProperty('--p', (bar.value - bar.min) / (bar.max - bar.min));
    list.style.setProperty('--slide', bar.value + 'px');
    list.querySelectorAll('.scene').forEach(fitScene);
  }
  set(Number(localStorage.getItem(KEY)) || USUAL);
  bar.addEventListener('input', () => { set(bar.value); localStorage.setItem(KEY, bar.value); });
  bar.addEventListener('pointerup', () => setTimeout(() => bar.blur(), 0));   // so the arrow keys choose slides again
  bar.addEventListener('dblclick', () => { set(USUAL); localStorage.setItem(KEY, USUAL); });
})();
