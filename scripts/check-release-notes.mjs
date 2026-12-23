// Fails when the version in the release notes (release.yml) differs from the version in the files a bump changes.
// Run: node scripts/check-release-notes.mjs
import { readFileSync } from 'node:fs';

const read = (p) => readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');
const versions = new Map();
versions.set('package.json', JSON.parse(read('package.json')).version);
versions.set('src-tauri/tauri.conf.json', JSON.parse(read('src-tauri/tauri.conf.json')).version);
for (const p of ['src-tauri/Cargo.toml', 'crates/pcopti-ai/Cargo.toml', 'crates/pcopti-core/Cargo.toml', 'crates/pcopti-win/Cargo.toml']) {
  const m = read(p).match(/^version\s*=\s*"([^"]+)"/m);
  versions.set(p, m ? m[1] : '(none)');
}

const problems = [];
const expected = versions.get('package.json');
for (const [file, v] of versions) if (v !== expected) problems.push(`${file} is ${v}, package.json is ${expected}`);

const notes = [...read('.github/workflows/release.yml').matchAll(/\*\*Lathe v(\d+\.\d+\.\d+[^\s*]*) /g)].map((m) => m[1]);
if (notes.length !== 1) problems.push(`release.yml should have exactly one "**Lathe vX.Y.Z" heading in the release body, found ${notes.length}`);
else if (notes[0] !== expected) problems.push(`release.yml notes say v${notes[0]} but the version files say ${expected}`);

if (problems.length) {
  console.error('Release notes and version files disagree:\n- ' + problems.join('\n- '));
  process.exit(1);
}
console.log(`Release notes and all version files agree on ${expected}`);
