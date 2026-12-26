// A rule id must appear in all four places the scan reads it from: the severity table, the evidence-tier table, the
// advice table and the report text. The Rust tests check this too, but only when the whole Windows build has run
// and only against the tree they were started on. This check takes seconds, so a PR whose rule list disagrees with
// main (a merge-order race) turns red on the PR itself.
// Run: node scripts/check-rule-tables.mjs
import { readFileSync } from 'node:fs';

const src = (f) => readFileSync(new URL(`../crates/pcopti-core/src/scan/${f}`, import.meta.url), 'utf8');
const ids = (text, re) => new Set([...text.matchAll(re)].map((m) => m[1]));

const tableBlock = (text) => text.split('pub const TABLE')[1]?.split('\n];')[0] ?? '';
const sets = {
  'severity.rs (severity)': ids(tableBlock(src('severity.rs')), /^\s*\("([a-z0-9.-]+)",\s*"/gm),
  'evidence.rs (evidence tier)': ids(tableBlock(src('evidence.rs')), /^\s*\("([a-z0-9.-]+)",\s*"/gm),
  'advice.rs (advice row)': ids(src('advice.rs'), /Advice \{ rule: "([a-z0-9.-]+)"/g),
  'view.rs (report text)': ids((src('view.rs').split('fn rule_text')[1] ?? '').split('\n}\n')[0], /^\s*"([a-z0-9.-]+)" => \("/gm),
};

const all = new Set(Object.values(sets).flatMap((s) => [...s]));
const problems = [];
for (const [name, set] of Object.entries(sets)) {
  if (set.size === 0) problems.push(`${name}: found no rules at all (did the file layout change? update this script)`);
  for (const id of [...all].sort()) if (!set.has(id)) problems.push(`rule "${id}" has no entry in ${name}`);
}
if (problems.length) {
  console.error('Rule tables disagree:\n- ' + problems.join('\n- '));
  process.exit(1);
}
console.log(`All ${all.size} rules appear in the severity, evidence, advice and report-text tables`);
