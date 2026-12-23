import { useState } from "react"
import { Alert, Anchor, Badge, Button, Collapse, Group, Progress, Slider, Stack, Table, Text, Tooltip } from "@mantine/core"
import { useDisclosure } from "@mantine/hooks"
import { Metric } from "@/components/Metric"
import { NetworkLogSection } from "@/components/NetworkLogSection"
import { PageHeader } from "@/components/PageHeader"
import { RadarDisplay } from "@/components/RadarDisplay"
import { Reveal } from "@/components/Reveal"
import { isTauri } from "@/lib/api"
import { scenarioParam } from "@/lib/nav"
import { getSavedSensitivity, LEARN_SECONDS, radarApi, useRadar, type Movement, type RadarSnapshot } from "@/lib/wifi"

const historyColor: Record<Movement, string> = { learning: "dark.3", still: "dark.4", moving: "orange", unavailable: "dark.5" }
const word: Record<Movement, string> = { learning: "Learning", still: "Still", moving: "Moving", unavailable: "No signal" }

const contextLine = (s: RadarSnapshot | null): string => {
  if (!s) return "Looking for your Wi-Fi."
  if (s.status !== "ok") return "Can't read Wi-Fi right now."
  if (s.movement === "learning") return `Learning how quiet this room is. ${s.learnLeft} seconds left.`
  if (s.movement === "moving") return "Movement sensed near the PC or between it and the router."
  if (s.movement === "still") return "No movement sensed in the last 10 seconds."
  return "Connect to Wi-Fi to sense movement."
}

export function Radar() {
  const { snap: last, error } = useRadar(scenarioParam())
  const [sens, setSens] = useState(getSavedSensitivity)
  const [open, { toggle }] = useDisclosure(false)

  // A failed look must never leave the last reading on screen as if it were current.
  const snap: RadarSnapshot | null = last && error
    ? { ...last, status: "error", statusNote: "Windows could not be asked about Wi-Fi just now. The radar will try again.", connected: null, nearby: [], movement: "unavailable", movementLevel: 0, learnLeft: 0 }
    : last
  const calibrate = () => { void radarApi.calibrate() }
  if (!snap) return null
  const learning = snap.movement === "learning"
  const history = snap.movementHistory

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Wi-Fi radar"
        context={contextLine(snap)}
        actions={<Button variant="default" onClick={calibrate} disabled={snap.status !== "ok"}>Recalibrate</Button>}
      />

      {!isTauri() && <Group gap="sm"><Badge color="orange" variant="light">Sample room, not your Wi-Fi</Badge><Text size="sm" c="dimmed">This is a made-up room, shown because the app is running in a browser. The desktop app reads your PC's Wi-Fi.</Text></Group>}
      {snap.status !== "ok" && <Alert color="orange" title="Wi-Fi can't be read">{snap.statusNote}</Alert>}

      <Group align="flex-start" gap="xl" wrap="nowrap">
        <Stack gap="xs" flex="0 0 460px" maw="100%">
          <RadarDisplay connected={snap.connected} nearby={snap.nearby} movement={snap.movement} scanning={snap.status === "ok"} />
          <Text size="sm" c="dimmed" ta="center">{snap.status === "ok" ? "Yellow is your network, grey are the others. The closer to the centre, the stronger the signal." : "Nothing to show until Wi-Fi can be read."}</Text>
        </Stack>

        <Stack gap="lg" flex={1} miw={0}>
          <Group gap="xl" wrap="nowrap" align="flex-start">
            <Metric value={word[snap.movement]} label="Movement" size="lg" color={snap.movement === "moving" ? "orange" : undefined} />
            <Metric value={snap.connected ? snap.connected.dbm : null} unit=" dBm" label={snap.connected ? `Signal to your router, ${snap.connected.signal}%` : "Signal to your router"} />
            <Metric value={snap.status === "ok" ? snap.nearby.length : null} label="Other networks" />
          </Group>

          {learning && (
            <Stack gap={4}>
              <Progress value={((LEARN_SECONDS - snap.learnLeft) / LEARN_SECONDS) * 100} size="sm" aria-label="Learning the quiet level" />
              <Text size="sm" c="dimmed">Stay still or leave the room while it learns how steady your signal is. It starts again if you change network.</Text>
            </Stack>
          )}

          <Stack gap={4}>
            <Text size="sm">Last 60 seconds</Text>
            <Progress.Root size="md" aria-label="Movement in the last 60 seconds">
              {history.length < 60 && <Progress.Section value={((60 - history.length) * 100) / 60} color="transparent" />}
              {history.map((m, i) => <Progress.Section key={i} value={100 / 60} color={historyColor[m]} />)}
            </Progress.Root>
          </Stack>

          <Stack gap={4}>
            <Group justify="space-between">
              <Text size="sm">Sensitivity</Text>
              <Text size="sm" c="dimmed">Higher catches smaller movement. High can false-alarm on a noisy link.</Text>
            </Group>
            <Slider
              min={1} max={5} step={1} value={sens} onChange={setSens} onChangeEnd={(v) => { void radarApi.setSensitivity(v) }}
              marks={[{ value: 1, label: "Low" }, { value: 3, label: "Medium" }, { value: 5, label: "High" }]}
              label={null} aria-label="Sensitivity" mb="md" disabled={snap.status !== "ok"}
            />
          </Stack>
        </Stack>
      </Group>

      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">
          It senses movement, from one signal reading per second. Someone walking near the PC or between it and the router makes the signal wobble more than a quiet room does. It can't tell who, how many, or where, and someone sitting still looks like an empty room.
        </Text>
        <Anchor size="sm" onClick={toggle}>{open ? "Hide details" : "More about how it works"}</Anchor>
        <Collapse expanded={open}>
          <Stack gap={4} mt="xs">
            <Text size="sm">After you calibrate, it measures how much the signal wobbles when the room is quiet, then flags the moments it wobbles well past that.</Text>
            <Text size="sm">A neighbour's router, a microwave, a closing door or moving the laptop can look like movement too. Calibrate again after you move the PC or router.</Text>
            <Text size="sm">Wi-Fi tells the radar how strong each network is, not which direction it is in. The angle on the dial only spreads the networks out; the distance from the centre follows signal strength.</Text>
            <Text size="sm">Every 15 seconds it asks the adapter to refresh the list of networks, which can briefly slow a game's connection. Nothing from this screen is sent anywhere.</Text>
          </Stack>
        </Collapse>
      </Alert>

      {(snap.connected || snap.nearby.length > 0) && (
        <Reveal>
          <Table layout="fixed">
            <Table.Thead>
              <Table.Tr>
                <Table.Th><Tooltip label="Network names are hidden. Networks are numbered in the order this app first saw them."><Text span fw="inherit">Network</Text></Tooltip></Table.Th>
                <Table.Th w="14%">Band</Table.Th>
                <Table.Th w="14%">Channel</Table.Th>
                <Table.Th w="30%">Signal</Table.Th>
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {[...(snap.connected ? [snap.connected] : []), ...snap.nearby].map((n) => (
                <Table.Tr key={n.alias}>
                  <Table.Td>{n.alias}{snap.connected?.alias === n.alias ? <Text span c="dimmed"> (connected)</Text> : null}</Table.Td>
                  <Table.Td>{n.band} GHz</Table.Td>
                  <Table.Td>{n.channel}</Table.Td>
                  <Table.Td><Group gap="sm" wrap="nowrap"><Progress value={n.signal} size="sm" flex={1} aria-label={`Signal ${n.signal}%`} /><Text size="sm" w={36} ta="right">{n.signal}%</Text></Group></Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </Reveal>
      )}

      <NetworkLogSection />
    </Stack>
  )
}
