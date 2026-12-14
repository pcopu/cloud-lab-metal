// The reference is a separate local input, never vendored in this branch.
import { createHash } from 'node:crypto';
import { constants, closeSync, fstatSync, lstatSync, openSync, readFileSync, realpathSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const checkout = fileURLToPath(new URL('../../', import.meta.url));
export const revision = 'f248776f42401642afb877dee238faee870b957b';
export const digest = data => createHash('sha256').update(data).digest('hex');

const files = {
  'engine/bake.glsl': [1853, '6e0b590d9b6d2e8bf57136c181f74f9713e986102002359e97745f2bbb474664'],
  'engine/trace.glsl': [13979, 'b78feb527265801d4d80bbf2732fb29e49585f0db8eed5e709e70214455f89e8'],
  'engine/volume.glsl': [3563, '6bf09f322b67f9938b369b2bbc2e9567760dd12320c0757053665726cfd8e118'],
  'engine/forms.mjs': [6990, '395934c257a05ff246917c9ab91331f36b72d01ebc9496fa394f1a6dbf1d3acb'],
  'engine/index.mjs': [11109, 'ca2908ae0eea346f63bab7cbd4ea944aa88b4777600b91e92b0c807defd97ca4'],
  'engine/library.mjs': [4113, '232e54cb2cf0653811fe44a60c3dcf185ee22a4dcadb1995159beaf96c5ae250'],
  'engine/samples.mjs': [5636, 'cf0d45827e49fe2d4c888c0553c88168e74c56baa6273e9f5c6734b674264b83'],
  'engine/cells.dat': [3538944, '1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf'],
  'examples/camera.mjs': [5708, '6a5028845ce95653258b9f6b16bbc3c7442a69a97c50a783f48604cc0dab405a'],
  'examples/experiences.mjs': [2010, 'daccee1b5a2a2e4821dc64f4fb634d417ce7ca4cfb79704dc9aa9a56f6836940']
};

export function pinned(reference = process.env.CLOUDLAB_REFERENCE) {
  if (!reference) throw Error('Set CLOUDLAB_REFERENCE to a separate local checkout of Lovis Odin’s Cloud Lab at ' + revision);
  const root = realpathSync(reference);
  for (const directory of ['engine','examples']) {
    if (!lstatSync(join(root,directory)).isDirectory()) {
      throw Error('Expected a regular reference directory: ' + directory);
    }
  }
  const inputs = {};
  for (const [name,[length,expected]] of Object.entries(files)) {
    const path = join(root,name);
    const fd = openSync(path,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const info = fstatSync(fd);
      if (!info.isFile() || info.size !== length) throw Error(name + ': wrong type or size');
      const bytes = readFileSync(fd);
      if (bytes.length !== length || digest(bytes) !== expected) {
        throw Error(name + ': expected original ' + revision);
      }
      inputs[name] = name.endsWith('.dat') ? bytes : bytes.toString('utf8');
    } finally { closeSync(fd); }
  }
  return inputs;
}
