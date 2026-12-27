import { useState } from "react"
import { Badge, Button, Code, Group, ScrollArea, Stack, Table, Text } from "@mantine/core"
import { S } from "@/lib/strings"

export interface SelfTestStep { id: string; result: "worked" | "not measured" | "error"; state: string; ms: number; factsExpected: number; factsRead: number; note: string | null }
export interface SelfTest { steps: SelfTestStep[]; totalMs: number; worked: number; notMeasured: number; errors: number; text: string }

interface Props {
  /** Runs every collector step once and returns what each could read. Reads only; nothing is judged, changed, sent or saved. */
  run: () => Promise<SelfTest>
}

const COLOR: Record<SelfTestStep["result"], string> = { worked: "green", "not measured": "yellow", error: "red" }

/** The collector's self-test: what Lathe could and could not read on this PC, step by step. Safe to paste, names removed. */
export function CollectorCheck({ run }: Props) {
  const [busy, setBusy] = useState(false)
  const [result, setResult] = useState<SelfTest | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)
  const start = async () => {
    setBusy(true); setError(null); setCopied(false)
    try { setResult(await run()) } catch (e) { setResult(null); setError(e instanceof Error ? e.message : String(e)) } finally { setBusy(false) }
  }
  const copy = async () => {
    if (!result) return
    try { await navigator.clipboard.writeText(result.text); setCopied(true) } catch { setError("Your PC would not let Lathe copy. Select the text instead.") }
  }
  return (
    <Stack gap="sm">
      <Group gap="sm">
        <Button variant="default" size="xs" onClick={start} loading={busy}>{result ? "Run the check again" : "Run the check"}</Button>
        {result && <Button variant="subtle" size="xs" onClick={copy}>{copied ? "Copied" : "Copy as text"}</Button>}
      </Group>
      {error && <Text size="sm" c="red" role="alert">{error}</Text>}
      {result && (
        <Stack gap="xs">
          <Text size="sm" role="status">
            {result.worked} worked, {result.notMeasured} not measured, {result.errors} failed, in {(result.totalMs / 1000).toFixed(1)} s. "Not measured" means Lathe could not read it, so it is never counted as fine.
          </Text>
          <ScrollArea.Autosize mah={320}>
            <Table verticalSpacing={4} aria-label={S.collectorCheck.whatEachStepCould}>
              <Table.Tbody>
                {result.steps.map((s) => (
                  <Table.Tr key={s.id}>
                    <Table.Td><Code>{s.id}</Code></Table.Td>
                    <Table.Td><Badge color={COLOR[s.result]} variant="light" size="sm">{s.result}</Badge></Table.Td>
                    <Table.Td><Text size="xs" c="dimmed">{s.factsRead} of {s.factsExpected} read · {s.ms} ms{s.note ? ` · ${s.note}` : ""}</Text></Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          </ScrollArea.Autosize>
        </Stack>
      )}
    </Stack>
  )
}
