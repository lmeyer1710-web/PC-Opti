import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { VramWatcher } from "./VramWatcher"

describe("VramWatcher", () => {
  it("shows the reading and says it cannot name the program", async () => {
    render(<MantineProvider><VramWatcher /></MantineProvider>)
    expect(await screen.findByText("In use now")).toBeTruthy()
    expect(screen.getByText(/never who is holding it/i)).toBeTruthy()
  })
})
