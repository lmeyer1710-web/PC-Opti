// Keeps "docs-only pull requests get no CI" safe. ci.yml and windows-installer.yml use a `paths` filter that skips a
// pull request whose changed files are all docs, packaging, screenshots, the licence or other *.md (a `!` pattern
// removes a path, a later plain pattern puts it back). That is only safe while nothing that is built or tested reads
// a skipped file. This fails when
//   1. the two workflows use different `paths` lists, or
//   2. code, config or a workflow names a file the filter skips.
// If it fails, either stop reading that file from code, or add the file to the end of the `paths` list in both workflows.
import { readdirSync, readFileSync, statSync } from "node:fs"
import { join } from "node:path"

const read = (p) => readFileSync(p, "utf8")

function pathsList(file) {
  const m = read(file).match(/^\s+paths:\s*(?:&docs\s*)?\[([^\]]*)\]/m)
  return m ? m[1].split(",").map((x) => x.trim().replace(/^['"]|['"]$/g, "")).filter(Boolean) : []
}

const ci = pathsList(".github/workflows/ci.yml")
const installer = pathsList(".github/workflows/windows-installer.yml")
const problems = []
if (!ci.length) problems.push("ci.yml has no `paths` list (the check cannot tell what is skipped)")
if (JSON.stringify(ci) !== JSON.stringify(installer)) problems.push(`ci.yml and windows-installer.yml use different paths lists:\n  ci.yml: ${ci.join(" ")}\n  installer: ${installer.join(" ")}`)

// GitHub's rule: start with nothing selected; each pattern in order selects (or, with !, deselects) matching files.
const glob = (g) => new RegExp("^" + g.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*\*/g, "\u0000").replace(/\*/g, "[^/]*").replace(/\u0000/g, ".*") + "$")
const rules = ci.map((g) => ({ not: g.startsWith("!"), re: glob(g.replace(/^!/, "")) }))
const runsCi = (file) => rules.reduce((on, r) => (r.re.test(file) ? !r.not : on), false)

// A name written in code: docs/..., packaging/..., screenshots/..., LICENSE or a *.md file.
const token = /[\w./-]*(?:\b(?:docs|packaging|screenshots)\/[\w./-]+|\bLICENSE\b|[\w-]+\.md\b)/g

function walk(dir, out = []) {
  for (const e of readdirSync(dir)) {
    if (["node_modules", "target", "dist", ".git", "fixtures"].includes(e)) continue
    const p = join(dir, e)
    if (statSync(p).isDirectory()) walk(p, out)
    else out.push(p)
  }
  return out
}

const roots = ["src", "src-tauri", "crates", "scripts", ".github/workflows", "index.html", "package.json", "vite.config.ts", "vitest.config.ts"]
const files = roots.flatMap((r) => { try { return statSync(r).isDirectory() ? walk(r) : [r] } catch { return [] } })
const isCode = (f) => /\.(rs|ts|tsx|mjs|js|json|toml|yml|yaml|ps1|html|nsh)$/.test(f) && !f.endsWith("scripts/check-ci-ignored.mjs") && !f.includes("/fixtures/")
for (const f of files.filter(isCode)) {
  read(f).split("\n").forEach((line, i) => {
    const t = line.trim()
    if (t.startsWith("//") || t.startsWith("#") || t.startsWith("*") || t.startsWith("<!--") || /\bpaths:/.test(line) || /grep -qE/.test(line)) return
    const loadsFile = /include_str!|include_bytes!|include!|\?raw|\?url|import\.meta\.glob|readFile|read_to_string|fs::read|File::open|resources|licenseFile|hashFiles|Get-Content|Copy-Item|Join-Path|join\(/.test(line)
    for (const m of line.matchAll(token)) {
      const name = m[0].replace(/^(?:\.\.?\/)+/, "")
      const underDir = /^(?:docs|packaging|screenshots)\//.test(name)
      // A bare file name (README.md, LICENSE) only counts on a line that loads a file; a sentence that mentions one does not.
      // Prose in code comments (a block comment is not caught by the `#`/`//` test) names docs too, so in source files
      // only a line that loads a file counts; config files (json, toml, yml) have no prose, so any mention counts.
      const config = /\.(json|toml|ya?ml)$/.test(f)
      if (!(loadsFile || (config && underDir))) continue
      if (!runsCi(name)) problems.push(`${f}:${i + 1} names ${name}, which pull requests can change without running CI: ${t.slice(0, 120)}`)
    }
  })
}

if (problems.length) { console.error(problems.join("\n")); process.exit(1) }
console.log(`ok: ${ci.length} path rules, nothing built or tested names a skipped file`)
