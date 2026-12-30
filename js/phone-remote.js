// "Phone remote" in the settings: shows the QR code that pairs a phone, and the phones that are paired.
// The phone itself opens remote.html. What it may do is decided in server.pl.
(function () {
  const $ = id => document.getElementById(id);
  let pairing = null;   // { code, addresses, port } while the QR code is on screen
  let count = 0;        // phones when the code was made, to see the new one arrive
  let signature = '';

  async function ask(what, body) {
    const res = await fetch('/api/remote/' + what, { method: 'POST', cache: 'no-store', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || 'That did not work. Try again.');
    return data;
  }
  function note(text, bad) { $('remote-note').textContent = text; $('remote-note').classList.toggle('is-bad', !!bad); }

  function stopPairing() {
    pairing = null;
    $('remote-pair').hidden = true;
    $('remote-add').textContent = 'Connect a phone';
    $('remote-add').className = 'btn btn-primary';
  }

  function show(data) {
    if (pairing && data.phones.length > count) {
      note(`${data.phones[data.phones.length - 1].name} is connected.`);
      stopPairing();
    } else if (pairing && !data.waiting) {
      stopPairing();
      note('The code is too old. Press "Connect a phone" for a new one.');
    }
    const now = JSON.stringify(data.phones);
    if (now === signature) return;   // redrawing would swallow a click on Remove
    signature = now;
    $('remote-phones').replaceChildren(...data.phones.map(p => {
      const row = document.createElement('div');
      row.className = 'phone-row';
      const name = document.createElement('span');
      name.textContent = p.name;
      const state = document.createElement('small');
      state.textContent = p.here ? 'Connected' : 'Not open';
      state.className = p.here ? 'is-good' : '';
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.className = 'btn btn-secondary is-away';
      remove.textContent = 'Remove';
      remove.setAttribute('aria-label', `Remove ${p.name}`);
      remove.addEventListener('click', async () => {
        try { note(''); show(await ask('remove', { id: p.id })); note(`${p.name} can no longer control this Mac.`); } catch (e) { note(e.message, true); }
      });
      row.append(name, state, remove);
      return row;
    }));
  }

  // The app gives this Mac a name that a phone can keep (app/PhoneName.swift)
  function tellName(data) {
    const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.setup;
    if (app && data.host) app.postMessage({ action: 'phone-name', name: data.host }).catch(() => {});
  }

  // Phones keep the address with the port in it
  async function checkPort() {
    if (!window.webkit) return;
    try {
      const data = await ask('phones'), { phones } = data;
      if (phones.length) tellName(data);
      if (phones.length && location.port && location.port !== '3000') Toast.show('Another program is using the usual port, so phones cannot find this Mac. Close that program and open ProPre2.0 again, or connect the phone again in Settings > Phone remote.', { seconds: 20 });
    } catch (e) { /* the server is not answering */ }
  }

  function drawCode() {
    const net = pairing.addresses[Number($('remote-net').value) || 0];
    QR.draw($('remote-qr'), `http://${net.ip}:${pairing.port}/remote.html#pair=${pairing.code}`);
    $('remote-how').textContent = net.kind === 'Wi-Fi'
      ? 'Put the phone on the same Wi-Fi as this Mac. Then point its camera at the code and open the link. The code works for one phone.'
      : 'This Mac is not using Wi-Fi for this. The phone has to reach the same router as this cable. The code works for one phone.';
  }

  $('remote-add').addEventListener('click', async () => {
    if (pairing) { stopPairing(); return; }
    note('');
    try {
      const data = await ask('code');
      if (!data.addresses.length) { note('This Mac is not on a network. Turn on Wi-Fi and join the same one as the phone.', true); return; }
      pairing = data;
      tellName(data);
      count = data.phones.length;
      $('remote-net').replaceChildren(...data.addresses.map((a, i) => new Option(`${a.kind} (${a.ip})`, i)));
      $('remote-net-field').hidden = data.addresses.length < 2;
      drawCode();
      $('remote-pair').hidden = false;
      $('remote-add').textContent = 'Hide the code';
      $('remote-add').className = 'btn btn-secondary';
      $('remote-pair').scrollIntoView({ block: 'nearest' });
    } catch (e) { note(e.message, true); }
  });
  $('remote-net').addEventListener('change', drawCode);

  async function poll() {
    if ($('output-panel').hidden) { if (pairing) stopPairing(); return; }
    try { show(await ask('phones')); } catch (e) { /* the server is not answering; the rest of the panel says so */ }
  }
  Store.mode().then(mode => {
    if (mode !== 'server') return;
    $('remote-section').hidden = false;
    setInterval(poll, 1000);
    setTimeout(checkPort, 1500);
    $('output-gear').addEventListener('click', () => { note(''); setTimeout(poll, 0); });
  });
})();
