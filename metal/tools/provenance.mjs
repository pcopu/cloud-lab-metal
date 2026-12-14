// Source-revision record for a local app bundle, not an attestation.
import { execFileSync } from 'node:child_process';
import { checkout, revision } from './pin.mjs';

export function buildRevision(development = false) {
  const git = (...args)=>execFileSync('git',args,{cwd:checkout,encoding:'utf8'}).trim();
  if (git('status','--porcelain','--untracked-files=normal')) {
    if (!development) throw Error('Use a clean checkout or add --development for a private build.');
    console.warn('Uncommitted changes: recording an unstamped development build.');
    return {commit:'0'.repeat(40),tree:'0'.repeat(40),upstream:revision};
  }
  return {commit:git('rev-parse','HEAD'),tree:git('rev-parse','HEAD^{tree}'),upstream:revision};
}
