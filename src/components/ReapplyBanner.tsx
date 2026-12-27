import { Alert, Anchor, Group, Text } from "@mantine/core"
import type { ResetTweak } from "@/lib/history"
import { S } from "@/lib/strings"

interface Props {
  /** Settings Lathe changed that no longer hold (from the same list as Restore & log). */
  items: ResetTweak[]
  /** Tweak ids to plain names. An id with no name is shown as it is. */
  names: Record<string, string>
  /** Opens the list where each one can be reapplied through the normal change dialog. */
  onReview: () => void
}

/**
 * Home and the Games hub show this when Windows (or another program) has put back a setting Lathe changed,
 * most often after a Windows update. It only points at the list: nothing is reapplied from here.
 */
export function ReapplyBanner({ items, names, onReview }: Props) {
  if (!items.length) return null
  const afterUpdate = items.some((i) => i.afterWindowsChange)
  const shown = items.slice(0, 3).map((i) => names[i.tweakId] ?? i.tweakId)
  const more = items.length - shown.length
  return (
    <Alert variant="light" color="yellow" title={items.length === 1 ? "A setting Lathe changed was put back" : `${items.length} settings Lathe changed were put back`}>
      <Text size="sm">
        {shown.join(", ")}{more > 0 ? ` and ${more} more` : ""}.{" "}
        {afterUpdate ? "Windows changed after you set " : "Something has changed "}{items.length === 1 ? "it" : "them"}. Nothing is reapplied unless you choose to.
      </Text>
      <Group mt={8}>
        <Anchor size="sm" component="button" onClick={onReview}>{S.reapplyBanner.reviewAndReapply}</Anchor>
      </Group>
    </Alert>
  )
}
