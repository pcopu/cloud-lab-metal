// Exercise the pinned page's actual event handlers. Replace only its platform
// (DOM, clock, motion preference and draw destination), not its controller.
import { runInNewContext } from 'node:vm';
import { strict as assert } from 'node:assert';

export async function observePassage(page, Camera, recipe, reduced) {
  const raw = /<script type="module">([\s\S]*?)<\/script>/.exec(page)[1];
  const body = raw.replace(/^\s*import .+? from '[^']+'\s*$/gm,'');
  const canvas = {}, button = { hidden:true }, output = {};
  const history = [];
  let resize, tick, draw, count = 0;
  const context = {
    innerWidth: 1920, innerHeight:1080, devicePixelRatio:2,
    document: {querySelector:name=>({canvas,button,output})[name]},
    Camera, recipe, matchMedia:()=>({matches:reduced}),
    addEventListener:(name,callback)=>{ assert.equal(name,'resize'); resize=callback; },
    requestAnimationFrame:callback=>{ tick=callback; },
    createCloudRenderer: async destination=>{
      assert.equal(canvas,destination);
      return { draw(state,view,time,options) {
        count++;
        draw = structuredClone({state,view,time,quality:options.quality,accumulate:options.accumulate});
      }};
    }
  };
  await runInNewContext('(async()=>{'+body+'})()',context,{timeout:1500});
  assert.equal(button.hidden,false,output.textContent);
  assert.equal(output.hidden,true);
  function snap() {
    history.push({count, label:button.textContent, pixels:[canvas.width,canvas.height],...draw});
  }
  snap();
  for(const now of [0,16,216,232]) { tick(now); snap(); }
  button.onclick(); snap();
  for(const now of [315,347]) { tick(now); snap(); }
  for (const [w,h,r] of [[390,844,3],[360,740,1],[965,615,1.5],[1920,1080,1]]) {
    context.innerWidth=w; context.innerHeight=h; context.devicePixelRatio=r;
    resize(); snap();
  }
  button.onclick(); snap();
  for (const now of [380,400,8000]) { tick(now); snap(); }
  return history;
}
