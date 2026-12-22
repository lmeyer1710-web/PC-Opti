import { useState } from "react"
import { Alert, Badge, Button, Checkbox, Group, Progress, Slider, Stack, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { DEFAULT_VOLUME, MAX_VOLUME, useSonar } from "@/lib/sonarAudio"
import type { PresenceState } from "@/lib/sonar"
import { CALIBRATE_SECONDS } from "@/lib/sonar"

const word: Record<PresenceState, string> = { calibrating: "Learning", present: "Someone is here", away: "Nobody near", "no-signal": "No signal" }
const historyColor: Record<PresenceState, string> = { calibrating: "dark.3", present: "yellow", away: "dark.4", "no-signal": "dark.5" }

const errorText = {
  denied: "The microphone is blocked. Allow it for this app in Windows privacy settings (Microphone), then start again.",
  "no-mic": "No microphone was found. Plug one in or turn it on, then start again.",
  "too-slow": "This sound setup can't play or hear a tone this high. Some headsets and Bluetooth speakers can't.",
  unsupported: "This window can't use the microphone.",
} as const

export function Sonar() {
  const sonar = useSonar()
  const [sure, setSure] = useState(false)
  const [sens, setSens] = useState(3)
  const [volume, setVolume] = useState(Math.round((DEFAULT_VOLUME / MAX_VOLUME) * 100))
  const on = sonar.run === "starting" || sonar.run === "running"
  const r = sonar.reading
  const state: PresenceState | null = r ? r.state : null

  const context = !on
    ? "Uses your speaker and microphone to notice movement near your desk."
    : !r || r.state === "calibrating"
      ? `Learning your quiet room. ${r?.calibrationLeft ?? CALIBRATE_SECONDS} seconds left. Step away from the desk.`
      : r.state === "no-signal"
        ? "Can't hear the tone. Check the speaker volume and that the speaker isn't muted."
        : r.state === "present" ? "Movement near the desk in the last few seconds." : "No movement near the desk."

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Desk sonar"
        context={context}
        actions={on
          ? <Button variant="default" onClick={sonar.stop}>Stop</Button>
          : <Button onClick={sonar.start} disabled={!sure}>Start sonar</Button>}
      />

      <Alert color="orange" variant="light" title="Experimental">
        <Text size="sm">Your speaker plays a steady tone above what most people can hear, and your microphone listens for how the room changes it. Pets can hear it, so keep it away from them. It needs speakers, not headphones, and results depend on your speaker, mic and room.</Text>
      </Alert>

      {!on && (
        <Checkbox
          checked={sure} onChange={(e) => setSure(e.currentTarget.checked)}
          label="Use my microphone and speaker for this. The sound is measured on this PC and never saved or sent anywhere."
        />
      )}

      {sonar.run === "failed" && sonar.error && <Alert color="red" title="Sonar can't start">{errorText[sonar.error.kind]}</Alert>}

      {on && (
        <Stack gap="lg">
          <Group gap="xl" wrap="nowrap" align="flex-start">
            <Metric value={state ? word[state] : "Starting"} label="Right now" size="lg" color={state === "present" ? "yellow" : undefined} />
            <Metric value={sonar.carrierDb > -100 ? Math.round(sonar.carrierDb) : null} unit=" dB" label="Tone strength" />
            <Badge color="red" variant="light">Microphone in use</Badge>
          </Group>

          {state === "calibrating" && <Progress value={((CALIBRATE_SECONDS - (r?.calibrationLeft ?? CALIBRATE_SECONDS)) / CALIBRATE_SECONDS) * 100} size="sm" aria-label="Learning the quiet room" />}

          <Stack gap={4}>
            <Text size="sm">Last 60 seconds</Text>
            <Progress.Root size="md" aria-label="Presence in the last 60 seconds">
              {sonar.history.length < 60 && <Progress.Section value={((60 - sonar.history.length) * 100) / 60} color="transparent" />}
              {sonar.history.map((h, i) => <Progress.Section key={i} value={100 / 60} color={historyColor[h]} />)}
            </Progress.Root>
          </Stack>

          <Group align="flex-start" gap="xl" grow>
            <Stack gap={4}>
              <Text size="sm">Sensitivity</Text>
              <Slider min={1} max={5} step={1} value={sens} onChange={(v) => { setSens(v); sonar.setSensitivity(v) }} label={null} aria-label="Sensitivity" marks={[{ value: 1, label: "Low" }, { value: 5, label: "High" }]} mb="md" />
            </Stack>
            <Stack gap={4}>
              <Text size="sm">Tone volume</Text>
              <Slider min={10} max={100} step={5} value={volume} onChange={(v) => { setVolume(v); sonar.setVolume((v / 100) * MAX_VOLUME) }} label={null} aria-label="Tone volume" marks={[{ value: 10, label: "Quiet" }, { value: 100, label: "Max" }]} mb="md" />
            </Stack>
          </Group>
          <Group><Button variant="default" onClick={sonar.recalibrate}>Recalibrate</Button><Text size="sm" c="dimmed">Step away from the desk first. Do this again after moving the speaker or mic.</Text></Group>
        </Stack>
      )}

      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">It notices movement close to the PC, such as sitting down, breathing, typing or leaning. Someone holding perfectly still, or a fan, a pet or a door nearby, can fool it. It can't tell who, or how many. Stopping, closing this screen or leaving the app turns the tone and the microphone off.</Text>
      </Alert>
    </Stack>
  )
}
