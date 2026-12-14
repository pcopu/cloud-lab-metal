// Match FlightTrial.batch: per-frame asynchronous witness, one CPU drain per
// group, no attempts to infer individual GPU frame times from the batch.
(async function batchWebGL(plan) {
  const send = value => window.webkit.messageHandlers.cloudReference.postMessage(value);
  try {
    const canvas=document.querySelector('canvas');
    canvas.width=plan.width;
    canvas.height=plan.height;
    const start=performance.now();
    const renderer=await library.createCloudRenderer(canvas);
    const gl=canvas.getContext('webgl2');
    if (gl.drawingBufferWidth!==plan.width || gl.drawingBufferHeight!==plan.height)
      throw Error('Unexpected drawing buffer size');
    const stride=256;
    const bytes=new Uint8Array(stride*36);
    const pbo=gl.createBuffer();
    gl.bindBuffer(gl.PIXEL_PACK_BUFFER,pbo);
    gl.bufferData(gl.PIXEL_PACK_BUFFER,bytes.byteLength,gl.STREAM_READ);
    const ready=performance.now()-start;
    const records=[], batches=[];
    for(const [base,count] of [[0,1],[1,1],[2,1],[3,1],[4,12],[16,36],[52,36],[88,36]]) {
      bytes.fill(0);
      gl.bufferSubData(gl.PIXEL_PACK_BUFFER,0,bytes);
      const from=performance.now();
      for(let j=0;j<count;j++) {
        const i=base+j, f=plan.frames[i];
        const x=(191*i+521)%plan.width, y=(137*i+313)%plan.height;
        renderer.draw(f.scene,f.camera,f.time,{quality:0,accumulate:false});
        gl.readPixels(x,plan.height-1-y,1,1,gl.RGBA,gl.UNSIGNED_BYTE,j*stride);
      }
      const submitted=performance.now();
      gl.getBufferSubData(gl.PIXEL_PACK_BUFFER,0,bytes,0,stride*count);
      const end=performance.now();
      if(gl.getError() || gl.isContextLost()) throw Error('WebGL batch failed');
      batches.push({base,count,submit:submitted-from,wall:end-from});
      for(let j=0;j<count;j++) {
        const offset=j*stride;
        if(bytes[offset+3]!==255) throw Error('Invalid WebGL witness');
        records.push({rgb:Array.from(bytes.subarray(offset,offset+3))});
      }
    }
    gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null);
    gl.deleteBuffer(pbo);
    renderer.dispose();
    send(JSON.stringify({backend:'WebGL2/WebKit',device:gl.getParameter(gl.RENDERER),ready,records,batches}));
  } catch(error) {
    send('Error: '+error.message);
  }
})(/*PLAN*/);
