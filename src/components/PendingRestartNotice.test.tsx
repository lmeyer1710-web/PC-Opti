import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./PendingRestartNotice.stories"

const { Waiting, Unknown, NotWaiting } = composeStories(stories)

describe("PendingRestartNotice", () => {
  it("says restart first and lists why when Windows is waiting", () => {
    render(<Waiting />)
    expect(screen.getByText("Restart first for a fair result")).toBeTruthy()
    expect(screen.getByText("Windows Update is waiting for a restart.")).toBeTruthy()
    expect(screen.queryByRole("button")).toBeNull()
  })
  it("says it could not tell, never that no restart is needed", () => {
    render(<Unknown />)
    expect(screen.getByText("Restart status unknown")).toBeTruthy()
    expect(screen.queryByText(/no restart/i)).toBeNull()
  })
  it("shows nothing when no restart is waiting", () => {
    const { container } = render(<NotWaiting />)
    expect(container.querySelector("[role=alert]")).toBeNull()
  })
  it("shows nothing in the browser, where there is no PC to ask", () => {
    const { container } = render(<PendingRestartNoArg />)
    expect(container.querySelector("[role=alert]")).toBeNull()
  })
})

import { PendingRestartNotice as PendingRestartNoArg } from "./PendingRestartNotice"
