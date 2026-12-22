import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { PreviewNotice } from "./PreviewNotice"

describe("PreviewNotice", () => {
  it("says the scan only reads", () => {
    render(<PreviewNotice />)
    expect(screen.getByText(/Preview\. This scan only reads your PC/)).toBeTruthy()
    expect(screen.getByText(/doesn't change anything yet/)).toBeTruthy()
  })
})
