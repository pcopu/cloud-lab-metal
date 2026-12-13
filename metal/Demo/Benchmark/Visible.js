// rAF is a browser callback proxy, not a display-present event. Do not insert
// readbacks or completion fences into this path: they change pacing.
(async function runVisible(plan) {
  const send = payload => window.webkit.messageHandlers.cloudReference.postMessage(payload);
  try {
    const canvas = document.querySelector("canvas");
    document.body.style.margin = "0";
    canvas.style.width = "100vw";
    canvas.style.height = "100vh";
    canvas.style.display = "block";
    canvas.width = plan.width;
    canvas.height = plan.height;
    const start = performance.now();
    const renderer = await library.createCloudRenderer(canvas);
    const gl = canvas.getContext("webgl2");
    const ready = performance.now()-start;
    if (gl.drawingBufferWidth !== plan.width || gl.drawingBufferHeight !== plan.height ||
        canvas.clientWidth !== 1120 || canvas.clientHeight !== 680) throw Error("WebKit size changed");
    const records = [];
    function advance(timestamp) {
      try {
        if (document.hidden || gl.isContextLost()) throw Error("WebKit unavailable during playback");
        const frame = plan.frames[records.length];
        if (!frame) {
          send(JSON.stringify({backend:"WebGL2/WebKit", device:gl.getParameter(gl.RENDERER),
            ready, signal:"requestAnimationFrame", scale:devicePixelRatio, records}));
          return;
        }
        const begin = performance.now();
        renderer.draw(frame.scene,frame.camera,frame.time,{quality:0,accumulate:false});
        const end = performance.now();
        records.push({callback:timestamp, from:begin, submit:end-begin});
        requestAnimationFrame(advance);
      } catch (error) { send("Error: "+error.message); }
    }
    requestAnimationFrame(advance);
  } catch (error) { send("Error: "+error.message); }
})(/*PLAN*/);
