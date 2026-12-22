import { useEffect, useRef } from "react"
import { Box } from "@mantine/core"
import { useMotion } from "@/lib/motion"
import { afterglow, blipAngle, blipPoint, ripplePhase, sweepAngle } from "@/lib/radarGeometry"
import type { Movement, RadarBlip, RadarLink } from "@/lib/wifi"

const SIZE = 400
const C = SIZE / 2
const R = 184
const RIPPLES = 3
const TRAIL = 9
const TRAIL_DEG = 5

interface Props {
  connected: RadarLink | null
  nearby: RadarBlip[]
  movement: Movement
  /** False when Wi-Fi can't be read: nothing is being scanned, so the sweep stays off. */
  scanning?: boolean
}

/** A pie slice from the top going `deg` degrees anticlockwise: the sweep's fading tail is built from these. */
const wedge = (from: number, to: number) => {
  const p = (d: number) => `${C + R * Math.sin((d * Math.PI) / 180)} ${C - R * Math.cos((d * Math.PI) / 180)}`
  return `M ${C} ${C} L ${p(from)} A ${R} ${R} 0 0 0 ${p(to)} Z`
}

const ringColor = "var(--mantine-color-dark-4)"
const dim = "var(--mantine-color-dark-2)"
const accent = "var(--mantine-color-lathe-5)"
const warn = "var(--mantine-color-orange-5)"

/**
 * The radar dial: this PC in the centre, the connected network and the ones around it at a distance that follows
 * their signal strength. Wi-Fi gives no direction, so the angle only spreads the networks out.
 * With animations off it is a still picture with every network fully lit. With them on, a sweep turns, networks
 * glow as it passes, and ripples leave the centre while something is moving. Only opacity and position change.
 */
export function RadarDisplay({ connected, nearby, movement, scanning = true }: Props) {
  const motion = useMotion()
  const sweep = useRef<SVGGElement>(null)
  const dots = useRef(new Map<string, SVGGElement>())
  const shown = useRef(new Map<string, { x: number; y: number }>())
  const ripples = useRef<(SVGCircleElement | null)[]>([])
  const latest = useRef({ connected, nearby, movement })
  latest.current = { connected, nearby, movement }

  useEffect(() => {
    const paint = (ms: number, animate: boolean) => {
      const { connected: link, nearby: others, movement: mv } = latest.current
      const deg = sweepAngle(ms)
      sweep.current?.setAttribute("transform", `rotate(${deg} ${C} ${C})`)
      const all: (RadarBlip | RadarLink)[] = [...(link ? [link] : []), ...others]
      for (const b of all) {
        const el = dots.current.get(b.alias)
        if (!el) continue
        const target = blipPoint(b.alias, b.signal, C, C, R)
        const now = shown.current.get(b.alias) ?? target
        // Slide a little each frame so a signal change moves the dot instead of jumping it.
        const next = animate ? { x: now.x + (target.x - now.x) * 0.12, y: now.y + (target.y - now.y) * 0.12 } : target
        shown.current.set(b.alias, next)
        el.setAttribute("transform", `translate(${next.x} ${next.y})`)
        el.setAttribute("opacity", String(animate ? 0.3 + 0.7 * afterglow(deg, blipAngle(b.alias)) : 0.9))
      }
      ripples.current.forEach((c, k) => {
        if (!c) return
        const on = animate && mv === "moving"
        const p = ripplePhase(ms, k, RIPPLES)
        c.setAttribute("opacity", on ? String(0.7 * (1 - p)) : "0")
        c.setAttribute("r", String(on ? 8 + p * (R - 8) : 8))
      })
    }
    if (!motion) {
      paint(0, false)
      return
    }
    let id = 0
    const frame = (ms: number) => { paint(ms, true); id = requestAnimationFrame(frame) }
    id = requestAnimationFrame(frame)
    return () => cancelAnimationFrame(id)
  }, [motion, connected, nearby, movement])

  const label = connected
    ? `Wi-Fi radar. Connected network at ${connected.signal} percent signal, ${nearby.length} other networks nearby. ${movement === "moving" ? "Movement detected." : ""}`
    : "Wi-Fi radar. No connected network."
  const moving = movement === "moving"

  return (
    <Box component="svg" viewBox={`0 0 ${SIZE} ${SIZE}`} role="img" aria-label={label} w="100%" maw={460}>
      {[0.25, 0.5, 0.75, 1].map((f) => <circle key={f} cx={C} cy={C} r={R * f} fill="none" stroke={ringColor} strokeWidth={1} />)}
      <line x1={C - R} y1={C} x2={C + R} y2={C} stroke={ringColor} strokeWidth={1} />
      <line x1={C} y1={C - R} x2={C} y2={C + R} stroke={ringColor} strokeWidth={1} />
      {Array.from({ length: RIPPLES }, (_, k) => (
        <circle key={k} ref={(el) => { ripples.current[k] = el }} cx={C} cy={C} r={8} fill="none" stroke={warn} strokeWidth={2} opacity={0} />
      ))}
      {motion && scanning && (
        <g ref={sweep}>
          {Array.from({ length: TRAIL }, (_, i) => <path key={i} d={wedge(-i * TRAIL_DEG, -(i + 1) * TRAIL_DEG)} fill={accent} opacity={0.2 * (1 - i / TRAIL)} />)}
          <line x1={C} y1={C} x2={C} y2={C - R} stroke={accent} strokeWidth={2} />
        </g>
      )}
      {nearby.map((b) => (
        <g key={b.alias} ref={(el) => { if (el) dots.current.set(b.alias, el); else dots.current.delete(b.alias) }} transform={`translate(${blipPoint(b.alias, b.signal, C, C, R).x} ${blipPoint(b.alias, b.signal, C, C, R).y})`}>
          <circle r={4.5} fill={dim} />
        </g>
      ))}
      {connected && (
        <g key={connected.alias} ref={(el) => { if (el) dots.current.set(connected.alias, el); else dots.current.delete(connected.alias) }} transform={`translate(${blipPoint(connected.alias, connected.signal, C, C, R).x} ${blipPoint(connected.alias, connected.signal, C, C, R).y})`}>
          <circle r={7} fill={accent} />
          <circle r={12} fill="none" stroke={accent} strokeWidth={1} />
        </g>
      )}
      <circle cx={C} cy={C} r={7} fill={moving ? warn : "var(--mantine-color-dark-0)"} />
    </Box>
  )
}
