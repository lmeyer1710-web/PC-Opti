import { Anchor, Box, Group, Stack, Text, Tooltip } from "@mantine/core"
import { RowAction } from "@/components/RowAction"
import { LOOK_LIMIT, type LookItem } from "@/lib/home"

interface Props {
  items: LookItem[]
  onOpen: (item: LookItem) => void
  /** Opens the full list, shown when there are more rows than fit. */
  onAll: () => void
  /** Nothing has been checked yet, so an empty list does not mean fine. */
  unchecked?: boolean
}

/** Up to four things that need the person, most severe first. Red is a problem, orange is worth fixing. */
export function NeedsLook({ items, onOpen, onAll, unchecked }: Props) {
  if (!items.length) return <Text size="sm" c="dimmed">{unchecked ? "Nothing has been checked yet." : "Nothing needs you."}</Text>
  const shown = items.slice(0, LOOK_LIMIT)
  return (
    <Stack gap="xs" maw={620}>
      {shown.map((i) => (
        <Group key={i.id} justify="space-between" wrap="nowrap">
          <Group gap="sm" wrap="nowrap">
            <Box role="img" w={10} h={10} bdrs="50%" bg={i.level === "problem" ? "red.6" : "orange.5"} aria-label={i.level === "problem" ? "Problem" : "Worth fixing"} />
            {i.hint ? <Tooltip label={i.hint}><Text size="sm">{i.text}</Text></Tooltip> : <Text size="sm">{i.text}</Text>}
          </Group>
          <RowAction aria-label={`${i.action}: ${i.text}`} onClick={() => onOpen(i)}>{i.action}</RowAction>
        </Group>
      ))}
      {items.length > LOOK_LIMIT && <Anchor size="sm" component="button" onClick={onAll} w="fit-content">See all {items.length} in Health check</Anchor>}
    </Stack>
  )
}
