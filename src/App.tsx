import { useEffect, useState } from "react"
import { Sidebar, SidebarContent, SidebarFooter, SidebarHeader, SidebarMenu, SidebarMenuButton, SidebarMenuItem } from "@/components/ui/sidebar"
import { TooltipProvider } from "@/components/ui/tooltip"
import { api, isTauri, type SystemInfo } from "@/lib/api"
import { useTelemetry } from "@/lib/useTelemetry"
import { Overview } from "@/screens/Overview"
import { Optimizations } from "@/screens/Optimizations"
import { Profiles } from "@/screens/Profiles"
import { RestoreLog } from "@/screens/RestoreLog"
import { SettingsScreen } from "@/screens/Settings"

const screens = [
  { id: "overview", label: "Overview", el: Overview },
  { id: "optimizations", label: "Optimizations", el: Optimizations },
  { id: "profiles", label: "Game profiles", el: Profiles },
  { id: "restore", label: "Restore & log", el: RestoreLog },
  { id: "settings", label: "Settings", el: SettingsScreen },
] as const

type ScreenId = (typeof screens)[number]["id"]

const fromHash = (): ScreenId => {
  const h = window.location.hash.replace("#/", "")
  return (screens.find((s) => s.id === h)?.id ?? "overview") as ScreenId
}

export function App() {
  const [screen, setScreen] = useState<ScreenId>(fromHash)
  const [sys, setSys] = useState<SystemInfo | null>(null)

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
                  <SidebarMenuButton isActive={s.id === screen} onClick={() => { window.location.hash = `#/${s.id}` }}>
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
            <div className="caption px-4 py-3">v0.3.0 · {isTauri() ? "Tauri" : "Browser preview"}</div>
          </SidebarFooter>
        </Sidebar>

        <div className="flex min-w-0 flex-1 flex-col">
          <header className="flex h-12 shrink-0 items-stretch border-b border-seam">
            <div className="flex items-center gap-3 border-r border-seam px-6">
              <span className="caption text-fg-dim">{String(index).padStart(2, "0")}</span>
              <h1 className="text-title font-semibold">{current.label}</h1>
            </div>
            <div className="ml-auto flex items-stretch text-fg-muted">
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
            <Screen />
          </main>
        </div>
      </div>
    </TooltipProvider>
  )
}
