import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { cases } from './partitions.mjs';

const group = process.argv[2] || 'smoke';
const path = process.argv[3] || '.parity/webgl-' + group + '/request.json';
const request = await cases(group);
mkdirSync(dirname(path),{recursive:true});
writeFileSync(path,JSON.stringify(request)+'\n');
console.log('Wrote',request.frames.length,'frame specifications to',path);
