// "What changed between two scans?" The backend compares the findings of two saved scans; this file holds the
// shape of its answer, the words, and a sample for the browser preview only.
export interface CompareItem { id: string; title: string; was: number; now: number }
export interface Comparison {
  earlier: string
  later: string
  /** One of the scans was saved before findings were kept: nothing is claimed about it. */
  unknown: boolean
  new: CompareItem[]
  resolved: CompareItem[]
  changed: CompareItem[]
  same: number
}

export const compareText = (c: Comparison): string => {
  if (c.unknown) return "One of these scans was saved before findings were kept, so they can't be compared."
  if (!c.new.length && !c.resolved.length && !c.changed.length) return "No difference in findings between these two scans."
  return `${c.new.length} new, ${c.resolved.length} no longer found, ${c.changed.length} changed.`
}

const records = (n: number) => `${n} record${n === 1 ? "" : "s"}`
/** "2 records then, 5 now". Evidence is counted, never numbered, because the numbering shifts between scans. */
export const evidenceText = (i: CompareItem): string => `${records(i.was)} then, ${records(i.now)} now`

/** Sample for the browser only. The oldest sample scan has no saved findings, so comparing with it shows the unknown state. */
export const sampleComparison = (a: string, b: string, oldest: string): Comparison => {
  const [earlier, later] = a <= b ? [a, b] : [b, a]
  const base = { earlier, later, new: [], resolved: [], changed: [], same: 0 }
  if (earlier === oldest || later === oldest) return { ...base, unknown: true }
  return {
    ...base,
    unknown: false,
    new: [{ id: "disk.errors", title: "The disk reported read errors", was: 0, now: 1 }],
    resolved: [{ id: "gpu.hang", title: "The graphics driver stopped responding and recovered", was: 1, now: 0 }],
    changed: [{ id: "crash.bugcheck", title: "Windows crashed with a blue screen", was: 2, now: 5 }],
    same: 1,
  }
}
