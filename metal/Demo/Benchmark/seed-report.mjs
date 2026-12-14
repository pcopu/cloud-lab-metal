// Validate complete opposite-order seed replays before comparing CPU cost.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

assert.equal(process.argv.length, 4, 'seed-report.mjs forward.json reverse.json');
const [forward, reverse] = process.argv.slice(2).map(path => JSON.parse(readFileSync(path)));
assert.ok(Array.isArray(forward) && Array.isArray(reverse));
assert.ok([80, 2048].includes(forward.length));
assert.equal(reverse.length, forward.length);

const seeds = [0, 1, 18, 19, 41, 32767, 44711, 123456789, 4294967294, 4294967295];
for (let state = 42; seeds.length < forward.length / 8;) {
  state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
  seeds.push(state);
}
const families = [...new Set(forward.map(row => row.family))].sort();
assert.equal(families.length, 8);
assert.ok(families.every(family => typeof family === 'string' && family.length));
for (const [run, records] of [forward, reverse].entries()) {
  records.forEach((row, k) => {
    const i = Math.floor(k / 8), j = k % 8;
    assert.equal(row.family, families[j]);
    assert.equal(row.seed, seeds[i]);
    assert.equal(row.stripedFirst, (i + j + run) % 2 === 1);
    assert.ok(Number.isSafeInteger(row.bytes) && row.bytes >= 112 * 80 * 112 + 24 &&
              (row.bytes - 112 * 80 * 112 - 24) % 28 === 0);
    assert.equal(row.bytes, forward[k].bytes);
    assert.ok([row.serialNs, row.stripedNs].every(v => Number.isSafeInteger(v) && v > 0));
  });
}
const bytes = forward.reduce((total, row) => total + row.bytes, 0);
assert.equal(bytes, forward.length === 80 ? 80655780 : 2064743168);

const round = n => +n.toFixed(4);
function timing(records, key) {
  const t = records.map(row => row[key] / 1e6).sort((a, b) => a - b);
  return { medianMs: round((t[t.length/2-1] + t[t.length/2]) / 2),
           p95Ms: round(t[Math.ceil(t.length * .95)-1]),
           meanMs: round(t.reduce((a, b) => a + b, 0) / t.length) };
}
console.log(JSON.stringify({
  scope: 'CPU seed generation only, not a renderer score',
  pairsPerRun: forward.length, matchingBytesPerRun: bytes,
  runs: [forward, reverse].map(records => ({
    serial: timing(records, 'serialNs'), striped: timing(records, 'stripedNs')
  }))
}, null, 2));
