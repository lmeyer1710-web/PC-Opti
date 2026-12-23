import { describe, expect, it } from "vitest"
import { fireEvent, render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { MouseTest } from "./MouseTest"

const wrap = () => render(<MantineProvider><MouseTest /></MantineProvider>)

describe("MouseTest", () => {
  it("starts with an invitation and no numbers", () => {
    wrap()
    expect(screen.getAllByText(/move your mouse over the box/i).length).toBeGreaterThan(0)
    expect(screen.getByText(/can't tell you/i)).toBeTruthy()
  })

  it("only counts a mouse, not a pen or touch", () => {
    wrap()
    const box = screen.getByLabelText("Move the mouse here")
    fireEvent.pointerMove(box, { pointerType: "touch" })
    expect(screen.getAllByText(/move your mouse over the box/i).length).toBeGreaterThan(0)
  })
})
