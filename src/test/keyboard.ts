// What a person using only the keyboard needs, checked without a real browser: every control can be reached by
// Tab, the Tab order is the page order (no positive tabindex), nothing hidden from screen readers still takes
// focus, and focus is never made invisible by CSS. It finds the common gaps, not every one.
const NATIVE = "button, a[href], input:not([type=hidden]), select, textarea, summary"
const ROLES = "[role=button], [role=link], [role=tab], [role=menuitem], [role=switch], [role=checkbox], [role=radio], [role=option]"
/** Roles that Mantine and the ARIA patterns move through with arrow keys: one tab stop for the group. */
const ARROW_GROUPS = "[role=tablist], [role=radiogroup], [role=listbox], [role=menu]"

const label = (el: Element) => `<${el.tagName.toLowerCase()}${el.getAttribute("role") ? ` role=${el.getAttribute("role")}` : ""}> "${(el.textContent ?? "").replace(/\s+/g, " ").trim().slice(0, 30)}"`

export function keyboardProblems(root: Element): string[] {
  const out: string[] = []
  const hidden = (el: Element) => !!el.closest("[aria-hidden='true'], [hidden], [inert]")
  const inArrowGroup = (el: Element) => !!el.closest(ARROW_GROUPS)

  for (const el of root.querySelectorAll("[tabindex]")) {
    const n = Number(el.getAttribute("tabindex"))
    if (n > 0) out.push(`Positive tabindex breaks the Tab order: ${label(el)}`)
  }
  for (const el of root.querySelectorAll(ROLES)) {
    if (hidden(el) || el.matches(NATIVE)) continue
    if (!el.hasAttribute("tabindex") && !inArrowGroup(el)) out.push(`Cannot be reached with Tab: ${label(el)}`)
  }
  for (const el of root.querySelectorAll(NATIVE)) {
    if (hidden(el) || (el as HTMLButtonElement).disabled) continue
    if (el.getAttribute("tabindex") === "-1" && !inArrowGroup(el)) out.push(`Skipped by Tab and not part of an arrow-key group: ${label(el)}`)
  }
  for (const el of root.querySelectorAll("[aria-hidden='true']")) {
    const stop = el.querySelector(`${NATIVE}, [tabindex]:not([tabindex='-1'])`)
    if (stop && !(stop as HTMLButtonElement).disabled && stop.getAttribute("tabindex") !== "-1") out.push(`Hidden from screen readers but still takes focus: ${label(stop)}`)
  }
  return out
}

/** Style rules that remove the focus ring without giving one back. `css` is the text of a stylesheet. */
export function focusRingProblems(css: string): string[] {
  const out: string[] = []
  for (const m of css.matchAll(/([^{}]+)\{([^{}]*)\}/g)) {
    const [, selector, body] = m
    if (!/outline\s*:\s*(none|0)\b/.test(body)) continue
    const gives = /box-shadow|border(-color)?\s*:|outline\s*:\s*[^;]*(solid|auto|\dpx)/.test(body)
    if (!gives) out.push(`Focus ring removed with nothing in its place: ${selector.trim().replace(/\s+/g, " ")}`)
  }
  return out
}
