// Verifies style.md rules on every screen in the running app (computed styles, not source).
import { chromium } from "playwright-core"

const base = process.env.BASE_URL ?? "http://localhost:1420"
const screens = ["overview", "health", "optimizations", "benchmarks", "profiles", "restore", "settings"]
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH ?? "/usr/bin/google-chrome", args: ["--no-sandbox"] })
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } })
let failures = 0
const report = (ok, msg) => { console.log(`${ok ? "PASS" : "FAIL"}  ${msg}`); if (!ok) failures++ }

async function audit(label) {
  return page.evaluate(() => {
    const els = [...document.querySelectorAll("body *")].filter((e) => e.getBoundingClientRect().width > 0)
    const fonts = new Set(), radii = [], shadows = [], gappedGrids = [], notTabular = []
    for (const e of els) {
      const cs = getComputedStyle(e)
      if (e.tagName !== "svg" && !(e instanceof SVGElement)) fonts.add(cs.fontFamily)
      const r = parseFloat(cs.borderTopLeftRadius) + parseFloat(cs.borderTopRightRadius) + parseFloat(cs.borderBottomLeftRadius) + parseFloat(cs.borderBottomRightRadius)
      if (r > 0) { const b = e.getBoundingClientRect(); if (Math.abs(b.width - b.height) > 0.5) radii.push(e.outerHTML.slice(0, 80)) }
      if (cs.boxShadow !== "none" || cs.textShadow !== "none") shadows.push(e.outerHTML.slice(0, 80))
      if ((cs.display === "grid" || cs.display === "flex") && cs.display === "grid" && (parseFloat(cs.columnGap) > 0 || parseFloat(cs.rowGap) > 0)) gappedGrids.push(e.outerHTML.slice(0, 80))
      if (/\d/.test(e.textContent ?? "") && e.children.length === 0 && !cs.fontVariantNumeric.includes("tabular-nums")) notTabular.push(e.outerHTML.slice(0, 80))
    }
    const primaries = [...document.querySelectorAll('[data-variant="primary"]')].filter((e) => !e.closest('[role="dialog"]')).length
    return { fonts: [...fonts], radii, shadows, gappedGrids, notTabular, primaries }
  }).then((r) => ({ label, ...r }))
}

for (const s of screens) {
  await page.goto(`${base}/#/${s}`)
  await page.waitForTimeout(700)
  const r = await audit(s)
  report(r.fonts.length === 1 && r.fonts[0].includes("IBM Plex Sans"), `${s}: one typeface (${r.fonts.join(" | ")})`)
  report(r.radii.length === 0, `${s}: 0px radius except true circles${r.radii.length ? " -> " + r.radii.join(" ; ") : ""}`)
  report(r.shadows.length === 0, `${s}: no shadows${r.shadows.length ? " -> " + r.shadows.join(" ; ") : ""}`)
  report(r.gappedGrids.length === 0, `${s}: no card grids (no gapped grids)${r.gappedGrids.length ? " -> " + r.gappedGrids.join(" ; ") : ""}`)
  report(r.primaries <= 1, `${s}: ${r.primaries} primary button(s) on screen`)
  report(r.notTabular.length === 0, `${s}: tabular numbers on every numeric text${r.notTabular.length ? " -> " + r.notTabular.slice(0, 3).join(" ; ") : ""}`)
}

// Dialog: exactly one primary inside, restore point checked by default.
await page.goto(`${base}/#/optimizations`)
await page.waitForTimeout(500)
await page.getByRole("button", { name: "Apply selected" }).click()
await page.waitForTimeout(300)
const dlg = await page.evaluate(() => {
  const d = document.querySelector('[role="dialog"]')
  return { primaries: d.querySelectorAll('[data-variant="primary"]').length, checked: d.querySelector('[role="checkbox"]').getAttribute("data-state") }
})
report(dlg.primaries === 1, `dialog: ${dlg.primaries} primary button`)
report(dlg.checked === "checked", `dialog: "Create restore point first" is ${dlg.checked} by default`)
await page.keyboard.press("Escape")

// Keyboard focus is a visible violet outline.
for (const s of screens) {
  await page.goto(`${base}/#/${s}`)
  await page.waitForTimeout(400)
  await page.keyboard.press("Tab")
  const f = await page.evaluate(() => { const cs = getComputedStyle(document.activeElement); return { w: cs.outlineWidth, s: cs.outlineStyle, c: cs.outlineColor } })
  report(f.s === "solid" && f.w === "2px" && f.c === "rgb(139, 92, 246)", `${s}: keyboard focus ${f.w} ${f.s} ${f.c}`)
}

await browser.close()
console.log(failures ? `${failures} check(s) failed` : "All checks passed")
process.exit(failures ? 1 : 0)
