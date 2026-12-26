import { Anchor, Badge, Collapse, Stack, Table, Text } from "@mantine/core"
import { useEffect, useState } from "react"
import { api, isTauri } from "@/lib/api"
import { day } from "@/lib/format"
import { DeviceInventory as Parts } from "@/components/DeviceInventory"
import type { DeviceInventory } from "@/lib/deviceInventory"
import type { ProblemDay } from "@/lib/crashes"
import { signatureText, type ErrorDigest, type ReliabilityTimeline, type StartupEntries } from "@/lib/extras"

/** Plain lists from the last scan that sit below the findings. Nothing here is scored or called good or bad. */
export function ScanExtras() {
  const [startup, setStartup] = useState<StartupEntries | null>(null)
  const [reliability, setReliability] = useState<ReliabilityTimeline | null>(null)
  const [digest, setDigest] = useState<ErrorDigest | null>(null)
  const [timeline, setTimeline] = useState<ProblemDay[] | null>(null)
  const [devices, setDevices] = useState<DeviceInventory | null>(null)
  const [open, setOpen] = useState<string | null>(null)
  useEffect(() => {
    api.getStartupEntries().then(setStartup, () => setStartup(null))
    api.getReliabilityTimeline().then(setReliability, () => setReliability(null))
    api.getErrorDigest().then(setDigest, () => setDigest(null))
    api.getCrashTimeline().then(setTimeline, () => setTimeline(null))
    api.getDeviceInventory().then(setDevices, () => setDevices(null))
  }, [])
  const toggle = (id: string) => setOpen((o) => (o === id ? null : id))
  const drawer = (id: string, label: string, body: React.ReactNode) => (
    <Stack key={id} gap="xs">
      <Anchor size="sm" component="button" w="fit-content" aria-expanded={open === id} onClick={() => toggle(id)}>{label}</Anchor>
      <Collapse expanded={open === id}>{body}</Collapse>
    </Stack>
  )
  const unread = <Text size="sm" c="dimmed">This could not be read in the last scan, so it is not checked. It is not the same as none.</Text>
  return (
    <Stack gap="sm">
      {!isTauri() && (startup || reliability || digest || timeline) && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {startup && drawer("startup", startup.checked ? `Programs that start with Windows (${startup.entries.length})` : "Programs that start with Windows",
        !startup.checked ? unread : (
          <Stack gap="xs" maw={900}>
            <Text size="sm" c="dimmed">A program with no signature in its file is not necessarily a problem: many Windows files are signed elsewhere, and small honest programs are often unsigned. The signature was read from the file, not checked online.</Text>
            {startup.entries.length === 0 ? <Text size="sm">No programs were found in the three startup lists Lathe reads.</Text> : (
              <Table layout="fixed" highlightOnHover={false}>
                <Table.Tbody>
                  {startup.entries.map((e) => (
                    <Table.Tr key={`${e.from}-${e.name}`}>
                      <Table.Td w="30%"><Text size="sm" truncate="end">{e.name}</Text></Table.Td>
                      <Table.Td w="22%"><Text size="sm" c="dimmed" truncate="end">{e.program ?? ""}</Text></Table.Td>
                      <Table.Td w="18%"><Text size="sm" c="dimmed">{e.from}</Text></Table.Td>
                      <Table.Td><Text size="sm">{signatureText(e)}</Text></Table.Td>
                    </Table.Tr>
                  ))}
                </Table.Tbody>
              </Table>
            )}
          </Stack>
        ))}
      {reliability && drawer("reliability", "Windows reliability history",
        !reliability.checked ? unread : (
          <Stack gap="xs" maw={760}>
            <Text size="sm" c="dimmed">Failures Windows itself recorded in its Reliability history, per day. The same crash can also appear in the crash list above, so the two are not added together.{reliability.truncated ? " Windows had more records than were read; the oldest days may show fewer." : ""}</Text>
            {reliability.days.length === 0 ? <Text size="sm">Windows recorded no failures in this period.</Text> : (
              <Table layout="fixed" highlightOnHover={false}>
                <Table.Thead><Table.Tr><Table.Th>Day</Table.Th><Table.Th>Programs</Table.Th><Table.Th>Windows</Table.Th><Table.Th>Other</Table.Th></Table.Tr></Table.Thead>
                <Table.Tbody>
                  {reliability.days.map((d) => (
                    <Table.Tr key={d.day}>
                      <Table.Td c="dimmed">{day(d.day)}</Table.Td><Table.Td>{d.appFailures}</Table.Td><Table.Td>{d.windowsFailures}</Table.Td><Table.Td>{d.other}</Table.Td>
                    </Table.Tr>
                  ))}
                </Table.Tbody>
              </Table>
            )}
          </Stack>
        ))}
      {digest && drawer("digest", digest.checked ? `Errors that keep coming back (${digest.items.length})` : "Errors that keep coming back",
        !digest.checked ? unread : (
          <Stack gap="xs" maw={900}>
            <Text size="sm" c="dimmed">Errors Windows logged on several different days. Many are harmless and a count does not say what is wrong. Lathe lists them so you can search for one by its source and number.{digest.truncated ? " The log held more errors than were counted, so these numbers are at least this high." : ""}</Text>
            {digest.items.length === 0 ? <Text size="sm">No error repeated on several days in this period.</Text> : (
              <Table layout="fixed" highlightOnHover={false}>
                <Table.Tbody>
                  {digest.items.map((e) => (
                    <Table.Tr key={`${e.log}-${e.source}-${e.eventId}`}>
                      <Table.Td w="38%"><Text size="sm" truncate="end" title={e.source}>{e.source}</Text><Text size="xs" c="dimmed">{e.log} log, event {e.eventId}</Text></Table.Td>
                      <Table.Td><Text size="sm">{e.text} {day(e.first)} to {day(e.last)}.</Text>{e.commonNote && <Text size="sm" c="dimmed">{e.commonNote}</Text>}</Table.Td>
                    </Table.Tr>
                  ))}
                </Table.Tbody>
              </Table>
            )}
            {digest.leftOut > 0 && <Text size="sm" c="dimmed">{digest.leftOut === 1 ? "1 other error was" : `${digest.leftOut} other errors were`} seen only a few times and left out.</Text>}
          </Stack>
        ))}
      {timeline && drawer("timeline", `Crashes and hangs by day (${timeline.length})`,
        <Stack gap="xs" maw={760}>
          <Text size="sm" c="dimmed">What Windows logged for each program, per day. It says nothing about why.</Text>
          {timeline.length === 0 ? <Text size="sm">No program crashes or hangs were logged in this period.</Text> : (
            <Table layout="fixed" highlightOnHover={false}>
              <Table.Thead><Table.Tr><Table.Th w={110}>Day</Table.Th><Table.Th>Program</Table.Th><Table.Th w={90}>Crashes</Table.Th><Table.Th w={90}>Hangs</Table.Th></Table.Tr></Table.Thead>
              <Table.Tbody>
                {timeline.map((d) => (
                  <Table.Tr key={`${d.day}-${d.program}`}>
                    <Table.Td c="dimmed">{day(d.day)}</Table.Td><Table.Td><Text size="sm" truncate="end">{d.program}{d.isGame ? " (game)" : ""}</Text></Table.Td><Table.Td>{d.crashes}</Table.Td><Table.Td>{d.hangs}</Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          )}
        </Stack>)}
      {devices && <Parts inventory={devices} sample={!isTauri()} />}
    </Stack>
  )
}
