// Offline only. The renderer is supplied by the checked WebKit reference page.
// A one-pixel drain after every frame serializes CPU + GPU for both backends.
(async function runWebGL(plan) {
  const send = payload => window.webkit.messageHandlers.cloudReference.postMessage(payload);
  try {
    const canvas = document.querySelector("canvas");
    canvas.width = plan.width;
    canvas.height = plan.height;
    const start = performance.now();
    const renderer = await library.createCloudRenderer(canvas);
    const gl = canvas.getContext("webgl2");
    const ready = performance.now();
    if (gl.drawingBufferWidth !== plan.width || gl.drawingBufferHeight !== plan.height)
      throw Error("Unexpected WebGL drawing buffer size");
    const records = [];
    const timer = gl.getExtension("EXT_disjoint_timer_query_webgl2");
    const queries = [];
    const pixel = new Uint8Array(4);
    for (const f of plan.frames) {
      const q = timer && gl.createQuery();
      const from = performance.now();
      if (q) gl.beginQuery(timer.TIME_ELAPSED_EXT,q);
      renderer.draw(f.scene,f.camera,f.time,{quality:0,accumulate:false});
      if (q) gl.endQuery(timer.TIME_ELAPSED_EXT);
      const submit = performance.now();
      gl.readPixels(0,plan.height-1,1,1,gl.RGBA,gl.UNSIGNED_BYTE,pixel);
      const end = performance.now();
      if (gl.getError() || gl.isContextLost() || pixel[3] !== 255) throw Error("Invalid WebGL output");
      records.push({submit:submit-from,wall:end-from,gpu:null,rgb:[...pixel.slice(0,3)]});
      if (q) queries.push(q);
    }
    if (queries.length) {
      await new Promise(resolve=>setTimeout(resolve,15));
      if (!gl.getParameter(timer.GPU_DISJOINT_EXT)) {
        queries.forEach((q,i)=>{
          if (gl.getQueryParameter(q,gl.QUERY_RESULT_AVAILABLE))
            records[i].gpu = gl.getQueryParameter(q,gl.QUERY_RESULT)/1000000;
        });
      }
    }
    renderer.dispose();
    send(JSON.stringify({backend:"WebGL2/WebKit",device:gl.getParameter(gl.RENDERER),
                         ready:ready-start,records}));
  } catch (error) {
    send("Error: "+error.message);
  }
})(/*PLAN*/);
