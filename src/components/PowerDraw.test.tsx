import { fireEvent, screen } from "@testing-library/react"
import { beforeEach, describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { PowerDraw } from "./PowerDraw"

beforeEach(() => window.localStorage.clear())
const samples = [{ gpuPowerW: 180 }, { gpuPowerW: 220 }]

describe("PowerDraw", () => {
  it("says parts only, not wall power, and that the processor is unavailable", () => {
    render(<PowerDraw samples={samples} />)
    expect(screen.getByText(/parts only \(not wall power\)/)).toBeTruthy()
    expect(screen.getByText(/220 W now, 200 W on average/)).toBeTruthy()
    expect(screen.getByText(/needs a sensor driver, which Lathe does not install/)).toBeTruthy()
    expect(screen.getByText(/The whole PC draws more/)).toBeTruthy()
  })
  it("does not invent a number when the card reports none", () => {
    render(<PowerDraw samples={[{ gpuPowerW: null }, {}]} />)
    expect(screen.getByText("Not reported by this card")).toBeTruthy()
    expect(screen.queryByText(/ W now/)).toBeNull()
  })
  it("shows a cost only once a valid price is typed, and explains a bad one", () => {
    render(<PowerDraw samples={samples} />)
    expect(screen.queryByText(/per hour at this draw/)).toBeNull()
    const box = screen.getByLabelText(/Electricity price/)
    fireEvent.change(box, { target: { value: "0.30" } })
    expect(screen.getByText(/0\.06 per hour at this draw/)).toBeTruthy()
    fireEvent.change(box, { target: { value: "lots" } })
    expect(screen.getByText(/Use a number like 0\.30/)).toBeTruthy()
    expect(screen.queryByText(/per hour at this draw/)).toBeNull()
  })
})
