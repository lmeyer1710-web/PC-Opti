import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleReport, type AutoFixLevel, type ScanReport, type Scenario } from "@/lib/scan"
import { ScanResults } from "./ScanResults"

const base = { symptoms: [], since: "", note: "", deep: false, ai: true, level: "auto" as AutoFixLevel }
const make = (scenario: Scenario, patch: (r: ScanReport) => void = () => {}): ScanReport => {
  const r = sampleReport(base, scenario)
  patch(r)
  return r
}
/** Applies the automatic fixes the way a scan would, so the stories show the finished states. */
const autoFixed = (r: ScanReport) => { for (const f of r.findings) if (f.handling === "auto") f.state = "fixed-auto" }

const meta: Meta<typeof ScanResults> = {
  component: ScanResults,
  title: "Lathe/ScanResults",
  args: { level: "auto", report: make("default", autoFixed), onReview: fn(), onRescan: fn(), onUndo: fn(), onUndoAll: fn(), onSteps: fn(), onRetryClaude: fn(), onOpenSettings: fn(), onResume: fn(), onSaveGood: fn(), onShowReport: fn() },
}
export default meta
type Story = StoryObj<typeof ScanResults>

export const AfterAScan: Story = {}
export const FixAndTellMe: Story = { args: { level: "tell" } }
export const AskFirst: Story = { args: { level: "ask", report: make("default") } }
export const HealthyPc: Story = { args: { report: make("healthy") } }
export const SomeChecksUnread: Story = { args: { report: make("unread", autoFixed) } }
export const NoClaudeKey: Story = { args: { report: make("default", (r) => { autoFixed(r); r.claude = "nokey" }) } }
export const ClaudeDidNotAnswer: Story = { args: { report: make("default", (r) => { autoFixed(r); r.claude = "failed" }) } }
export const FixPutBack: Story = { args: { report: make("putback", (r) => { for (const f of r.findings) if (f.handling === "auto") f.state = f.id === "dump" ? "put-back" : "fixed-auto" }) } }
export const WaitingForAGame: Story = { args: { report: make("waiting", (r) => { for (const f of r.findings) if (f.handling === "auto") f.state = "waiting" }) } }
export const FirstScanNothingChanged: Story = { args: { level: "auto", report: make("default", (r) => { r.fixNotes = ["This is the first scan on this PC, so nothing was changed. Press Fix to apply what is listed. Later scans follow your Automatic fixes setting."] }) } }
export const DidItWork: Story = { args: { report: make("followup") } }
