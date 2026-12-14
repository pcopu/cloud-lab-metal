// Generate local-only inputs from a separately acquired, hash-verified reference.
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { pinned, checkout, revision } from './pin.mjs';
import { catalog, recipes, routes } from './swift.mjs';
import { shaders } from './shaders.mjs';

async function sceneModules(inputs) {
  // Import only snapshots of verified bytes. Never run modules directly from
  // the user-selected tree or copy neighboring, unverified modules.
  const temporary = mkdtempSync(join(tmpdir(),'cloudlab-pinned-'));
  try {
    const load = name => import(pathToFileURL(join(temporary,name)).href);
    for (const folder of ['engine','examples']) mkdirSync(join(temporary,folder),{mode:0o700});
    for (const [name, body] of Object.entries(inputs)) {
      if (name.endsWith('.mjs')) {
        writeFileSync(join(temporary,name),body,{mode:0o600,flag:'wx'});
      }
    }
    const [source,camera,motion] = await Promise.all([
      load('engine/library.mjs'), load('examples/camera.mjs'), load('examples/experiences.mjs')
    ]);
    return {source,camera,motion};
  } finally {
    // Only the newly created private copy; never the checkout or supplied source.
    rmSync(temporary,{recursive:true,force:true});
  }
}

export async function prepare() {
  const inputs = pinned();
  const msl = shaders(inputs);
  const {source,camera,motion} = await sceneModules(inputs);
  const families = Object.keys(source.clouds);
  const products = new Map([
    ['CloudLabMetal/Generated/Resources/CloudLab.metal.txt', msl.source],
    ['CloudLabMetal/Generated/ShaderABI.swift', msl.swift],
    ['CloudLabMetal/Generated/Catalog.swift', catalog(source,revision)],
    ['CloudLabMetal/Generated/Recipes.swift', recipes(inputs['engine/forms.mjs'],families)],
    ['CloudLabMetal/Generated/Resources/cells.dat', inputs['engine/cells.dat']],
    ['Flight/Generated/Paths.swift', routes(camera,motion,inputs['examples/camera.mjs'],families)]
  ]);
  for (const [name,data] of products) {
    const out = join(checkout,'metal',name);
    mkdirSync(dirname(out),{recursive:true});
    writeFileSync(out,data);
  }
  console.log('Prepared',products.size,'local build inputs from',revision);
  return inputs;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  if (process.argv.length !== 2) throw Error('Use: CLOUDLAB_REFERENCE=/path/to/original node metal/tools/prepare.mjs');
  await prepare();
}
