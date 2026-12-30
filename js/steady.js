// Keeps the time steady when answers from the Mac take uneven time, such as over Wi-Fi. Used by output.html and remote.html.
// An answer says how far a timer was at some moment between asking and getting the answer. While the time on screen fits
// in between, it is left alone, so the numbers never flicker back. When it does not fit, it is put right at once.
const Steady = (function () {
  return {
    // One for each page. at(sent, got, id, elapsed): when, on this page's clock (ms), the timer was at "elapsed" (seconds).
    clock() {
      let zero = null, of = null;   // when this timer was at 0
      return (sent, got, id, elapsed) => {
        const middle = (sent + got) / 2, unsure = (got - sent) / 2 + 2;
        const seen = middle - elapsed * 1000;
        if (of !== id || zero === null || Math.abs(seen - zero) > unsure) zero = seen;
        of = id;
        return zero + elapsed * 1000;
      };
    }
  };
})();
