import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const checkout = fileURLToPath(new URL('../../', import.meta.url));
export const revision = 'f248776f42401642afb877dee238faee870b957b';
export const digest = data => createHash('sha256').update(data).digest('hex');

// Reject a mixed reference (including any changes in a JS module before importing it).
const hashes = {
  'engine/bake.glsl': '6e0b590d9b6d2e8bf57136c181f74f9713e986102002359e97745f2bbb474664',
  'engine/trace.glsl': 'b78feb527265801d4d80bbf2732fb29e49585f0db8eed5e709e70214455f89e8',
  'engine/volume.glsl': '6bf09f322b67f9938b369b2bbc2e9567760dd12320c0757053665726cfd8e118',
  'engine/forms.mjs': '395934c257a05ff246917c9ab91331f36b72d01ebc9496fa394f1a6dbf1d3acb',
  'engine/index.mjs': 'ca2908ae0eea346f63bab7cbd4ea944aa88b4777600b91e92b0c807defd97ca4',
  'engine/library.mjs': '232e54cb2cf0653811fe44a60c3dcf185ee22a4dcadb1995159beaf96c5ae250',
  'engine/noise.mjs': '0ed81c9a075832cf543ccff234e3ab7033bc2bbd7f17ec0503cedd88da660921',
  'engine/samples.mjs': 'cf0d45827e49fe2d4c888c0553c88168e74c56baa6273e9f5c6734b674264b83',
  'engine/cells.dat': '1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf',
  'examples/camera.mjs': '6a5028845ce95653258b9f6b16bbc3c7442a69a97c50a783f48604cc0dab405a',
  'examples/experiences.mjs': 'daccee1b5a2a2e4821dc64f4fb634d417ce7ca4cfb79704dc9aa9a56f6836940',
  'examples/index.html': 'fad5023506b72b7cf613911efb6f5a1180fd109914d47be9f63f645d43ecdd7c',
  'tests/stability.html': 'ea4d0f60261fc7074962e122c870411af584694274fd1fe11fa6dae4632e276a',
  'tests/stability.mjs': 'd0faf2ea8f51e53d6bb0af1863b46bd054b2186ab6c0ed0db8161324dfac078b'
};

export function pinned() {
  const inputs = {};
  for (const [name, expected] of Object.entries(hashes)) {
    const bytes = readFileSync(checkout + name);
    if (digest(bytes) !== expected) throw Error(name + ': expected original ' + revision);
    inputs[name] = name.endsWith('.dat') ? bytes : bytes.toString('utf8');
  }
  return inputs;
}
