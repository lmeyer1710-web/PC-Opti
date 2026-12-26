import { describe, expect, it } from "vitest"
import { fireEvent, screen } from "@testing-library/react"
import { render } from "@/test/render"
import { HelpScreen } from "@/screens/Help"
import { guides } from "@/lib/help"

describe("HelpScreen", () => {
  it("lists the bundled guides, says they work without a network, and has no primary button", () => {
    const { container } = render(<HelpScreen />)
    expect(screen.getByText(/work without a network/)).toBeTruthy()
    expect(screen.getByRole("button", { name: guides[0].title })).toBeTruthy()
    expect(container.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
  })

  it("opens a guide and goes back to the list", () => {
    render(<HelpScreen />)
    fireEvent.click(screen.getByRole("button", { name: guides[0].title }))
    expect(screen.getByRole("button", { name: "All guides" })).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "All guides" }))
    expect(screen.queryByRole("button", { name: "All guides" })).toBeNull()
  })

  it("searches every guide and says plainly when nothing matches", () => {
    render(<HelpScreen />)
    const box = screen.getByLabelText("Search the guides")
    fireEvent.change(box, { target: { value: "restore" } })
    expect(screen.getAllByRole("button").some((b) => /restore/i.test(b.textContent ?? ""))).toBe(true)
    fireEvent.change(box, { target: { value: "qqqqzzzz" } })
    expect(screen.getByText(/Nothing in the guides matches that/)).toBeTruthy()
  })

  it("never shows a link that leaves the app", () => {
    const { container } = render(<HelpScreen />)
    fireEvent.click(screen.getByRole("button", { name: guides.find((g) => g.id === "faq")?.title ?? guides[0].title }))
    expect(container.querySelectorAll("a[href]").length).toBe(0)
  })
})
