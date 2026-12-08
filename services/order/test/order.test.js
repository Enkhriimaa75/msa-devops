'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');

// Нөөцийн сервисийн орлуулагч (stub): SKU-SLOW нь timeout-оос удаан хариулна.
let slowTimer;
const stub = http.createServer((req, res) => {
  const reply = (code, obj) => { res.writeHead(code, { 'content-type': 'application/json', 'x-inventory-version': 'v1' }); res.end(JSON.stringify(obj)); };
  if (req.url === '/inventory/SKU-SLOW') { slowTimer = setTimeout(() => reply(200, { sku: 'SKU-SLOW', available: 1 }), 600); return; }
  if (req.url === '/inventory/SKU-1001') return reply(200, { sku: 'SKU-1001', available: 25, version: 'v1', pod: 'stub' });
  if (req.method === 'POST' && req.url === '/inventory/reserve') {
    let raw = ''; req.on('data', (c) => { raw += c; });
    req.on('end', () => { const b = JSON.parse(raw); if (b.sku === 'SKU-1003') return reply(409, { error: 'INSUFFICIENT_STOCK', available: 0 }); reply(200, { sku: b.sku, reserved: b.qty, remaining: 1, version: 'v1' }); });
    return;
  }
  reply(404, { error: 'SKU_NOT_FOUND' });
});

let base, server;
before(async () => {
  await new Promise((r) => stub.listen(0, r));
  process.env.INVENTORY_URL = `http://127.0.0.1:${stub.address().port}`;
  process.env.INVENTORY_TIMEOUT_MS = '300';
  ({ server } = require('../server.js'));
  await new Promise((r) => server.listen(0, r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => { clearTimeout(slowTimer); await new Promise((r) => server.close(r)); stub.closeAllConnections(); await new Promise((r) => stub.close(r)); });

test('availability — нөөцийн хувилбарыг хариунд дамжуулна', async () => {
  const r = await fetch(`${base}/api/orders/availability?sku=SKU-1001&qty=2`);
  assert.equal(r.status, 200);
  const d = await r.json();
  assert.equal(d.canOrder, true);
  assert.equal(d.inventory.version, 'v1');
});

test('availability — буруу оролт 400, байхгүй SKU 404', async () => {
  assert.equal((await fetch(`${base}/api/orders/availability?sku=SKU-1001&qty=0`)).status, 400);
  assert.equal((await fetch(`${base}/api/orders/availability?sku=SKU-9999`)).status, 404);
});

test('нөөцийн сервис удаашрахад 503 INVENTORY_UNAVAILABLE (TIMEOUT)', async () => {
  const r = await fetch(`${base}/api/orders/availability?sku=SKU-SLOW`);
  assert.equal(r.status, 503);
  const d = await r.json();
  assert.equal(d.reason, 'TIMEOUT');
  assert.equal(d.orderStatus, 'NOT_PLACED');
});

test('захиалга — CONFIRMED 201, нөөц хүрэлцэхгүй бол REJECTED 409', async () => {
  const post = (b) => fetch(`${base}/api/orders`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(b) });
  let r = await post({ sku: 'SKU-1001', qty: 1 });
  assert.equal(r.status, 201);
  const o = await r.json();
  assert.equal(o.status, 'CONFIRMED');
  assert.equal((await fetch(`${base}/api/orders/${o.id}`)).status, 200);
  r = await post({ sku: 'SKU-1003', qty: 1 });
  assert.equal(r.status, 409);
  assert.equal((await r.json()).status, 'REJECTED');
});
