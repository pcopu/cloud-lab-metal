// Build the original client, NOT a renderer with baked-in reference assets.
// Does not read the reference, the ignored Generated subtree, or a browser profile.
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';

const home = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const path = process.argv[2] ?? '.parity/source-client';
const read = name => readFileSync(join(home,name),'utf8');
const local = name => read('Demo/Download/'+name);
function replace(source, before, after) {
  if (source.split(before).length !== 2) throw Error('Update the client adapter before building: '+before);
  return source.replace(before,()=>after);
}

const translation = read('tools/shaders.mjs').replace(/^import .*$/m,'').replace('export function shaders','function shaders');
const adapter = replace(local('Converter.js'),'// @TRANSLATOR@',translation);
if (adapter.includes('"""####') || adapter.includes('\\####')) throw Error('Invalid adapter delimiter.');
const compiled = 'private let localTranslator = ####"""\n'+adapter+'\n"""####\n';
const source = name=>read(name+'.swift').replace(/^import CloudLab(?:Metal|Flight)[ \t]*$/gm,'');
const cloud = name=>source('CloudLabMetal/'+name);
const flight = name=>source('Flight/'+name);
const demo = name=>source('Demo/Sources/'+name);
const schema = cloud('Scene').split('public enum CloudResource {');
if (schema.length!==2) throw Error('Expected resource boundary');
let scaffold = replace(cloud('Scaffold'),'func finish(_ family: String) -> Form {','func finish(_ rows: [[Double]]) -> Form {');
scaffold = replace(scaffold,'        emit(family)',[
  '        for r in rows {',
  '            if r.count == 6 { _puff(r[0],r[1],r[2],r[3],r[4],r[5]) }',
  '            else { _puff(r[0],r[1],r[2],r[3],r[4],r[5],r[6]) }',
  '        }'
].join('\n'));
scaffold = replace(scaffold,'_ seed: UInt32) -> Form {','_ seed: UInt32) throws -> Form {');
scaffold = replace(scaffold,'    return Scaffold(clouds[key]!, seed).finish(key)',[
  '    let model = clouds[key]!',
  '    let rows = try LocalSession.current.machine.lobes(model.kind,seed)',
  '    return Scaffold(model,seed).finish(rows)'
].join('\n'));
// The local parser decodes the slot *name*. Its verified integer position
// comes from the input catalog, including for every compute-pass subscript.
function dynamicUniforms(name) {
  const src = cloud(name)
    .replace(/\bSlot\b/g,'Uniform')
    .replace(/\[(slot|key|k|Uniform\.\w+)\.rawValue\]/g,'[$1.location]');
  if (!src.includes('.location]') || src.includes('.rawValue')) {
    throw Error('Update the dynamic uniform adapter for '+name);
  }
  return src;
}
const frame = dynamicUniforms('Frame');
const envelope = dynamicUniforms('TraceEnvelope');
const rendering = replace(cloud('Rendering'),'let fresh = buildForm(','let fresh = try buildForm(');
let main = replace(demo('Main'),'        do { try show() }',[
  '        guard SelectSource.open() else { NSApp.terminate(nil); return }',
  '        do { try show() }'
].join('\n'));
main = replace(main,'            do { try verify() } catch {',[
  '            do {',
  '                guard CommandLine.arguments.count == 3,CommandLine.arguments[1] == "--verify" else {',
  '                    throw InputIssue("Use --verify with a local reference folder.")',
  '                }',
  '                try LocalSession.load(URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true))',
  '                try verify()',
  '            } catch {'
].join('\n'));
const swift = [compiled,local('Inputs.swift'),local('Reader.swift'),local('Select.swift'),
  schema[0],scaffold,frame,envelope,cloud('Device'),rendering,cloud('Readback'),
  flight('Camera'),flight('Passage'),flight('RenderPassage'),
  demo('Playback'),demo('Studio'),demo('Sky'),main].join('\n');
const info = replace(read('Demo/Info.plist'),'Cloud Lab reference by Lovis Odin. Private local build.',
                     'Native Metal viewer. Original Cloud Lab materials not included.')
  .replace('com.petercopu.cloudlabmetal.demo','com.petercopu.cloudlabmetal.viewer');
mkdirSync(path,{recursive:true});
const digests = [];
for (const [file,contents] of [
  ['Client.swift',swift],['Info.plist',info],['build.sh',local('build.sh')]
]) {
  writeFileSync(join(path,file),contents,{flag:'wx'});
  digests.push(createHash('sha256').update(contents).digest('hex')+'  '+file);
}
writeFileSync(join(path,'SHA256SUMS'),digests.join('\n')+'\n',{flag:'wx'});
console.log('Prepared original source-only client at',path);
