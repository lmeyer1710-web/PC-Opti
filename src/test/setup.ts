// jsdom lacks these browser APIs that Mantine and Recharts use.
window.matchMedia ||= ((query: string) => ({ matches: false, media: query, onchange: null, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {}, dispatchEvent: () => false })) as typeof window.matchMedia
globalThis.ResizeObserver ||= class { observe() {} unobserve() {} disconnect() {} } as unknown as typeof ResizeObserver
Element.prototype.scrollIntoView ||= () => {}

import { afterEach } from "vitest"
import { cleanup } from "@testing-library/react"
afterEach(() => cleanup())
