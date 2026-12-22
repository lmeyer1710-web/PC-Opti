import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { RestoreLog } from "./RestoreLog"

describe("Restore & log", () => {
  it("names a change after its tweak and keeps the raw path for anything else", async () => {
    render(<RestoreLog />)
    expect(await screen.findByText("Hardware-accelerated GPU scheduling")).toBeTruthy()
    expect(screen.getByText(/Mouse.MouseSpeed/)).toBeTruthy()
  })
})
