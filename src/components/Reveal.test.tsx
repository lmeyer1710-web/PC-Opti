import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { getMotionSetting, setMotionSetting } from "@/lib/motion"
import { SettingsScreen } from "@/screens/Settings"
import * as stories from "./Reveal.stories"
import { Reveal } from "./Reveal"

const { Default, Staggered } = composeStories(stories)

describe("Reveal", () => {
  it("shows its content at once when animations are off", () => {
    render(<Default />)
    expect(screen.getByText("Content that fades in")).toBeTruthy()
  })
  it("does not hold a late list item back when animations are off", () => {
    render(<Staggered />)
    expect(screen.getByText("The fifth item in a list")).toBeTruthy()
  })
})

describe("Animations setting", () => {
  it("is off in tests and can be switched from Settings", async () => {
    expect(getMotionSetting()).toBe(false)
    render(<SettingsScreen />)
    const sw = await screen.findByLabelText("Animations")
    fireEvent.click(sw)
    expect(getMotionSetting()).toBe(true)
    setMotionSetting(false)
  })
})

describe("Reveal with a row", () => {
  it("passes no animation styles when animations are off", () => {
    let got: object | null = null
    render(<Reveal>{(st) => { got = st; return <span>row</span> }}</Reveal>)
    expect(got).toEqual({})
  })
})

describe("Reveal with animations on", () => {
  it("still renders its content in the wrapper", async () => {
    setMotionSetting(true)
    try {
      render(<Default />)
      expect(await screen.findByText("Content that fades in")).toBeTruthy()
    } finally { setMotionSetting(false) }
  })
})

describe("Reveal in a long list", () => {
  it("passes no animation styles to rows past the first dozen, even with animations on", () => {
    setMotionSetting(true)
    try {
      let late: object | null = null
      render(<Reveal index={40}>{(st) => { late = st; return <span>late row</span> }}</Reveal>)
      expect(late).toEqual({})
      expect(screen.getByText("late row")).toBeTruthy()
    } finally { setMotionSetting(false) }
  })
})

