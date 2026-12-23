import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { FramePacing } from "./FramePacing"

describe("FramePacing", () => {
  it("shows the reference frame times and the honest limit", () => {
    render(<MantineProvider><FramePacing /></MantineProvider>)
    expect(screen.getByText("16.67 ms")).toBeTruthy()
    expect(screen.getByText("6.94 ms")).toBeTruthy()
    expect(screen.getByText("4.17 ms")).toBeTruthy()
    expect(screen.getByText(/cannot prove that a refresh was skipped/i)).toBeTruthy()
  })
  it("offers the full screen pattern", () => {
    render(<MantineProvider><FramePacing /></MantineProvider>)
    expect(screen.getByRole("button", { name: /full screen pattern/i })).toBeTruthy()
  })
})
