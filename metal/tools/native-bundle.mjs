// Produce an isolated, private, offline validation input for a host with a
// recent macOS SDK. No package manager, Xcode project, signing or simulator.
import './prepare.mjs';
import { cleanPort } from './provenance.mjs';
import { existsSync, mkdirSync, writeFileSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest, pinned } from './pin.mjs';
import { cases } from './cases.mjs';
cleanPort();
const inputs = pinned();
const folder = process.argv[2] || '.parity/native';
if (existsSync(folder) && readdirSync(folder).length) throw Error('Use a fresh empty directory');
mkdirSync(join(folder,'Resources'),{recursive:true});
const checksums = [];
function save(name,data) {
  writeFileSync(join(folder,name),data);
  checksums.push(digest(data)+'  '+name);
}
const swift = [];
// Only merge vetted library, example, and validation sources. No hidden
// metadata, Git history, dependency folders or unrelated files enter a bundle.
const files = [
  'CloudLabMetal/Generated/Catalog','CloudLabMetal/Generated/Recipes','CloudLabMetal/Generated/ShaderABI',
  'CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame','CloudLabMetal/TraceEnvelope','CloudLabMetal/Device',
  'CloudLabMetal/Rendering','CloudLabMetal/Readback','Flight/Generated/Paths','Flight/Camera',
  'Flight/Passage','Flight/RenderPassage','Validation/Generated/CaptureBuild','Validation/Capture',
  'Validation/Replay','Validation/HostCheck','Validation/MetalCheck','Check/main'
];
for (const item of files) {
  const source = readFileSync(checkout+'metal/'+item+'.swift','utf8')
    .replace(/^(?:@_spi\(Parity\) )?import CloudLab(?:Metal|Flight|Validation)\s*$/gm,'');
  swift.push('// '+item+'.swift\n'+source);
}
save('main.swift',swift.join('\n'));
save('Resources/cells.dat',inputs['engine/cells.dat']);
save('Resources/CloudLab.metal.txt',readFileSync(checkout+'metal/CloudLabMetal/Generated/Resources/CloudLab.metal.txt'));
const groups = process.argv.slice(3);
for(const group of groups.length ? groups : ['smoke']) {
  const request = await cases(group);
  save(group+'.json',JSON.stringify(request)+'\n');
}
writeFileSync(join(folder,'SHA256SUMS'),checksums.join('\n')+'\n');
console.log('Prepared private validation input:',folder);
