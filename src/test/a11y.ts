// A small accessibility net that needs no extra package: names for controls, labels for inputs, unique ids,
// references that point somewhere, and headings that do not skip a level. It finds the common gaps, not every one.
const text = (el: Element) => (el.textContent ?? "").replace(/\s+/g, " ").trim()

function nameOf(el: Element, root: Document | Element): string {
  const aria = el.getAttribute("aria-label")?.trim()
  if (aria) return aria
  const by = el.getAttribute("aria-labelledby")
  if (by) { const t = by.split(/\s+/).map((id) => { const n = root.ownerDocument?.getElementById(id) ?? document.getElementById(id); return n ? text(n) : "" }).join(" ").trim(); if (t) return t }
  if (el.getAttribute("title")?.trim()) return el.getAttribute("title")!.trim()
  return text(el)
}

function labelled(el: Element): boolean {
  if (el.getAttribute("aria-label")?.trim() || el.getAttribute("aria-labelledby")) return true
  if (el.id && document.querySelector(`label[for="${CSS.escape(el.id)}"]`)) return true
  if (el.closest("label")) return true
  return !!el.getAttribute("title")?.trim()
}

export function a11yProblems(root: Element): string[] {
  const out: string[] = []
  const tag = (el: Element) => `<${el.tagName.toLowerCase()}${el.getAttribute("role") ? ` role=${el.getAttribute("role")}` : ""}> "${text(el).slice(0, 30)}"`
  const hidden = (el: Element) => !!el.closest("[aria-hidden='true'], [hidden]")

  for (const el of root.querySelectorAll("button, a[href], [role=button], [role=tab], [role=option], [role=menuitem]")) {
    if (!hidden(el) && !nameOf(el, root)) out.push(`No name: ${tag(el)}`)
  }
  for (const el of root.querySelectorAll("input:not([type=hidden]), textarea, select, [role=combobox], [role=slider], [role=switch], [role=checkbox], [role=radio]")) {
    if (!hidden(el) && !labelled(el)) out.push(`No label: ${tag(el)} ${el.getAttribute("name") ?? el.id}`)
  }
  for (const el of root.querySelectorAll("img:not([alt]), [role=img]:not([aria-label]):not([aria-labelledby])")) {
    if (!hidden(el)) out.push(`Picture without a description: ${tag(el)}`)
  }
  const seen = new Set<string>()
  for (const el of root.querySelectorAll("[id]")) {
    if (seen.has(el.id)) out.push(`Duplicate id: ${el.id}`)
    seen.add(el.id)
  }
  for (const attr of ["aria-labelledby", "aria-describedby"]) {
    for (const el of root.querySelectorAll(`[${attr}]`)) {
      for (const id of el.getAttribute(attr)!.split(/\s+/)) if (id && !document.getElementById(id)) out.push(`${attr} points to a missing id (${id}) on ${tag(el)}`)
    }
  }
  let last = 0
  for (const h of root.querySelectorAll("h1, h2, h3, h4, h5, h6")) {
    const level = Number(h.tagName[1])
    if (last && level > last + 1) out.push(`Heading jumps from h${last} to h${level}: "${text(h).slice(0, 30)}"`)
    last = level
  }
  return out
}
