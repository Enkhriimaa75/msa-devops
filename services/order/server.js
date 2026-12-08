'use strict';
// Захиалгын сервис (order) — захиалгыг ЭЗЭМШИНЭ; үлдэгдлийг өөрөө хадгалахгүй,
// нөөцийн сервисээс HTTP-ээр (Kubernetes DNS нэр: inventory) асууна.
const http = require('node:http');
const os = require('node:os');
const fs = require('node:fs');
const path = require('node:path');

const VERSION = fs.readFileSync(path.join(__dirname, 'VERSION'), 'utf8').trim();
const POD = os.hostname();
const PORT = Number(process.env.PORT) || 8080;
const INVENTORY_URL = process.env.INVENTORY_URL || 'http://inventory:8080';
const TIMEOUT_MS = Number(process.env.INVENTORY_TIMEOUT_MS) || 1000;

const orders = new Map();
let seq = 0;

function send(res, code, obj, extra = {}) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'content-type': 'application/json; charset=utf-8', 'content-length': Buffer.byteLength(body), ...extra });
  res.end(body);
}

function readJson(req) {
  return new Promise((resolve) => {
    let raw = '';
    req.on('data', (c) => { raw += c; if (raw.length > 1e5) req.destroy(); });
    req.on('end', () => { try { resolve(raw ? JSON.parse(raw) : {}); } catch { resolve(null); } });
  });
}

// Нөөцийн сервис рүү дуудах. Хариу TIMEOUT_MS-ээс удаавал TIMEOUT гэж тооцно.
async function callInventory(method, p, body) {
  const t0 = performance.now();
  try {
    const r = await fetch(INVENTORY_URL + p, {
      method,
      headers: body ? { 'content-type': 'application/json' } : undefined,
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const data = await r.json().catch(() => null);
    return { ok: true, status: r.status, data, version: r.headers.get('x-inventory-version') || (data && data.version) || null, ms: performance.now() - t0 };
  } catch (e) {
    const reason = (e.name === 'TimeoutError' || e.name === 'AbortError') ? 'TIMEOUT' : 'UNREACHABLE';
    return { ok: false, reason, ms: performance.now() - t0 };
  }
}

function parseQty(v) {
  const n = Number(v);
  return Number.isInteger(n) && n >= 1 && n <= 100 ? n : null;
}
const SKU_RE = /^[A-Za-z0-9-]{1,40}$/;

async function handle(req, res, ctx) {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;

  if (req.method === 'GET' && p === '/health/live') return send(res, 200, { status: 'ok' });
  if (req.method === 'GET' && p === '/health/ready') return send(res, 200, { status: 'ready', version: VERSION });

  // УНШИХ: захиалга өгч болох эсэхийг шалгах (туршилтад ашиглана)
  if (req.method === 'GET' && p === '/api/orders/availability') {
    const sku = url.searchParams.get('sku');
    const qty = parseQty(url.searchParams.get('qty') ?? '1');
    if (!sku || !SKU_RE.test(sku) || qty === null) return send(res, 400, { error: 'INVALID_REQUEST', detail: 'sku болон qty (1..100) шаардлагатай' });
    const inv = await callInventory('GET', `/inventory/${sku}`);
    ctx.inv = inv;
    if (!inv.ok) return send(res, 503, { error: 'INVENTORY_UNAVAILABLE', reason: inv.reason, orderStatus: 'NOT_PLACED', inventoryMs: Math.round(inv.ms) });
    if (inv.status === 404) return send(res, 404, { error: 'SKU_NOT_FOUND', sku });
    if (inv.status !== 200 || !inv.data) return send(res, 502, { error: 'INVENTORY_ERROR', upstreamStatus: inv.status });
    const d = inv.data;
    const inventory = { version: inv.version, pod: d.pod };
    if (d.warehouse) inventory.warehouse = d.warehouse;
    return send(res, 200, { sku, qty, canOrder: d.available >= qty, available: d.available, inventory, inventoryMs: Math.round(inv.ms), orderPod: POD });
  }

  // БИЧИХ: захиалга үүсгэх (нөөцийг захиална)
  if (req.method === 'POST' && p === '/api/orders') {
    const b = await readJson(req);
    const qty = b ? parseQty(b.qty) : null;
    if (!b || typeof b.sku !== 'string' || !SKU_RE.test(b.sku) || qty === null) return send(res, 400, { error: 'INVALID_REQUEST', detail: 'sku болон qty (1..100) шаардлагатай' });
    const inv = await callInventory('POST', '/inventory/reserve', { sku: b.sku, qty });
    ctx.inv = inv;
    const id = `ORD-${String(++seq).padStart(5, '0')}`;
    const order = { id, sku: b.sku, qty, createdAt: new Date().toISOString() };
    if (!inv.ok) {
      Object.assign(order, { status: 'FAILED', reason: 'INVENTORY_UNAVAILABLE', detail: inv.reason });
      orders.set(id, order);
      return send(res, 503, order);
    }
    if (inv.status === 404) return send(res, 404, { error: 'SKU_NOT_FOUND', sku: b.sku });
    if (inv.status === 409) {
      Object.assign(order, { status: 'REJECTED', reason: 'INSUFFICIENT_STOCK', available: inv.data && inv.data.available });
      orders.set(id, order);
      return send(res, 409, order);
    }
    if (inv.status !== 200) return send(res, 502, { error: 'INVENTORY_ERROR', upstreamStatus: inv.status });
    Object.assign(order, { status: 'CONFIRMED', inventoryVersion: inv.version });
    orders.set(id, order);
    return send(res, 201, order);
  }

  const m = p.match(/^\/api\/orders\/(ORD-\d{5})$/);
  if (req.method === 'GET' && m) {
    const o = orders.get(m[1]);
    return o ? send(res, 200, o) : send(res, 404, { error: 'ORDER_NOT_FOUND' });
  }
  if (req.method === 'GET' && p === '/api/orders') return send(res, 200, [...orders.values()]);

  return send(res, 404, { error: 'NOT_FOUND' });
}

const server = http.createServer((req, res) => {
  const t0 = performance.now();
  const ctx = {};
  res.on('finish', () => {
    if (req.url.startsWith('/health')) return;
    const line = { ts: new Date().toISOString(), svc: 'order', pod: POD, method: req.method, path: req.url, status: res.statusCode, ms: +(performance.now() - t0).toFixed(2) };
    if (ctx.inv) Object.assign(line, ctx.inv.ok ? { invVersion: ctx.inv.version, invStatus: ctx.inv.status, invMs: +ctx.inv.ms.toFixed(2) } : { invError: ctx.inv.reason, invMs: +ctx.inv.ms.toFixed(2) });
    console.log(JSON.stringify(line));
  });
  handle(req, res, ctx).catch((e) => { console.error('[order] алдаа:', e.message); send(res, 500, { error: 'INTERNAL' }); });
});

if (require.main === module) {
  server.listen(PORT, () => console.log(`[order] ${VERSION} ${POD} :${PORT}; inventory=${INVENTORY_URL}, timeout=${TIMEOUT_MS}ms`));
  process.on('SIGTERM', () => { console.log('[order] SIGTERM — унтарч байна'); server.close(() => process.exit(0)); });
}

module.exports = { server };
