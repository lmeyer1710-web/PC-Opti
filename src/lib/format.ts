const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

const parts = (s: string) => {
  const m = /^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}))?/.exec(s)
  return m ? { month: MONTHS[Number(m[2]) - 1], day: Number(m[3]), time: m[4] ? `${m[4]}:${m[5]}` : "" } : null
}

/** The one date style in the app: "18 Dec". Anything that isn't a timestamp comes back unchanged. */
export function day(s: string): string {
  const p = parts(s)
  return p ? `${p.day} ${p.month}` : s
}

/** A date with its time, "18 Dec, 02:10". */
export function when(s: string): string {
  const p = parts(s)
  return p ? `${p.day} ${p.month}${p.time ? `, ${p.time}` : ""}` : s
}
