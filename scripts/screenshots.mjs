// Screenshots every screen at 1440x900 and 1280x720 with Playwright (system Chrome).
// Usage: npm run dev (in another terminal), then npm run screenshots [suffix]
import { chromium } from "playwright-core"
import { mkdirSync } from "node:fs"

const base = process.env.BASE_URL ?? "http://localhost:1420"
const suffix = process.argv[2] ? `-${process.argv[2]}` : ""
const screens = ["overview", "health", "optimizations", "benchmarks", "profiles", "restore", "settings"]
const sizes = [[1440, 900], [1280, 720]]
mkdirSync("screenshots", { recursive: true })

const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH ?? "/usr/bin/google-chrome", args: ["--no-sandbox"] })
for (const [w, h] of sizes) {
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 })
  for (const s of screens) {
    await page.goto(`${base}/#/${s}`)
    await page.waitForTimeout(1200)
    await page.screenshot({ path: `screenshots/${s}-${w}x${h}${suffix}.png` })
  }
  // The registry confirmation dialog and keyboard focus, at each size.
  await page.goto(`${base}/#/optimizations`)
  await page.waitForTimeout(600)
  await page.getByRole("button", { name: "Apply selected" }).click()
  await page.waitForTimeout(400)
  await page.screenshot({ path: `screenshots/apply-dialog-${w}x${h}${suffix}.png` })
  await page.keyboard.press("Escape")
  // Exact changes expanded inline, and a score factor opening its Health finding.
  await page.locator("button[aria-expanded]").first().click()
  await page.waitForTimeout(300)
  await page.screenshot({ path: `screenshots/optimizations-expanded-${w}x${h}${suffix}.png` })
  await page.goto(`${base}/#/overview`)
  await page.waitForTimeout(800)
  await page.locator('button[title$="open in Health"]').first().click()
  await page.waitForTimeout(800)
  await page.screenshot({ path: `screenshots/health-from-score-${w}x${h}${suffix}.png` })
  await page.goto(`${base}/#/settings`)
  await page.waitForTimeout(500)
  await page.keyboard.press("Tab")
  await page.keyboard.press("Tab")
  await page.keyboard.press("Tab")
  await page.screenshot({ path: `screenshots/focus-${w}x${h}${suffix}.png` })
  await page.close()
}
await browser.close()
console.log("screenshots written")
