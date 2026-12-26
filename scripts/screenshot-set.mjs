// One screenshot of every screen (1280x720) as the browser preview shows it, saved for testers to compare.
// Every shot must show the "Sample data" label, so nobody mistakes preview numbers for a real PC.
// Usage: npm run dev (another terminal), then npm run screenshot:set. CI uploads the folder as an artifact.
import { chromium } from "playwright-core"
import { mkdirSync, readFileSync } from "node:fs"

const base = process.env.BASE_URL ?? "http://localhost:1420"
const out = process.env.OUT_DIR ?? "screenshot-set"
mkdirSync(out, { recursive: true })

// The screen list comes from the one place that names them, so a new screen is photographed without editing this file.
const nav = readFileSync("src/lib/nav.ts", "utf8")
const ids = [...(nav.match(/export type ScreenId =([^\n]+)/)?.[1].matchAll(/"([a-z]+)"/g) ?? [])].map((m) => m[1])
if (ids.length < 10) throw new Error(`Found only ${ids.length} screens in src/lib/nav.ts; the ScreenId line may have moved.`)

const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH ?? "/usr/bin/google-chrome", args: ["--no-sandbox"] })
const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 })
// Skip the one-time welcome dialog and the first-scan guide so every shot is the screen itself.
await page.addInitScript(() => { localStorage.setItem("pcopti.welcomed", "yes"); localStorage.setItem("pcopti.firstScanStarted", "yes") })
let missing = 0
for (const id of ids) {
  await page.goto(`${base}/#/${id}`)
  // The first load of a cold dev server can take many seconds; the label is the sign the app has drawn.
  const label = page.getByText("Sample data", { exact: true }).first()
  const labelled = await label.waitFor({ state: "visible", timeout: 30000 }).then(() => true, () => false)
  await page.waitForTimeout(1200)
  if (!labelled) { console.log(`FAIL  ${id}: the Sample data label is not visible`); missing++ }
  await page.screenshot({ path: `${out}/${id}.png` })
}
await browser.close()
console.log(`${ids.length} screenshots in ${out}/${missing ? ` (${missing} without the Sample data label)` : ""}`)
if (missing) process.exit(1)
