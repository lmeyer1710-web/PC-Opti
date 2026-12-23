import { useEffect, useState } from "react"
import { Group, NativeSelect, Stack, Text, Title } from "@mantine/core"
import { api } from "@/lib/api"
import { when } from "@/lib/format"
import type { ScanPoint } from "@/lib/history"
import { compareText, evidenceText, type CompareItem, type Comparison } from "@/lib/scanCompare"

interface Props { scans: ScanPoint[] }

function Group3({ title, note, items, detail }: { title: string; note?: string; items: CompareItem[]; detail: (i: CompareItem) => string }) {
  if (!items.length) return null
  return (
    <Stack gap={4}>
      <Text size="sm" fw={600}>{title}</Text>
      {note && <Text size="sm" c="dimmed">{note}</Text>}
      {items.map((i) => (
        <Group key={i.id} justify="space-between" wrap="nowrap" align="flex-start">
          <Text size="sm">{i.title}</Text>
          <Text size="sm" c="dimmed" ff="monospace" miw="fit-content">{detail(i)}</Text>
        </Group>
      ))}
    </Stack>
  )
}

/** Two saved scans side by side: findings that are new, no longer found, or backed by a different amount of evidence. */
export function ScanCompare({ scans }: Props) {
  const [a, setA] = useState("")
  const [b, setB] = useState("")
  const [result, setResult] = useState<Comparison | null>(null)
  const [error, setError] = useState<string | null>(null)

  // Newest first. Start with the latest two scans.
  useEffect(() => {
    if (scans.length >= 2 && !a && !b) { setA(scans[1].takenAt); setB(scans[0].takenAt) }
  }, [scans, a, b])

  useEffect(() => {
    if (!a || !b || a === b) { setResult(null); return }
    let live = true
    setError(null)
    api.compareScans(a, b).then((r) => { if (live) setResult(r) }).catch((e) => { if (live) { setResult(null); setError(e instanceof Error ? e.message : String(e)) } })
    return () => { live = false }
  }, [a, b])

  const options = scans.map((s) => ({ value: s.takenAt, label: when(s.takenAt) }))
  return (
    <Stack gap="sm">
      <Title order={2}>Compare two scans</Title>
      {scans.length < 2 ? (
        <Text size="sm" c="dimmed">Compare needs two saved scans. Lathe saves one each time you scan.</Text>
      ) : (
        <>
          <Group gap="md" align="flex-end">
            <NativeSelect label="Scan" data={options} value={a} onChange={(e) => setA(e.currentTarget.value)} />
            <NativeSelect label="Compared with" data={options} value={b} onChange={(e) => setB(e.currentTarget.value)} />
          </Group>
          {a === b && <Text size="sm" c="dimmed">Pick two different scans.</Text>}
          {error && <Text size="sm" c="red.4">{error}</Text>}
          {result && (
            <Stack gap="md" aria-live="polite">
              <Text size="sm">{compareText(result)}</Text>
              {!result.unknown && (
                <>
                  <Group3 title="New" items={result.new} detail={(i) => evidenceText(i)} />
                  <Group3 title="No longer found" note="The check found nothing this time. That does not prove the cause is gone." items={result.resolved} detail={(i) => evidenceText(i)} />
                  <Group3 title="Changed" items={result.changed} detail={evidenceText} />
                  {result.same > 0 && <Text size="sm" c="dimmed">{result.same} finding{result.same === 1 ? "" : "s"} unchanged.</Text>}
                </>
              )}
            </Stack>
          )}
        </>
      )}
    </Stack>
  )
}
