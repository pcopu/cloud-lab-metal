import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { revision, digest } from './pin.mjs';
const [reference = '.parity/reference', candidate = '.parity/swift'] = process.argv.slice(2);
const data = (dir, path) => readFileSync(join(dir, path));
const expected = JSON.parse(data(reference,'host.json'));
const actual = JSON.parse(data(candidate,'host.json'));
actual.noise = digest(data(candidate, 'cells.dat'));
if (expected.revision !== revision || actual.revision !== revision) throw Error('Revision mismatch');
let maxError = 0, total = 0, discrepancies = 0;
function mismatch(message) {
  if (++discrepancies <= 12) console.error(message.slice(0,300));
}
function compare(a,b,path) {
  if (a === b) return;
  if (a && b && typeof a === 'object' && typeof b === 'object' && Array.isArray(a) === Array.isArray(b)) {
    if (Array.isArray(a) && a.length !== b.length) return mismatch(path + ': length differs');
    for (const key of new Set([...Object.keys(a), ...Object.keys(b)])) compare(a[key],b[key],path+'.'+key);
    return;
  }
  // Only trigonometric host computations may differ at the last few bits of a double.
  if (typeof a === 'number' && typeof b === 'number' && /\.(frames|flights|motions|passages)\./.test(path)
      && !/\.(state|aims)\./.test(path) && Math.abs(a-b) <= 1e-11) {
    maxError = Math.max(maxError, Math.abs(a-b)); return;
  }
  mismatch(path + ': expected ' + JSON.stringify(a) + ', got ' + JSON.stringify(b));
}
compare(expected,actual,'host');
for (const { filename } of expected.forms) for (const ext of ['.r8','.f32']) {
  const name = filename + ext;
  const a = data(reference,name), b = data(candidate,name);
  total += a.length;
  if (!a.equals(b)) {
    const first = a.findIndex((n,i) => n !== b[i]);
    mismatch(name + ': first difference at byte ' + (first < 0 ? a.length : first)
      + ', SHA-256 ' + digest(a) + ' vs ' + digest(b));
  }
}
if (discrepancies) throw Error(discrepancies + ' host mismatches');
console.log('PASS: ' + total + ' exact bytes plus scenes, offsets and camera replay; max camera error ' + maxError);
