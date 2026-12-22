import { describe, expect, it } from "vitest"
import { screen } from "@testing-library/react"
import { Modal } from "@mantine/core"
import { render } from "@/test/render"

describe("theme", () => {
  it("gives every dialog's close button a name a screen reader can read", () => {
    render(<Modal opened onClose={() => {}} title="Example">Body</Modal>)
    expect(screen.getByRole("button", { name: "Close" })).toBeTruthy()
  })
})
