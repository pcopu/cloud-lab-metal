// Do not pool the order reversal: a late run may hide a thermal slowdown.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { pinned } from '../../tools/pin.mjs';

pinned();
const { Camera } = await import('../../../examples/camera.mjs');
const { recipe } = await import('../../../examples/experiences.mjs');
const state = recipe('passage');
const warmup=1000, seedAt=6000, lightAt=7000, stop=8000;
const finite = Number.isFinite;

export function checkClock(records) {
  assert(records.length>1 && records.length<=4096);
  const start = records[0].wall;
  const rig = new Camera(state.cloud,1120/680);
  rig.setMode('fly','passage');
  const components = v=>[...v.position,v.yaw,v.pitch,v.fov,v.roll??0];
  let prior, time=0, error=0;
  for(const row of records) {
    assert(finite(row.clock) && finite(row.wall) && row.wall>=(prior?.wall??start));
    const ms = row.wall-start;
    assert(ms>=0 && ms<stop);
    assert.equal(row.seed,ms>=seedAt ? (state.seed+1)>>>0 : state.seed);
    assert.equal(row.elevation,state.elevation+(ms>=lightAt?9:0));
    time += Math.min(.1,(row.clock-(prior?.clock??row.clock))/1000);
    assert(Math.abs(time-row.time)<1e-8 && Math.abs(row.cameraTime-time)<1e-8,'Incorrect animation clock');
    rig.seek(row.cameraTime);
    const given = components(row.pose), expected = components(rig.view);
    assert.equal(given.length,expected.length);
    for(const [i,v] of given.entries()) {
      assert(finite(v));
      error = Math.max(error,Math.abs(expected[i]-v));
    }
    prior = row;
  }
  assert(error<1e-9,'Camera diverged from the original browser path');
  return error;
}

function stats(values) {
  if(!values.length) return null;
  const sorted = [...values].sort((a,b)=>a-b);
  assert(sorted.every(n=>finite(n) && n>=0));
  const pct = q=>sorted[Math.ceil(sorted.length*q)-1];
  return {count:values.length,mean:values.reduce((a,b)=>a+b,0)/values.length,
          p50:pct(.5),p95:pct(.95),p99:pct(.99),max:sorted.at(-1)};
}

const delta = (rows,fn)=>rows.slice(1).map((v,i)=>fn(v,rows[i]));

// Use only delivered frames, not callback counts. A long presentation gap
// and an incorrect motion step are different observations. The two adjacent
// command durations do not account for time in the compositor or queue.
function presentationPacing(arrivals, hz) {
  if (!(hz>0) || arrivals.length<2) return null;
  const budget = 1000/hz;
  let missed = 0, phaseSlip = 0, bothWithin = 0, eitherOver = 0, unknown = 0;
  let delayedMotion = 0;
  for (let i=1;i<arrivals.length;i++) {
    const a=arrivals[i-1], b=arrivals[i];
    const display = b.present-a.present;
    const camera = (b.cameraTime-a.cameraTime)*1000;
    const drift = Math.abs(display-camera)>budget/2;
    if (drift) phaseSlip++;
    if (display<1.5*budget) continue;
    missed++;
    if (drift) delayedMotion++;
    if (![a.gpu,b.gpu].every(t=>finite(t) && t>0)) unknown++;
    else if (Math.max(a.gpu,b.gpu)>budget) eitherOver++;
    else bothWithin++;
  }
  return {
    refreshMS:budget, intervals:arrivals.length-1,
    cameraMismatchOverHalfRefresh:phaseSlip,
    gapsAtLeastOneAndHalfRefreshes:missed,
    cameraMismatchesInsideThoseGaps:delayedMotion,
    adjacentGPU:{bothWithinRefresh:bothWithin, eitherOverRefresh:eitherOver, unknown}
  };
}

export function summarize(run) {
  const rows = run.records;
  const web = run.backend==='WebGL2/WebKit';
  const first = rows[0].wall;
  const cameraMaxError = checkClock(rows);
  assert(finite(run.ready) && run.ready>=0 && run.ended>=stop);
  assert.equal(run.signal,web?'requestAnimationFrame':'presentedTime');
  const displayed = v=>v.outcome===(web?'callback':'presented');
  // Animation timestamps describe the requested phase, not when JS ran.
  // The only comparable browser observation here is the actual callback entry.
  const stamp = v=>web ? v.wall : v.present;
  const valid = web ? ['callback'] : ['busy','drawable','dropped','presented'];
  for(const v of rows) {
    assert(valid.includes(v.outcome));
    if(v.outcome==='busy'||v.outcome==='drawable') {
      assert.equal(v.submit,undefined);
      assert.equal(v.present,undefined);
      continue;
    }
    assert(finite(v.submit)&&v.submit>=0);
    if(!web) {
      assert(finite(v.acquire)&&v.acquire>=0);
      assert(finite(v.present)&&v.present>=0);
      assert.equal(v.present===0,v.outcome==='dropped');
    }
  }
  const submits = web ? null : rows.filter(r=>r.submit!==undefined).length;
  const specialized = run.specializedSubmissions??null;
  if(specialized!==null) {
    assert(!web && Number.isInteger(specialized) && specialized>=0 && specialized<=submits);
    if(run.source==='Before') assert.equal(specialized,0);
  }
  const envelope=run.envelopeSubmissions??null;
  if(envelope!==null) {
    assert(!web && specialized!==null && Number.isInteger(envelope) && envelope>=0 && envelope<=specialized);
    if(run.source==='Before') assert.equal(envelope,0);
  }
  const delivered = rows.filter(displayed);
  const elapsed = v=>stamp(v)-first;
  assert(delivered.every((v,i)=>!i||elapsed(v)>=elapsed(delivered[i-1])),
    'Non-monotonic delivery timestamps');
  function range(from,to) {
    // Keep operations attributed to the tick that submitted them, including
    // skipped ticks. Do not substitute this bin for observed presentation.
    const scheduled = rows.filter(v=>v.wall-first>=from && v.wall-first<to);
    const byStart = scheduled.filter(displayed);
    const arrivals = delivered.filter(v=>elapsed(v)>=from && elapsed(v)<to);
    const crossings = [];
    for(let i=1;i<delivered.length;i++) {
      const start = elapsed(delivered[i-1]), end = elapsed(delivered[i]);
      const edges = [from,to].filter(t=>start<t && end>=t);
      if(edges.length) crossings.push({start,end,gap:end-start,edges});
    }
    // Gaps for timing statistics need BOTH endpoints in this half-open
    // window. Keep a full crossing gap separately, and include its overlap
    // in longestSilence even if the window received fewer than two frames.
    const spans = delta([from,...arrivals.map(elapsed),to],(a,b)=>a-b);
    const intervals = delta(arrivals,(a,b)=>stamp(a)-stamp(b));
    const interval = stats(intervals);
    const count = name=>scheduled.filter(v=>v.outcome===name).length;
    const lost = rate=>intervals.reduce((n,t)=>n+Math.max(0,Math.round(t*rate/1000)-1),0);
    const numeric = key=>stats(scheduled.map(v=>v[key]).filter(v=>v!==undefined));
    const distance = (a,b)=>Math.hypot(...a.pose.position.map((p,i)=>p-b.pose.position[i]));
    const gap = delta(arrivals,(a,b)=>(a.time-b.time)*1000);
    const byStartIntervals = delta(byStart,(a,b)=>stamp(a)-stamp(b));
    return {ticks:scheduled.length,observed:byStart.length,
      byCallbackStart:{interval:stats(byStartIntervals),
        stallsOver50ms:byStartIntervals.filter(t=>t>50).length,
        stallsOver100ms:byStartIntervals.filter(t=>t>100).length,
        requestedClock:web?stats(delta(byStart,(a,b)=>a.clock-b.clock)):null},
      inWindow:arrivals.length,inWindowFPS:arrivals.length*1000/(to-from),crossings,
      longestSilence:Math.max(...spans),silentSpansOver50ms:spans.filter(t=>t>50).length,
      busy:web?null:count('busy'),noDrawable:web?null:count('drawable'),dropped:web?null:count('dropped'),
      clockClamps:delta(scheduled,(a,b)=>a.clock-b.clock).filter(v=>v>100).length,
      callbackGap:stats(delta(scheduled,(a,b)=>a.wall-b.wall)),interval,
      fps:interval?.mean?1000/interval.mean:null,medianFPS:interval?.p50?1000/interval.p50:null,
      stallsOver50ms:intervals.filter(t=>t>50).length,stallsOver100ms:intervals.filter(t=>t>100).length,
      estimatedMissed60Hz:lost(60),estimatedMissedAtMaximum:run.nominalHz>0?lost(run.nominalHz):null,
      cameraStepMS:stats(gap),cameraStepKM:stats(delta(arrivals,distance)),
      presentationPacing:web?null:presentationPacing(arrivals,run.nominalHz),
      cameraVsSignalMS:stats(gap.map((t,i)=>Math.abs(t-intervals[i]))),
      submit:numeric('submit'),
      // A supplied drawable is already available at callback entry. No
      // measurement made from inside that callback can time its acquisition.
      acquire:run.drawableSource==='metal-display-link'?null:numeric('acquire'),gpu:numeric('gpu'),
      presentLatency:web?null:stats(byStart.map(v=>v.present-v.wall))};
  }
  function transition(at,until) {
    const inWindow = v=>v.wall-first>=at && v.wall-first<until;
    const firstTick = rows.find(inWindow);
    const delivery = rows.find(v=>inWindow(v)&&displayed(v));
    if(!delivery) return {observed:false,firstTickLate:firstTick?firstTick.wall-first-at:null};
    const i = rows.indexOf(delivery);
    const previous = rows.slice(0,i).reverse().find(displayed);
    const next = rows[i+1];
    return {observed:true,firstTickLate:firstTick.wall-first-at,submittedAfter:delivery.wall-first-at+delivery.submit,
      presentAfter:web?null:delivery.present-first-at,nextCallbackAfter:web&&next?next.wall-first-at:null,
      submit:delivery.submit,gpu:delivery.gpu??null,
      arrivalGap:previous?stamp(delivery)-stamp(previous):null,
      nextGap:next&&web?next.wall-delivery.wall:null};
  }
  return {signal:run.signal,timingBasis:web?'callback entry (proxy)':'actual drawable presentation',
    device:run.device,source:run.source,engine:run.engine,setup:run.ready,
    submits,specialized,envelope,cameraMaxError,elapsed:run.ended,simulated:rows.at(-1).time*1000,
    deadlineOverrun:run.ended-stop,lastCallbackGap:run.ended-(rows.at(-1).wall-first),
    first:transition(0,warmup),steady:range(warmup,seedAt),
    seed:transition(seedAt,lightAt),light:transition(lightAt,stop),all:range(0,stop)};
}

if(process.argv[1] && fileURLToPath(import.meta.url)===process.argv[1]) {
  const root=process.argv[2];
  assert(root,'Supply an offline flight results directory');
  const order=['web','before','after','after','before','web'];
  const engines = {};
  let expected;
  const runs=order.map((arm,i)=>{
    const r=JSON.parse(readFileSync(join(root,(i+1)+'-'+arm+'.json')));
    const family=arm==='before'?'Before':'After';
    assert.equal(r.source,family);
    assert.equal(r.backend,arm==='web'?'WebGL2/WebKit':'Metal');
    assert.match(r.engine,/^[a-f0-9]{64}$/);
    assert.match(r.plan,/^[a-f0-9]{64}$/);
    assert.equal(r.width,1283);
    assert.equal(r.height,779);
    assert(r.nominalHz>0 && r.scale>=1.2 && Number.isInteger(r.screen));
    const identity=[r.plan,r.nominalHz,r.screen,r.scale];
    expected??=identity;
    assert.deepEqual(identity,expected);
    engines[family]??=r.engine;
    assert.equal(engines[family],r.engine);
    const result=summarize(r);
    const missing = ['first','seed','light'].filter(key=>!result[key].observed);
    if(!result.steady.interval || result.steady.inWindow<2) missing.push('steady');
    return {order:i+1,arm,missing,...result};
  });
  assert.notEqual(engines.Before,engines.After);
  const complete = runs.every(r=>!r.missing.length);
  console.log(JSON.stringify({complete,plan:expected[0],nominalHz:expected[1],scale:expected[3],
     units:'ms unless labeled; WebKit rAF callbacks are not presented frames',runs},null,2));
  if(!complete) process.exitCode=2;
}
