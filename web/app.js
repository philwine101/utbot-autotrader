const form = document.querySelector('#connect-form');
const button = document.querySelector('#refresh-button');
const errorMessage = document.querySelector('#error-message');
const state = document.querySelector('#connection-state');
let requestNumber = 0;

const byId = (id) => document.getElementById(id);
const setText = (id, value) => { byId(id).textContent = value; };
const money = (value) => `${value < 0 ? '−' : ''}$${Math.abs(value).toFixed(2)}`;
const timeText = (value) => {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? value || '—' : date.toLocaleString();
};

function renderEvents(events) {
  const body = byId('events-body');
  body.replaceChildren();
  if (!events.length) {
    const row = document.createElement('tr');
    const cell = document.createElement('td');
    cell.colSpan = 5;
    cell.className = 'empty';
    cell.textContent = 'No events received from MT5 yet.';
    row.append(cell);
    body.append(row);
    return;
  }
  const badgeStyles = { signal_buy: 'buy', signal_sell: 'sell', order_open: 'order_open', order_close: 'order_close', blocked: 'blocked' };
  for (const event of events) {
    const row = document.createElement('tr');
    const kind = String(event.event_type || 'unknown');
    const cells = [document.createElement('td'), document.createElement('td'), document.createElement('td'), document.createElement('td'), document.createElement('td')];
    const badge = document.createElement('span');
    badge.className = `badge ${badgeStyles[kind] || ''}`;
    badge.textContent = kind.replaceAll('_', ' ').toUpperCase();
    cells[0].append(badge);
    cells[1].textContent = timeText(event.created_at);
    cells[2].textContent = String(event.message || '');
    cells[2].className = 'details';
    cells[3].textContent = event.price == null ? '—' : Number(event.price).toFixed(5);
    cells[4].textContent = event.pnl == null ? '—' : money(Number(event.pnl));
    if (event.pnl != null) cells[4].classList.add(Number(event.pnl) >= 0 ? 'positive' : 'negative');
    for (const cell of cells) row.append(cell);
    body.append(row);
  }
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  const thisRequest = ++requestNumber;
  const base = byId('bridge-url').value.trim().replace(/\/+$/, '');
  const token = byId('read-token').value;
  errorMessage.hidden = true;
  if (!/^https:\/\//i.test(base)) {
    errorMessage.textContent = 'Enter a valid HTTPS bridge URL.';
    errorMessage.hidden = false;
    return;
  }
  button.disabled = true;
  button.innerHTML = '<span aria-hidden="true">↻</span> Loading…';
  state.textContent = 'Connecting…';
  state.classList.remove('connected');
  try {
    const response = await fetch(`${base}/v1/status`, {
      method: 'GET',
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
      cache: 'no-store',
      signal: AbortSignal.timeout(10000)
    });
    if (!response.ok) throw new Error(response.status === 401 ? 'Read token was rejected.' : `Bridge returned HTTP ${response.status}.`);
    const payload = await response.json();
    if (!Array.isArray(payload.events)) throw new Error('Bridge response did not contain an events list.');
    if (thisRequest !== requestNumber) return;
    const events = payload.events;
    const signals = events.filter((item) => item.event_type === 'signal_buy' || item.event_type === 'signal_sell');
    const buys = signals.filter((item) => item.event_type === 'signal_buy').length;
    const sells = signals.filter((item) => item.event_type === 'signal_sell').length;
    const closes = events.filter((item) => item.event_type === 'order_close');
    const pnl = closes.reduce((total, item) => total + (Number.isFinite(Number(item.pnl)) ? Number(item.pnl) : 0), 0);
    const latestSignal = signals[0];

    setText('latest-signal', latestSignal ? (latestSignal.event_type === 'signal_buy' ? 'BUY' : 'SELL') : '—');
    byId('latest-signal').className = `metric-value ${latestSignal ? (latestSignal.event_type === 'signal_buy' ? 'positive' : 'negative') : ''}`;
    setText('latest-signal-time', latestSignal ? timeText(latestSignal.created_at) : 'No signal reported');
    setText('signal-count', String(signals.length));
    setText('signal-breakdown', `BUY ${buys} / SELL ${sells}`);
    setText('closed-count', String(closes.length));
    setText('realized-pnl', money(pnl));
    byId('realized-pnl').className = `metric-value ${pnl >= 0 ? 'positive' : 'negative'}`;
    const latestGuard = events[0]?.demo_guard;
    setText('demo-status', latestGuard === true ? 'Latest EA event reports its demo-account guard passed. Verify the account in MT5.' : latestGuard === false ? 'Latest EA event reports a failed demo guard. Trading must remain disabled.' : 'No EA account status received. No account status is assumed.');
    setText('event-total', `${events.length} event${events.length === 1 ? '' : 's'} loaded`);
    renderEvents(events);
    state.textContent = 'Connected';
    state.classList.add('connected');
  } catch (error) {
    if (thisRequest !== requestNumber) return;
    errorMessage.textContent = error.name === 'TimeoutError' ? 'Bridge request timed out. Check the URL and network.' : `${error.message || 'Could not connect.'} If cross-origin access is blocked, configure the bridge web origin as described in the README.`;
    errorMessage.hidden = false;
    state.textContent = 'Connection failed';
  } finally {
    if (thisRequest === requestNumber) {
      button.disabled = false;
      button.innerHTML = '<span aria-hidden="true">↻</span> Refresh data';
    }
  }
});
