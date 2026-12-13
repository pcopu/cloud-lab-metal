// A pinned offline source-to-source pass: keep the equations and control flow
// local, replacing only stage interfaces, explicit texture operations and GLSL
// dialect. No runtime parsing, shader downloads, or launcher-specific language.
import { strict as assert } from 'node:assert';

function template(source, name) {
  const start = new RegExp('const\\s+' + name + '=header(?:\\+shared)?\\+\\x60').exec(source);
  assert(start, 'No shader template: '+name);
  const i = start.index + start[0].length;
  const end = source.indexOf(String.fromCharCode(96),i);
  assert(end > i && !source.slice(i,end).includes('$'));
  return source.slice(i,end);
}
const clean = s => s.replace(/\/\/[^\r\n]*/g,'').replace(/\/\*[\s\S]*?\*\//g,'');
function closing(s,start,open,close) {
  let depth=0;
  for(let i=start;i<s.length;i++) {
    if(s[i]===open) depth++;
    else if(s[i]===close && --depth===0) return i;
  }
  throw Error('Unterminated '+open+' at '+start);
}
function definitions(src) {
  const map = new Map();
  for(const match of src.matchAll(/^\s*(bool|float|vec[234]|void)\s+(\w+)\s*\(([^)]*)\)\s*\{/gm)) {
    const from=match.index+match[0].length-1;
    const end=closing(src,from,'{','}');
    assert(!map.has(match[2]),'Duplicate function: '+match[2]);
    map.set(match[2],{type:match[1],args:match[3],body:src.slice(from+1,end)});
  }
  return map;
}
function reachable(defs,root) {
  const ordered = new Map();
  function visit(key) {
    if(ordered.has(key)) return;
    const def=defs.get(key);
    assert(def,'Missing function: '+key);
    for(const [other] of defs) if (new RegExp('\\b'+other+'\\s*\\(').test(def.body)) visit(other);
    ordered.set(key,def);
  }
  visit(root);
  return ordered;
}
const spelling = { vec2:'float2',vec3:'float3',vec4:'float4',ivec3:'int3',atan:'atan2',mod:'glMod',
  gl_FragCoord:'pixel',gl_PointCoord:'uvPoint',gl_VertexID:'int(vertexID)',gl_InstanceID:'int(instanceID)',
  gl_Position:'clip',gl_PointSize:'diameter',discard:'discard_fragment()' };
const textures = {cells:0,form:1,field:2,lighting:3,history:4,imageTex:4};
const sampler = {cells:'tileFilter',form:'edgeFilter',field:'volumeFilter',lighting:'volumeFilter',
  history:'imageFilter', imageTex:'imageFilter'};
const selectors = {vec2:'xy',vec3:'xyz',float:'x',int:'x'};
function translateCalls(body) {
  const re=/\b(textureLod|texelFetch|textureSize|mat2)\s*\(/g;
  let match;
  while((match=re.exec(body))) {
    const begin = re.lastIndex;
    const end = closing(body,begin-1,'(',')');
    const args=[];
    let depth=0, cursor=begin;
    for(let i=begin;i<=end;i++) {
      if(i===end || (body[i]===',' && depth===0)) {
        args.push(translateCalls(body.slice(cursor,i).trim()));
        cursor=i+1;
      } else if(body[i]==='(') depth++;
      else if(body[i]===')') depth--;
    }
    const [a,b,c,d] = args;
    let result;
    switch(match[1]) {
      case 'textureLod':
        assert(sampler[a] && args.length===3);
        result=a+'.sample('+sampler[a]+', '+b+', level('+c+'))'; break;
      case 'texelFetch':
        assert.equal(args.length,3);
        result=a+'.read(uint3('+b+'), uint('+c+'))'; break;
      case 'textureSize':
        assert.equal(args.length,2);
        result='int3('+['width','height','depth'].map(k=>'int('+a+'.get_'+k+'('+b+'))').join(', ')+')'; break;
      case 'mat2':
        assert.equal(args.length,4);
        result='float2x2(float2('+a+', '+b+'), float2('+c+', '+d+'))'; break;
    }
    body = body.slice(0,match.index)+result+body.slice(end+1);
    re.lastIndex=match.index+result.length;
  }
  return body;
}
function lex(s,slots) {
  const result = s.replace(/\b[A-Za-z_]\w*|(?:\d+\.\d*|\.\d+|\d+)(?:[Ee][+-]?\d+)?/g,token=>{
    if(/^[0-9.]/.test(token)) return /[.Ee]/.test(token) ? token+'f' : token;
    if (slots.has(token)) {
      const type = slots.get(token);
      const value = 'clParams.'+token+'.'+selectors[type];
      return type==='int' ? 'int('+value+')' : value;
    }
    return Object.hasOwn(spelling,token) ? spelling[token] : token;
  });
  return translateCalls(result);
}
const common = [
  '#include <metal_stdlib>',
  'using namespace metal;',
  'constexpr sampler tileFilter(coord::normalized, address::repeat, filter::linear);',
  'constexpr sampler edgeFilter(coord::normalized, address::clamp_to_edge, filter::linear);',
  'constexpr sampler imageFilter(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);',
  'inline float glMod(float a, float b) { return a - b * floor(a / b); }',
  'inline float2 glMod(float2 a, float b) { return a - b * floor(a / b); }',
  'struct LobeRecord { packed_float3 position; packed_float3 radii; float smoothing; };',
  'struct DotVertex { float4 clip [[position]]; float size [[point_size]]; float4 ink [[user(color0)]]; };',
  'struct DotInput { float4 ink [[user(color0)]]; };',
  'inline DotVertex putPoint(float4 position, float size, float4 ink) {',
  '  position.y = -position.y;', // Logical bottom row is stored at y=0 internally.
  '  return DotVertex{position,size,ink};',
  '}',
  'vertex float4 screenVertex(uint id [[vertex_id]]) {',
  '  return float4(float2((id << 1u) & 2u, id & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);',
  '}'
].join('\n');

function program(name, code, slots, mode) {
  const compute = mode==='compute';
  const root = compute ? 'sampleVolume' : 'main';
  const funcs = reachable(definitions(code),root);
  const combined = Array.from(funcs.values(),f=>f.body).join('\n');
  const resources = Object.keys(textures).filter(t=>new RegExp('\\b'+t+'\\b').test(combined));
  const volume = resources.some(t=>sampler[t]==='volumeFilter');
  function params(entry) {
    const args = ['constant Params& clParams'+(entry?' [[buffer(0)]]':'')];
    if(!entry) args.push('float2 pixel');
    if(volume) args.push('sampler volumeFilter'+(entry?' [[sampler(0)]]':''));
    for(const t of resources) {
      const type = textures[t]===4 ? 'texture2d' : 'texture3d';
      args.push(type+'<float> '+t+(entry?' [[texture('+textures[t]+')]]':''));
    }
    return args;
  }
  const context = ['clParams','pixel',...(volume ? ['volumeFilter'] : []),...resources].join(', ');
  function lower(body) {
    let result=lex(body,slots);
    for(const [fn] of funcs) {
      const pattern = new RegExp('\\b'+fn+'\\s*\\(\\s*(\\)?)','g');
      result=result.replace(pattern,(_,empty)=>name+'_'+fn+'('+context+(empty?')':', '));
    }
    if(/\b(gl_\w+|textureLod|textureSize|texelFetch|mat2|u\.undefined)\b/.test(result)) throw Error('Unsupported GLSL: '+result);
    return result;
  }
  const helpers=[];
  for(const [fn,{type,args,body}] of funcs) {
    if(fn==='main') continue;
    const parameters=params(false);
    if(args.trim()) parameters.push(lex(args,new Map()).replace(/\bout\s+(\w+)\s+/g,'thread $1& '));
    helpers.push('inline '+lex(type,new Map())+' '+name+'_'+fn+'('+parameters.join(', ')+') {\n'+lower(body)+'\n}');
  }
  let stage='fragment float4', start='', finish='';
  const args=params(true);
  let body=compute ? '' : lower(funcs.get('main').body);
  if(compute) {
    stage='kernel void';
    args.push('texture3d<float, access::write> output [[texture(5)]]','uint3 gid [[thread_position_in_grid]]');
    body=[
      'uint3 size = uint3(output.get_width(),output.get_height(),output.get_depth());',
      'if (any(gid >= size)) return;',
      'float3 delta = 1.0f / float3(size);',
      'float2 pixel = float2(gid.xy) + 0.5f;',
      // The reference batches four slices. Preserve its z arithmetic, not just the real-number formula.
      'uint base = gid.z & ~3u;',
      'float3 uv = float3(pixel, float(base) + 0.5f) * delta;',
      'for (uint i = base; i < gid.z; ++i) uv.z += delta.z;',
      'output.write('+name+'_'+root+'('+context+', uv), gid);'
    ].join('\n');
  } else if(mode==='points') {
    stage='vertex DotVertex';
    args.push('device const LobeRecord *records [[buffer(1)]]','uint vertexID [[vertex_id]]','uint instanceID [[instance_id]]');
    start='float2 pixel = float2(0.0f);\nfloat4 clip, ink;\nfloat diameter;\n'+
      'float3 centre = float3(records[instanceID].position);\nfloat3 radii = float3(records[instanceID].radii);';
    finish='return putPoint(clip, diameter, ink);';
    body=body.replace(/\breturn\s*;/g,finish);
  } else {
    const result=/\bout\s+vec4\s+(\w+)\s*;/.exec(code)?.[1];
    assert(result,'Missing fragment output: '+name);
    args.push('float4 position [[position]]');
    start='float4 '+result+';\nfloat2 pixel = position.xy;';
    if(mode==='lens') start+='\npixel.y = clParams.resolution.y - pixel.y;';
    if(mode==='dots') {
      args.push('DotInput point [[stage_in]]','float2 uvPoint [[point_coord]]');
      start+='\nfloat4 ink = point.ink;';
    }
    finish='return '+result+';';
  }
  return [...helpers,stage+' '+name+'('+args.join(', ')+') {',start,body,finish,'}'].join('\n');
}

export function shaders(input) {
  const shared=clean(input['engine/volume.glsl']);
  const bake=clean(input['engine/bake.glsl']);
  const branches=/#ifdef BUILD_FIELD([\s\S]+?)#else([\s\S]+?)#endif/.exec(bake);
  assert(branches);
  const points=input['engine/samples.mjs'];
  const stages = [
    ['bakeField',shared+'\n'+branches[1],'compute'],
    ['bakeLight',shared+'\n'+branches[2],'compute'],
    ['traceFrame',shared+'\n'+clean(input['engine/trace.glsl']),'trace'],
    ['finishFrame',clean(template(input['engine/index.mjs'],'finish')),'lens'],
    ['pointVertex',shared+'\n'+clean(template(points,'vert')),'points'],
    ['pointFragment',clean(template(points,'frag')),'dots'],
    ['sampleProfile',shared+'\n'+clean(template(points,'shader')),'profile']
  ];
  const slots = new Map(), constants = new Set();
  for(const [,code] of stages) {
    for(const [,type,names] of code.matchAll(/\buniform\s+(?:highp\s+)?(\w+)\s+([^;]+);/g)) {
      if(type.startsWith('sampler')) continue;
      assert(selectors[type]);
      for(const n of names.split(',').map(t=>t.trim())) {
        if(slots.has(n)) assert.equal(slots.get(n),type);
        slots.set(n,type);
      }
    }
    for(const [line] of code.matchAll(/\bconst\s+(?:vec3|float)\s+\w+\s*=\s*[^;]+;/g))
      constants.add(lex(line.replace(/^const /,'constant '),new Map()));
  }
  const fields=Array.from(slots.keys());
  const params='struct Params {\n' + fields.map(k=>'  float4 '+k+';').join('\n') + '\n};';
  const functions=stages.map(([name,code,mode])=>program(name,code,slots,mode));
  const source = [common,params,...constants,...functions].join('\n\n')+'\n';
  const swift = 'enum Slot: Int, CaseIterable {\n' + fields.map(k=>'    case '+k).join('\n') + '\n}\n';
  return {source,swift};
}
