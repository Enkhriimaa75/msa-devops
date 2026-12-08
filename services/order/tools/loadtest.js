'use strict';
// Ачааллын тест: ижил GET хүсэлтийг N удаа, C зэрэгцээтэйгээр илгээнэ.
// Амжилтын шалгуур: HTTP 200 БӨГӨӨД хариунд inventory.version байгаа.
// Клиентийн хугацаа (--timeout) хэтэрвэл TIMEOUT гэж бүртгэж, амжилтгүйд тооцно.
// Хэрэглээ: node loadtest.js --url URL --n 200 --c 10 --label baseline [--timeout 5000] [--quiet]

const args = Object.fromEntries(process.argv.slice(2).reduce((a, v, i, arr) => {
  if (v.startsWith('--')) a.push([v.slice(2), arr[i + 1] && !arr[i + 1].startsWith('--') ? arr[i + 1] : true]);
  return a;
}, []));
const URL_ = args.url;
const N = Number(args.n || 200);
const C = Number(args.c || 10);
const LABEL = args.label || 'run';
const TIMEOUT = Number(args.timeout || 5000);
if (!URL_) { console.error('--url шаардлагатай'); process.exit(2); }

function pct(sorted, p) {
  if (!sorted.length) return null;
  const idx = Math.ceil((p / 100) * sorted.length) - 1;   // nearest-rank арга
  return +sorted[Math.max(0, idx)].toFixed(1);
}
function stats(list) {
  const ms = list.map((r) => r.ms).sort((a, b) => a - b);
  const mean = ms.length ? ms.reduce((a, b) => a + b, 0) / ms.length : null;
  return { count: list.length, ok: list.filter((r) => r.ok).length, p50: pct(ms, 50), p95: pct(ms, 95), p99: pct(ms, 99), max: ms.length ? +ms[ms.length - 1].toFixed(1) : null, mean: mean === null ? null : +mean.toFixed(1) };
}

async function one(i) {
  const t0 = performance.now();
  let status = 'ERR', version = '-', ok = false;
  try {
    const r = await fetch(URL_, { signal: AbortSignal.timeout(TIMEOUT) });
    status = r.status;
    const d = await r.json().catch(() => null);
    if (d && d.inventory && d.inventory.version) version = d.inventory.version;
    else if (d && d.error) version = d.error;
    ok = r.status === 200 && version.startsWith('v');
  } catch (e) {
    status = (e.name === 'TimeoutError' || e.name === 'AbortError') ? 'TIMEOUT' : 'ERR';
  }
  return { i, status, version, ok, ms: performance.now() - t0 };
}

(async () => {
  const results = [];
  let next = 0;
  const start = new Date();
  const t0 = performance.now();
  await Promise.all(Array.from({ length: C }, async () => {
    while (next < N) { const i = next++; results.push(await one(i)); }
  }));
  const dur = (performance.now() - t0) / 1000;
  const end = new Date();
  results.sort((a, b) => a.i - b.i);
  if (!args.quiet) for (const r of results) console.log(`REQ ${String(r.i + 1).padStart(3)} status=${r.status} version=${r.version} ms=${r.ms.toFixed(1)}`);

  const byVersion = {};
  for (const r of results) (byVersion[r.version] = byVersion[r.version] || []).push(r);
  const byStatus = {};
  for (const r of results) byStatus[r.status] = (byStatus[r.status] || 0) + 1;
  const all = stats(results);
  const summary = {
    label: LABEL, url: URL_, requests: N, concurrency: C, clientTimeoutMs: TIMEOUT,
    windowStart: start.toISOString(), windowEnd: end.toISOString(), durationSec: +dur.toFixed(2), rps: +(N / dur).toFixed(1),
    success: all.ok, successRate: +((100 * all.ok) / N).toFixed(1),
    latencyMs: { p50: all.p50, p95: all.p95, p99: all.p99, max: all.max, mean: all.mean },
    byStatus,
    byVersion: Object.fromEntries(Object.entries(byVersion).map(([k, v]) => [k, stats(v)])),
  };
  console.log('SUMMARY ' + JSON.stringify(summary));
  console.log(`\n== ${LABEL}: ${N} хүсэлт, зэрэгцээ ${C}, цонх ${summary.windowStart} → ${summary.windowEnd} (${summary.durationSec} с)`);
  console.log(`   амжилт ${all.ok}/${N} = ${summary.successRate}%   p50=${all.p50} мс  p95=${all.p95} мс  p99=${all.p99} мс  max=${all.max} мс`);
  for (const [k, v] of Object.entries(summary.byVersion)) console.log(`   ${k.padEnd(22)} тоо=${v.count}  амжилт=${v.ok}  p95=${v.p95} мс`);
  console.log(`   HTTP төлөв: ${JSON.stringify(byStatus)}`);
})();
