// Capture *behavior* of the pinned engine, before running the independent Swift replay.
// The source inputs are checked before dynamic import and the captured bytes stay local.
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { revision, pinned, digest } from './pin.mjs';

import { observePassage } from './passage.mjs';
const source = pinned();
const noise = source['engine/cells.dat'];
const { clouds, lighting, scene, frame } = await import('../../engine/index.mjs');
const { buildForm } = await import('../../engine/forms.mjs');
const { Camera, flight, aim } = await import('../../examples/camera.mjs');
const { recipe, experiences } = await import('../../examples/experiences.mjs');
const dir = process.argv[2] || '.parity/reference';
mkdirSync(dir, { recursive: true });
const json = (name, data) => writeFileSync(join(dir, name), JSON.stringify(data) + '\n');

const request = {
  revision, families: Object.keys(clouds), lights: Object.keys(lighting),
  routes: Object.keys(experiences), seeds: [0, 18, 19, 4294967295, -1],
  aspects: [16 / 9, 9 / 16, 1], times: [-.001, 0, .12, 4.5, 13.25, 27, 53.999, 54, 108.5],
  pixels: [[0,0],[1,0],[.5,.5],[0,1],[1,1]]
};
assert.equal(request.families.length, 8);
assert.equal(request.lights.length, 7);
assert.equal(request.routes.length, 6);
json('request.json', request);
const fixtures = { revision, noise: digest(noise), forms: [], scenes: [], frames: [], flights: [], motions: [] };
for (const cloud of request.families) {
  for (const input of request.seeds) {
    const { seed } = scene({cloud, seed: input});
    const { data, offset, lobes } = buildForm(cloud, seed);
    const filename = cloud + '-' + input;
    assert.equal(data.byteLength, 1003520);
    assert.equal(lobes.byteLength % 28, 0);
    if (cloud === 'cumulus' && input === 18) {
      assert.equal(lobes.byteLength, 225 * 28);
      assert.equal(digest(data), 'fcca218d91ffe13df0048a9dbff10edd98c67c6c859945461f86d3b73a5c59ca');
    }
    writeFileSync(join(dir, filename + '.r8'), data);
    writeFileSync(join(dir, filename + '.f32'), lobes);
    fixtures.forms.push({ filename, seed, offset });
  }
  for (const light of request.lights) fixtures.scenes.push(scene({cloud, lighting: light}));
  for (const aspect of request.aspects) {
    const view = frame(cloud, aspect);
    fixtures.frames.push({ view, aims: request.pixels.map(([u,v]) => aim(view,u,v,aspect)) });
    for (const time of request.times) fixtures.flights.push(flight(cloud, time, aspect));
  }
}
fixtures.scenes.push(scene({cloud:'unknown', lighting:'unknown', seed:-42.75}),
  scene({lighting:'storm', bearing:0, elevation:-8, seed:4294967297}));
for (const route of request.routes) {
  const state = recipe(route);
  for (const aspect of request.aspects) {
    const rig = new Camera(state.cloud, aspect);
    const observations = [];
    const snap = () => observations.push(structuredClone({
      view:rig.view, guided:rig.guided, elapsed:rig.elapsed, mode:rig.mode, pristine:rig.pristine
    }));
    snap();
    rig.resize(1/aspect); snap();
    rig.setMode('fly', route);
    for (const time of request.times) { rig.seek(time); snap(); }
    rig.tick(.07,new Set(),false); snap();
    rig.tick(.09,new Set(),true); snap();
    rig.rotate(.14,.32); snap();
    rig.tick(.06,new Set(['w','a','e','shift']),true); snap();
    rig.resize(aspect); snap();
    rig.setMode('orbit'); rig.rotate(-.13,-.04); snap();
    rig.fly(.25); snap();
    rig.reset(); snap();
    fixtures.motions.push({state, observations});
  }
}
fixtures.passages = [];
for (const reduced of [false,true]) fixtures.passages.push(
  await observePassage(source['examples/index.html'],Camera,recipe,reduced));
json('host.json', fixtures);
console.log('Pinned', revision, 'noise', fixtures.noise);
for (const key of Object.keys(fixtures)) if (Array.isArray(fixtures[key])) console.log(key,fixtures[key].length);
