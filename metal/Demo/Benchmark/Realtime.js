// WebKit does not expose the compositor's presentation times. Keep both
// rAF's timestamp and callback entry time and explicitly label this a proxy.
(async function runLive(plan) {
  const send = value=>window.webkit.messageHandlers.cloudReference.postMessage(value);
  function fail(error) { send("Error: "+error.message); }

  // Evaluate the same spline using only the locally verified camera knots.
  // The cloud report checks every pose against the original camera module.
  function pose(seconds) {
    const {keys,period,lead} = plan;
    const n = keys.length;
    const raw = ((seconds+lead)%period+period)%period*n/period;
    const i = Math.floor(raw);
    const u = raw-i;
    const sample = (k,axis)=>keys[(k+n)%n][axis]-(axis===3 ? Math.floor(k/n)*2*Math.PI : 0);
    function axis(j) {
      const a = sample(i-1,j), b = sample(i,j), c = sample(i+1,j), d = sample(i+2,j);
      const cubic = (d-a)+3*(b-c), quadratic = (2*a-5*b)+(4*c-d);
      return b+.5*u*(c-a+u*(quadratic+u*cubic));
    }
    return {position:[axis(0),axis(1),axis(2)],yaw:axis(3),pitch:axis(4),fov:axis(5)};
  }

  try {
    const canvas = document.querySelector("canvas");
    document.body.style.margin = "0";
    canvas.style.width = "100vw";
    canvas.style.height = "100vh";
    canvas.style.display = "block";
    canvas.width = plan.width;
    canvas.height = plan.height;
    const setup = performance.now();
    const renderer = await library.createCloudRenderer(canvas);
    const gl = canvas.getContext("webgl2");
    const ready = performance.now()-setup;
    const records = [];
    let start, last, time = 0;
    const state = {...plan.scene};
    function tick(clock) {
      const wall = performance.now();
      try {
        if (document.hidden || gl.isContextLost() || records.length>=4096 ||
            gl.drawingBufferWidth!==plan.width || gl.drawingBufferHeight!==plan.height ||
            canvas.clientWidth!==1120 || canvas.clientHeight!==680) throw Error("WebKit changed during live trial");
        start ??= wall;
        const elapsed = wall-start;
        if (elapsed>=plan.stop) {
          send(JSON.stringify({backend:"WebGL2/WebKit",device:gl.getParameter(gl.RENDERER),
            ready,signal:"requestAnimationFrame",scale:devicePixelRatio,ended:elapsed,records}));
          return;
        }
        if (elapsed>=plan.seedAt) state.seed = (plan.scene.seed+1)>>>0;
        if (elapsed>=plan.lightAt) state.elevation = plan.scene.elevation+9;
        // Preserve Passage's 100 ms cap even when callbacks arrive late.
        time += Math.min(100,clock-(last??clock))/1000;
        last = clock;
        const view = pose(time);
        renderer.draw(state,view,time,{quality:0,accumulate:false});
        const submit = performance.now()-wall;
        records.push({wall,clock,time,cameraTime:time,pose:view,seed:state.seed,
                      elevation:state.elevation,outcome:"callback",submit});
        requestAnimationFrame(tick);
      } catch (error) { fail(error); }
    }
    requestAnimationFrame(tick);
  } catch (error) { fail(error); }
})(/*PLAN*/);
