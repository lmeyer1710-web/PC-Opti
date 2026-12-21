// Screenshots every screen at 1440x900 and 1280x720 with Playwright (system Chrome).
// Usage: npm run dev (in another terminal), then npm run screenshots [suffix]
import { chromium } from "playwright-core"
import { mkdirSync } from "node:fs"

const base = process.env.BASE_URL ?? "http://localhost:1420"
const suffix = process.argv[2] ? `-${process.argv[2]}` : ""
const screens = ["overview", "health", "optimizations", "benchmarks", "fans", "profiles", "restore", "settings"]
const sizes = [[1440, 900], [1280, 720]]
const out = process.env.OUT_DIR ?? "screenshots"
mkdirSync(out, { recursive: true })
const shot = (page, name, w, h) => page.screenshot({ path: `${out}/${name}-${w}x${h}${suffix}.png` })

const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH ?? "/usr/bin/google-chrome", args: ["--no-sandbox"] })
for (const [w, h] of sizes) {
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 })
  for (const s of screens) {
    await page.goto(`${base}/#/${s}`)
    await page.waitForTimeout(1200)
    await shot(page, s, w, h)
  }
  // The confirmation dialog for registry changes, and a row opened to its exact changes.
  await page.goto(`${base}/#/optimizations`)
  await page.waitForTimeout(600)
  await page.getByRole("button", { name: /Select the \d+ recommended/ }).click()
  await page.getByRole("button", { name: /Apply \d+ selected/ }).click()
  await page.waitForTimeout(500)
  await shot(page, "apply-dialog", w, h)
  await page.keyboard.press("Escape")
  await page.waitForTimeout(300)
  await page.locator("button[aria-expanded]").nth(1).click()
  await page.waitForTimeout(300)
  await shot(page, "optimizations-expanded", w, h)
  // Overview's main action lands on the finding it names.
  await page.goto(`${base}/#/overview`)
  await page.waitForTimeout(800)
  await page.getByRole("button", { name: "Where points are lost" }).click()
  await page.waitForTimeout(400)
  await shot(page, "overview-breakdown", w, h)
  await page.getByRole("button", { name: "Fix in Health check" }).click()
  await page.waitForTimeout(800)
  await shot(page, "health-from-score", w, h)
  // Keyboard focus.
  await page.goto(`${base}/#/settings`)
  await page.waitForTimeout(500)
  for (let i = 0; i < 9; i++) await page.keyboard.press("Tab")
  await shot(page, "focus", w, h)
  await page.close()
}
await browser.close()
console.log("screenshots written")
