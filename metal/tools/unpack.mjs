// Unpack local Capture streams from either GPU backend. Only plain, fresh
// artifacts are allowed; truncation, stale data or an absent seal are errors.
import { gunzipSync } from 'node:zlib';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { cases } from './partitions.mjs';
import { verifyCapture } from './provenance.mjs';
import { verificationPort } from './report-inputs.mjs';

const [archive,dir] = process.argv.slice(2);
assert(archive && dir && !existsSync(dir),'Usage: node metal/tools/unpack.mjs CAPTURE.gz NEW_DIRECTORY');
const port = verificationPort();
const limit = 400 * 1024 * 1024;
const bytes = gunzipSync(readFileSync(archive), {maxOutputLength:limit});
mkdirSync(dir,{recursive:true});
let last;
for(let cursor=0;cursor<bytes.length;) {
  const newline = bytes.indexOf(10,cursor);
  assert(newline>cursor && newline-cursor<160,'Bad frame header');
  const header = bytes.toString('utf8',cursor,newline);
  const fields = /^([A-Za-z0-9][A-Za-z0-9.-]*)\t([0-9]{1,9})$/.exec(header);
  assert(fields,'Bad frame header');
  const [,name,length]=fields;
  assert(last!=='seal.json','Trailing output after seal');
  cursor = newline+1;
  const end = cursor+Number(length);
  assert(end<=bytes.length,'Truncated artifact');
  writeFileSync(join(dir,name),bytes.subarray(cursor,end),{flag:'wx'});
  cursor = end;
  last = name;
}
assert.equal(last,'seal.json','Unsealed stream');
const {group} = JSON.parse(readFileSync(join(dir,'request.json')));
const proof = verifyCapture(dir,await cases(group),port);
console.log('Verified',group,proof.backend,proof.commit,proof.run);
