// Draws a QR code. Nothing is downloaded, so it also works without internet.
// Text as bytes, medium error correction, versions 1 to 10 (up to 213 letters).
const QR = (function () {
  // Per version: error correction bytes in a block, then the data bytes of each block
  const BLOCKS = [null, [10, [16]], [16, [28]], [26, [44]], [18, [32, 32]], [24, [43, 43]], [16, [27, 27, 27, 27]], [18, [31, 31, 31, 31]],
    [22, [38, 38, 39, 39]], [22, [36, 36, 36, 37, 37]], [26, [43, 43, 43, 43, 44]]];
  const ALIGN = [null, [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];

  const EXP = [], LOG = [];
  for (let i = 0, x = 1; i < 255; i++) { EXP[i] = x; LOG[x] = i; x <<= 1; if (x & 256) x ^= 0x11d; }
  const mul = (a, b) => (a && b ? EXP[(LOG[a] + LOG[b]) % 255] : 0);

  function correction(data, n) {
    let gen = [1];
    for (let i = 0; i < n; i++) {
      const next = new Array(gen.length + 1).fill(0);
      gen.forEach((g, j) => { next[j] ^= g; next[j + 1] ^= mul(g, EXP[i]); });
      gen = next;
    }
    const rest = [...data, ...new Array(n).fill(0)];
    for (let i = 0; i < data.length; i++) { const f = rest[i]; if (f) gen.forEach((g, j) => { rest[i + j] ^= mul(g, f); }); }
    return rest.slice(data.length);
  }

  function codewords(bytes, version) {
    const [ec, sizes] = BLOCKS[version];
    const room = sizes.reduce((a, b) => a + b, 0);
    let bits = '0100' + bytes.length.toString(2).padStart(version < 10 ? 8 : 16, '0') + bytes.map(b => b.toString(2).padStart(8, '0')).join('');
    bits += '0'.repeat(Math.min(4, room * 8 - bits.length));
    bits += '0'.repeat((8 - bits.length % 8) % 8);
    const data = bits.match(/.{8}/g).map(b => parseInt(b, 2));
    for (let pad = 0xec; data.length < room; pad ^= 0xec ^ 0x11) data.push(pad);
    let at = 0;
    const blocks = sizes.map(n => data.slice(at, at += n));
    const fixes = blocks.map(b => correction(b, ec));
    const out = [];
    for (let i = 0; i < Math.max(...sizes); i++) blocks.forEach(b => { if (i < b.length) out.push(b[i]); });
    for (let i = 0; i < ec; i++) fixes.forEach(f => out.push(f[i]));
    return out;
  }

  const MASKS = [(r, c) => (r + c) % 2, r => r % 2, (r, c) => c % 3, (r, c) => (r + c) % 3, (r, c) => ((r >> 1) + Math.floor(c / 3)) % 2,
    (r, c) => (r * c) % 2 + (r * c) % 3, (r, c) => ((r * c) % 2 + (r * c) % 3) % 2, (r, c) => ((r + c) % 2 + (r * c) % 3) % 2];

  // Returns rows of true (dark) and false
  function matrix(text) {
    const bytes = [...new TextEncoder().encode(text)];
    let version = 1;
    while (version <= 10 && BLOCKS[version][1].reduce((a, b) => a + b, 0) * 8 < 4 + (version < 10 ? 8 : 16) + bytes.length * 8) version++;
    if (version > 10) throw new Error('Too long for a QR code');
    const n = version * 4 + 17;
    const grid = Array.from({ length: n }, () => new Array(n).fill(null));
    const set = (r, c, on) => { if (r >= 0 && c >= 0 && r < n && c < n) grid[r][c] = !!on; };

    [[0, 0], [0, n - 7], [n - 7, 0]].forEach(([y, x]) => {
      for (let r = -1; r < 8; r++) for (let c = -1; c < 8; c++) {
        const ring = Math.max(Math.abs(r - 3), Math.abs(c - 3));
        set(y + r, x + c, ring !== 2 && ring !== 4);
      }
    });
    ALIGN[version].forEach(y => ALIGN[version].forEach(x => {
      if (grid[y][x] !== null) return;
      for (let r = -2; r < 3; r++) for (let c = -2; c < 3; c++) set(y + r, x + c, Math.max(Math.abs(r), Math.abs(c)) !== 1);
    }));
    for (let i = 8; i < n - 8; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
    set(n - 8, 8, true);

    const remainder = (value, poly, length) => { let v = value << length; for (let i = 31 - Math.clz32(v); i >= length; i = 31 - Math.clz32(v)) v ^= poly << (i - length); return v; };
    const format = (mask, put) => {
      const v = ((mask << 10) | remainder(mask, 0x537, 10)) ^ 0x5412;   // medium error correction is 00
      const bit = i => (v >> i) & 1;
      for (let i = 0; i < 6; i++) put(i, 8, bit(i));
      put(7, 8, bit(6)); put(8, 8, bit(7)); put(8, 7, bit(8));
      for (let i = 9; i < 15; i++) put(8, 14 - i, bit(i));
      for (let i = 0; i < 8; i++) put(8, n - 1 - i, bit(i));
      for (let i = 8; i < 15; i++) put(n - 15 + i, 8, bit(i));
    };
    format(0, set);   // keeps its place free
    if (version > 6) {
      const v = (version << 12) | remainder(version, 0x1f25, 12);
      for (let i = 0; i < 18; i++) { const a = Math.floor(i / 3), b = n - 11 + i % 3; set(a, b, (v >> i) & 1); set(b, a, (v >> i) & 1); }
    }

    const bits = codewords(bytes, version).map(b => b.toString(2).padStart(8, '0')).join('');
    const free = grid.map(row => row.map(v => v === null));
    let at = 0;
    for (let right = n - 1; right > 0; right -= 2) {
      if (right === 6) right = 5;
      for (let i = 0; i < n; i++) {
        const r = ((right + 1) & 2) === 0 ? n - 1 - i : i;
        for (const c of [right, right - 1]) if (free[r][c]) { grid[r][c] = bits[at] === '1'; at++; }
      }
    }

    // The mask with the fewest confusing patterns
    const tries = MASKS.map((mask, m) => {
      const g = grid.map((row, r) => row.map((v, c) => (free[r][c] && mask(r, c) === 0 ? !v : v)));
      format(m, (r, c, on) => { g[r][c] = !!on; });
      return g;
    });
    const score = g => {
      let s = 0, dark = 0;
      for (const lines of [g, g[0].map((_, c) => g.map(row => row[c]))]) for (const line of lines) {
        const t = line.map(v => (v ? 1 : 0)).join('');
        for (const run of t.match(/0{5,}|1{5,}/g) || []) s += run.length - 2;
        for (let i = 0; i + 11 <= n; i++) if (/^(10111010000|00001011101)$/.test(t.substr(i, 11))) s += 40;
      }
      for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
        dark += g[r][c] ? 1 : 0;
        if (r && c && g[r][c] === g[r - 1][c] && g[r][c] === g[r][c - 1] && g[r][c] === g[r - 1][c - 1]) s += 3;
      }
      return s + Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
    };
    return tries.reduce((best, g) => (score(g) < score(best) ? g : best));
  }

  function draw(canvas, text) {
    const m = matrix(text);
    const step = Math.floor(400 / (m.length + 8));   // with an empty edge of four squares
    canvas.width = canvas.height = step * (m.length + 8);
    const g = canvas.getContext('2d');
    g.fillStyle = '#fff';
    g.fillRect(0, 0, canvas.width, canvas.height);
    g.fillStyle = '#000';
    m.forEach((row, r) => row.forEach((on, c) => { if (on) g.fillRect((c + 4) * step, (r + 4) * step, step, step); }));
  }
  return { matrix, draw };
})();
