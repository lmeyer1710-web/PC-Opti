import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ConflictNotice.stories"

const { Fans, ModManager, Nothing, Browser } = composeStories(stories)

describe("ConflictNotice", () => {
  it("names the program that may control the same fans, and offers no button that closes it", () => {
    render(<Fans />)
    expect(screen.getByText("Another program may control your fans")).toBeTruthy()
    expect(screen.getByText(/iCUE is running/)).toBeTruthy()
    expect(screen.queryByRole("button")).toBeNull()
  })
  it("says to close the mod manager first, and that Lathe never touches mod folders", () => {
    render(<ModManager />)
    expect(screen.getByText("A mod manager is running")).toBeTruthy()
    expect(screen.getByText(/Lathe never touches mod folders/)).toBeTruthy()
  })
  it("shows nothing when no known program is running", () => {
    const { container } = render(<Nothing />)
    expect(container.querySelector("[role=alert]")).toBeNull()
  })
  it("shows nothing in the browser, where there is no PC to ask", () => {
    const { container } = render(<Browser />)
    expect(container.querySelector("[role=alert]")).toBeNull()
  })
})
