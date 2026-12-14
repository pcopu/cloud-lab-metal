// Produce private local build inputs from an exact reference and clean checkout.
// This folder includes the generated recipes and shader. Never redistribute it.
import { prepare } from '../tools/prepare.mjs';
import { buildRevision } from '../tools/provenance.mjs';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../tools/pin.mjs';

const pin = buildRevision(process.argv.includes('--development'));
const target = process.argv[2] || '.parity/desktop';
if (target.startsWith('--')) throw Error('Specify the target directory first.');
if (existsSync(target) && readdirSync(target).length) throw Error('Choose a fresh directory, not an existing build.');
const assets = await prepare();
mkdirSync(target,{recursive:true});
const sha = [];
function save(name,input) {
  writeFileSync(join(target,name),input,{flag:'wx'});
  sha.push(digest(input)+'  '+name);
}
const list = [
  'CloudLabMetal/Generated/Catalog','CloudLabMetal/Generated/Recipes','CloudLabMetal/Generated/ShaderABI',
  'CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame','CloudLabMetal/TraceEnvelope','CloudLabMetal/Device',
  'CloudLabMetal/Rendering','CloudLabMetal/Readback','Flight/Generated/Paths','Flight/Camera',
  'Flight/Passage','Flight/RenderPassage','Demo/Sources/Playback','Demo/Sources/Studio',
  'Demo/Sources/Sky','Demo/Sources/Main'
];
const swift = list.map(name => '// '+name+'.swift\n'+
  readFileSync(checkout+'metal/'+name+'.swift','utf8').replace(/^import CloudLab(?:Metal|Flight)[ \t]*$/gm,''));
// Mirror SwiftPM's Resources subdirectory in the standalone app, without
// depending on a SwiftPM product or other files next to the installed app.
swift.push('private extension Bundle { static var module: Bundle { .main } }');
save('CloudLab.swift',swift.join('\n')+'\n');
save('Info.plist',readFileSync(checkout+'metal/Demo/Info.plist'));
save('build.sh',readFileSync(checkout+'metal/Demo/build.sh'));
save('cells.dat',assets['engine/cells.dat']);
save('CloudLab.metal.txt',readFileSync(checkout+'metal/CloudLabMetal/Generated/Resources/CloudLab.metal.txt'));
save('source.json',JSON.stringify(pin)+'\n');
writeFileSync(join(target,'SHA256SUMS'),sha.join('\n')+'\n',{flag:'wx'});
console.log('Prepared private macOS build at',target,'from',pin.commit);
