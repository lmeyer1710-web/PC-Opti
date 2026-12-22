import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { App } from "./App"

describe("App navigation", () => {
  it("lists every screen as a real link, so the keyboard can reach it", async () => {
    window.localStorage.setItem("pcopti.welcomed", "yes")
    window.location.hash = "#/overview"
    render(<App />)
    const nav = await screen.findByRole("link", { name: "Health check" })
    expect(nav.getAttribute("href")).toBe("#/health")
    expect(screen.getByRole("link", { name: "Overview" }).getAttribute("aria-current")).toBe("page")
    expect(screen.getAllByRole("link").length).toBeGreaterThanOrEqual(8)
  })
})
