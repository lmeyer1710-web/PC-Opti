// jsdom lacks these browser APIs that Mantine and Recharts use.
window.matchMedia ||= ((query: string) => ({ matches: false, media: query, onchange: null, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {}, dispatchEvent: () => false })) as typeof window.matchMedia
globalThis.ResizeObserver ||= class { observe() {} unobserve() {} disconnect() {} } as unknown as typeof ResizeObserver
Element.prototype.scrollIntoView ||= () => {}

import { afterEach, beforeEach } from "vitest"
import { cleanup } from "@testing-library/react"
// Animations are off in tests, so no test depends on timing.
beforeEach(() => window.localStorage.setItem("pcopti.motion", "off"))
afterEach(() => cleanup())
