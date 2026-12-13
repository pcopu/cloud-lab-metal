import { ast } from './swift.mjs';
import { pinned, revision } from './pin.mjs';

export async function cases(group) {
  const input = pinned();
  const { scene, frame, clouds, lighting } = await import('../../engine/index.mjs');
  const { flight } = await import('../../examples/camera.mjs');
  const frames = [];
  const include = id => group === 'all' || group === id;
  function add(id, options = {}, view = {}) {
    const state = scene(options);
    const { width = 64, height = 36, seconds = 0, samples = 0, quality = 1,
      accumulate = true, history = 0.88, camera = frame(state.cloud,width/height),
      slices = false, region } = view;
    frames.push({id,state,camera,width,height,seconds,samples,quality,accumulate,history,slices,region});
  }
  if (include('smoke')) {
    add('initial', {}, { accumulate:false,slices:true });
    add('animated', {}, { seconds:10 });
    add('one', {}, { seconds:10,samples:1 });
    add('three', {}, { seconds:10,samples:3 });
    add('eight', {}, { seconds:10,samples:8 });
    for (let pass=1; pass<=6; pass++) add('diagnostic-'+pass,
      {pass, slice:0.43, reveal:0.66, assembly:0.54}, {quality:0});
  }
  if (include('cache')) {
    let options = {}, view = {};
    function step(id, values={}, updates={}) {
      options = {...options,...values};
      view = {...view,...updates};
      add('cache-'+id,options,view);
    }
    step('default',{},{width:48,height:27,slices:true});
    step('wind',{wind:0},{seconds:10});
    step('blend',{},{history:0.31});
    step('disable',{},{accumulate:false});
    step('resume',{},{accumulate:true});
    step('roll',{},{camera:{...frame('cumulus',16/9),roll:0.24}});
    step('camera',{},{camera:flight('cumulus',13.5,16/9)});
    step('quality',{},{quality:2});
    step('size',{},{width:27,height:48});
    step('temperature',{lighting:'storm',bearing:56,elevation:13});
    step('elevation',{elevation:27});
    step('bearing',{bearing:-45});
    step('density',{density:0.55});
    step('erosion',{erosion:0.89});
    step('seed',{seed:19});
    step('family',{cloud:'sea'},{slices:true});
    step('deck',{cloud:'stratocumulus'},{slices:true});
    for(const pass of [5,6]) for(const twice of [1,2]) step('points-'+pass+'-'+twice,{pass});
  }
  if (include('inspect')) {
    for (let pass=0; pass<=6; pass++) for (const value of [0,0.5,1])
      add('inspect-'+pass+'-'+value,{pass,slice:value,reveal:value,assembly:value});
    add('backlit',{lighting:'silver',wind:0},{camera:flight('cumulus',14,16/9),seconds:10,quality:2});
  }
  if (include('matrix')) {
    for (const cloud of Object.keys(clouds)) for (const light of Object.keys(lighting)) {
      for (const [width,height] of [[96,54],[54,96]]) {
        add([cloud,light,width].join('-'), {cloud,lighting:light},
          {width,height,seconds:10,slices:width===96 && light==='gold',accumulate:false});
      }
    }
  }
  if (include('authored')) {
    for (const [width,height] of [[1280,720],[720,1280]]) for (const seconds of [0,10]) {
      const key = [width,seconds].join('-');
      const view = { width,height,seconds };
      add('first-'+key,{}, {...view,accumulate:false,slices:true});
      for (let i=1;i<=3;i++) add('history-'+key+'-'+i,{},view);
      add('still-'+key,{}, {...view,samples:8});
    }
  }
  if (include('wisp')) {
    const check = ast(input['tests/stability.mjs']).find(n=>n.id?.name === 'checkStability');
    const track = check.body.body.flatMap(n=>n.declarations||[]).find(d=>d.id.name==='track').init;
    if (track.elements.length !== 10) throw Error('Unexpected wisp track');
    track.elements.forEach((item,i) => {
      const [x,y] = item.elements.map(e=>e.value);
      const t = ((994+i)/60-16.25)/2.25;
      const camera = flight('cumulus',4.33+7.52*t,16/9);
      camera.yaw -= 0.122;
      camera.pitch += 0.065;
      add('wisp-'+i,{lighting:'moon', exposure:0.62, erosion:1.43},
        {width:1920,height:1080,seconds:10+6*t,camera,samples:3,region:{x,y,width:16,height:13}});
    });
  }
  if (!frames.length) throw Error('Choose smoke, cache, inspect, matrix, authored, wisp or all');
  return {revision,group,frames};
}
