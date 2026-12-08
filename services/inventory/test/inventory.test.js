'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { server, TRACK } = require('../server.js');

let base;
before(() => new Promise((r) => server.listen(0, () => { base = `http://127.0.0.1:${server.address().port}`; r(); })));
after(() => new Promise((r) => server.close(r)));

test('GET /inventory/:sku — үлдэгдэл ба хувилбар буцаана', async () => {
  const r = await fetch(`${base}/inventory/SKU-1001`);
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('x-inventory-version'), TRACK);
  const d = await r.json();
  assert.equal(d.sku, 'SKU-1001');
  assert.equal(d.version, TRACK);
  assert.ok(Number.isInteger(d.available));
  if (TRACK === 'v2') assert.ok(d.warehouse, 'v2 нь warehouse талбартай байх ёстой');
});

test('байхгүй SKU — 404', async () => {
  const r = await fetch(`${base}/inventory/SKU-9999`);
  assert.equal(r.status, 404);
  assert.equal((await r.json()).error, 'SKU_NOT_FOUND');
});

test('reserve — амжилттай, хүрэлцэхгүй, буруу оролт', async () => {
  const post = (b) => fetch(`${base}/inventory/reserve`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(b) });
  let r = await post({ sku: 'SKU-1004', qty: 2 });
  assert.equal(r.status, 200);
  assert.equal((await r.json()).remaining, 5);
  r = await post({ sku: 'SKU-1003', qty: 1 });
  assert.equal(r.status, 409);
  assert.equal((await r.json()).error, 'INSUFFICIENT_STOCK');
  r = await post({ sku: 'SKU-1001', qty: 0 });
  assert.equal(r.status, 400);
});

test('health/ready — 200', async () => {
  const r = await fetch(`${base}/health/ready`);
  assert.equal(r.status, 200);
});
