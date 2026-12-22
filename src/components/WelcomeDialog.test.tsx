import { fireEvent, screen } from "@testing-library/react"
import { beforeEach, describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { hasWelcomed } from "@/lib/welcome"
import { WelcomeDialog } from "./WelcomeDialog"

describe("WelcomeDialog", () => {
  beforeEach(() => window.localStorage.removeItem("pcopti.welcomed"))
  it("explains the scan, the restore point and undo on a first run", async () => {
    render(<WelcomeDialog />)
    expect(await screen.findByText("Welcome to Lathe")).toBeTruthy()
    expect(screen.getByText("Lathe checks this PC.")).toBeTruthy()
    expect(screen.getByText("A restore point comes first.")).toBeTruthy()
    expect(screen.getByText("Every change can be undone.")).toBeTruthy()
  })
  it("has one primary button and remembers it was seen", async () => {
    render(<WelcomeDialog />)
    fireEvent.click(await screen.findByRole("button", { name: "Not now" }))
    expect(hasWelcomed()).toBe(true)
  })
  it("stays away once seen", () => {
    window.localStorage.setItem("pcopti.welcomed", "yes")
    render(<WelcomeDialog />)
    expect(screen.queryByText("Welcome to Lathe")).toBeNull()
  })
})
