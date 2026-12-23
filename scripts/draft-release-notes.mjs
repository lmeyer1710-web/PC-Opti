// Lists the pull requests merged since the latest published release, as a starting point for the release notes.
// It only collects titles; a person (or the release engineer) still writes the honest wording and marks what has no screen.
// Run: node scripts/draft-release-notes.mjs [--since 2026-12-23T12:51:13Z] [--repo owner/name]
// Needs the GitHub CLI (`gh`) signed in or with GH_TOKEN set.
import { execFileSync } from 'node:child_process';

const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i > -1 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
};
const gh = (...a) => JSON.parse(execFileSync('gh', a, { encoding: 'utf8' }));

const repo = arg('--repo', 'lmeyer1710-web/PC-Opti');
let since = arg('--since', '');
let from = since;
if (!since) {
  // `releases/latest` skips pre-releases, and every Lathe release is one, so take the newest published release.
  const newest = gh('api', `repos/${repo}/releases?per_page=5`).filter((r) => !r.draft)[0];
  if (!newest) throw new Error('no published release found; pass --since');
  since = newest.published_at;
  from = `${newest.tag_name} (${since})`;
}

const items = gh('api', '-X', 'GET', 'search/issues', '-f', `q=repo:${repo} is:pr is:merged merged:>${since}`, '-f', 'per_page=100').items;
items.sort((a, b) => a.number - b.number);

console.log(`# Merged since ${from}: ${items.length} pull requests\n`);
console.log('| PR | Title | On screen? |\n|---|---|---|');
for (const p of items) console.log(`| #${p.number} | ${p.title.replace(/\|/g, '\\|')} | decide: screen or no screen |`);
console.log('\nWrite one honest line per user-visible change. Mark anything without its own screen as "no screen yet". No speed or frame-rate claims.');
