// Checks the running app for the tells listed in style.md. Usage: npm run dev, then npm run check:style
import { chromium } from "playwright-core"
import { readFileSync, readdirSync, statSync } from "node:fs"
import { join } from "node:path"

const base = process.env.BASE_URL ?? "http://localhost:1420"
const screens = ["overview", "health", "optimizations", "benchmarks", "fans", "radar", "profiles", "upgrades", "restore", "settings"]
let failed = 0
const check = (ok, msg) => { console.log(`${ok ? "PASS" : "FAIL"}  ${msg}`); if (!ok) failed++ }

// Source rules: stock components only, one theme file, a tiny global stylesheet.
const files = (d) => readdirSync(d).flatMap((f) => (statSync(join(d, f)).isDirectory() ? files(join(d, f)) : [join(d, f)]))
const src = files("src").filter((f) => /\.(tsx?|css)$/.test(f) && !/\.(test|stories)\.tsx$/.test(f))
const css = src.filter((f) => f.endsWith(".css"))
const cssLines = css.map((f) => readFileSync(f, "utf8").split("\n").filter((l) => l.trim() && !l.trim().startsWith("/*")).length).reduce((a, b) => a + b, 0)
check(css.length === 1 && cssLines <= 5, `custom CSS: ${css.length} file(s), ${cssLines} rule line(s) (budget 5)`)
const inline = src.flatMap((f) => (readFileSync(f, "utf8").match(/style=\{\{/g) ?? []).map(() => f))
check(inline.length <= 4, `inline style props: ${inline.length} (budget 4)`)
const hand = src.filter((f) => /<(div|span|button|table|input)\b/.test(readFileSync(f, "utf8")))
check(hand.length === 0, `no hand-built elements where Mantine has a component${hand.length ? ": " + hand.join(", ") : ""}`)
const emoji = src.filter((f) => /\p{Extended_Pictographic}/u.test(readFileSync(f, "utf8").replace(/[°·…→−×✓]/g, "")))
check(emoji.length === 0, `no emoji in the UI${emoji.length ? ": " + emoji.join(", ") : ""}`)
check(!/gradient/i.test(src.map((f) => readFileSync(f, "utf8")).join("")), "no gradients in source")

const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH ?? "/usr/bin/google-chrome", args: ["--no-sandbox"] })
// First run: the welcome dialog shows once, with one primary button.
const first = await browser.newPage({ viewport: { width: 1440, height: 900 } })
await first.goto(`${base}/#/overview`)
await first.getByText("Welcome to Lathe").waitFor({ timeout: 10000 })
check((await first.locator("[role=dialog] .mantine-Button-root:not([data-variant])").count()) === 1, "welcome: one primary button")
await first.close()
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } })
// Every other check runs after the welcome has been seen.
await page.addInitScript(() => {
  window.localStorage.setItem("pcopti.welcomed", "yes")
  // A PC that has started a scan before skips the first-scan page; the "scan: first" state keeps it by asking for it.
  if (!window.sessionStorage.getItem("keepFirstScanPage")) window.localStorage.setItem("pcopti.firstScanStarted", "yes")
})
// The full scan: the screens the scan flow shows on Health check, checked with the same rules.
const scanStates = ["scan: first", "scan: options", "scan: results"]
async function reach(name) {
  if (name === "scan: first") {
    await page.goto(`${base}/#/health`)
    await page.evaluate(() => { window.sessionStorage.setItem("keepFirstScanPage", "yes"); window.localStorage.removeItem("pcopti.firstScanStarted") })
    await page.reload(); await page.waitForTimeout(700)
    await page.getByRole("button", { name: "Full scan", exact: true }).click()
    await page.getByRole("button", { name: "Start the first scan" }).waitFor({ timeout: 10000 })
    await page.waitForTimeout(400)
    // Back to a PC that has scanned before, for the states that follow (a same-page navigation would not run the init script).
    await page.evaluate(() => { window.sessionStorage.removeItem("keepFirstScanPage"); window.localStorage.setItem("pcopti.firstScanStarted", "yes") })
    await page.reload(); await page.waitForTimeout(500)
    return
  }
  if (name === "scan: options") { await page.goto(`${base}/#/health`); await page.waitForTimeout(700); await page.getByRole("button", { name: "Full scan", exact: true }).click(); await page.waitForTimeout(400); return }
  await page.goto(`${base}/#/health`); await page.reload(); await page.waitForTimeout(700)
  await page.getByRole("button", { name: "Full scan", exact: true }).click()
  await page.getByRole("button", { name: "Start full scan" }).click()
  await page.getByRole("button", { name: "Send" }).click({ timeout: 15000 })
  await page.getByRole("button", { name: "Scan again" }).waitFor({ timeout: 15000 })
  await page.waitForTimeout(400)
}
for (const s of [...screens, ...scanStates, "restore: timeline"]) {
  if (s === "restore: timeline") { await page.goto(`${base}/#/restore`); await page.waitForTimeout(600); await page.getByRole("tab", { name: "Timeline" }).click(); await page.waitForTimeout(900) }
  else if (s.startsWith("scan:")) await reach(s); else { await page.goto(`${base}/#/${s}`); await page.waitForTimeout(900) }
  const r = await page.evaluate(() => {
    const els = [...document.querySelectorAll("body *")].filter((e) => e.getClientRects().length)
    const cs = (e) => getComputedStyle(e)
    const text = els.filter((e) => [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim()))
    const fonts = new Set(text.map((e) => cs(e).fontFamily.split(",")[0].replace(/["']/g, "").trim()))
    const upper = text.filter((e) => cs(e).textTransform === "uppercase").map((e) => e.textContent.trim().slice(0, 30))
    const spaced = text.filter((e) => parseFloat(cs(e).letterSpacing) > 0.6).map((e) => e.textContent.trim().slice(0, 30))
    // The colour swatch's transparency checkerboard sits under an opaque colour; it never shows.
    const gradients = els.filter((e) => cs(e).backgroundImage.includes("gradient") && !e.className.toString().includes("ColorSwatch-alphaOverlay")).length
    const shadows = els.filter((e) => cs(e).boxShadow !== "none" && !e.closest("[role=dialog],[role=menu],[role=listbox],.mantine-Popover-dropdown,.mantine-Notification-root,.mantine-ChartTooltip-tooltip,.mantine-SegmentedControl-root,.mantine-Switch-root")).map((e) => e.className.toString().slice(0, 40))
    const rounded = els.filter((e) => { const rad = parseFloat(cs(e).borderTopLeftRadius); const b = e.getBoundingClientRect(); return rad > 8 && rad < Math.min(b.width, b.height) / 2 - 1 }).map((e) => e.className.toString().slice(0, 40))
    const primaries = [...document.querySelectorAll("main .mantine-Button-root:not([data-variant])")].length
    const digits = text.filter((e) => /\d/.test(e.textContent) && !cs(e).fontVariantNumeric.includes("tabular-nums")).length
    return { fonts: [...fonts], upper, spaced, gradients, shadows, rounded, primaries, digits }
  })
  // IBM Plex Sans for text; JetBrains Mono only for the wordmark and large numbers.
  check(r.fonts.includes("IBM Plex Sans") && r.fonts.every((f) => f === "IBM Plex Sans" || f === "JetBrains Mono"), `${s}: only the two Lathe typefaces (${r.fonts.join(", ")})`)
  check(r.upper.length === 0, `${s}: no all-caps eyebrows${r.upper.length ? ": " + r.upper.join(" | ") : ""}`)
  check(r.spaced.length === 0, `${s}: no letter-spaced labels${r.spaced.length ? ": " + r.spaced.join(" | ") : ""}`)
  check(r.gradients === 0, `${s}: no gradients`)
  check(r.shadows.length === 0, `${s}: shadows only on overlays${r.shadows.length ? ": " + r.shadows.join(" | ") : ""}`)
  check(r.rounded.length === 0, `${s}: radius at most 8px except pills and circles${r.rounded.length ? ": " + r.rounded.join(" | ") : ""}`)
  check(r.primaries <= 1, `${s}: ${r.primaries} primary button(s)`)
  check(r.digits === 0, `${s}: tabular figures on every number`)
}
// The support report preview, from the scan results.
await reach("scan: results")
await page.getByText("Support report", { exact: true }).click()
await page.getByLabel("Support report text").waitFor()
check((await page.locator("[role=dialog] .mantine-Button-root:not([data-variant])").count()) === 1, "support report: one primary button")
await page.keyboard.press("Escape")
// The game upgrade preview drawer: one primary button.
await page.goto(`${base}/#/profiles`)
await page.waitForTimeout(600)
await page.getByRole("button", { name: "Preview" }).click()
await page.locator("[role=dialog]").first().waitFor()
await page.waitForTimeout(400)
check((await page.locator("[role=dialog] .mantine-Button-root:not([data-variant])").count()) === 1, "upgrade preview: one primary button")
await page.keyboard.press("Escape")
await page.goto(`${base}/#/optimizations`)
await page.waitForTimeout(600)
await page.getByRole("button", { name: /Select the \d+ recommended/ }).click()
await page.getByRole("button", { name: /Apply \d+ selected/ }).click()
await page.waitForTimeout(400)
check(await page.getByLabel("Create restore point first").isChecked(), "dialog: 'Create restore point first' is checked by default")
check((await page.locator("[role=dialog] .mantine-Button-root:not([data-variant])").count()) === 1, "dialog: one primary button")
// The Startup view: no primary button, and the switch-off dialog has one.
await page.keyboard.press("Escape")
await page.goto(`${base}/#/optimizations`)
await page.waitForTimeout(600)
await page.getByText("Startup", { exact: true }).click()
await page.getByLabel("Discord starts with Windows").waitFor()
check((await page.locator(".mantine-Button-root:not([data-variant])").count()) === 0, "startup: no primary button")
await page.getByLabel("Discord starts with Windows").click()
await page.getByText("Switch off Discord at startup").waitFor()
check((await page.locator("[role=dialog] .mantine-Button-root:not([data-variant])").count()) === 1, "startup dialog: one primary button")
// Drive latency: no primary button, and the clear dialog has one.
await page.keyboard.press("Escape")
await page.goto(`${base}/#/benchmarks`)
await page.waitForTimeout(600)
await page.getByText("Drive latency", { exact: true }).click()
await page.getByText("Slowest moments").waitFor()
check((await page.locator(".mantine-Button-root:not([data-variant])").count()) === 0, "drive latency: no primary button")
// PC speed test: one primary button (Run test).
await page.keyboard.press("Escape")
await page.goto(`${base}/#/benchmarks`)
await page.waitForTimeout(600)
await page.getByText("PC speed", { exact: true }).click()
await page.getByText("Processor, one core", { exact: true }).waitFor()
check((await page.locator("main .mantine-Button-root:not([data-variant])").count()) === 1, "pc speed: one primary button")
await browser.close()
console.log(failed ? `${failed} check(s) failed` : "All checks passed")
process.exit(failed ? 1 : 0)
