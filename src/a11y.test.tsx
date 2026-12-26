import type { ReactElement } from "react"
import { waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { composeStories } from "@storybook/react-vite"
import { a11yProblems } from "@/test/a11y"
import { render } from "@/test/render"
import { Benchmarks } from "@/screens/Benchmarks"
import { Fans } from "@/screens/Fans"
import { Health } from "@/screens/Health"
import { Optimizations } from "@/screens/Optimizations"
import { Overview } from "@/screens/Overview"
import { Profiles } from "@/screens/Profiles"
import { Radar } from "@/screens/Radar"
import { RestoreLog } from "@/screens/RestoreLog"
import { SettingsScreen } from "@/screens/Settings"
import { Sonar } from "@/screens/Sonar"
import * as deviceStories from "@/components/DeviceInventory.stories"
import * as historyStories from "@/components/TweakHistory.stories"
import * as netStories from "@/components/NetworkLog.stories"

const settle = () => new Promise((r) => setTimeout(r, 400))

describe("every screen names its controls and labels its inputs", () => {
  const screens: [string, () => ReactElement][] = [
    ["Home", () => <Overview />], ["Health check", () => <Health />], ["Optimizations", () => <Optimizations />],
    ["Benchmarks", () => <Benchmarks />], ["Fans", () => <Fans />], ["Wi-Fi radar", () => <Radar />], ["Desk sonar", () => <Sonar />],
    ["Games", () => <Profiles />], ["Restore & log", () => <RestoreLog />], ["Settings", () => <SettingsScreen />],
  ]
  for (const [name, el] of screens) {
    it(name, async () => {
      const { container } = render(el())
      await settle()
      await waitFor(() => expect(container.firstChild).toBeTruthy())
      expect(a11yProblems(container)).toEqual([])
    })
  }
})

describe("the newer sections name their controls too, in every state", () => {
  const groups: Record<string, Record<string, unknown>> = {
    DeviceInventory: composeStories(deviceStories),
    TweakHistory: composeStories(historyStories),
    NetworkLog: composeStories(netStories),
  }
  for (const [name, stories] of Object.entries(groups)) {
    for (const [state, Story] of Object.entries(stories)) {
      it(`${name}: ${state}`, () => {
        const C = Story as () => ReactElement
        const { container } = render(<C />)
        expect(a11yProblems(container)).toEqual([])
      })
    }
  }
})
