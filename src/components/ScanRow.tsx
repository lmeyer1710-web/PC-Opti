import { RowAction } from "@/components/RowAction"
import { Fragment, type ReactNode } from "react"
import { Checkbox, Group, List, Stack, Table, Text, Title, UnstyledButton } from "@mantine/core"
import { ChevronDown, ChevronRight } from "lucide-react"

export interface RowPart { head: string; items: string[] }
export interface RowAction { label: string; aria: string; onClick: () => void }

/** One line of the scan results: a rule finding, Claude's opinion or a "did it work" verdict. */
export interface RowModel {
  id: string
  title: string
  line: string
  badge: ReactNode
  why: string
  parts: RowPart[]
  selectable?: boolean
  selected?: boolean
  onSelect?: () => void
  action?: RowAction
  /** Shown at the end of the opened detail, such as the ignore form. */
  extra?: ReactNode
}

/** Two table rows: the line itself, and its detail once opened. Put inside a Table.Tbody. */
export function ScanRow({ row, open, onToggle }: { row: RowModel; open: boolean; onToggle: () => void }) {
  return (
    <Fragment>
      <Table.Tr>
        <Table.Td w={44}>
          {row.selectable && <Checkbox aria-label={`Include fix: ${row.title}`} checked={!!row.selected} onChange={row.onSelect} />}
        </Table.Td>
        <Table.Td>
          <UnstyledButton onClick={onToggle} aria-expanded={open} w="100%">
            <Group gap="sm" wrap="nowrap" align="center">
              {open ? <ChevronDown size={14} aria-hidden /> : <ChevronRight size={14} aria-hidden />}
              <Stack gap={0}>
                <Text size="sm" fw={500}>{row.title}</Text>
                <Text size="sm" c="dimmed">{row.line}</Text>
              </Stack>
            </Group>
          </UnstyledButton>
        </Table.Td>
        <Table.Td w={170}>{row.badge}</Table.Td>
        <Table.Td w={130} ta="right">
          {row.action && <RowAction aria-label={row.action.aria} onClick={row.action.onClick}>{row.action.label}</RowAction>}
        </Table.Td>
      </Table.Tr>
      {open && (
        <Table.Tr>
          <Table.Td />
          <Table.Td colSpan={3} pb="lg">
            <Stack gap="md" maw={760} pl={28}>
              <Text size="md">{row.why}</Text>
              {row.parts.filter((p) => p.items.length > 0).map((p) => (
                <Stack key={p.head} gap={4}>
                  <Title order={3}>{p.head}</Title>
                  <List size="sm" c="dimmed" spacing={2}>{p.items.map((i) => <List.Item key={i}>{i}</List.Item>)}</List>
                </Stack>
              ))}
              {row.extra}
            </Stack>
          </Table.Td>
        </Table.Tr>
      )}
    </Fragment>
  )
}
