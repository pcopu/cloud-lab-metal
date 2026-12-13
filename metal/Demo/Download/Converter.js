// This adapter is compiled into the downloadable Mac client. Its only data
// source is a fixed set of local files checked in full before creating JSCore.
// No WebKit, DOM, URL loader, native object bridge or persistent JavaScript VM
// is shared with a browser. Translation happens once, not for each frame.
const assert = (result, label) => { if (!result) throw Error(label || 'Invalid source'); };
assert.equal = (a,b) => assert(a === b);

// @TRANSLATOR@

function prepare(input) {
  const translated = shaders(input);
  const slots = Array.from(translated.swift.matchAll(/^\s+case (\w+)/gm), match=>match[1]);
  const api = (() => {
    // @VERIFIED_DECLARATIONS@
    const paths = {};
    for (const [name, spec] of Object.entries(experiences)) {
      paths[name] = {name:spec.name,lead:spec.lead ?? 0,pan:spec.pan ?? null,
                     phase:spec.phase ?? 0,state:recipe(name)};
    }
    const knots = {};
    for (const name of Object.keys(clouds)) {
      knots[name] = Array.from({length:12}, (_,index) => {
        const v = flight(name,index*duration/12,16/9);
        return [...v.position,v.yaw,v.pitch,v.fov];
      });
    }
    const snapshot = {clouds,lighting,initial:scene(),duration,knots,paths};
    function generate(kind, seed) {
      const name = Object.keys(clouds).find(key => clouds[key].kind === kind);
      if (!name) throw Error('Unknown family');
      const rand = generator(seed);
      // The native Scaffold consumes the first three draws for noise offset.
      rand(); rand(); rand();
      const rows = [];
      const puff = (...values) => { rows.push(values); };
      recipes[name]({rand,puff,jitter:amount=>(rand()*2-1)*amount});
      return JSON.stringify(rows);
    }
    return {snapshot,generate};
  })();
  return {metadata: JSON.stringify({...api.snapshot,slots,shader:translated.source}), generate:api.generate};
}
