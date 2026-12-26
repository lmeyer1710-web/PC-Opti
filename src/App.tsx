import { CrashNoteNotice } from "@/components/CrashNoteNotice"
import { lazy, Suspense, useEffect, useState } from "react"
import { Anchor, AppShell, Badge, Divider, Group, NavLink, Stack, Text, Tooltip } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { Fragment } from "react"
import { api, isTauri, onActivity, startUpdateEvents, startWatcherEvents } from "@/lib/api"
import { ErrorBoundary } from "@/components/ErrorBoundary"
import { Reveal } from "@/components/Reveal"
import { ChangelogModal } from "@/components/ChangelogModal"
import { CommandPalette } from "@/components/CommandPalette"
import { WelcomeDialog } from "@/components/WelcomeDialog"
import { go, type ScreenId } from "@/lib/nav"
import { Overview } from "@/screens/Overview"
const Health = lazy(() => import("@/screens/Health").then((m) => ({ default: m.Health })))
const Optimizations = lazy(() => import("@/screens/Optimizations").then((m) => ({ default: m.Optimizations })))
const Benchmarks = lazy(() => import("@/screens/Benchmarks").then((m) => ({ default: m.Benchmarks })))
const Fans = lazy(() => import("@/screens/Fans").then((m) => ({ default: m.Fans })))
const Profiles = lazy(() => import("@/screens/Profiles").then((m) => ({ default: m.Profiles })))
const RestoreLog = lazy(() => import("@/screens/RestoreLog").then((m) => ({ default: m.RestoreLog })))
const MouseTest = lazy(() => import("@/screens/MouseTest").then((m) => ({ default: m.MouseTest })))
const SettingsScreen = lazy(() => import("@/screens/Settings").then((m) => ({ default: m.SettingsScreen })))
const HelpScreen = lazy(() => import("@/screens/Help").then((m) => ({ default: m.HelpScreen })))
const Sonar = lazy(() => import("@/screens/Sonar").then((m) => ({ default: m.Sonar })))
const FramePacing = lazy(() => import("@/screens/FramePacing").then((m) => ({ default: m.FramePacing })))
const TempSound = lazy(() => import("@/screens/TempSound").then((m) => ({ default: m.TempSound })))
const Monitors = lazy(() => import("@/screens/Monitors").then((m) => ({ default: m.Monitors })))
const WakeReport = lazy(() => import("@/screens/WakeReport").then((m) => ({ default: m.WakeReport })))
const VramWatcher = lazy(() => import("@/screens/VramWatcher").then((m) => ({ default: m.VramWatcher })))
const Radar = lazy(() => import("@/screens/Radar").then((m) => ({ default: m.Radar })))

const screens: { id: ScreenId; label: string; el: React.ComponentType }[] = [
  { id: "overview", label: "Home", el: Overview },
  { id: "health", label: "Health check", el: Health },
  { id: "optimizations", label: "Optimizations", el: Optimizations },
  { id: "benchmarks", label: "Benchmarks", el: Benchmarks },
  { id: "fans", label: "Fans", el: Fans },
  { id: "radar", label: "Wi-Fi radar", el: Radar },
  { id: "sonar", label: "Desk sonar", el: Sonar },
  { id: "mouse", label: "Mouse test", el: MouseTest },
  { id: "monitors", label: "Monitors", el: Monitors },
  { id: "wake", label: "Who woke my PC", el: WakeReport },
  { id: "pacing", label: "Frame pacing", el: FramePacing },
  { id: "tempsound", label: "Temperature sound", el: TempSound },
  { id: "vramwatch", label: "GPU memory watcher", el: VramWatcher },
  { id: "profiles", label: "Games", el: Profiles },
  { id: "restore", label: "Restore & log", el: RestoreLog },
  { id: "settings", label: "Settings", el: SettingsScreen },
  { id: "help", label: "Help", el: HelpScreen },
]

// Grouped by job: check, tune, measure, then the app itself.
const groups: ScreenId[][] = [["overview", "profiles"], ["health", "radar", "sonar", "mouse", "monitors", "pacing", "vramwatch", "tempsound", "wake", "benchmarks"], ["optimizations", "fans"], ["restore", "settings", "help"]]

const fromHash = (): ScreenId => {
  const raw = window.location.hash.replace("#/", "").split("?")[0]
  const h = raw === "upgrades" ? "profiles" : raw // Game upgrades now live on each game's page
  return screens.find((s) => s.id === h)?.id ?? "overview"
}

const linkText = { restore: "View log", benchmarks: "View run", health: "View", fans: "View" } as const

export function App() {
  const [screen, setScreen] = useState<ScreenId>(fromHash)
  const [version, setVersion] = useState("")

  useEffect(() => {
    const onHash = () => setScreen(fromHash())
    window.addEventListener("hashchange", onHash)
    api.getAppVersion().then(setVersion)
    startWatcherEvents().catch(() => {})
    startUpdateEvents().catch(() => {})
    // Every action confirms itself in a short notification, with a link to the record.
    let first = true
    const off = onActivity((a) => {
      if (first || !a) { first = false; return }
      notifications.show({
        message: (
          <Group gap="sm" wrap="nowrap" justify="space-between">
            <Text size="sm">{a.text}</Text>
            {a.link && <Anchor size="sm" onClick={() => go(a.link!)}>{linkText[a.link]}</Anchor>}
          </Group>
        ),
        autoClose: 5000,
      })
    })
    return () => { window.removeEventListener("hashchange", onHash); off() }
  }, [])

  const current = screens.find((s) => s.id === screen)!
  const Screen = current.el

  return (
    <>
    <ChangelogModal />
    <WelcomeDialog />
    <CommandPalette />
    <AppShell navbar={{ width: 216, breakpoint: 0 }} padding="xl">
      <AppShell.Navbar p="sm">
        <AppShell.Section>
          <Reveal transition="fade-right" duration={500}><Text ff="monospace" fw={700} size="lg" px="sm" py="xs" mb="sm">Lathe</Text></Reveal>
        </AppShell.Section>
        <AppShell.Section grow>
          <Stack gap={2}>
            {groups.map((ids, i) => (
              <Fragment key={i}>
                {i > 0 && <Divider my="xs" />}
                {ids.map((id) => {
                  const s = screens.find((x) => x.id === id)!
                  return <NavLink key={s.id} label={s.label} href={`#/${s.id}`} aria-current={s.id === screen ? "page" : undefined} active={s.id === screen} variant="light" />
                })}
              </Fragment>
            ))}
          </Stack>
        </AppShell.Section>
        <AppShell.Section>
          <Group gap="xs" px="sm" py="xs">
            <Text size="xs" c="dimmed">v{version}</Text>
            <Text size="xs" c="dimmed">Ctrl+K to search</Text>
            {!isTauri() && (
              <Tooltip label="You are looking at the browser preview. Every number and name here is sample data. The desktop app shows what your PC really reports, or says it can't.">
                <Badge size="sm" color="orange" variant="light">Sample data</Badge>
              </Tooltip>
            )}
          </Group>
        </AppShell.Section>
      </AppShell.Navbar>
      <AppShell.Main>
        <CrashNoteNotice />
        <Reveal key={screen}><ErrorBoundary what={current.label}><Suspense fallback={null}><Screen /></Suspense></ErrorBoundary></Reveal>
      </AppShell.Main>
    </AppShell>
    </>
  )
}
