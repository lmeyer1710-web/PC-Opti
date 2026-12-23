import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { Monitors } from "./Monitors"

describe("Monitors", () => {
  it("labels the browser's made-up monitor and shows what it lists next to what runs", async () => {
    render(<MantineProvider><Monitors /></MantineProvider>)
    expect(await screen.findByText(/Sample monitor, not yours/i)).toBeTruthy()
    expect(await screen.findByText("Fastest it lists here")).toBeTruthy()
    expect(screen.getByText(/lists up to 144 Hz/i)).toBeTruthy()
    expect(screen.getByText(/place to look, not a diagnosis/i)).toBeTruthy()
  })
})
