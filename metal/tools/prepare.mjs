// Generate local-only inputs; explicitly name every emitted file. No downloads, network,
// JS execution at runtime, changes to the reference, or recursive output deletion.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { pinned, checkout, revision } from './pin.mjs';
import { catalog, recipes, routes } from './swift.mjs';
import { cleanPort, swiftStamp } from './provenance.mjs';
import { shaders } from './shaders.mjs';
const inputs = pinned();
const msl = shaders(inputs);
const source = await import('../../engine/library.mjs');
const families = Object.keys(source.clouds);
const camera = await import('../../examples/camera.mjs');
const motion = await import('../../examples/experiences.mjs');
const products = new Map([
  ['Validation/Generated/CaptureBuild.swift', swiftStamp(cleanPort(true))],
  ['CloudLabMetal/Generated/Resources/CloudLab.metal.txt', msl.source],
  ['CloudLabMetal/Generated/ShaderABI.swift', msl.swift],
  ['CloudLabMetal/Generated/Catalog.swift', catalog(source,revision)],
  ['CloudLabMetal/Generated/Recipes.swift', recipes(inputs['engine/forms.mjs'],families)],
  ['CloudLabMetal/Generated/Resources/cells.dat', inputs['engine/cells.dat']],
  ['Flight/Generated/Paths.swift', routes(camera,motion,inputs['examples/camera.mjs'],families)]
]);
for (const [name, data] of products) {
  const out = checkout + 'metal/' + name;
  mkdirSync(dirname(out), {recursive:true});
  writeFileSync(out, data);
}
console.log('Prepared',products.size,'local build inputs from',revision);
