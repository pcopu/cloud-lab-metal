// Prepare either the Metal study or its separate WebKit control from a local checkout.
// Never include the resulting folder in a source archive or test handoff.
import { strict as assert } from 'node:assert';
import { existsSync, lstatSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { checkout, digest, pinned } from '../../tools/pin.mjs';

const target = process.argv[2];
const fine = process.argv.length === 4 && process.argv[3] === '--fine';
const stream = fine || (process.argv.length === 4 && process.argv[3] === '--stream');
const twins = process.argv.length === 4 && process.argv[3] === '--twins';
const mirrored = process.argv.length === 4 && process.argv[3] === '--decks';
const browser = process.argv.length === 4 && process.argv[3] === '--web';
const bent = process.argv.length === 4 && process.argv[3] === '--bend';
const routes = process.argv.length === 4 && process.argv[3] === '--routes';
assert((process.argv.length === 3 || twins || mirrored || browser || routes || bent || stream) && /^\.parity\/[a-zA-Z0-9_-]{1,64}$/.test(target),
  'Specify a new private output, e.g. .parity/front-local');
const root = realpathSync(checkout);
assert.equal(realpathSync('.'),root,'Run from the checkout root');
const parent = join(root,'.parity');
const dir = resolve(root,target);
if (existsSync(parent)) {
  assert(lstatSync(parent).isDirectory() && realpathSync(parent) === parent);
} else {
  mkdirSync(parent,{mode:0o700});
}
assert(!existsSync(dir),'Choose an unused output directory');

function checked(file) {
  const path = join(root,'metal',file);
  const info = lstatSync(path);
  assert(info.isFile() && info.size <= 4_000_000 && realpathSync(path) === path,
    'Unexpected generated input: '+file);
  return readFileSync(path);
}

// Concatenate exactly the checked definitions used by the offline harness.
// The Metal stage remains free of any browser dependency. The explicit
// WebKit control reconstructs the pinned, offline page at build time.
const names = ['CloudLabMetal/Generated/Catalog.swift',
  'CloudLabMetal/Generated/Recipes.swift','CloudLabMetal/Generated/ShaderABI.swift',
  'Flight/Generated/Paths.swift'];
const definitions = names.map(file =>
  '// '+file+'\n'+checked(file).toString('utf8').replace('import CloudLabMetal','')+'\n').join('');
const resources = 'CloudLabMetal/Generated/Resources/';
const files = [
  ['Definitions.swift',definitions,'7c4cbd77289081a5498284d81e38338d7365827d894863a8f0beef0d411e6371'],
  ['Resources/cells.dat',checked(resources+'cells.dat'),'1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf'],
  ['Resources/CloudLab.metal.txt',checked(resources+'CloudLab.metal.txt'),
    '3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361']
];
if (browser) {
  const { offlinePage } = await import('../../tools/offline-page.mjs');
  files.push(['reference.html',offlinePage(pinned()),
    'c0e905286eca7996e53a77031d76ae529fa31f508c2747a419257c18d24d91b1']);
}
for (const [name,bytes,pin] of files) {
  assert.equal(digest(bytes),pin,'Unexpected local resource: '+name);
}

// The source-only and local builds must agree on the complete original
// study input. Only after that check may we add the local private resources.
mkdirSync(dir,{mode:0o700});
if (stream) await import('./stream-stage.mjs');
else if (browser) await import('./family-stage.mjs');
else await import('./front-stage.mjs');
assert.equal(digest(readFileSync(join(dir,'SHA256SUMS'))),
  fine ? '8e4652971abda8c01078f18b7abbb05d17e4f4ffc9d6ea14a52a9a5aea991191' :
  stream ? 'b484554e00ccf18f66900973786362b9f66c6965cd9a883dda40873977868d0f' :
  bent ? 'd8219edb0774e1049aef10d518b274e94ebab079db27e4b834cf7d51de05793a' :
  routes ? '4224edf3cbfc955264ec4dbb7fbf3a57ebc4fb78a4445fc6c24e89a597080364' :
  browser ? '06f240d25ddbec6c6aca0336a43d4d071927d56d89d3e0330f5dbb182cbaa83c' :
  twins ? '5539242aa3e791a8db3cc6d7fd854e3c3375c022aaeb2170401c92c7b8446659' :
  mirrored ? '8f46322f1c5efc1bfc18fffe4d4f386c9d3c2289a40ef6b8c3c10cf508276b2e'
           : 'd8cda3d91be5814451a2e3c2bc2f60968eb6dd94317a0b7f4057c457de26c810');
const assembly = readFileSync(join(dir,'assemble.sh'),'utf8');
assert.equal(digest(assembly),browser
  ? '6222dc2e9596c976bb73972b70fcd9661be13d03224bd101e69abaad24f6ccdf'
  : 'd25e57b4167825d89a141a5e53860e1db7cd1571bac2d503d5d0c404a93b151e');
const compiler = assembly.indexOf('xcrun --sdk macosx swiftc');
assert(compiler > 0);
const script = [
  '#!/bin/bash',
  'set -euo pipefail',
  'cd "$(dirname "$0")"',
  'shasum -a 256 -c SHA256SUMS',
  'shasum -a 256 -c LOCAL_SHA256SUMS',
  'cache="$PWD/cache"',
  'mkdir "$cache"',
  'mode=COPY_PINNED_NOISE',
  assembly.slice(compiler)
].join('\n');
const put = (name,bytes) => writeFileSync(join(dir,name),bytes,{flag:'wx',mode:0o600});
mkdirSync(join(dir,'Resources'),{mode:0o700});
for (const [name,bytes] of files) put(name,bytes);
put('LOCAL_SHA256SUMS',files.map(([name,,pin]) => pin+'  '+name+'\n').join(''));
put('build-local.sh',script);
console.log('Ready for local build only:',target);
