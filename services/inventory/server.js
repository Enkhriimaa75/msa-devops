'use strict';
// Нөөцийн сервис (inventory) — барааны үлдэгдлийг ЭЗЭМШДЭГ цорын ганц сервис.
// Өгөгдөл: санах ойд хадгалсан зохиомол SKU жагсаалт (pod бүр өөрийн хуулбартай).
const http = require('node:http');
const os = require('node:os');
const fs = require('node:fs');
const path = require('node:path');

const VERSION = fs.readFileSync(path.join(__dirname, 'VERSION'), 'utf8').trim();
const TRACK = 'v' + VERSION.split('.')[0];          // 1.0.0 -> v1
const POD = os.hostname();
const PORT = Number(process.env.PORT) || 8080;

function seed() {
  return new Map([
    ['SKU-1001', { name: 'Зөөврийн компьютер', available: 25 }],
    ['SKU-1002', { name: 'Гар утас', available: 40 }],
    ['SKU-1003', { name: 'Чихэвч', available: 0 }],
    ['SKU-1004', { name: 'Дэлгэц', available: 7 }],
  ]);
}
const stock = seed();

// v2 ӨӨРЧЛӨЛТ: хариунд барааг хадгалж буй агуулахын мэдээлэл нэмэв.
const WAREHOUSE = process.env.WAREHOUSE || 'УБ-Төв агуулах';
function view(sku, item) {
  return { sku, name: item.name, available: item.available, warehouse: WAREHOUSE, version: TRACK, pod: POD };
}

function send(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': Buffer.byteLength(body),
    'x-inventory-version': TRACK,
  });
  res.end(body);
}

function readJson(req) {
  return new Promise((resolve) => {
    let raw = '';
    req.on('data', (c) => { raw += c; if (raw.length > 1e5) req.destroy(); });
    req.on('end', () => { try { resolve(raw ? JSON.parse(raw) : {}); } catch { resolve(null); } });
  });
}

async function handle(req, res) {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;

  if (req.method === 'GET' && p === '/health/live') return send(res, 200, { status: 'ok' });
  if (req.method === 'GET' && p === '/health/ready') return send(res, 200, { status: 'ready', version: TRACK, build: VERSION });

  // Унших үйлдэл: нэг барааны үлдэгдэл
  let m = p.match(/^\/inventory\/([A-Za-z0-9-]{1,40})$/);
  if (req.method === 'GET' && m) {
    const item = stock.get(m[1]);
    if (!item) return send(res, 404, { error: 'SKU_NOT_FOUND', sku: m[1], version: TRACK });
    return send(res, 200, view(m[1], item));
  }

  // Бичих үйлдэл: нөөц захиалах (үлдэгдлийг хасна)
  if (req.method === 'POST' && p === '/inventory/reserve') {
    const b = await readJson(req);
    if (!b || typeof b.sku !== 'string' || !Number.isInteger(b.qty) || b.qty < 1 || b.qty > 100) {
      return send(res, 400, { error: 'INVALID_REQUEST', detail: 'sku (string), qty (1..100 бүхэл тоо) шаардлагатай' });
    }
    const item = stock.get(b.sku);
    if (!item) return send(res, 404, { error: 'SKU_NOT_FOUND', sku: b.sku, version: TRACK });
    if (item.available < b.qty) return send(res, 409, { error: 'INSUFFICIENT_STOCK', sku: b.sku, available: item.available, version: TRACK });
    item.available -= b.qty;
    return send(res, 200, { sku: b.sku, reserved: b.qty, remaining: item.available, version: TRACK, pod: POD });
  }

  return send(res, 404, { error: 'NOT_FOUND' });
}

const server = http.createServer((req, res) => {
  const t0 = process.hrtime.bigint();
  res.on('finish', () => {
    if (req.url.startsWith('/health')) return;          // probe-ийн логийг бичихгүй
    const ms = Number(process.hrtime.bigint() - t0) / 1e6;
    console.log(JSON.stringify({ ts: new Date().toISOString(), svc: 'inventory', version: TRACK, pod: POD, method: req.method, path: req.url, status: res.statusCode, ms: +ms.toFixed(2) }));
  });
  handle(req, res).catch((e) => { console.error('[inventory] алдаа:', e.message); send(res, 500, { error: 'INTERNAL' }); });
});

if (require.main === module) {
  server.listen(PORT, () => console.log(`[inventory] ${TRACK} (${VERSION}) ${POD} :${PORT} порт дээр ажиллаж байна`));
  process.on('SIGTERM', () => { console.log('[inventory] SIGTERM — унтарч байна'); server.close(() => process.exit(0)); });
}

module.exports = { server, TRACK, VERSION };
