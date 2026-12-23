import { useCallback, useEffect, useState } from "react"
import { NetworkLog } from "@/components/NetworkLog"
import { api, isTauri } from "@/lib/api"
import { sampleNetStatus, sampleNetSummary, type NetStatus, type NetSummary } from "@/lib/netLog"

/**
 * Loads the network log for the desktop app. If the app has no such command (an older build), the section says
 * nothing rather than show an error. The browser preview shows invented figures under a sample label.
 */
export function NetworkLogSection() {
  const desktop = isTauri()
  const [status, setStatus] = useState<NetStatus | null>(desktop ? null : sampleNetStatus)
  const [summary, setSummary] = useState<NetSummary | null>(desktop ? null : sampleNetSummary)
  const [hours, setHours] = useState(6)

  const load = useCallback(async (h: number) => {
    try {
      const [st, su] = await Promise.all([api.netLogStatus(), api.netLogSummary(h)])
      setStatus(st)
      setSummary(su)
    } catch { setStatus(null) }
  }, [])

  useEffect(() => {
    if (!desktop) return
    void load(hours)
    const t = window.setInterval(() => void load(hours), 30_000)
    return () => window.clearInterval(t)
  }, [desktop, hours, load])

  if (!status) return null
  return (
    <NetworkLog
      status={status} summary={summary} hours={hours} sample={!desktop}
      onHours={setHours}
      onEnabled={(on) => { void api.netLogSetEnabled(on).then((s) => { if (s) setStatus(s) }).catch(() => {}) }}
      onClear={() => { void api.netLogClear().then(() => load(hours)).catch(() => {}) }}
    />
  )
}
