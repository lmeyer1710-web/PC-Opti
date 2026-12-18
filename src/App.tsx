import { useEffect, useState } from "react"
import { Sidebar, SidebarContent, SidebarFooter, SidebarHeader, SidebarMenu, SidebarMenuButton, SidebarMenuItem } from "@/components/ui/sidebar"
import { TooltipProvider } from "@/components/ui/tooltip"
import { api, isTauri, onActivity, type Activity, type SystemInfo } from "@/lib/api"
import { go, type ScreenId } from "@/lib/nav"
import { useTelemetry } from "@/lib/useTelemetry"
import { Overview } from "@/screens/Overview"
import { Health } from "@/screens/Health"
import { Benchmarks } from "@/screens/Benchmarks"
import { Optimizations } from "@/screens/Optimizations"
import { Profiles } from "@/screens/Profiles"
import { RestoreLog } from "@/screens/RestoreLog"
import { SettingsScreen } from "@/screens/Settings"

const screens = [
  { id: "overview", label: "Overview", el: Overview },
  { id: "health", label: "Health check", el: Health },
  { id: "optimizations", label: "Optimizations", el: Optimizations },
  { id: "benchmarks", label: "Benchmarks", el: Benchmarks },
  { id: "profiles", label: "Game profiles", el: Profiles },
  { id: "restore", label: "Restore & log", el: RestoreLog },
  { id: "settings", label: "Settings", el: SettingsScreen },
] as const satisfies readonly { id: ScreenId; label: string; el: () => React.JSX.Element | null }[]

const fromHash = (): ScreenId => {
  const h = window.location.hash.replace("#/", "").split("?")[0]
  return (screens.find((s) => s.id === h)?.id ?? "overview") as ScreenId
}

export function App() {
  const [screen, setScreen] = useState<ScreenId>(fromHash)
  const [sys, setSys] = useState<SystemInfo | null>(null)
  const [activity, setActivity] = useState<Activity | null>(null)
  const [version, setVersion] = useState("")
  useEffect(() => onActivity(setActivity), [])
  useEffect(() => { api.getAppVersion().then(setVersion) }, [])

  useEffect(() => {
    api.getSystemInfo().then(setSys)
    const onHash = () => setScreen(fromHash())
    window.addEventListener("hashchange", onHash)
    return () => window.removeEventListener("hashchange", onHash)
  }, [])

  const current = screens.find((s) => s.id === screen)!
  const index = screens.indexOf(current) + 1
  const tel = useTelemetry()
  const now = tel[tel.length - 1]
  const Screen = current.el

  return (
    <TooltipProvider>
      <div className="flex h-screen overflow-hidden bg-bg">
        <Sidebar>
          <SidebarHeader>
            <span className="caption text-fg">PC-Opti</span>
          </SidebarHeader>
          <SidebarContent>
            <SidebarMenu>
              {screens.map((s, i) => (
                <SidebarMenuItem key={s.id}>
                  <SidebarMenuButton isActive={s.id === screen} onClick={() => go(s.id)}>
                    <span className="w-5 text-fg-dim">{String(i + 1).padStart(2, "0")}</span>
                    {s.label}
                  </SidebarMenuButton>
                </SidebarMenuItem>
              ))}
            </SidebarMenu>
          </SidebarContent>
          <SidebarFooter className="p-0">
            <div className="grid grid-cols-2 divide-x divide-seam border-b border-seam">
              <div className="flex flex-col px-4 py-2"><span className="caption">CPU</span><span>{now.cpuTemp.toFixed(0)} °C</span></div>
              <div className="flex flex-col px-4 py-2"><span className="caption">GPU</span><span>{now.gpuTemp.toFixed(0)} °C</span></div>
            </div>
            <div className="caption px-4 py-3">v{version} · {isTauri() ? "Tauri" : "Browser preview"}</div>
          </SidebarFooter>
        </Sidebar>

        <div className="flex min-w-0 flex-1 flex-col">
          <header className="flex h-12 shrink-0 items-stretch border-b border-seam">
            <div className="flex items-center gap-3 border-r border-seam px-6">
              <span className="caption text-fg-dim">{String(index).padStart(2, "0")}</span>
              <h1 className="text-title font-semibold">{current.label}</h1>
            </div>
            {activity && (
              <div role="status" aria-live="polite" className="flex min-w-0 items-center gap-3 px-4 text-fg-muted">
                <span className="text-fg-dim">{activity.time}</span>
                <span className="truncate text-fg">{activity.text}</span>
                {activity.link && activity.link !== screen && (
                  <button className="shrink-0 text-cyan underline-offset-4 hover:underline" onClick={() => go(activity.link!)}>
                    {activity.link === "restore" ? "View log" : activity.link === "benchmarks" ? "View run" : "View"}
                  </button>
                )}
              </div>
            )}
            <div className="ml-auto flex shrink-0 items-stretch text-fg-muted">
              {sys && (
                <>
                  <span className="flex items-center gap-2 border-l border-seam px-4"><span className="caption">CPU</span>{sys.cpu.replace("AMD ", "")}</span>
                  <span className="flex items-center gap-2 border-l border-seam px-4"><span className="caption">GPU</span>{sys.gpu.replace("NVIDIA GeForce ", "")}</span>
                  <span className="flex items-center gap-2 border-l border-seam px-4"><span className="caption">OS</span>{sys.windows}</span>
                </>
              )}
              {!isTauri() && <span className="caption flex items-center border-l border-seam px-4 text-risk-medium">Mock data</span>}
            </div>
          </header>
          <main className="flex min-h-0 flex-1 flex-col overflow-auto p-6 [&>*]:flex-1">
            <Screen key={screen} />
          </main>
        </div>
      </div>
    </TooltipProvider>
  )
}
