import { useState } from "react"
import { Button, Chip, Divider, Group, NativeSelect, Stack, Switch, Text, TextInput, Title } from "@mantine/core"
import { SettingRow } from "@/components/SettingRow"
import { SYMPTOMS, type AutoFixLevel, type ScanOptions as Options } from "@/lib/scan"

interface Props {
  level: AutoFixLevel
  /** Turning the switch on or off changes the saved automatic-fix level. */
  onLevelChange: (l: AutoFixLevel) => void
  onStart: (o: Options) => void
  claudeAvailable?: boolean
  /** The scan only reports: the automatic-fix controls are hidden and the level is always "off". */
  previewOnly?: boolean
}

/** Before a scan: what is going wrong (optional), the three switches, and the one button. */
export function ScanOptions({ level, onLevelChange, onStart, claudeAvailable = true, previewOnly = false }: Props) {
  const [symptoms, setSymptoms] = useState<string[]>([])
  const [since, setSince] = useState("Not sure")
  const [note, setNote] = useState("")
  const [deep, setDeep] = useState(false)
  const [ai, setAi] = useState(claudeAvailable)
  const auto = level === "auto" || level === "tell"

  return (
    <Stack gap="xl" maw={720}>
      <Stack gap="sm">
        <Title order={2}>What's going wrong?</Title>
        <Chip.Group multiple value={symptoms} onChange={setSymptoms}>
          <Group gap="xs">{SYMPTOMS.map((s) => <Chip key={s.value} value={s.value} variant="light">{s.label}</Chip>)}</Group>
        </Chip.Group>
        <Group gap="md" align="flex-end" grow>
          <NativeSelect label="When did it start?" value={since} onChange={(e) => setSince(e.currentTarget.value)} data={["Not sure", "In the last week", "In the last month", "Longer ago"]} />
          <TextInput label="Anything else?" placeholder="Mostly in the evening, while gaming" value={note} onChange={(e) => setNote(e.currentTarget.value)} />
        </Group>
      </Stack>
      <Stack gap={0}>
        <Divider />
        <SettingRow label="Check Windows files and drives too" hint="Takes much longer. You can cancel at any time." labelFor="deep">
          <Switch id="deep" checked={deep} onChange={(e) => setDeep(e.currentTarget.checked)} />
        </SettingRow>
        <Divider />
        {!previewOnly && <>
        <SettingRow label="Fix high-confidence problems automatically" hint="Only settings with a documented right value. Each one can be undone." labelFor="auto">
          <Switch id="auto" checked={auto} onChange={(e) => onLevelChange(e.currentTarget.checked ? "auto" : "ask")} />
        </SettingRow>
        <Divider />
        </>}
        <SettingRow label="Ask Claude what's behind the problems" hint={claudeAvailable ? "You see exactly what gets sent before it goes." : "Add a Claude API key in Settings to turn this on."} labelFor="ai">
          <Switch id="ai" checked={ai && claudeAvailable} disabled={!claudeAvailable} onChange={(e) => setAi(e.currentTarget.checked)} />
        </SettingRow>
        <Divider />
      </Stack>
      <Group gap="md">
        <Button onClick={() => onStart({ symptoms, since, note, deep, ai: ai && claudeAvailable, level: previewOnly ? "off" : level })}>Start full scan</Button>
        <Text size="sm" c="dimmed">{previewOnly ? "Only reads." : "Only reads. Changes happen only as set under Automatic fixes."}</Text>
      </Group>
    </Stack>
  )
}
