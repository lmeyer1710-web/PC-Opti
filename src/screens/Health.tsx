import { useEffect, useState } from "react"
import { Alert, Anchor, Button, Collapse, Popover, Stack, Table, Text } from "@mantine/core"
import { useDisclosure } from "@mantine/hooks"
import { notifications } from "@mantine/notifications"
import { ChangeDialog } from "@/components/ChangeDialog"
import { PageHeader } from "@/components/PageHeader"
import { SeverityBadge } from "@/components/Severity"
import { api, type HealthFinding, type Severity } from "@/lib/api"
import { focusParam } from "@/lib/nav"

const order: Severity[] = ["problem", "warn", "info"]

export function Health() {
  const [items, setItems] = useState<HealthFinding[]>([])
  const [checking, setChecking] = useState(true)
  const [fixing, setFixing] = useState<HealthFinding[] | null>(null)
  const [bios, setBios] = useState<HealthFinding | null>(null)
  const [passedOpen, { toggle: togglePassed }] = useDisclosure(false)
  const focus = focusParam()

  const [failed, setFailed] = useState<string | null>(null)
  const run = async () => {
    setChecking(true); setFailed(null)
    try { setItems(await api.getHealth()) } catch (e) { setFailed(String(e)) } finally { setChecking(false) }
  }
  useEffect(() => { run() }, [])

  const open = items.filter((i) => i.severity !== "ok").sort((a, b) => order.indexOf(a.severity) - order.indexOf(b.severity))
  const passed = items.filter((i) => i.severity === "ok")
  const auto = open.filter((i) => i.fixKind === "auto")
  const count = (s: Severity) => items.filter((i) => i.severity === s).length

  const context = checking ? "Checking…" : failed ? "The check didn't finish." : open.length === 0 ? "Nothing to fix." :
    [count("problem") && `${count("problem")} problem`, count("warn") && `${count("warn")} worth fixing`, count("info") && `${count("info")} optional`].filter(Boolean).join(" · ")

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Health check"
        context={context}
        actions={<>
          <Button variant="default" onClick={run} loading={checking}>Check again</Button>
          {auto.length > 0 && <Button onClick={() => setFixing(auto)}>Fix {auto.length} automatically</Button>}
        </>}
      />

      {failed && <Alert color="red" title="Windows didn't answer">{failed}</Alert>}

      {open.length > 0 && (
        <Table layout="fixed">
          <Table.Tbody>
            {open.map((f) => (
              <Table.Tr key={f.id} bg={focus === f.id ? "var(--mantine-color-dark-6)" : undefined}>
                <Table.Td w="58%">
                  <Text size="sm" fw={500}>{f.check}</Text>
                  <Text size="sm" c="dimmed">{f.detail}</Text>
                </Table.Td>
                <Table.Td w="18%"><SeverityBadge severity={f.severity} /></Table.Td>
                <Table.Td ta="right">
                  {f.fixKind === "auto" && <Button size="xs" variant="default" onClick={() => setFixing([f])}>Fix</Button>}
                  {f.fixKind === "bios" && <Button size="xs" variant="subtle" onClick={() => setBios(f)}>BIOS steps</Button>}
                  {f.fixKind === "manual" && (
                    <Popover width={300} position="bottom-end">
                      <Popover.Target><Button size="xs" variant="subtle">How to fix</Button></Popover.Target>
                      <Popover.Dropdown><Text size="sm">{f.fix}</Text></Popover.Dropdown>
                    </Popover>
                  )}
                </Table.Td>
              </Table.Tr>
            ))}
          </Table.Tbody>
        </Table>
      )}

      {passed.length > 0 && (
        <Stack gap="sm">
          <Anchor size="sm" component="button" onClick={togglePassed} w="fit-content">{passedOpen ? "Hide" : "Show"} {passed.length} checks that passed</Anchor>
          <Collapse expanded={passedOpen}>
            <Table layout="fixed" highlightOnHover={false}>
              <Table.Tbody>
                {passed.map((f) => (
                  <Table.Tr key={f.id}>
                    <Table.Td w="30%"><Text size="sm">{f.check}</Text></Table.Td>
                    <Table.Td><Text size="sm" c="dimmed">{f.detail}</Text></Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          </Collapse>
        </Stack>
      )}

      <ChangeDialog
        opened={!!fixing}
        onClose={() => setFixing(null)}
        title={fixing?.length === 1 ? `Fix: ${fixing[0].check}` : `Fix ${fixing?.length ?? 0} findings`}
        changes={fixing?.flatMap((f) => f.changes ?? []) ?? []}
        confirmLabel="Apply"
        onConfirm={async (opts) => {
          const list = fixing ?? []
          for (const [i, f] of list.entries()) {
            opts.onProgress(i, list.length, f.check)
            await api.fixFinding(f.id, { ...opts, createRestorePoint: opts.createRestorePoint && i === 0, quiet: list.length > 1 })
          }
          if (list.length > 1) notifications.show({ message: `Fixed ${list.length} findings: ${list.map((f) => f.check.toLowerCase()).join(", ")}` })
          setItems(await api.getHealth())
        }}
      />
      <ChangeDialog
        opened={!!bios}
        onClose={() => setBios(null)}
        title={`${bios?.check ?? ""} is set in the BIOS`}
        description={`${bios?.fix ?? ""} PC-Opti can restart straight into BIOS setup. Save your work first.`}
        changes={[]}
        restorePointOption={false}
        confirmLabel="Restart into BIOS"
        onConfirm={async () => { await new Promise((r) => setTimeout(r, 400)) }}
      />
    </Stack>
  )
}
