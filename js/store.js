// Data layer for ProPre2.0.
// When server.pl is running (started by the launcher), timers and live state are shared
// through it, and the mirror screen on a second computer works.
// When it is not (e.g. the file was double-clicked, or the site is on GitHub Pages),
// everything is kept in this browser's localStorage, so nothing needs to be installed.
// In browser mode the control page and output page must be opened in the same browser.
(function () {
  const TIMERS_KEY = 'propre_timers';
  const NEXT_ID_KEY = 'propre_next_id';
  const LIVE_KEY = 'propre_live';

  // Decide the mode once: /api/live only exists when server.pl is running
  let serverMode = false;
  const ready = fetch('/api/live', { cache: 'no-store' })
    .then(res => { serverMode = res.ok; })
    .catch(() => { serverMode = false; });

  async function http(method, url, body) {
    const res = await fetch(url, {
      method,
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || 'Request failed');
    return data;
  }

  const serverStore = {
    listTimers: () => http('GET', '/api/timers'),
    createTimer: payload => http('POST', '/api/timers', payload),
    updateTimer: (id, payload) => http('PUT', `/api/timers/${id}`, payload),
    deleteTimer: id => http('DELETE', `/api/timers/${id}`),
    importTimers: (timers, replace) => http('POST', '/api/timers/import', { timers, replace }),
    getLive: () => http('GET', '/api/live'),
    setLive: state => http('POST', '/api/live', state),
    network: () => http('GET', '/api/network'),
    sync: have => http('POST', '/api/session', have),
    // action: start, join, leave, send or fetch
    link: (action, payload) => http('POST', `/api/link/${action}`, payload || {}),
    getOutput: () => http('GET', '/api/output'),
    // action: try, keep, undo, identify or test
    setOutput: (action, payload) => http('POST', `/api/output/${action}`, payload || {})
  };

  // The live state holds a chain: the shown timer's small timer, its small timer, and so on (at most 8 deep)
  function normNode(n, depth = 0) {
    if (!n || !n.timer || depth > 8) return null;
    return { timer: n.timer, elapsed: Number(n.elapsed) || 0, isRunning: !!n.isRunning, inset: normNode(n.inset, depth + 1) };
  }
  // Each level's elapsed time moves on from the stamp while it runs
  function nodeNow(n, stamp, now) {
    if (!n) return null;
    return { timer: n.timer, elapsed: n.elapsed + (n.isRunning ? (now - stamp) / 1000 : 0), isRunning: n.isRunning, inset: nodeNow(n.inset, stamp, now) };
  }

  // A colour is a preset name or a #rrggbb value from the colour wheel
  function colourValue(c) {
    if (c === undefined || c === null || c === '') return 'white';
    const v = String(c);
    if (['white', 'yellow', 'red'].includes(v)) return v;
    if (/^#[0-9a-f]{6}$/i.test(v)) return v.toLowerCase();
    throw new Error('Colour must be a preset (white, yellow, red) or a #rrggbb value');
  }

  function read(key, fallback) {
    try {
      const value = JSON.parse(localStorage.getItem(key));
      return value === null ? fallback : value;
    } catch (e) {
      return fallback;
    }
  }

  function write(key, value) {
    localStorage.setItem(key, JSON.stringify(value));
  }

  const browserStore = {
    async listTimers() {
      return read(TIMERS_KEY, []);
    },

    async createTimer(payload) {
      const id = read(NEXT_ID_KEY, 1);
      const now = new Date().toISOString();
      const timer = {
        id,
        name: payload.name,
        title: String(payload.title ?? payload.name).trim(),
        duration_seconds: payload.duration_seconds,
        type: payload.type,
        position: payload.position,
        size: payload.size,
        colour: colourValue(payload.colour),
        show_title: payload.show_title ? 1 : 0,
        show_current_time: payload.show_current_time ? 1 : 0,
        count_over: payload.count_over ? 1 : 0,
        text: String(payload.text || '').trim(),
        inset_id: null,
        inset_position: 'bottom-right',
        inset_size: 'small',
        highlight: payload.highlight || '',
        group_name: payload.group_name || '',
        created_at: now,
        updated_at: now
      };
      if (timer.type === 'text' && !timer.text) throw new Error('Text is required for a text slide');
      write(TIMERS_KEY, [...read(TIMERS_KEY, []), timer]);
      write(NEXT_ID_KEY, id + 1);
      return timer;
    },

    async updateTimer(id, payload) {
      const timers = read(TIMERS_KEY, []);
      const timer = timers.find(t => t.id === id);
      if (!timer) throw new Error('Timer not found');
      if ('name' in payload) {
        const name = String(payload.name).trim();
        if (!name) throw new Error('Timer name is required');
        // A timer saved before titles were separate keeps its old name as its title
        timer.title = timer.title ?? timer.name;
        timer.name = name;
      }
      if ('title' in payload) timer.title = String(payload.title).trim();
      if ('type' in payload) timer.type = payload.type;
      if ('duration_seconds' in payload) {
        const minimum = (timer.type === 'countup' || timer.type === 'blank' || timer.type === 'text') ? 0 : 1;
        if (!(payload.duration_seconds >= minimum)) throw new Error(`Duration must be at least ${minimum} second(s)`);
        timer.duration_seconds = payload.duration_seconds;
      }
      if ('text' in payload) timer.text = String(payload.text || '').trim();
      if (timer.type === 'text' && !timer.text) throw new Error('Text is required for a text slide');
      if ('inset_id' in payload) {
        const target = payload.inset_id === null ? null : read(TIMERS_KEY, []).find(t => t.id === payload.inset_id);
        if (payload.inset_id !== null) {
          if (!target) throw new Error('Small timer not found');
          if (target.id === id) throw new Error('A timer cannot be its own small timer');
          if (target.type === 'blank' || target.type === 'text') throw new Error('Blank and text slides cannot be a small timer');
          if (timers.some(x => x.id !== id && x.inset_id === target.id)) throw new Error('That timer is already the small timer of another timer');
          // Walk down from the chosen timer: reaching this timer again would make a loop
          let cur = target;
          for (let n = 0; cur && n < 50; n++) {
            if (cur.id === id) throw new Error('A small timer cannot contain the timer that holds it');
            cur = (cur.inset_id != null) ? timers.find(x => x.id === cur.inset_id) : null;
          }
        }
        timer.inset_id = payload.inset_id;
      }
      if ('inset_position' in payload) timer.inset_position = payload.inset_position;
      if ('highlight' in payload) timer.highlight = payload.highlight || '';
      if ('group_name' in payload) timer.group_name = payload.group_name || '';
      if ('inset_size' in payload) timer.inset_size = payload.inset_size;
      if ('position' in payload) timer.position = payload.position;
      if ('size' in payload) timer.size = payload.size;
      if ('colour' in payload) timer.colour = colourValue(payload.colour);
      if ('show_title' in payload) timer.show_title = payload.show_title ? 1 : 0;
      if ('count_over' in payload) timer.count_over = payload.count_over ? 1 : 0;
      if ('show_current_time' in payload) timer.show_current_time = payload.show_current_time ? 1 : 0;
      timer.updated_at = new Date().toISOString();
      write(TIMERS_KEY, timers);
      return timer;
    },

    async deleteTimer(id) {
      const timers = read(TIMERS_KEY, []);
      const remaining = timers.filter(t => t.id !== id);
      if (remaining.length === timers.length) throw new Error('Timer not found');
      // A big timer whose small timer was deleted simply has none now
      remaining.forEach(t => { if (t.inset_id === id) t.inset_id = null; });
      write(TIMERS_KEY, remaining);
    },

    // Elapsed time keeps advancing while running, so it is computed from the stored stamp
    async getLive() {
      const state = read(LIVE_KEY, null);
      if (!state || !state.timer) return { timer: null, elapsed: 0, isRunning: false, off: !!(state && state.off) };
      const elapsed = state.elapsed + (state.isRunning ? (Date.now() - state.stamp) / 1000 : 0);
      return { timer: state.timer, elapsed, isRunning: state.isRunning, inset: nodeNow(state.inset, state.stamp, Date.now()), off: !!state.off };
    },

    async setLive(body) {
      write(LIVE_KEY, {
        timer: body.timer || null,
        elapsed: Number(body.elapsed) || 0,
        isRunning: !!body.isRunning,
        stamp: Date.now(),
        inset: normNode(body.inset),
        off: !!body.off
      });
      return { success: true };
    },

    // The mirror address only exists when the server is running
    async network() {
      return null;
    },

    // Choosing a screen needs the output window, which only the server version has
    async sync() { return {}; },
    async link() { return null; },
    async getOutput() { return null; },
    async setOutput() { return null; }
  };

  async function call(name, ...args) {
    await ready;
    return (serverMode ? serverStore : browserStore)[name](...args);
  }

  window.Store = {
    mode: () => ready.then(() => (serverMode ? 'server' : 'browser')),
    listTimers: (...args) => call('listTimers', ...args),
    createTimer: (...args) => call('createTimer', ...args),
    updateTimer: (...args) => call('updateTimer', ...args),
    deleteTimer: (...args) => call('deleteTimer', ...args),
    importTimers: async (timers, replace) => {
      await ready;
      if (!serverMode) throw new Error('Import needs the ProPre2.0 app.');
      return serverStore.importTimers(timers, replace);
    },
    getLive: (...args) => call('getLive', ...args),
    setLive: (...args) => call('setLive', ...args),
    network: (...args) => call('network', ...args),
    sync: (...args) => call('sync', ...args),
    link: (...args) => call('link', ...args),
    getOutput: (...args) => call('getOutput', ...args),
    setOutput: (...args) => call('setOutput', ...args)
  };
})();
