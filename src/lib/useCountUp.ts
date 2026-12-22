import { useEffect, useRef, useState } from "react"
import { useMotion } from "@/lib/motion"

/** Counts from 0 up to `target` once, easing out. With animations off it returns the target at once. */
export function useCountUp(target: number | null, ms = 700): number | null {
  const motion = useMotion()
  const [value, setValue] = useState<number | null>(target != null && motion ? 0 : target)
  const done = useRef(false)
  useEffect(() => {
    if (target == null || !motion || done.current) { setValue(target); return }
    let frame = 0
    const start = performance.now()
    const tick = (now: number) => {
      const t = Math.min(1, (now - start) / ms)
      setValue(target * (1 - Math.pow(1 - t, 3)))
      if (t < 1) frame = requestAnimationFrame(tick)
      else done.current = true
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [target, motion, ms])
  return value
}
