import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./Severity.stories"

const { Severities, Risks } = composeStories(stories)

describe("Severity and risk badges", () => {
  it("uses plain sentence-case words", () => {
    render(<Severities />)
    for (const w of ["Problem", "Worth fixing", "Optional", "OK"]) expect(screen.getByText(w)).toBeTruthy()
  })
  it("says nothing for low risk", () => {
    render(<Risks />)
    expect(screen.queryByText(/low/i)).toBeNull()
    expect(screen.getByText("Medium risk")).toBeTruthy()
    expect(screen.getByText("High risk")).toBeTruthy()
  })
})
