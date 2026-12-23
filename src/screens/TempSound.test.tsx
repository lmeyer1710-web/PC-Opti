import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { TempSound } from "./TempSound"

describe("TempSound", () => {
  it("is off until started and says it is not an alarm", () => {
    render(<MantineProvider><TempSound /></MantineProvider>)
    expect(screen.getByRole("button", { name: "Start" })).toBeTruthy()
    expect(screen.getByText(/not a safety alarm/i)).toBeTruthy()
  })
})
