import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { shortTarget } from "./ChangeList"
import * as stories from "./ChangeList.stories"

const { Mixed } = composeStories(stories)

describe("ChangeList", () => {
  it("lists every change with its area, now and after values", () => {
    render(<Mixed />)
    expect(screen.getAllByRole("row")).toHaveLength(4)
    expect(screen.getByText("Registry")).toBeTruthy()
    expect(screen.getByText("(not set)")).toBeTruthy()
    expect(screen.getByText("Manual")).toBeTruthy()
  })
  it("shortens long registry paths to their last two parts", () => {
    expect(shortTarget("HKLM\\SYSTEM\\CurrentControlSet\\Control\\Power\\PowerThrottlingOff")).toBe("…\\Power\\PowerThrottlingOff")
    expect(shortTarget("SysMain")).toBe("SysMain")
  })
})
