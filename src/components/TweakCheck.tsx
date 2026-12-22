import { Badge, Button, Group, Stack, Text, Title } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import type { Step, Verdict } from "@/lib/verdict"

const verdictLook: Record<Verdict, { color: string; label: string }> = {
  better: { color: "green", label: "Better" },
  worse: { color: "red", label: "Worse" },
  mixed: { color: "orange", label: "Mixed" },
  "no-change": { color: "gray", label: "No measurable change" },
  "need-repeat": { color: "gray", label: "Needs a repeat" },
}

interface Props {
  steps: Step[]
  /** Tweak id to its name. */
  names: Record<string, string>
  /** Record the current setup again, to learn the noise. */
  onRepeat: () => void
  /** Open Restore & log, where the changes can be reverted. */
  onUndo: (tweakIds: string[]) => void
  /** True while the runs are sample data (the browser, or the desktop app until real capture exists). */
  sample?: boolean
}

const list = (ids: string[], names: Record<string, string>) => ids.map((id) => names[id] ?? id).join(", ")

/** "Did it help?": for each change of tweaks, whether the benchmark moved more than normal run-to-run noise. */
export function TweakCheck({ steps, names, onRepeat, onUndo, sample }: Props) {
  if (!steps.length) return null
  return (
    <Stack gap="sm">
      <Group justify="space-between" align="baseline">
        <Title order={2}>Did it help?</Title>
        {sample && <Badge variant="light" color="orange">Sample runs, not measured on this PC</Badge>}
      </Group>
      {[...steps].reverse().map((s, i) => {
        const look = verdictLook[s.judgement.verdict]
        const ids = [...s.added, ...s.removed]
        const title = [s.added.length ? `Turned on: ${list(s.added, names)}` : "", s.removed.length ? `Turned off: ${list(s.removed, names)}` : ""].filter(Boolean).join(" · ")
        return (
          <Reveal key={`${s.before[0].id}-${s.after[0].id}`} index={i}>
            <Stack gap={4} py="xs">
              <Group justify="space-between" wrap="nowrap" align="flex-start">
                <Stack gap={2}>
                  <Text fw={600}>{title}</Text>
                  <Text size="sm">{s.judgement.text}</Text>
                  {ids.length > 1 && <Text size="sm" c="dimmed">These changed together, so this cannot say which one did it.</Text>}
                  <Text size="xs" c="dimmed">{s.before.length} {s.before.length === 1 ? "run" : "runs"} before, {s.after.length} after</Text>
                </Stack>
                <Group gap="sm" wrap="nowrap">
                  <Badge variant="dot" color={look.color} aria-label={`${look.label}: ${title}`}>{look.label}</Badge>
                  {s.judgement.verdict === "need-repeat" && <Button size="xs" variant="default" onClick={onRepeat}>Record again</Button>}
                  {(s.judgement.verdict === "no-change" || s.judgement.verdict === "worse" || s.judgement.verdict === "mixed") && <Button size="xs" variant="default" onClick={() => onUndo(ids)}>Revert in log</Button>}
                </Group>
              </Group>
            </Stack>
          </Reveal>
        )
      })}
      <Text size="xs" c="dimmed">A few percent is normal between runs of the same game. Use the same spot, the same settings and a quiet PC. This shows what these runs measured and is not a promise of more frames.</Text>
    </Stack>
  )
}
