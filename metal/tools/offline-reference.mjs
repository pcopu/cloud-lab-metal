// Private same-device WebGL reference. The page uses the *same* observation
// driver as the full browser run. Only module linkage and resource resolution
// change: every image equation, shader and control function comes from the pin.
import { existsSync, readdirSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { offlinePage } from './offline-page.mjs';
import { checkout, pinned, digest } from './pin.mjs';
import { cleanPort, swiftStamp } from './provenance.mjs';

const folder = process.argv[2] || '.parity/offline-reference';
if (existsSync(folder) && readdirSync(folder).length) throw Error('Use an empty output folder');
const inputs = pinned();
const stamp = swiftStamp(cleanPort());
const page = offlinePage(inputs);
mkdirSync(folder,{recursive:true});
const host = [stamp,...['Validation/Capture.swift','tools/ReferenceHost.swift'].map(name=>
  readFileSync(checkout+'metal/'+name,'utf8'))].join('\n');
const files = { 'ReferenceHost.swift': host, 'reference.html': page };
for (const [file,data] of Object.entries(files)) writeFileSync(join(folder,file),data);
writeFileSync(join(folder,'SHA256SUMS'),Object.entries(files).map(([f,t])=>digest(t)+'  '+f+'\n').join(''));
console.log('Prepared local WebGL harness. Use the exact cells.dat and request from native validation.');
