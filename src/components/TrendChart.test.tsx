import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { TrendChart } from "./TrendChart"

describe("TrendChart", () => {
  it("describes where each line ends and its range for a screen reader", async () => {
    render(<TrendChart label="Temperature" unit="°" data={[{ i: 0, CPU: 50 }, { i: 1, CPU: 62 }, { i: 2, CPU: 58 }]} series={[{ name: "CPU", color: "lathe.5" }]} />)
    expect((await screen.findByRole("img", { name: "Temperature. CPU now 58°, from 50 to 62°." }))).toBeTruthy()
  })
})
