// Run the unchanged, strict per-pair comparator for all six independent
// groups, then weight means by pixel count rather than by image or group.
import { strict as assert } from 'node:assert';
import { spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { cases } from './cases.mjs';
import { verificationPort } from './report-inputs.mjs';

const [left,right,out,mode,...extra] = process.argv.slice(2);
assert(left && right && out && (!mode || mode === '--repeat') && extra.length === 0,
  'Usage: node metal/tools/check-suite.mjs WEBGL_ROOT METAL_ROOT NEW_REPORT [--repeat]');
const checker = fileURLToPath(new URL('./check-gpu.mjs',import.meta.url));
const suite = {
  port:verificationPort(), comparison:mode ? 'repeat' : 'pair',
  engines:{}, groups:{}, frames:0, draws:0, exactFinal:0, discrete:[], failures:[], summaries:{}
};
const ids = new Set();

function bind(group,side,report) {
  const {backend,source,commit,tree,upstream,executable,run,segments} = report.proofs[side];
  const manifest = {backend,source,commit,tree,upstream,executable,environment:report[side]};
  suite.engines[side] ??= manifest;
  assert.deepEqual(manifest,suite.engines[side],group+': device or build changed for '+side);
  for (const entry of segments ?? [{run}]) {
    assert(!ids.has(entry.run),group+': duplicate run ID '+entry.run);
    ids.add(entry.run);
  }
}

function add(stage,item) {
  const total = suite.summaries[stage] ??= {
    buffers:0,differingBuffers:0,changed:0,pixels:0,
    max:item.max.map(()=>0),sum:item.mean.map(()=>0)
  };
  for (const key of ['buffers','differingBuffers','changed','pixels']) total[key]+=item[key];
  assert.equal(total.max.length,item.max.length);
  for (const [i,x] of item.max.entries()) {
    total.max[i] = Math.max(total.max[i],x);
    // Sums are integral byte levels. Even the full-resolution suite has
    // fewer than 2^34 levels per channel, well within JS integer precision.
    total.sum[i] += Math.round(item.mean[i]*item.pixels);
  }
}

mkdirSync(out);
for (const group of ['smoke','cache','inspect','matrix','authored','wisp']) {
  const dst = join(out,group);
  const plan = await cases(group);
  const command = [checker,join(left,group),join(right,group),dst];
  if (mode) command.push(mode);
  const child = spawnSync(process.execPath,command,{stdio:'inherit'});
  if (child.error) throw child.error;
  const report = JSON.parse(readFileSync(join(dst,'report.json')));
  assert.equal(report.group,group);
  assert.equal(child.status,report.failures.length ? 1 : 0,group+': comparator did not finish');
  assert.deepEqual(report.frames.map(frame=>frame.id),plan.frames.map(frame=>frame.id));
  for (const side of ['reference','candidate']) bind(group,side,report);
  const frames = report.frames.length;
  const exactFinal = report.frames.filter(frame=>frame.outputs.final.pixels===0).length;
  const draws = plan.frames.reduce((count,frame)=>count+Math.max(1,frame.samples),0);
  suite.groups[group] = {frames,draws,exactFinal,summary:report.summaries.final};
  if (group === 'wisp') suite.groups[group].wisp = report.wisp;
  suite.frames+=frames;
  suite.draws+=draws;
  suite.exactFinal+=exactFinal;
  for (const field of ['discrete','failures'])
    for (const name of report[field]) suite[field].push(group+'/'+name);
  for (const [name,item] of Object.entries(report.summaries)) add(name,item);
}
for (const item of Object.values(suite.summaries)) {
  item.mean = item.sum.map(x=>x/item.pixels);
  delete item.sum;
}
writeFileSync(join(out,'suite.json'),JSON.stringify(suite,null,2)+'\n',{flag:'wx'});
const last = suite.summaries.final;
console.log('Suite:',suite.frames,'frames,',suite.draws,'scheduled draws,',suite.discrete.length,
  'discrete differences,',suite.exactFinal,'exact final frames,',last.changed+'/'+last.pixels,
  'changed final pixels; RGBA max',last.max.join(','),'mean',last.mean.map(x=>x.toFixed(8)).join(','));
if (suite.failures.length) process.exitCode=1;
