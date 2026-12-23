// Bundle size budget: run after `npm run build`. The app's first load is the main script and the main stylesheet
// (everything else, charts and screens, loads when it is opened), so those two are what must stay small. The
// limits sit 20% above the baselines: a change that crosses them has to say why, or split a chunk.
// Sizes are gzip, as served. Block City (stress.html) is its own page and has its own, larger budget.
import { readdirSync, readFileSync, appendFileSync } from "node:fs"
import { gzipSync } from "node:zlib"
import { join } from "node:path"

const dir = "dist/assets"
// Baselines and the 20% tolerance live in perf-budget.json (one place for every perf number).
const budget = JSON.parse(readFileSync("perf-budget.json", "utf8"))
const BUDGET_KB = Object.fromEntries(Object.entries(budget.bundleKb).map(([k, v]) => [k, Math.round(v * (1 + budget.tolerance) * 10) / 10]))

const files = readdirSync(dir)
const rows = []
let failed = false
for (const [pattern, limit] of Object.entries(BUDGET_KB)) {
  const re = new RegExp("^" + pattern.replace(/[.]/g, "\\.").replace("*", "[^.]+") + "$")
  const hits = files.filter((f) => re.test(f))
  if (hits.length !== 1) { console.error(`Expected one file matching ${pattern} in ${dir}, found ${hits.length}`); failed = true; continue }
  const kb = gzipSync(readFileSync(join(dir, hits[0]))).length / 1024
  const over = kb > limit
  if (over) failed = true
  rows.push(`${over ? "OVER " : "ok   "} ${hits[0]}: ${kb.toFixed(1)} kB gzip (budget ${limit} kB)`)
}
console.log(rows.join("\n"))
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, "### Bundle size\n```\n" + rows.join("\n") + "\n```\n")
if (failed) { console.error("Bundle budget exceeded."); process.exit(1) }
